"""Checks of orchestrate.py without the games: small scripts stand for the tests, a fake pair of PCs for the games.
Run: python orchestrate_test.py"""
import os, shutil, sys, tempfile, threading, time
import orchestrate as O
TMP = tempfile.mkdtemp(prefix='mpzoo_orch_')
O.LOGS = TMP; O.STATE = os.path.join(TMP, 'state.json'); O.PAUSE = os.path.join(TMP, 'pause')
ok = n = 0
def check(name, cond, info=''):
    global ok, n; n += 1; ok += bool(cond); print(('PASS ' if cond else 'FAIL ') + name + ('' if cond else '   ' + str(info)), flush=True)
def script(name, body): p = os.path.join(TMP, name + '.py'); open(p, 'w').write(body); return [p]
GOOD, BAD = "print('PASS x'); print('3 / 3 reussis')", "print('FAIL la piece manque'); print('2 / 3 reussis')"
class Fake(O.Games):
    """two PCs in memory: procs[pc] = {pid: name}"""
    def __init__(self, st, crash_in=()):
        super().__init__(st); self.procs = {1: {5: 'steam.exe'}, 2: {5: 'steam.exe'}}; self.next = 100; self.did = []
    def listing(self, pc): return '\n'.join('"%s","%d","x"' % (v, k) for k, v in self.procs[pc].items())
    def kill(self, pc, pid): self.did.append(('kill', pc, pid)); self.procs[pc].pop(pid, None)
    def ready(self):
        if self.foreign(): raise O.Refused('a game that was not started here is running')
    def start(self):
        self.close(); self.ready(); self.st['used'] = True; self.did.append('start')
        for pc in (1, 2): self.next += 1; self.procs[pc][self.next] = O.GAME
        self.adopt()
    def session(self, old=False): self.did.append('session')
    def shared(self): return True
    def keep_logs(self, folder, name): self.did.append('logs ' + name)
    def restore(self): self.did.append('restore'); self.st['release_installed'] = False
def state(steps, **k): st = O.new_state(['quick']); st['steps'] = steps; st.update(k); st['folder'] = os.path.join(TMP, 'run%d' % time.time_ns()); return st
T = O.T
tests = {'a': T(script('a', GOOD)), 'b': T(script('b', BAD)), 's1': T(script('s1', GOOD), 'session'), 's2': T(script('s2', GOOD), 'session', chain=True), 'm': T(script('m', GOOD), 'menu'),
         'slow': T(script('slow', "import time\ntime.sleep(60)\nprint('1 / 1 reussis')"), 'menu'), 'long': T(script('long', "import time\ntime.sleep(60)"), minutes=0.03),
         'none': T(script('none', "import sys\nsys.exit('PC1: no running session')")), 'zero': T(script('zero', "print('0 / 0 reussis')")), 'own': T(script('own', GOOD), 'own'),
         'die': T(script('die', "print('3 / 3 reussis')\nraise SystemExit(3)"))}

st = state(['a', 'b', 'none', 'zero', 'long', 'die']); g = Fake(st); r = O.go(st, g, tests); R = st['results']
check('un test complet passe', R['a']['ok'] and R['a']['detail'] == '3 / 3')
check('un echec est vu, la suite continue', not R['b']['ok'] and R['b']['fails'] == ['FAIL la piece manque'] and 'none' in R and r == 1, R)
check('un test sans resultat n\'est pas reussi', not R['none']['ok'] and 'no running session' in R['none']['detail'] and not R['zero']['ok'], R)
check('un test trop long est arrete', not R['long']['ok'] and R['long']['detail'] == 'took too long', R['long'])
check('un test qui finit en erreur n\'est pas reussi', not R['die']['ok'], R['die'])
check('sans jeu : les PC ne sont pas touches', g.did == [], g.did)
rep = open(os.path.join(st['folder'], 'report.md'), encoding='utf8').read()
check('rapport : resultats et echecs', '| a | passed |' in rep and '| b | **failed** |' in rep and '- FAIL la piece manque' in rep, rep)

st = state(['s1', 's2', 'm']); g = Fake(st); r = O.go(st, g, tests)
check('jeux : la partie est gardee pour le test qui suit, relancee pour un autre besoin', g.did.count('start') == 2 and g.did.count('session') == 1 and r == 0, g.did)
check('jeux : fermes a la fin, Steam laisse', all(list(p.values()) == ['steam.exe'] for p in g.procs.values()), g.procs)

st = state(['a', 'm', 's1']); g = Fake(st); g.procs[2][77] = O.GAME; r = O.go(st, g, tests)
check('quelqu\'un joue : refus, son jeu n\'est pas ferme', 77 in g.procs[2] and 'not started here' in st['status'] and st['results']['a']['ok'] and 'm' not in st['results'] and r == 1, (st['status'], g.procs))

class Crash(Fake):
    def adopt(self):
        super().adopt()
        if 'start' in self.did and not getattr(self, 'c', 0): self.c = 1
        elif getattr(self, 'c', 0) == 1: self.c = 2; self.procs[2][900] = O.CRASH
st = state(['m']); g = Crash(st); O.go(st, g, tests)
check('plantage du jeu : test en echec, journaux gardes, rapport ferme', not st['results']['m']['ok'] and 'crash on PC 2' in st['results']['m']['detail'] and 'logs m' in g.did and 900 not in g.procs[2], (st['results'], g.did))

st = state(['own']); g = Fake(st); O.go(st, g, tests)
check('essai de la release : l\'installation habituelle est remise', g.did.count('restore') == 1 and st['results']['own']['ok'], g.did)

st = state(['a', 'slow', 'm']); g = Fake(st)
threading.Timer(4, lambda: open(O.PAUSE, 'w').close()).start(); t = time.time(); O.go(st, g, tests)
check('pause : arret en quelques secondes, jeux fermes', st['status'] == 'paused' and time.time() - t < 12 and not any(O.GAME in p.values() for p in g.procs.values()), (st['status'], time.time() - t, g.procs))
check('pause : ce qui est fait est garde, le reste est a faire', list(st['results']) == ['a'], st['results'])
check('pause : la demande est effacee', not os.path.exists(O.PAUSE))
tests['slow'] = tests['m']; st2 = O.load(); g = Fake(st2); first = st2['results']['a']['minutes']; r = O.go(st2, g, tests)
check('reprise : va au bout sans refaire ce qui etait passe', r == 0 and st2['results']['a']['minutes'] == first and st2['status'] == 'finished', st2['results'])

st = state(['m'], idle=9999); g = Fake(st); threading.Timer(3, lambda: open(O.PAUSE, 'w').close()).start(); O.go(st, g, tests)
check('PC utilise : les jeux ne sont pas lances', 'start' not in g.did and st['status'] == 'paused', g.did)
st = state(['b', 'a'], stop_on_fail=True); O.go(st, Fake(st), tests); check('arret au premier echec', 'a' not in st['results'])
tests['c'] = T(script('c', GOOD), after='b'); st = state(['b', 'c']); r = O.go(st, Fake(st), tests); check('un test qui depend d\'un echec n\'est pas lance', 'c' not in st['results'] and r == 1)
check('liste : chaque suite ne nomme que des tests connus, chaque script existe', all(x in O.TESTS for s in O.SUITES.values() for x in s) and all(os.path.exists(os.path.join(O.HERE, t['cmd'][0])) for t in O.TESTS.values()))

# a shared zoo is kept from a test to the next; what fails in a used zoo is tried once more in a new one
flag = os.path.join(TMP, 'flag').replace('\\', '/')
tests['s3'] = T(script('s3', GOOD), 'session'); tests['twice'] = T(script('twice', "import os\nif os.path.exists('%s'): print('3 / 3 reussis')\nelse: open('%s', 'w').close(); print('FAIL un reste'); print('2 / 3 reussis')" % (flag, flag)), 'session')
tests['bad2'] = T(script('bad2', BAD), 'session'); tests['plantx'] = T(script('plantx', GOOD), 'session')
st = state(['s1', 's3', 'plantx', 's2']); g = Fake(st); r = O.go(st, g, tests); check('zoo garde pour un autre essai, celui qui laisse un outil en main compris, mais pas apres lui', g.did.count('start') == 2 and r == 0, g.did)
st = state(['s1', 'twice', 's3']); g = Fake(st); r = O.go(st, g, tests)
check('echec dans un zoo deja utilise : repris seul, et c\'est dit', r == 0 and g.did.count('start') == 2 and 'in a used zoo: 2 / 3' in st['results']['twice']['detail'], (g.did, st['results']))
st = state(['s1', 'bad2']); g = Fake(st); r = O.go(st, g, tests); check('... un vrai echec reste un echec', r == 1 and not st['results']['bad2']['ok'] and g.did.count('start') == 2, st['results'])
st = state(['s1', 's3'], apart=True); g = Fake(st); O.go(st, g, tests); check('--apart : les jeux sont relances', g.did.count('start') == 2, g.did)
class Crash2(Fake):
    def crashes(self): return [(2, 1)] if sum(d == 'session' for d in self.did) and len(st['results']) == 1 else []
st = state(['s1', 's3']); g = Crash2(st); O.go(st, g, tests); check('un jeu arrete n\'est jamais repris', not st['results']['s3']['ok'] and g.did.count('start') == 1, (g.did, st['results']))

# the tests a change calls for
def sel(*ch): return O.impact.select([(c + ('', '', 9))[:4] if len(c) < 4 else c for c in ch], O.TESTS)
D = 'mod_test/dev/'
w, risk, rel = sel((D + 'skysync.lua', '', '', 40)); check('un fichier : son essai seulement, sans regression', list(w) == ['sky2'] and not risk and not rel, w)
w, risk, rel = sel((D + 'coop.lua', 'H.LAKE', 'x', 2)); check('petit changement d\'une fonction : un seul essai', list(w) == ['lake1'] and not risk, w)
w, risk, rel = sel((D + 'coop.lua', 'forward', 'x', 9)); check('partie commune : regression demandee', risk and not w, (w, risk))
w, risk, rel = sel((D + 'coop.lua', 'inconnue', 'x', 9), (D + 'nouveau.lua', '', '', 9)); check('changement qu\'aucune regle ne connait : regression demandee', len(risk) == 2, risk)
w, risk, rel = sel(('README.md', '', '', 9), ('launcher/Report.cs', '', '', 9)); check('launcher et textes : aucun essai de jeu', not w and not risk and rel, (w, risk, rel))
check('regles : chaque essai nomme existe', all(t == '*' or t in O.TESTS for x, l in O.impact.FILES + O.impact.COOP for t in l or []) and all(t in O.TESTS for t in O.impact.CORE))
shutil.rmtree(TMP, ignore_errors=True)
K = dict({'s%d' % i: O.T([], 'session') for i in range(12)}, plant=O.T([], 'session'), leave2=O.T([], 'session'), safety=O.T([], 'session'), menu=O.T([], 'menu'), bench=O.T([]), first=O.T([], 'session', old=True))
a = ['bench', 'plant'] + ['s%d' % i for i in range(12)] + ['leave2', 'menu', 'first', 'safety']; g_ = O.grouped(a, K)
check('regroupes : tous la une seule fois, un essai qui salit ferme chaque groupe', sorted(g_) == sorted(a) and g_[0] == 'bench' and [g_.index(x) for x in ('plant', 'leave2', 'safety')] == [5, 10, 15] and g_[-2:] == ['menu', 'first'], g_)
check('... sans essai qui salit : groupes de SHARE ; que des salissants : tels quels', O.grouped(['s1', 's2'], K) == ['s1', 's2'] and O.grouped(['plant', 'safety'], K) == ['plant', 'safety'] and O.grouped(['bench'], K) == ['bench'])
print('%d / %d reussis' % (ok, n)); sys.exit(0 if ok == n else 1)
