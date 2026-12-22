"""Two PCs: the difficulty one player sets (the call the game's options screen makes) is the other's too.
  python difficulty2_test.py   (a game running: host PC 1, guest PC 2, through the lobby)"""
import time, sys
from tlib import *
for pc in (1, 2):
    if 'session=true' not in val(pc, 'MPZ.Link.State()'): sys.exit('PC%d: no running session' % pc)
SM = "local sm=api.world.GetScript(api.world.GetActive()).tEnvironment:RequireInterface('Interfaces.IScenarioManager') "
GET = "(function() %s return tostring(sm:GetGameDifficulty()) end)()" % SM
ALL = val(1, "(function() local r={} for k in pairs(require('Database.GameDatabase').GetAllGameDifficultyData()) do r[#r+1]=k end table.sort(r) return table.concat(r,' ') end)()").split()
a, b = both(GET); print('   difficulties', ALL, 'now', a, b)
check('le jeu connait plusieurs difficultes', len(ALL) >= 2, ALL)
check('la meme au depart', a == b, (a, b))
others = [x for x in ALL if x != a]
if len(others) >= 1:
    lua(1, SM + "sm:SetGameDifficulty('%s') return 1" % others[0], 4); time.sleep(4); x, y = both(GET)
    check('changee par l\'hote', x == y == others[0], (x, y))
    back = a if a in ALL else others[-1]
    lua(2, SM + "sm:SetGameDifficulty('%s') return 1" % back, 4); time.sleep(4); x, y = both(GET)
    check('changee par l\'invite', x == y == back, (x, y))
check('aucun refus', val(1, STATS).split('/')[1:] == ['0', '0'] and val(2, STATS).split('/')[1:] == ['0', '0'], both(STATS))
check('les deux jeux tiennent', alive(1) and alive(2)); print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES)))
