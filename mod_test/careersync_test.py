"""Checks of dev/careersync.lua without the game: a host and two guests, each with a small imitation of the game's narrative
manager (chapters, stages, objectives, "complete the stage"). Run: python careersync_test.py"""
import os, sys, lupa
HERE = os.path.dirname(os.path.abspath(__file__))
MOCK = """
local sPeer, bCareer = ...
NOW, OUT, LOGS, EXEC = 0, {}, {}, {}
MPZ = { log = function(s) LOGS[#LOGS + 1] = s end, sCoopPeer = sPeer, Coop = { H = {}, N = { send = function(s) OUT[#OUT + 1] = s return #s end } } }
local function obj(id, kind) return { nUniqueNarrativeID = id, _NAME = 'objectives.objective' .. (kind or 'camera'), b = false, bS = true, IsFinished = function(self) return self.b end, IsComplete = function(self) return self.b end,
  IsStarted = function(self) return self.bS and not self.b end, Finish = function(self, x) assert(x == true and self.bS, 'not started') self.b = true end } end
STAGES = { { { obj(11), obj(12) }, { obj(21) } }, { { obj(31), obj(32, 'animalcount'), obj(33) } } }   -- chapter -> stage -> objectives
SN = { bEnabled = true, bCurrentStageStarted = true, nCurrentChapterIndex = 1, nCurrentStageIndex = 1, scenarioNarrative = { GetStage = function(_, c, s) local t = STAGES[c] and STAGES[c][s] return t and { tObjectives = t } end } }
SN._CompleteObjectives = function(self) local st = self.scenarioNarrative:GetStage(self.nCurrentChapterIndex, self.nCurrentStageIndex) for _, o in ipairs(st and st.tObjectives or {}) do o.b = true end end
-- the game opens the next stage a moment after the last objective
function story() local st = STAGES[SN.nCurrentChapterIndex] and STAGES[SN.nCurrentChapterIndex][SN.nCurrentStageIndex] if not st then return end
  for _, o in ipairs(st) do if not o.b then return end end
  if STAGES[SN.nCurrentChapterIndex][SN.nCurrentStageIndex + 1] then SN.nCurrentStageIndex = SN.nCurrentStageIndex + 1 elseif STAGES[SN.nCurrentChapterIndex + 1] then SN.nCurrentChapterIndex, SN.nCurrentStageIndex = SN.nCurrentChapterIndex + 1, 1 end end
SCN = { IsScenarioCareerMode = function() return bCareer end }
package.preload['Events.Event'] = function() return { Execute = function(self) self.bHasExecuted = true end } end
for _, s in ipairs({ 'MedalComplete', 'CreateConservationProject', 'CreateReleaseGroup', 'SpawnExchangeListing', 'RequestAutosave', 'ReturnToDefaultSpeed', 'AddCash', 'MakeAnimalSick' }) do
  package.preload['Events.EventAction' .. s] = function() return { Execute = function(self) EXEC[#EXEC + 1] = s self.bHasExecuted = true end } end end
SAVE = 'on'
api = { world = { GetActive = function() return 'sandbox' end, GetScript = function() return { tEnvironment = { RequireInterface = function(_, s) return s == 'Interfaces.IScenarioManager' and SCN or SN end } } end },
  save = { CreateSaveSuspensionControl = function() return { SuspendAutosave = function() SAVE = 'off' end, ResumeAutosave = function() SAVE = 'on' end } end }, player = { GetGameOwner = function() return 1 end },
  time = { GetTotalTimeUnscaled = function() return NOW end }, task = { Spawn = function(f) TASK = coroutine.create(f) return TASK end, YieldFrame = function() coroutine.yield() return false end } }
function recv(m) local a = {} for p in (m .. '|'):gmatch('(.-)|') do a[#a + 1] = p end local h = MPZ.Coop.H[a[1]] return h and h(a) or 'NO HANDLER' end
function tick() NOW = NOW + 1.1 story() if TASK and coroutine.status(TASK) == 'suspended' then assert(coroutine.resume(TASK)) end end
function take() local r = OUT OUT = {} return table.concat(r, '\\n') end
function medal() local C = require('Events.EventActionMedalComplete') local e = {} C.Execute(e) return tostring(e.bHasExecuted) .. ' ' .. #EXEC end
"""
SRC = open(os.path.join(HERE, 'dev', 'careersync.lua'), encoding='utf8').read()
lk = open(os.path.join(HERE, 'dev', 'link.lua'), encoding='utf8').read()
GUARD = 'local M, L = {}, function(s) LOGS[#LOGS + 1] = s end MPZ.Link = M\n' + lk[lk.index('local tGuardEvents'):lk.index('-- true when a zoo is loaded')]
def game(peer=None, career=True):
    L = lupa.LuaRuntime(unpack_returned_tuples=True)
    L.eval('function(s, ...) return assert(load(s))(...) end')(MOCK, peer, career); L.execute(GUARD); L.eval('function(s) RET = assert(load(s, "careersync"))() end')(SRC); return L
ok = n = 0
def check(name, cond, info=''):
    global ok, n; n += 1; ok += bool(cond); print(('PASS ' if cond else 'FAIL ') + name + ('' if cond else '   ' + str(info)))
H, A, B = game(), game('host'), game('host'); ALL = [H, A, B]; R = []
def pump(rounds=1):
    for _ in range(rounds):
        for g in ALL: g.globals().tick()
        h, a, b = ([m for m in g.globals().take().split('\n') if m] for g in ALL)
        for m in h: R.extend(g.globals().recv(m) for g in (A, B))
        for ms in (a, b):
            for m in ms: R.append(H.globals().recv(m))
def where(): return [g.eval('MPZ.Career.Read()') for g in ALL]
def same(x): return x[0] == x[1] == x[2]
check('module charge dans les trois jeux', all(g.eval('RET') == 'careersync ready' for g in ALL)); pump(2)
check('au depart : meme chapitre, meme etape', same(where()) and where()[0] == '1|1|', where())
H.execute('STAGES[1][1][1]:Finish(true)'); pump(2); check('objectif fini chez l\'hote : fini chez les invites', same(where()) and where()[0] == '1|1|11', where())
A.execute('STAGES[1][1][2]:Finish(true)'); pump(6); check('objectif fini par un invite : compte pour tous, etape suivante partout', same(where()) and where()[0] == '1|2|', where())
H.execute('SN:_CompleteObjectives() story() SN:_CompleteObjectives() story()'); w = H.eval('MPZ.Career.Read()'); pump(12)
check('hote en avance de deux etapes : les invites le rattrapent', same(where()) and where()[0].startswith('2|1|'), (w, where()))
check('... une etape a la fois', A.eval('MPZ.Career.nPushed') >= 1 and not [r for r in R if not r.startswith('OK')], [r for r in R if not r.startswith('OK')][:3])
check('invite : la medaille et les recompenses restent a l\'hote', A.eval('medal()') == 'true 0' and H.eval('medal()') == 'true 1', (A.eval('medal()'), H.eval('medal()')))
check('invite : pas de sauvegarde automatique de la carriere de l\'hote', A.eval('SAVE') == 'off' and H.eval('SAVE') == 'on')
[g.execute('for _, o in ipairs(STAGES[2][1]) do o.b = false end') for g in ALL]; pump(2)
H.execute('NOW = NOW + 5'); r1 = H.globals().recv('NARRDONE|2|1|32'); r2 = H.globals().recv('NARRDONE|2|1|31'); r3 = H.globals().recv('NARRDONE|2|1|33')
check('invite : un objectif que seul le jeu de l\'hote juge est refuse', r1.endswith("the host's game decides") and r2.endswith('done') and H.eval('MPZ.Career.Read()') == '2|1|31', (r1, r2))
check('... et un seul objectif toutes les deux secondes', r3.endswith('later'), r3)
A.execute('STAGES[2][1][3].bS = false'); H.execute('STAGES[2][1][3]:Finish(true)'); pump(3); check('objectif pas encore commence chez l\'invite : attendu, pas force', A.eval('STAGES[2][1][1].b') is True and A.eval('STAGES[2][1][3].b') is False, where())
check('objectif d\'une autre etape : ignore', H.globals().recv('NARRDONE|1|1|11').endswith('another stage') and A.globals().recv('NARR|x|y|').startswith('REFUSED'))
A.execute('MPZ.Career.Uninstall()'); check('entre deux chargements : les protections restent', A.eval('medal()').endswith(' 0') and A.eval('SAVE') == 'off' and A.globals().recv('NARR|1|1|') == 'NO HANDLER')
A.execute('MPZ.Link.CareerGuard(true) MPZ.Link.CareerGuard(false)'); check('en quittant la partie : tout est rendu au jeu', A.eval('medal()').endswith(' 1') and A.eval('SAVE') == 'on')
S = game('host', False); S.globals().tick(); check('zoo qui n\'est pas une carriere : rien n\'est touche', S.eval('MPZ.Career.bCareer') is False and S.eval('medal()') == 'true 1' and S.eval('SAVE') == 'on' and S.globals().take() == '')
print('%d / %d reussis' % (ok, n)); sys.exit(0 if ok == n else 1)
