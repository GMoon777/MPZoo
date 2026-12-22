"""Checks of dev/healthsync.lua without the game: the functions behave as seen in the game on 22/12/2026. Run: python health_test.py"""
import os, sys, lupa
HERE = os.path.dirname(os.path.abspath(__file__))
MOCK = """
local nOff, sPeer = ...
NOW, OUT = 0, {}
MPZ = { log = print, sCoopPeer = sPeer, Coop = { H = {}, N = { send = function(s) OUT[#OUT + 1] = s end } } }
ILL, KNOWN, DEAD = {}, {}, {}
local D = { [64] = 'Vibrosis', [7] = 'Flu' }
local function ok(e) assert(e == nOff + 1 or e == nOff + 2, 'not an animal: the game would crash') return e end
local W = { habitat = { GetHabitats = function() return { 1 } end, GetAnimalsInHabitat = function() return { nOff + 1, nOff + 2 } end }, animals = {
  IsAlive = function(_, e) return not DEAD[ok(e)] end, EntityIDToAnimalGUID = function(_, e) return 'guid-' .. (ok(e) - nOff) end, GetSpecies = function(_, e) ok(e) return 'Boar' end, GetDiseasesForSpecies = function() return D end,
  IsAnimalInfected = function(_, e) return ILL[ok(e)] ~= nil end, GetAnimalDisease = function(_, e) return D[ILL[ok(e)]] or '' end, IsAnimalDiseaseIdentified = function(_, e) return KNOWN[ok(e)] or false end,
  SetAnimalInfected = function(_, e, n) assert(D[n]) ILL[ok(e)] = n KNOWN[e] = nil end, ToggleInfection = function(_, e, n) if ILL[ok(e)] then ILL[e] = nil KNOWN[e] = nil else ILL[e] = n end end, SetAnimalDiseaseIdentified = function(_, e) assert(ILL[ok(e)]) KNOWN[e] = true end } }
api = { world = { GetWorldAPIs = function() return W end }, time = { GetTotalTimeUnscaled = function() return NOW end }, task = { Spawn = function(f) TASK = coroutine.create(f) return TASK end, YieldFrame = function() coroutine.yield() return false end } }
function show() local r = {} for i = 1, 2 do local e = nOff + i r[i] = ILL[e] and (D[ILL[e]] .. (KNOWN[e] and '!' or '')) or '-' end return table.concat(r, ' ') end
function set(i, n) ILL[nOff + i] = n KNOWN[nOff + i] = nil end function know(i) KNOWN[nOff + i] = true end
"""
def game(off, peer=None):
    L = lupa.LuaRuntime(unpack_returned_tuples=True)
    L.eval('function(s, ...) return assert(load(s))(...) end')(MOCK + open(os.path.join(HERE, 'dev', 'healthsync.lua'), encoding='utf8').read(), off, peer); return L
ok = n = 0
def check(name, cond, info=''):
    global ok, n; n += 1; ok += bool(cond); print(('PASS ' if cond else 'FAIL ') + name + ('' if cond else '   ' + str(info)))
H, G = game(100), game(900, 'host')
def round_(k=1):
    for _ in range(k):
        H.execute('NOW = NOW + 31 local ok, e = coroutine.resume(TASK) if not ok then error(e) end')
        for m in list(H.eval('OUT').values()): r = G.eval('function(s) local a = {} for p in (s .. "|"):gmatch("(.-)|") do a[#a + 1] = p end return MPZ.Coop.H.HEALTH(a) end')(m); assert r == 'OK|HEALTH', r
        H.execute('OUT = {}')
def both(): return H.globals().show(), G.globals().show()
H.globals().set(1, 64); round_(); check('animal malade chez l\'hote : malade chez l\'invite', both() == ('Vibrosis -',) * 2, both())
H.globals().know(1); round_(); check('maladie diagnostiquee', both() == ('Vibrosis! -',) * 2, both())
G.globals().set(1, None); round_(3); check('soigne par le veterinaire de l\'invite : ne retombe pas malade', both() == ('Vibrosis! -', '- -'), both())
H.globals().set(1, None); round_(); check('gueri chez l\'hote aussi', both() == ('- -',) * 2, both())
H.globals().set(1, 64); round_(); check('retombe malade plus tard : suivi a nouveau', both() == ('Vibrosis -',) * 2, both())
H.globals().set(1, None); round_(1); a = both(); round_(); check('gueri chez l\'hote : gueri chez l\'invite au deuxieme message', a[1] == 'Vibrosis -' and both() == ('- -',) * 2, (a, both()))
G.globals().set(2, 7); round_(2); check('malade seulement chez l\'invite : gueri', both() == ('- -',) * 2, both())
H.globals().set(2, 7); G.globals().set(2, 64); round_(3); check('pas la meme maladie : celle de l\'hote', both() == ('- Flu',) * 2, both())
H.execute('DEAD[101] = true ILL[101] = 7'); G.execute('DEAD[901] = true'); round_(); check('animal mort : ignore', G.globals().show() == '- Flu', both())
check('animal inconnu, texte abime : sans effet', G.eval('MPZ.Coop.H.HEALTH({ "HEALTH", "guid-99=Flu=1;x;=;guid-2=Nimp=1" })') == 'OK|HEALTH')
print('%d / %d reussis' % (ok, n)); sys.exit(0 if ok == n else 1)
