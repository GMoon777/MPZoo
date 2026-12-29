"""Two PCs: the career played together. The host starts the first career level (the call the game's own globe makes), the guest
receives it; then the story (chapter, stage, objectives) must stay the host's in both games.
  python career2_test.py [long]   (long: the host then plays the whole level, stage after stage; both games at the main menu, as the orchestrator leaves them for a 'menu' test)"""
import time, sys
from tlib import *
from lanconf import PC1
LONG = 'long' in sys.argv; A = [x for x in sys.argv[1:] if x != 'long']
CODE = A[0] if A else 'Career_Zoo_01_01'
def page(pc, *m):
    for _ in range(4):
        if lua(pc, "MPZ.N.js_push([[%s]]) return 1" % ' '.join("window.__mpzOut.push('%s');" % '\\u001f'.join(x) for x in m), 3)[0] == '1': return
        time.sleep(1)
# the host's "start" loads the career level instead of a save: same calls as CareerZooSelectMode.OnStartNewSelected
HOOK = """local hud=require('StartScreen.Shared.BaseStartScreenMode').GetCurrentMode().startScreenHUD
rawset(hud,'LoadZoo',function() local env=api.game.GetEnvironment() local nw=env:RequireInterface('Interfaces.INextWorldDataManager') local pl=env:RequireInterface('Interfaces.IParkLoadSaveManager')
 local d=require('Database.GameDatabase').GetScenarioData('%s') nw:SetGameMode('ScenarioCareer','ScenarioEdit') nw:SetScenarioCode('%s') nw:SetParkName('Carriere a deux') nw:SetOriginalParkName(d.parkToLoad)
 nw:SetGameDifficulty('Default') pl:RequestLoadParkFromFile(d.parkToLoad) end) return 'hooked'""" % (CODE, CODE)
ENV = "local env=api.world.GetScript(api.world.GetActive()).tEnvironment local sn=env:RequireInterface('Interfaces.IScenarioNarrativeManager') local sm=env:RequireInterface('Interfaces.IScenarioManager') local si=env:RequireInterface('Interfaces.IScenarioIntroManager') "
def fn(s): return "(function() %s return %s end)()" % (ENV, s)
MODE = fn("tostring(sm:GetGameMode())..' '..tostring(sm:GetScenarioCode())..' story='..tostring(sn.bEnabled)")
WHERE = "tostring(MPZ.Career and MPZ.Career.Read())"
OBJ = ENV + "local st=sn.scenarioNarrative:GetStage(sn.nCurrentChapterIndex, sn.nCurrentStageIndex) local o for _,x in ipairs(st.tObjectives) do if not x:IsFinished() then o=o or x end end "
def same(name, ok, sec=40):
    t = time.time(); a, b = both(WHERE)
    while not (a == b and ok(a)) and time.time() - t < sec: time.sleep(3); a, b = both(WHERE)
    return check(name, a == b and ok(a), '%s | %s apres %.0f s' % (a, b, time.time() - t))
lua(1, "MPZ.N.js_push([[MPZ.open()]]) return 1", 2); page(1, ('host', test_save(), '')); time.sleep(2)
lua(2, "MPZ.N.js_push([[MPZ.open()]]) return 1", 2); page(2, ('join', PC1), ('ready', '1')); time.sleep(8)
print('   hook', lua(1, HOOK, 4)[0]); page(1, ('start',)); t = time.time(); skipped = False
while time.time() - t < 420:
    a, b = both('MPZ.Link.State()')
    if 'state=idle session=true' in a and 'state=idle session=true' in b: break
    # the level opens on a cinematic; nobody is there to watch it
    if not skipped and time.time() - t > 60 and 'sandbox' in val(1, 'tostring(api.world.GetActive())'):
        print('   intro', lua(1, ENV + "si.bSkipVO=true pcall(function() si.iCinematicsManager:SkipAll() end) return 'skip asked, story='..tostring(sn.bEnabled)", 5)[0]); skipped = True
    time.sleep(6)
check('niveau de carriere charge chez l\'hote et recu par l\'invite', 'session=true' in a and 'session=true' in b, '%.0f s | %s | %s' % (time.time() - t, a[:70], b[:70]))
if not ('session=true' in a and 'session=true' in b): print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES))); sys.exit(1)
t = time.time()
while time.time() - t < 120 and 'story=true' not in val(1, MODE): time.sleep(5)
time.sleep(10); a, b = both(MODE); check('les deux jeux sont en mode carriere, recit lance', a == b and a.startswith('ScenarioCareer ' + CODE) and 'story=true' in a, (a, b))
print('   ', both("tostring(MPZ.Career and MPZ.Career.State())"))
same('meme chapitre, meme etape, memes objectifs au depart', lambda s: s.count('|') == 2)
w0 = val(1, WHERE)
r = lua(1, OBJ + "if o then o:Finish(true) return 'fini '..tostring(o.nUniqueNarrativeID) end return 'aucun'", 5)[0]; print('   hote', r)
same('objectif fini chez l\'hote : fini chez l\'invite', lambda s: s != w0)
w1 = val(1, WHERE)
r = lua(2, OBJ + "if o then o:Finish(true) return 'fini '..tostring(o.nUniqueNarrativeID) end return 'aucun'", 5)[0]; print('   invite', r)
same('objectif fini par l\'invite : compte pour l\'hote', lambda s: s != w1)
w2 = val(1, WHERE)
lua(1, ENV + "sn:_CompleteObjectives(false) return 1", 5); time.sleep(8)
same('etape terminee chez l\'hote : l\'invite passe a la suivante', lambda s: s.split('|')[:2] != w2.split('|')[:2], 60)
w3 = val(1, WHERE)
lua(2, ENV + "sn:_CompleteObjectives(false) return 1", 5); time.sleep(8)
same('etape terminee par l\'invite : l\'hote passe a la suivante', lambda s: s.split('|')[:2] != w3.split('|')[:2], 60)
MEDAL = fn("(function() local st=sn.scenarioNarrative:GetStage(sn.nCurrentChapterIndex, sn.nCurrentStageIndex) for _,k in ipairs({'tEndEvents','tStartEvents'}) do for _,e in ipairs(st[k] or {}) do if type(e)=='table' and (e.sMedalToUnlock or (e.tData and e.tData.sMedalToUnlock)) then return 'medal' end end end return 'false' end)()")
# The end of stage 1.3 of this level makes the game forget its steps for undo (Events.EventActionClearUndoHistory), each game at its own moment. The
# guest builds before, and presses Ctrl+Z once the host's game has forgotten: nothing goes, in either game, and the zoo is not sent
if not LONG and CODE == 'Career_Zoo_01_01':
    FORGOT = 'tostring(MPZ.Coop.tStats.nForgot or 0)'; SYNCS = "MPZ.Link.State():match('syncs=(%d+)')"; COUNT = "(function() local P,n=api.world.GetWorldAPIs().placement,0 for id=1,30000 do if P:GetPartResourceName(id) then n=n+1 end end return n end)()"
    KEY = "if not api.undo.IsBusy() and api.undo.CanUndo() then api.undo.Undo() end return 1"; s0 = both(SYNCS); f0 = both(FORGOT); at = lambda: tuple(int(x) for x in val(1, WHERE).split('|')[:2])
    POLL = {True: "local N=getmetatable(MPZ.Coop.N).__index if not MPZ.fnPoll0 then MPZ.fnPoll0=N.poll N.poll=function() return -1 end end return 1", False: "if MPZ.fnPoll0 then getmetatable(MPZ.Coop.N).__index.poll=MPZ.fnPoll0 MPZ.fnPoll0=nil end return 1"}
    SPOT = []
    def plants(n):
        """the guest places n plants, where the zoo has room (this level only lets a player build inside the box of its stage: not what is tried here)"""
        for pc in (1, 2): lua(pc, "api.world.GetWorldAPIs().editors:SetIsTutorialActive(false) return 1", 3)
        g = [float(x) for x in val(2, "(function() local W=api.world.GetWorldAPIs() local P=W.placement local PU=W.scenery_puppets for id=1,30000 do local s=P:GetPartResourceName(id) if s and s:find('^Plant_') then local e=PU:PlacementIDToEntityID(id) local v=e and W.transform:CalculateWorldPosition(e) if v then return string.format('%.1f,%.1f,%.1f',v:GetX(),v:GetY(),v:GetZ()) end end end end)()").split(',')]; r = ''
        for x, z in SPOT or [(g[0] + a, g[2] + b) for r_ in (6, 15, 30, 50, 80) for a, b in ((r_, 0), (-r_, 0), (0, r_), (0, -r_))]:
            lua(2, "MPZ.tGroup={sOp='PLACE',sName='Plant_Candelabra_Aloe_Medium_01',n=%d,x=%s,y=%s,z=%s} return dofile('%st_group.lua')" % (n, x, g[1], z, D), 3); t = time.time()
            while time.time() - t < 8 and val(2, 'tostring(MPZ.sGroup)') == 'running': time.sleep(0.3)
            r = val(2, 'tostring(MPZ.sGroup)')
            if 'refused' not in r: SPOT[:] = [(x + 4, z + 4)]; break
        time.sleep(1.5); return r
    def next_stage(w):
        t = time.time()
        while time.time() - t < 60 and val(1, fn("tostring(sn.bEnabled)..' '..tostring(sn.bCurrentStageStarted)")) != 'true true': time.sleep(2)
        if val(1, MEDAL) != 'false': print('   medaille : etape laissee'); return
        lua(1, ENV + "sn:_CompleteObjectives(false) return 1", 5)
    for _ in range(4):
        if at() >= (1, 3): break
        w = at(); next_stage(w); same('etape %d.%d terminee' % w, lambda s, w=w: tuple(int(x) for x in s.split('|')[:2]) > w, 60)
    n0 = int(val(1, COUNT)); print('   plantes de l\'invite :', plants(3)); c = both(COUNT); check('l\'invite construit avant la fin de l\'etape', c == (str(n0 + 3),) * 2, (n0, c))
    w = at(); lua(2, POLL[True], 3)   # (what the host tells waits: the two surely cross)
    try:
        next_stage(w); t = time.time()
        while time.time() - t < 30 and val(1, FORGOT) == f0[0]: time.sleep(0.2)
        f = both(FORGOT); lua(2, KEY, 3); time.sleep(1); print('   l\'hote a oublie apres %.1f s, oublis au moment du Ctrl+Z de l\'invite : %s, pieces %s' % (time.time() - t, f, both(COUNT)))
    finally: lua(2, POLL[False], 3)
    check('l\'hote a oublie, pas encore l\'invite', f[0] != f0[0] and f[1] == f0[1], (f0, f)); time.sleep(3); c = both(COUNT); check('Ctrl+Z de l\'invite apres l\'oubli de l\'hote : rien ne part', c == (str(n0 + 3),) * 2, (n0, c))
    same('l\'invite passe a l\'etape suivante', lambda s: tuple(int(x) for x in s.split('|')[:2]) > w, 60)
    t = time.time()
    while time.time() - t < 30 and val(2, FORGOT) == f0[1]: time.sleep(1)
    f = both(FORGOT); check('les deux jeux ont oublie leurs etapes, vu par le mod', f[0] != f0[0] and f[1] != f0[1], (f0, f))
    plants(2); c1 = both(COUNT); lua(2, KEY, 3); time.sleep(3); c = both(COUNT); check('ce qui est construit ensuite s\'annule', c1 == (str(n0 + 5),) * 2 and c == (str(n0 + 3),) * 2, (n0, c1, c))
    check('le zoo n\'a pas ete renvoye', both(SYNCS) == s0, (s0, both(SYNCS)))
if LONG:
    # the whole level: the host's game ends every stage, one after the other; the guest must follow each time, up to the end
    n, late, t0 = 0, 0, time.time(); seen = []
    while n < 80 and time.time() - t0 < 1500:
        w = val(1, WHERE); st = val(1, fn("tostring(sn.bEnabled)..' '..tostring(sn.bCurrentStageStarted)"))
        if not w.split('|')[0].isdigit() or st.startswith('false'): break
        if 'true true' not in st: time.sleep(4); continue          # (the stage's opening events still run)
        # a medal writes the player's profile, the Steam statistics and the publisher's records: never earned by a test
        if val(1, MEDAL) != 'false': print('   arret avant la medaille, etape', w); break
        lua(1, ENV + "sn:_CompleteObjectives(false) return 1", 5); n += 1; t = time.time(); time.sleep(4)
        while time.time() - t < 90:
            a, b = both(WHERE)
            if a == b and a.split('|')[:2] != w.split('|')[:2]: break
            if not alive(1) or not alive(2): break
            time.sleep(3)
        a, b = both(WHERE); seen.append(a.split('|')[:2])
        if a != b: late += 1; print('   etape %d : hote %s invite %s' % (n, a, b))
        if not alive(1) or not alive(2): break
    print('   %d etapes jouees en %.0f s, derniere %s, recit hote/invite %s' % (n, time.time() - t0, seen[-1:] , both(fn("tostring(sn.bEnabled)"))))
    check('le niveau entier : l\'invite suit chaque etape de l\'hote', n > 3 and late == 0 and alive(1) and alive(2), '%d etapes, %d en retard' % (n, late))
    time.sleep(15); a, b = both(WHERE); check('meme point du recit a la fin', a == b, (a, b))
    print('   ', both('MPZ.Career.State()'))
CASH = "(function() local m=api.world.GetWorldAPIs().money return string.format('%.0f', m:GetCash()) end)()"
def cash_follows(tries=6):
    """The zoo earns and spends all the time and the guest copies the host's cash once a second: the guest's
    cash must lie between two readings of the host's, give or take what the host's moved meanwhile."""
    r = None
    for _ in range(tries):
        try: h1 = float(val(1, CASH)); g = float(val(2, CASH)); h2 = float(val(1, CASH))
        except ValueError: time.sleep(2); continue
        m = max(2000, 2 * abs(h2 - h1)); r = (h1, g, h2)
        if min(h1, h2) - m <= g <= max(h1, h2) + m: return True, r
        time.sleep(2)
    return False, r
ok_, r = cash_follows(); check('meme argent (l\'invite suit celui de l\'hote)', ok_, r)
same_parts('memes pieces')
check('l\'invite laisse les recompenses a l\'hote', 'guest=true' in val(2, 'MPZ.Career.State()') and 'guest=false' in val(1, 'MPZ.Career.State()'), both('MPZ.Career.State()'))
check('aucune erreur, les jeux tiennent', alive(1) and alive(2) and both('MPZ.Coop.tStats.nError') == ('0', '0'), both(STATS))
print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES)))
