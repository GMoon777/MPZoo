"""Checks of fencesync.lua without the game: the host's wear in the guest's zoo, panels of different strength, both ends swapped, bad messages,
a repair asked by a guest. Run: python fence_test.py"""
import os, sys, lupa
HERE = os.path.dirname(os.path.abspath(__file__)); SRC = open(os.path.join(HERE, 'dev', 'fencesync.lua'), encoding='utf8').read()
def game(peer, panels, swap=False):
    """panels: [(x, strength, share left)]"""
    L = lupa.LuaRuntime(unpack_returned_tuples=True); g = L.globals(); g.PEER = peer; g.SWAP = swap
    L.execute("""NOW, SENT, SETS, PANELS = 0, {}, 0, {}
    local function V(x, y, z) return { GetX = function() return x end, GetY = function() return y end, GetZ = function() return z end } end
    function add(x, max, n) local o = setmetatable({}, { __index = { max = max, left = n * max } }) local a, b = V(x, 2, 5), V(x + 4, 2.5, 5) if SWAP then a, b = b, a end
      local d = { nEntityID = 100 + #PANELS, vBasePosStart = a, vBasePosEnd = b } getmetatable(o).__index.GetAllData = function() return d end PANELS[#PANELS + 1] = o end
    local function left(o) return getmetatable(o).__index end
    B = { SetPanelDurability = function(_, o, v) SETS = SETS + 1 left(o).left = math.min(left(o).max, v) end, GetPanelDurabilityProp = function(_, o) return left(o).left / left(o).max end,
      GetPanelRepairCost = function(_, o) return left(o).left < left(o).max and 100 or 0 end, RepairPanel = function(_, o) left(o).left = left(o).max end,
      GetBoundaryObjectsForHabitat = function(_, id) local t = {} for i, o in ipairs(PANELS) do if i % 2 == id % 2 then t[o] = true end end return { t, "text" } end }
    local W = { habitatboundary = B, habitat = { GetHabitats = function() return { 1, 2 } end, GetHabitatIDFromEntityID = function(_, h) return h end } }
    TASKS = {}
    api = { world = { GetWorldAPIs = function() return W end }, time = { GetTotalTimeUnscaled = function() return NOW end }, task = { Spawn = function(f) return coroutine.create(f) end, YieldFrame = coroutine.yield } }
    MPZ = { log = function() end, sCoopPeer = PEER, tTasks = TASKS, Coop = { H = {}, N = { send = function(s) SENT[#SENT + 1] = s end } } }
    MPZ.Coop.FencePanel = function(a) for _, o in ipairs(PANELS) do local d = o:GetAllData() if math.abs(d.vBasePosStart:GetX() - a[1]) < 0.1 or math.abs(d.vBasePosEnd:GetX() - a[1]) < 0.1 then return o end end end
    function frames(n) for i = 1, n do NOW = NOW + 0.1 for _, t in ipairs(TASKS) do if coroutine.status(t) ~= "dead" then local ok, e = coroutine.resume(t) if not ok then error(e) end end end end end
    function recv(s) local a = {} for p in (s .. "|"):gmatch("(.-)|") do a[#a + 1] = p end return MPZ.Coop.H[a[1]](a) end
    function state() local r = {} for i, o in ipairs(PANELS) do r[i] = string.format("%.2f", B:GetPanelDurabilityProp(o)) end return table.concat(r, " ") end
    function set(i, n) local t = getmetatable(PANELS[i]).__index t.left = n * t.max end""")
    for x, m, n in panels: g.add(x, m, n)
    L.execute(SRC); return g
ok = n = 0
def check(name, cond, info=''):
    global ok, n; n += 1; ok += bool(cond); print(('PASS ' if cond else 'FAIL ') + name + ('' if cond else '   ' + str(info)))
def sent(g): r = list(g.SENT.values()); g.SENT.clear() if hasattr(g.SENT, 'clear') else None; return r
P = [(0, 1, 1), (10, 0.5, 1), (20, 4, 1), (-3.5, 1, 1)]
H = game(None, P); G = game('host', P, swap=True); H.set(2, 0.3); H.set(3, 0.6); H.frames(6); m = list(H.SENT.values())[-1]
check('l\'hote envoie les panneaux uses', m.count('=') == 2 and '=0.30' in m and '=0.60' in m, m)
check('l\'invite les use autant, quelle que soit leur solidite', G.recv(m) == 'OK|FENCES' and G.state() == '1.00 0.30 0.60 1.00', G.state())
s = G.SETS; G.recv(m); check('le meme message ne change plus rien', G.SETS == s)
G.set(1, 0.1); G.recv(m); check('usure propre a l\'invite : effacee', G.state().startswith('0.90'), G.state())
H.set(2, 0); H.set(3, 1); H.frames(110); m = list(H.SENT.values())[-1]; G.recv(m); check('cloture tombee, autre reparee', G.state() == '0.90 0.00 0.90 1.00', (m, G.state()))
k = len(list(H.SENT.values())); H.frames(100); check('rien de neuf : au plus un envoi toutes les 30 s', len(list(H.SENT.values())) - k <= 1)
for bad in ('FENCES|', 'FENCES|a,b,c>1,2,3=0.5', 'FENCES|1,2>3,4,5=0.5;;>=', 'FENCES|0,2,5>4,2.5,5=99', 'FENCES|0,2,5>4,2.5,5=1.2.3', 'FENCES|900,2,5>904,2.5,5=0'): G.recv(bad)
check('messages abimes ou lieux inconnus : sans effet', all(float(x) >= 0.9 for x in G.state().split()), G.state())
G.SENT[1] = ''; G.B.RepairPanel(G.B, G.PANELS[2]); m = [x for x in G.SENT.values() if x.startswith('REPAIR|')]; check('reparation par l\'invite : envoyee', len(m) == 1, m)
check('... et faite chez l\'hote', H.recv(m[0]) == 'OK|REPAIR' and H.state().split()[1] == '1.00', H.state()); check('reparation d\'un lieu inconnu ou abimee : refusee', H.recv('REPAIR|1,1,1>2,2,2').startswith('REFUSED') and H.recv('REPAIR|x').startswith('REFUSED'))
check('un invite n\'impose pas son usure a l\'hote', H.recv('FENCES|0,2,5>4,2.5,5=0').startswith('REFUSED'))
k = H.SETS; H.MPZ.bFrozen = True; H.frames(50); a = len(list(H.SENT.values())); H.MPZ.bFrozen = False; H.set(1, 0.2); H.frames(120); check('hote parti au hub puis revenu : il envoie encore', len(list(H.SENT.values())) > a)
H.set(1, 0.01); H.frames(120); m = list(H.SENT.values())[-1]; G.recv(m); check('presque tombee chez l\'hote : encore debout chez l\'invite', G.state().startswith('0.05'), (m, G.state()))
G.set(1, 0.02); H.set(1, 0); H.frames(120); G.recv(list(H.SENT.values())[-1]); check('... puis tombee : tombee aussi', G.state().startswith('0.00'), G.state())
H.MPZ.FenceSync.Uninstall(); a = len(list(H.SENT.values())); H.frames(400); check('session arretee : plus rien', len(list(H.SENT.values())) == a and H.MPZ.Coop.H.FENCES is None)
# as in the game: the pump says it is busy while it handles a message; a change shown or being made holds everything back
H = game(None, P); G = game('host', P); H.set(2, 0.3); H.frames(6); m = list(H.SENT.values())[-1]
for g in (H, G): g.load("PREV = false api.undo = { IsPreviewingChangeList = function() return PREV end, IsBusy = function() return false end }")()
G.MPZ.Coop.bBusy = True; G.recv(m); check('message traite pendant que la pompe est occupee : l\'usure passe', G.state().split()[1] == '0.30', G.state())
G.PREV = True; G.recv(m.replace('0.30', '0.20')); check('un outil en main : rien n\'est touche, le message suivant suffira', G.state().split()[1] == '0.30', G.state())
G.PREV = False; G.recv(m.replace('0.30', '0.20')); check('... et il suffit', G.state().split()[1] == '0.20', G.state())
H.PREV = True; k = len(list(H.SENT.values())); H.set(3, 0.1); H.frames(400); a = len(list(H.SENT.values())); H.PREV = False; H.frames(110); check('l\'hote ne lit pas les clotures pendant un changement', a == k and len(list(H.SENT.values())) > k, (k, a))
print('%d / %d reussis' % (ok, n)); sys.exit(0 if ok == n else 1)
