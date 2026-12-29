"""A session never starts on a zoo in the background (dev/link.lua), without the game. Issue 8: a guest went back to the hub right after it had shared
its zoo, the host's answer started the session there, and the game stopped once the player was back.   python hubstart_test.py"""
import os, sys
from lupa.lua53 import LuaRuntime
HERE = os.path.dirname(os.path.abspath(__file__))
src = open(os.path.join(HERE, 'dev', 'link.lua'), encoding='utf8').read().replace('\r\n', '\n'); ok = n = 0
def check(name, cond, info=''):
    global ok, n; n += 1; ok += bool(cond); print(('PASS ' if cond else 'FAIL ') + name + ('' if cond else '   ' + str(info)))
def cut(a, b): i = src.index(a); return src[i:src.index(b, i)]
start = cut('local function startSession()', '-- every world change goes through')
rebase = cut('      L("the host took this zoo: the session starts again")', '  elseif c == "FILE" then')
rebase = rebase.rstrip()[:-len('end')]
back = cut('M.BackFromHub = function()', '  -- An animal that waits for its habitat') + '\nend'
i = src.index('  if M.sRestartLate and bStable'); late = src[i:src.index('  if M.tArrivalWait and bStable', i)]
def game(active, hub, role='guest'):
    L = LuaRuntime(unpack_returned_tuples=True)
    L.execute('''global, LOG, DID = _G, {}, {}
      ACTIVE, SWITCH = "%s", false
      api = { world = { GetActive = function() return ACTIVE end }, game = { IsInWorldSwitch = function() return SWITCH end } }
      L = function(s) LOG[#LOG + 1] = s end
      MPZ = { sBase = "", bSession = true, bFrozen = %s, Coop = { tInject = {} } }
      M = { sRole = "%s", sPeer = "x", tBuf = {}, bInHub = %s, bHubHold = %s, bHold = %s, sHandoff = "sent" }
      M.StopSession = function(s) if MPZ.bSession then DID[#DID + 1] = "stop " .. s MPZ.bSession = false end end
      dofile = function() DID[#DID + 1] = "start in " .. ACTIVE .. (MPZ.bFrozen and " frozen" or "") MPZ.Coop = { tInject = {} } return "ok" end''' % ((active, hub, role, hub, hub, hub)))
    L.execute(start.replace('local function', 'function') + '\nfunction REBASE()\n' + rebase + '\nend\n' + back)
    L.execute('function TICK(bHub, bStable)\nM.bInHub = bHub\n' + late + '\nend')
    return L
did = lambda L: list(L.eval('DID').values())
L = game('sandbox', 'false'); L.eval('REBASE()'); check('dans son zoo : la session repart tout de suite', did(L) == ['stop rebase', 'start in sandbox'] and L.eval('M.sHandoff') is None and L.eval('M.sRestartLate') is None, did(L))
L = game('startscreenglobe', 'true'); L.eval('REBASE()'); check('au hub : rien ne s\'arrete ni ne repart', did(L) == [] and L.eval('MPZ.bSession') is True and L.eval('M.sHandoff') == 'sent', did(L))
L.execute('M.tBuf = { { s = "PLACE|1", k = 1 }, { s = "PLACE|2", k = 1 } } TICK(true, false)'); check('... tant que le joueur y est', did(L) == [])
L.execute('ACTIVE = "sandbox" M.bBackFromHub = true TICK(false, false)'); check('... ni pendant que le zoo se stabilise', did(L) == [])
L.execute('TICK(false, true)'); check('... de retour : la session repart dans le zoo', did(L) == ['stop rebase', 'start in sandbox'] and L.eval('M.sHandoff') is None, did(L))
check('... et ce que les autres ont fait passe a la nouvelle session, dans l\'ordre', [L.eval('MPZ.Coop.tInject[%d].s' % j) for j in (1, 2)] == ['PLACE|1', 'PLACE|2'] and L.eval('#M.tBuf') == 0 and L.eval('M.bHubHold') is False)
L.execute('TICK(false, true)'); check('... une seule fois', len(did(L)) == 2)
L = game('startscreenglobe', 'false'); L.eval('REBASE()'); check('sur le chemin du hub (pas encore note) : attend aussi', did(L) == [] and L.eval('M.sRestartLate') == 'rebase')
L = game('sandbox', 'false'); L.execute('SWITCH = true'); L.eval('REBASE()'); check('pendant un changement de monde : attend aussi', did(L) == [])
L = game('startscreenglobe', 'true'); L.eval('REBASE()'); L.execute('M.StopSession("resync") ACTIVE = "sandbox" TICK(false, true)'); check('un autre zoo est arrive entre-temps : pas de session de trop', did(L) == ['stop resync'] and L.eval('M.sRestartLate') is None, did(L))
check('aucun autre redemarrage sans regarder ou est le joueur', src.count('StopSession("rebase") startSession()') + src.count('StopSession("resync") startSession()') == 0)
print('%d / %d reussis' % (ok, n)); sys.exit(0 if ok == n else 1)
