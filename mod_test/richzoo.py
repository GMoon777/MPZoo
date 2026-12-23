"""The zoo the two-PC tests of shops and exhibits need: the game's own zoo of the first career level, opened as a sandbox
(9 shops, 4 exhibits with animals, 9 habitat animals; seen on 22/12/2026). Nothing is saved, no file is added to the game.
  from richzoo import start; start()   (both games at the main menu; the host is PC 1)"""
import time
from tlib import *
from lanconf import PC1
def page(pc, *m):
    for _ in range(4):
        if lua(pc, "MPZ.N.js_push([[%s]]) return 1" % ' '.join("window.__mpzOut.push('%s');" % '\\u001f'.join(x) for x in m), 3)[0] == '1': return
        time.sleep(1)
# the host's "start" loads the game's zoo instead of a save
HOOK = """local hud=require('StartScreen.Shared.BaseStartScreenMode').GetCurrentMode().startScreenHUD
rawset(hud,'LoadZoo',function() local env=api.game.GetEnvironment() local nw=env:RequireInterface('Interfaces.INextWorldDataManager') local pl=env:RequireInterface('Interfaces.IParkLoadSaveManager')
 local d=require('Database.GameDatabase').GetScenarioData('%s') nw:SetGameMode('Sandbox') pl:RequestLoadParkFromFile(d.parkToLoad) end) return 'hooked'"""
def start(code='Career_Zoo_01_01', sec=420):
    """True when both games share that zoo"""
    a, b = both('MPZ.Link.State()')
    if 'session=true' in a and 'session=true' in b: return True
    lua(1, "MPZ.N.js_push([[MPZ.open()]]) return 1", 2); page(1, ('host', test_save(), '')); time.sleep(2)
    lua(2, "MPZ.N.js_push([[MPZ.open()]]) return 1", 2); page(2, ('join', PC1), ('ready', '1')); time.sleep(8)
    print('   hook', lua(1, HOOK % code, 4)[0]); page(1, ('start',)); t = time.time()
    while time.time() - t < sec:
        a, b = both('MPZ.Link.State()')
        if 'state=idle session=true' in a and 'state=idle session=true' in b: break
        time.sleep(6)
    ok = 'session=true' in a and 'session=true' in b
    print('   zoo complet partage : %s en %.0f s | %s | %s' % (ok, time.time() - t, a[:60], b[:60]), flush=True); time.sleep(20)
    return ok
