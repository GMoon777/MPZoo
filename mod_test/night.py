"""Unattended night run of every two-PC test, with a written report. No mouse, no keyboard.
  python night.py              -> all phases (about 1 h 15)
  python night.py --soak 120   -> length of the endurance phase in minutes (default 40)
  python night.py --keep       -> leave both games running at the end (default: both are closed)
Phases, each one on freshly restarted games so that a crash in one does not spoil the others:
  A  autotest.py   : known-good checks + staff + rating (first run in the game for the last two)
  B  endurance     : the session of phase A is left running; drift measured every 5 minutes
  C  autotest2.py  : undo / redo, barriers, terrain between the two PCs (never run before: riskiest, hence after B)
  D  hub probe     : opens the research screen on PC 2 from Lua and looks at what the mod still sees
The games are started the usual way only (Steam on PC 1, the PZ2Launch scheduled task on PC 2).
Report: H:\\Planete zoo 2\\reports\\Essai de nuit.md   Logs: mod_test\\logs\\night_<date>\\"""
import sys, os, time, datetime, re, shutil
from tlib import *
P = __import__('lanconf').USER + '@' + IP
ARGS = sys.argv[1:]
SOAK = int(ARGS[ARGS.index('--soak') + 1]) if '--soak' in ARGS else 40
STAMP = datetime.datetime.now().strftime('%Y-%m-%d_%H%M')
LOGD = os.path.join(HERE, 'logs', 'night_' + STAMP); os.makedirs(LOGD, exist_ok=True)
REPORT = os.path.join(os.path.dirname(HERE), 'reports', 'Essai de nuit.md')
OUT = []
def say(s=''):
    OUT.append(s)
    try: print(s, flush=True)
    except Exception: pass
    open(REPORT, 'w', encoding='utf8').write('\n'.join(OUT) + '\n')   # rewritten at every line: a report exists even if the run is cut short
def now(): return datetime.datetime.now().strftime('%H:%M:%S')
def ssh(c, timeout=30): return sh(['ssh', '-o', 'BatchMode=yes', '-o', 'ConnectTimeout=8', P, c], timeout=timeout)
def running(pc):
    out = sh(['tasklist', '/fi', 'imagename eq PlanetZoo2.exe'], timeout=30) if pc == 1 else ssh('tasklist /fi "imagename eq PlanetZoo2.exe"')
    return 'PlanetZoo2.exe' in out
def crash_windows():
    """the crash reporter must never be sent: close it by process id, on both PCs, and say so"""
    found = []
    for pc in (1, 2):
        out = sh(['tasklist', '/fo', 'csv', '/nh'], timeout=30) if pc == 1 else ssh('tasklist /fo csv /nh')
        for name, pid in re.findall(r'"(crash_reporter\.exe)","(\d+)"', out, re.I):   # the game's own reporter only, by exact name
            found.append('PC%d %s' % (pc, name))
            if pc == 1: sh(['taskkill', '/f', '/pid', pid], timeout=30)
            else: ssh('taskkill /f /pid ' + pid)
    return found
def health(label):
    """one line on whether both games are there and answering; returns True when both answer"""
    r = []
    for pc in (1, 2):
        run = running(pc); up = alive(pc) if run else False
        r.append('PC%d %s' % (pc, 'repond' if up else ('FIGE (processus present, pas de reponse)' if run else 'ARRETE (processus absent)')))
    c = crash_windows()
    say('- %s %s : %s%s' % (now(), label, ', '.join(r), (' ; fenetre de plantage fermee sans envoi : ' + ', '.join(c)) if c else ''))
    return all('repond' in x and 'FIGE' not in x for x in r)
def save_logs(tag):
    try:
        shutil.copy(os.path.join(HERE, 'dev', 'out.log'), os.path.join(LOGD, tag + '_pc1.log'))
        sh(['scp', '-q', '-o', 'BatchMode=yes', P + ':H:/Planete zoo 2/mod_test/dev/out.log', os.path.join(LOGD, tag + '_pc2.log')], timeout=120)
    except Exception as e: say('- journaux %s non copies : %s' % (tag, e))
def lines(text, pat): return [l for l in text.splitlines() if re.search(pat, l)]
def run_test(script, timeout):
    out = sh([sys.executable, os.path.join(HERE, script), '--restart'], timeout=timeout)
    open(os.path.join(LOGD, script.replace('.py', '.txt')), 'w', encoding='utf8').write(out)
    res = lines(out, r'^(PASS|FAIL) ')
    n = sum(1 for l in res if l.startswith('PASS'))
    say('**%d / %d reussis**%s' % (n, len(res), '' if res else ' (aucun resultat : le script n\'a pas pu demarrer, voir ' + script.replace('.py', '.txt') + ')'))
    say(); say('```'); [say(l[:230]) for l in res]; say('```')
    fails = [l for l in res if l.startswith('FAIL')]
    return n, len(res), fails
def stop_games():
    sh(['taskkill', '/f', '/im', 'PlanetZoo2.exe'], timeout=30); ssh('taskkill /f /im PlanetZoo2.exe'); time.sleep(5); crash_windows()

T0 = time.time()
say('# Essai de nuit du mod co-op (%s)' % STAMP.replace('_', ' a '))
say(); say('Lance par `python night.py`. Aucune souris ni clavier : les deux jeux sont pilotes par le mod. Journaux bruts : `mod_test\\logs\\night_%s\\`.' % STAMP)
say(); say('Version : `%s`' % open(os.path.join(HERE, 'dev', 'version.lua')).read().strip())
TOT = [0, 0]; FAILS = []

# ---------------------------------------------------------------- A
say(); say('## A. Banc principal (`autotest.py --restart`)'); say()
try:
    n, m, f = run_test('autotest.py', 1500); TOT[0] += n; TOT[1] += m; FAILS += f
except Exception as e: say('ERREUR du lanceur : %r' % e)
okA = health('apres le banc principal')
say(); say('### Premier passage en jeu des modules ecrits jeu ferme'); say()
if okA:
    a, b = both("MPZ.StaffSync and MPZ.StaffSync.Roster() or 'no staffsync'")
    say('- Liste des employes identique sur les deux PC (cles communes) : **%s**' % ('oui' if a == b and ':' in a else 'NON'))
    say('  - PC1 : `%s`' % a[:700]); say('  - PC2 : `%s`' % b[:700])
    a, b = both("MPZ.StaffSync and MPZ.StaffSync.Names() or '-'"); say('- Noms PC1 : `%s`' % a[:500]); say('- Noms PC2 : `%s`' % b[:500])
    a, b = both("MPZ.StaffSync and MPZ.StaffSync.State() or '-'"); say('- Compteurs employes : `%s` / `%s`' % (a, b))
    a, b = both("MPZ.RatingSync and MPZ.RatingSync.State() or 'no ratingsync'"); say('- Reputation : `%s` / `%s`' % (a, b))
    CH = "(function() local ok, r = pcall(function() local t = {} api.world.GetWorldAPIs().ChallengeManager:WorldSave(t) return MPZ.dump(t) end) return (tostring(r):gsub('%s+', ' ')):sub(1, 900) end)()"
    a, b = both(CH); say('- Defis, etat enregistre par le jeu (les tirages sont aleatoires, donc attendus differents) : **%s**' % ('identiques' if a == b else 'differents'))
    say('  - PC1 : `%s`' % a); say('  - PC2 : `%s`' % b)
    for pc in (1, 2):
        log = open(os.path.join(HERE, 'dev', 'out.log'), encoding='utf8', errors='replace').read() if pc == 1 else ssh('findstr /c:"SESSION" /c:"NOT SENT" /c:"record error" /c:"patch error" "H:\\Planete zoo 2\\mod_test\\dev\\out.log"', 60)
        log = log[log.rfind('SESSION start'):]
        for l in lines(log, r'SESSION \w+ module|NOT SENT|record error|patch error|no function')[:14]: say('  - PC%d `%s`' % (pc, l.strip()[:220]))
save_logs('A')

# ---------------------------------------------------------------- B
say(); say('## B. Endurance (%d min sur la session du banc principal)' % SOAK); say()
if okA:
    say('| Heure | Ecart d\'horloge (s de jeu) | Visiteurs PC1 / PC2 | Reputation, note, cible PC1 | PC2 | Pieces identiques | Employes identiques | Refus/erreurs PC1, PC2 | Animaux PC1 / PC2 | Veille de derive (invite) |'); say('|---|---|---|---|---|---|---|---|---|---|')
    ST = "(function() local s=MPZ.Coop.tStats return s.nRefused..'/'..s.nError end)()"
    tEnd = time.time() + SOAK * 60; worst = 0.0; dead = False
    while True:
        if not (running(1) and running(2) and alive(1) and alive(2)): dead = True; break
        e = val(2, "string.format('%.3f', MPZ.SimSync.nErr)"); g = both("api.world.GetWorldAPIs().guests:GetNumGuests()")
        r = both("MPZ.RatingSync and MPZ.RatingSync.Read() or '-'"); p = both(PARTS); ro = both("MPZ.StaffSync and MPZ.StaffSync.Roster() or '-'"); st = both(ST); an = both("MPZ.AnimalSync.List():match('^%d+')"); dr = val(2, "MPZ.Drift and MPZ.Drift.State():match('diff=.- last') or '-'")
        try: worst = max(worst, abs(float(e)))
        except ValueError: pass
        say('| %s | %s | %s / %s | %s | %s | %s | %s | %s, %s | %s / %s | %s |' % (now(), e, g[0], g[1], r[0], r[1], 'oui' if p[0] == p[1] else 'NON', 'oui' if ro[0] == ro[1] else 'NON', st[0], st[1], an[0], an[1], dr))
        if time.time() >= tEnd: break
        time.sleep(min(300, max(1, tEnd - time.time())))
    say(); say('Plus grand ecart d\'horloge releve : %.3f s de jeu.' % worst)
    if dead: say(); say('**Un jeu a cesse de repondre pendant l\'endurance.**'); health('pendant l\'endurance')
    else:
        out = sh([sys.executable, os.path.join(HERE, 'simcmp.py')], timeout=120); say(); say('Sonde complete en fin d\'endurance :'); say('```'); [say(l[:200]) for l in out.splitlines()[:40]]; say('```')
    save_logs('B')
    sh([sys.executable, os.path.join(HERE, 'session.py'), 'collect'], timeout=300)
else: say('Non faite : les jeux ne repondaient pas apres le banc principal.')

# ---------------------------------------------------------------- C
say(); say('## C. Annuler / retablir, barrieres, terrain (`autotest2.py --restart`)'); say()
try:
    n, m, f = run_test('autotest2.py', 1500); TOT[0] += n; TOT[1] += m; FAILS += f
except Exception as e: say('ERREUR du lanceur : %r' % e)
okC = health('apres le deuxieme banc')
if okC:
    for pc in (1, 2):
        log = open(os.path.join(HERE, 'dev', 'out.log'), encoding='utf8', errors='replace').read() if pc == 1 else ssh('findstr /c:"SESSION start" /c:"reply " /c:"TER " /c:"local barrier" "H:\\Planete zoo 2\\mod_test\\dev\\out.log"', 60)
        log = log[log.rfind('SESSION start'):]
        for l in lines(log, r'reply (REFUSED|ERROR)|TER |local barrier|LAN (error|.*refused)')[:12]: say('  - PC%d `%s`' % (pc, l.strip()[:220]))
save_logs('C')

# ---------------------------------------------------------------- C2
say(); say('## C2. Synchronisation complete, veille de derive, animaux (`autotest3.py --restart`)'); say()
try:
    n, m, f = run_test('autotest3.py', 1800); TOT[0] += n; TOT[1] += m; FAILS += f
except Exception as e: say('ERREUR du lanceur : %r' % e)
okC = health('apres le banc de synchronisation') or okC
save_logs('C2')

# ---------------------------------------------------------------- D
say(); say('## D. Sonde de l\'ecran « hub » (recherche, marche aux animaux, stockage)'); say()
say('Question : quand un joueur ouvre cet ecran, le mod continue-t-il de tourner, le lien tient-il, et les interceptions du zoo restent-elles en place ? Essai sur le PC 2 seulement, en dernier, car on ne sait pas en revenir sans clic.'); say()
if okC or (running(1) and running(2) and alive(1) and alive(2)):
    lua(2, "MPZ.W0 = api.world.GetWorldAPIs() return 'x'", 3)
    probe = lambda: lua(2, "return dofile('%sq_hub.lua')" % D, 4)[0]
    say('- %s avant : `%s`' % (now(), probe()))
    hud = val(2, "MPZ.Speed and MPZ.Speed.hud ~= nil")
    if hud == 'true':
        r = lua(2, "local ok, e = pcall(function() MPZ.Speed.hud:OnOpenResearch() end) return tostring(ok) .. ' ' .. tostring(e)", 5)[0]
        say('- %s `MainHUD:OnOpenResearch()` appele sur le PC 2 -> `%s`' % (now(), r))
        for i in range(8):
            time.sleep(5); say('- %s +%d s : `%s`' % (now(), (i + 1) * 5, probe()))
        e = val(1, "MPZ.Coop.tStats.nError"); say('- PC 1 pendant ce temps : repond=%s, erreurs=%s' % (alive(1), e))
    else: say('- Le mod n\'a pas vu le HUD du PC 2 (`MPZ.Speed.hud` = %s) : sonde non faite.' % hud)
    health('apres la sonde du hub')
else: say('Non faite : les jeux ne repondaient pas.')
save_logs('D')

# ---------------------------------------------------------------- end
if '--keep' not in ARGS: stop_games(); say(); say('Les deux jeux ont ete fermes a %s.' % now())
say(); say('## Bilan'); say()
say('- Controles reussis : **%d / %d**' % tuple(TOT))
say('- Duree totale : %d min' % ((time.time() - T0) / 60))
if FAILS:
    say('- Echecs :'); [say('  - `%s`' % l[:230]) for l in FAILS]
sys.exit(0 if not FAILS and TOT[1] else 1)
