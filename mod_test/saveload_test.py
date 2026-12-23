"""Two PCs, by itself (starts and closes the games): a save made by each game during a shared game, after animals escaped and
were caught, must load again without crashing. A guest's autosave of 22/12/2026 crashed the game each time it was loaded.
  python saveload_test.py   (the games closed or not; needs the scripts go.sh, restart.sh, close.sh of the session's temp folder)"""
import time, sys, os, subprocess
from tlib import *
T = os.environ.get('TEMP', '')
def bash(f, sec=600): return subprocess.run([r'C:\Program Files\Git\bin\bash.exe', os.path.join(T, f)], capture_output=True, text=True, encoding='utf8', errors='replace', timeout=sec).stdout
P = subprocess.run([sys.executable, 'lanconf.py'], capture_output=True, text=True).stdout.strip()
def crash(pc):
    if pc == 1: return 'crash_reporter' in subprocess.run('tasklist', capture_output=True, text=True, encoding='cp850', errors='replace').stdout
    return 'crash_reporter' in subprocess.run(['ssh', '-o', 'BatchMode=yes', P, 'tasklist | findstr /i crash_reporter'], capture_output=True, text=True, encoding='cp850', errors='replace').stdout
t0 = time.time()
r = bash('go.sh'); check('partie partagee lancee', 'session prete' in r, r[-120:])
if 'session prete' not in r: summary(t0); sys.exit(1)
r = sh([sys.executable, os.path.join(HERE, 'escape3_test.py')], 1500); print(r[-1500:]); check('animaux echappes puis rattrapes (escape3)', 'reussis' in r and 'FAIL' not in r, r.strip().splitlines()[-1] if r.strip() else '')
SAVE = "local n=0 for _ in pairs(api.world.GetWorldAPIs().animalsDataHelpers:GetAllAnimalEntities() or {}) do n=n+1 end api.save.RequestAutosave(api.player.GetGameOwner(), 'zooauto', true) return 'autosave asked, animals='..n"
print('   ', lua(1, SAVE, 5)[0], '|', lua(2, SAVE, 5)[0]); time.sleep(45)
check('les deux jeux tiennent apres la sauvegarde', alive(1) and alive(2))
bash('restart.sh')
LIST = "(function() local hud=require('StartScreen.Shared.BaseStartScreenMode').GetCurrentMode().startScreenHUD if not hud.tAvailableSaves then hud:CacheSaveData() end local d=hud.parkLoadSaveManager:GetFlatSaveDataTableForSave(hud.tAvailableSaves[1],1,1) return tostring(d.sSaveType)..' '..tostring(d.nAnimalCount)..' animaux '..tostring(d.date):sub(1,90) end)()"
LOAD = "local hud=require('StartScreen.Shared.BaseStartScreenMode').GetCurrentMode().startScreenHUD return tostring(select(1,pcall(hud.LoadZoo,hud,'userPark_1','Sandbox')))"
for pc in (1, 2):
    t = time.time()
    while time.time() - t < 300 and 'startscreen' not in val(pc, "tostring(api.world.GetActive())", 3).lower(): time.sleep(5)
    time.sleep(20); d = val(pc, LIST); print('    PC%d derniere sauvegarde : %s' % (pc, d)); check('PC%d : une sauvegarde faite pendant la partie partagee' % pc, time.strftime('%d/%m/%Y') in d, d[-40:])
    lua(pc, LOAD, 6); t = time.time(); w = ''
    while time.time() - t < 240:
        w = val(pc, "tostring(api.world.GetActive())..' '..tostring(api.game.IsInWorldSwitch())", 3)
        if w.startswith('sandbox false') or crash(pc): break
        time.sleep(5)
    time.sleep(30)
    check('PC%d : sa derniere sauvegarde se recharge sans plantage' % pc, alive(pc) and not crash(pc) and w.startswith('sandbox false'), w)
bash('close.sh'); summary(t0)
