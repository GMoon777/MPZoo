"""Two PCs: the career played together. The host starts the first career level (the call the game's own globe makes), the guest
receives it; then the story (chapter, stage, objectives) must stay the host's in both games.
  python career2_test.py   (both games at the main menu, as the orchestrator leaves them for a 'menu' test)"""
import time, sys
from tlib import *
from lanconf import PC1
CODE = sys.argv[1] if len(sys.argv) > 1 else 'Career_Zoo_01_01'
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
lua(1, "MPZ.N.js_push([[MPZ.open()]]) return 1", 2); page(1, ('host', '1', '')); time.sleep(2)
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
a, b = both("(function() local m=api.world.GetWorldAPIs().money return string.format('%.0f', m:GetCash()) end)()"); check('meme argent', a == b, (a, b))
same_parts('memes pieces')
check('l\'invite laisse les recompenses a l\'hote', 'guest=true' in val(2, 'MPZ.Career.State()') and 'guest=false' in val(1, 'MPZ.Career.State()'), both('MPZ.Career.State()'))
check('aucune erreur, les jeux tiennent', alive(1) and alive(2) and both('MPZ.Coop.tStats.nError') == ('0', '0'), both(STATS))
print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES)))
