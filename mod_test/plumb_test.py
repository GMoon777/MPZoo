"""Checks of plumbsync.lua without the game: the water network (junctions, pipes between lakes and filters) made by the host or by a guest,
three games with other numbers for the same things. Run: python plumb_test.py"""
import os, lupa
HERE = os.path.dirname(os.path.abspath(__file__)); SRC = open(os.path.join(HERE, 'dev', 'plumbsync.lua'), encoding='utf8').read()
class Game:
    def __init__(s, first):
        s.L = lupa.LuaRuntime(unpack_returned_tuples=True); s.g = s.L.globals(); s.g.FIRST = first
        s.L.execute("""NEXT, SENT, NODE, PIPE, LAKES, FILTERS, WHOLE, TOOL, WAIT, OTHERS = FIRST, {}, {}, {}, {}, {}, {}, "Plumbing", {}, 0
        local Vm = {} Vm.__index = Vm function Vm:GetX() return self.x end function Vm:GetY() return self.y end function Vm:GetZ() return self.z end function Vm:PlusY(d) return V(self.x, self.y + d, self.z) end
        function V(x, y, z) return setmetatable({ x = x, y = y, z = z }, Vm) end
        package.loaded.Vector3 = { new = function(_, x, y, z) return V(x, y, z) end } package.loaded.Quaternion = { Identity = 1 }
        package.loaded.TransformQ = { FromOrPos = function(_, v) return { GetPos = function() return v end } end }
        package.loaded["Editors.Shared.BaseEditMode"] = { GetModeHelperEntity = function() return 1 end }
        local function key(a, b) return a < b and a .. "-" .. b or b .. "-" .. a end
        function node(kind, x, y, z) NEXT = NEXT + 7 NODE[NEXT] = { kind = kind, v = V(x, y, z) } return NEXT end
        local function strict(id) if not NODE[id] or WAIT[id] then error("the game stops: not a node " .. tostring(id)) end return NODE[id] end
        P = { PlumbingNodeType_Producer = 0, PlumbingNodeType_Consumer = 1, PlumbingNodeType_Junction = 2 }
        function P:IsPlumbingNode(id) return NODE[id] ~= nil and not WAIT[id] end
        function P:GetPlumbingNodeType(id) return strict(id).kind end
        function P:GetPlumbingNodePosition(id) return strict(id).v end
        function P:GetPlumbingNodeForLake(l) return LAKES[l] end
        function P:GetAllWaterTreatmentEntityIDs() return FILTERS end
        function P:ArePlumbingNodesNeighbours(a, b) strict(a) strict(b) return PIPE[key(a, b)] == true end
        function P:GetConnectedPlumbingNodes(a) strict(a) local r, seen, todo = {}, { [a] = true }, { a }
          while #todo > 0 do local x = table.remove(todo) r[#r + 1] = x for k in pairs(PIPE) do local p, q = k:match("(%d+)-(%d+)") p, q = tonumber(p), tonumber(q)
            local o = p == x and q or q == x and p if o and not seen[o] then seen[o] = true todo[#todo + 1] = o end end end return r end
        function P:PlumbingAddPipe(a, b) strict(a) strict(b) if PIPE[key(a, b)] or NOPIPE then return false end PIPE[key(a, b)] = true return true end
        function P:PlumbingRemovePipe(a, b) strict(a) strict(b) PIPE[key(a, b)] = nil end
        local gt = { GetAllLakes = function() local r = {} for l in pairs(LAKES) do r[#r + 1] = l end return r end }
        E = { InstantiatePrefab = function(name, _, tok, tr) local id if name == "PlumbingJunction" then id = node(2, tr:GetPos().x, tr:GetPos().y, tr:GetPos().z) WAIT[id] = 3 else NEXT = NEXT + 1 id = NEXT end return id end,
          DestroyEntity = function(id) if NODE[id] then NODE[id] = nil for k in pairs(PIPE) do local p, q = k:match("(%d+)-(%d+)") if tonumber(p) == id or tonumber(q) == id then PIPE[k] = nil end end else OTHERS = OTHERS + 1 end end,
          CreateRequestCompletionToken = function() return {} end, HaveRequestsCompleted = function() for id, n in pairs(WAIT) do WAIT[id] = n > 1 and n - 1 or nil end return next(WAIT) == nil end }
        function P:GetPlumbingNodeFromSpatial(e) return NODE[e] and e or nil end
        local SP = { Flag_Plumbing = 1, CylinderQuery = function(_, a, b, r) local t = {} for id, n in pairs(NODE) do if math.abs(n.v.x - a.x) <= r and math.abs(n.v.z - a.z) <= r then t[#t + 1] = id end end return t end }
        local W = { park = P, spatial = SP, gameterrain = gt, transform = { HasTransform = function(_, id) return NODE[id] ~= nil end },
          ModeHelperComponent = { GetModeHelper = function() return { GetCurrentModeName = function() return TOOL end } end } }
        api = { world = { GetWorldAPIs = function() return W end }, entity = E, time = { GetTotalTimeUnscaled = function() return NOW or 0 end }, task = { Spawn = function(fn) TASK = coroutine.create(fn) return 1 end, YieldFrame = function() return coroutine.yield() end } }
        MPZ = { log = function() end, Coop = { H = {}, N = { send = function(s) SENT[#SENT + 1] = s end, send_to = function(k, s) SENT[#SENT + 1] = k .. ":" .. s end }, Uncovered = function(s) WHOLE[#WHOLE + 1] = s end } }
        LAKES[1000 + FIRST] = node(1, 0, 0, 0) LAKES[2000 + FIRST] = node(1, 50, 2, 0) FILTERS[1] = node(0, 20, 2, 30)
        function recv(s) local a = {} for p in (s .. "|"):gmatch("(.-)|") do a[#a + 1] = p end
          local co = coroutine.create(function() return MPZ.Coop.H[a[1]](a) end) for _ = 1, 700 do local ok, r = coroutine.resume(co) if not ok then error(r) end if coroutine.status(co) == "dead" then return r end end return "never done" end
        function take() local r = SENT SENT = {} return table.concat(r, " ") end
        -- what the tool of the game does
        function at(kind, x, z) for id, n in pairs(NODE) do if n.kind == kind and math.abs(n.v.x - x) < 1 and math.abs(n.v.z - z) < 1 then return id end end end
        function place(x, y, z) local id = E.InstantiatePrefab("PlumbingJunction", nil, {}, package.loaded.TransformQ.FromOrPos(1, V(x, y, z))) while not E.HaveRequestsCompleted() do end return id end""")
        s.L.execute(SRC)
    def text(s): return s.g.MPZ.PlumbSync.Text()
def pass_on(src, others):
    r = [x.g.recv(m) for m in src.g.take().split() for x in others]; return r
ok = n = 0
def check(name, cond, info=''):
    global ok, n; n += 1; ok += bool(cond); print(('PASS ' if cond else 'FAIL ') + name + ('' if cond else '   ' + str(info)))
a, b, c = Game(100), Game(5000), Game(90000); all3 = lambda: [x.text() for x in (a, b, c)]
def same(): return len(set(all3())) == 1
check('three games start with the same network', same() and a.text().startswith('3 nodes 0 junctions 0 pipes'), all3())
e = a.L.eval
e('P:PlumbingAddPipe(at(1,0,0), at(0,20,30))'); r = pass_on(a, [b, c]); check('a lake joined to a filter', same() and '1 pipes' in b.text() and r == ['OK|PIPE|ADD'] * 2, (r, all3()))
e('place(25.004, 1.996, 10)'); r = pass_on(a, [b, c]); e('P:PlumbingAddPipe(at(2,25,10), at(1,50,0))'); e('P:PlumbingAddPipe(at(2,25,10), at(0,20,30))'); r += pass_on(a, [b, c])
check('a junction, then its two pipes', same() and '1 junctions 3 pipes' in c.text() and all(x.startswith('OK') for x in r), (r, all3()))
b.L.eval('P:PlumbingRemovePipe(at(1,0,0), at(0,20,30))'); r = pass_on(b, [a, c]); check('another player removes a pipe', same() and '2 pipes' in a.text(), (r, all3()))
b.L.eval('E.DestroyEntity(at(2,25,10))'); m = b.g.SENT[1]; r = pass_on(b, [a, c]); check('... and the junction, made by the first: its pipes go with it', same() and '0 junctions 0 pipes' in a.text(), (m, r, all3()))
check('what is received is not sent again', all(x.g.take() == '' for x in (a, b, c)))
r = a.g.recv('PIPE|DELNODE|2:25.00,2.00,10.00'), a.g.recv('PIPE|DEL|1:0.00,0.00,0.00|2:25.00,2.00,10.00'); check('what is already gone: nothing to do', r == ('OK|PIPE|DELNODE', 'OK|PIPE|DEL'), r)
e('place(10,0,10)'); m = a.g.take(); r = b.g.recv(m), b.g.recv(m), c.g.recv(m); check('the same junction twice makes one', same() and r == ('OK|PIPE|NODE',) * 3, (r, all3()))
e('P:PlumbingAddPipe(at(2,10,10), at(1,0,0))'); m = a.g.take(); r = b.g.recv(m), b.g.recv(m), c.g.recv(m); check('the same pipe twice makes one', same() and r == ('OK|PIPE|ADD',) * 3, r)
r = b.g.recv('PIPE|ADD|2:99.00,0.00,99.00|1:0.00,0.00,0.00'); check('a node that is not here: refused, and the game goes on', r.startswith('REFUSED|PIPE|ADD|no node'), r)
b.L.execute('OLDY = coroutine.yield local n = 0 coroutine.yield = function() n = n + 1 if n == 50 then FILTERS[2] = node(0, 70, 2, 70) end return OLDY() end'); r = b.g.recv('PIPE|ADD|0:70.00,2.00,70.00|1:0.00,0.00,0.00'); ok1 = '1' if b.L.eval('P:ArePlumbingNodesNeighbours(at(0,70,70), at(1,0,0))') else ''
check('... a filter that arrives a second later: joined', r == 'OK|PIPE|ADD' and ok1, r); b.L.execute('coroutine.yield = OLDY E.DestroyEntity(at(0,70,70)) FILTERS[2] = nil SENT = {}')
b.g.NOPIPE = True; r = b.g.recv('PIPE|ADD|0:20.00,2.00,30.00|1:0.00,0.00,0.00'); b.g.NOPIPE = None; check('a pipe the game does not make is refused', r.startswith('REFUSED'), r)
bad = ['PIPE', 'PIPE|NODE', 'PIPE|NODE|x', 'PIPE|NODE|1,2', 'PIPE|NODE|9e9,1,1', 'PIPE|NODE|999999,1,1', 'PIPE|NODE|nan,1,1', 'PIPE|ADD', 'PIPE|ADD|1:0,0,0', 'PIPE|DEL', 'PIPE|DELNODE', 'PIPE|DELNODE|1:0.00,0.00,0.00', 'PIPE|XX|1:0,0,0|0:20,2,30', 'PIPE|NODE|1..2,1,1']
was = b.text(); r = [b.g.recv(x) for x in bad]; check('bad messages change nothing', b.text() == was and all(isinstance(x, str) for x in r), r)
e('E.InstantiatePrefab("Other", nil, {}, nil)'); e('E.DestroyEntity(4)'); check('the other things of the game are left alone', a.g.take() == '' and a.g.OTHERS == 1)
a.g.TOOL = 'Select'; e('E.DestroyEntity(at(1,50,0))'); check('a lake that goes with its habitat is not a junction', a.g.take() == '')
a.g.MPZ.bCoopMute = True; e('place(70,0,70)'); a.g.MPZ.bCoopMute = None; check('nothing is sent while the mod rebuilds by itself', a.g.take() == '')
b.L.execute('MPZ.PlumbSync.Uninstall()'); b.L.eval('place(1,2,3)'); check('stopped: nothing is sent, nothing received', b.g.take() == '' and b.g.MPZ.Coop.H.PIPE is None)
a, b = Game(100), Game(5000); [x.g.node(2, 80, 1, 80) for x in (a, b)]; a.L.eval('P:PlumbingAddPipe(at(2,80,80), at(1,50,0))'); m = a.g.take(); r = b.g.recv(m)
check('a junction of the saved zoo, joined to nothing yet', r == 'OK|PIPE|ADD' and '1 pipes' in b.text(), (m, r))
# a refused pipe: the guest compares its network with the host's and changes what differs (no zoo sent)
def pair():
    a, b = Game(100), Game(5000); b.g.MPZ.sCoopPeer = 'host'
    a.L.execute('place(25,2,10) P:PlumbingAddPipe(at(2,25,10), at(1,50,0)) P:PlumbingAddPipe(at(1,0,0), at(0,20,30))'); pass_on(a, [b]); return a, b
def ask(a, b):   # until the guest has nothing more to ask
    r = []
    for _ in range(9):
        q = b.g.take().split()
        if not q: break
        for m in q: x = a.g.recv(m); r.append(x if not x.startswith('PIPEA') else b.g.recv(x))
    return r
a, b = pair(); lost = 'E.DestroyEntity(at(2,25,10)) local j = place(70,2,70) P:PlumbingAddPipe(j, at(1,50,0)) P:PlumbingRemovePipe(at(1,0,0), at(0,20,30))'
b.g.MPZ.bCoopMute = True; b.L.execute(lost); b.g.MPZ.bCoopMute = None; was = a.text()
ok1 = a.text() != b.text() and a.g.MPZ.PlumbSync.Repair(3) and a.g.take(); r = b.g.recv('PIPEL'); r2 = ask(a, b)
check('un tuyau refuse chez l\'invite : il compare son reseau et ne change que ce qui differe', ok1 == '3:PIPEL' and r == 'OK|PIPEL' and r2 == ['OK|PIPEA'] and a.text() == b.text() == was, (ok1, r, r2, a.text(), b.text()))
check('... rien n\'est renvoye aux autres', b.g.take() == '' and a.g.take() == '' and len(list(b.g.WHOLE)) == 0)
b.g.recv('PIPEL'); r = ask(a, b); check('... deja pareils : rien ne change', r == ['OK|PIPEA'] and b.text() == was, r)
b.L.execute('P:PlumbingAddPipe(at(2,25,10), at(1,0,0))'); m = b.g.take(); ok1 = b.g.MPZ.PlumbSync.Repair(1); r = ask(a, b); check('un tuyau de l\'invite refuse chez l\'hote : le reseau de l\'hote gagne', ok1 and r == ['OK|PIPEA'] and a.text() == b.text() == was, (m, r, b.text()))
a, b = pair(); b.g.recv('PIPEL'); q = b.g.take(); x = a.g.recv(q); b.L.execute('P:PlumbingAddPipe(at(2,25,10), at(1,0,0))'); m = b.g.take(); r = b.g.recv(x); a.g.recv(m); r2 = ask(a, b)
check('... il a pose un tuyau entre-temps : il redemande, son tuyau reste', r == 'OK|PIPEA|again' and r2 == ['OK|PIPEA'] and a.text() == b.text() and '3 pipes' in b.text(), (r, r2, b.text()))
a, b = pair(); r = []
for _ in range(7): b.g.take(); b.L.execute('MPZ.PlumbSync.nSent = MPZ.PlumbSync.nSent + 1'); r.append(b.g.recv('PIPEA|0||'))
check('... sans fin : le zoo sera envoye', r[:6] == ['OK|PIPEA|again'] * 6 and r[6].startswith('REFUSED|PIPEA'), r)
a, b = pair(); b.L.execute('for l in pairs(LAKES) do if l > 6000 then local id = LAKES[l] LAKES[l] = nil NODE[id] = nil PIPE = {} end end'); b.g.recv('PIPEL'); r = ask(a, b); check('un lac inconnu ici : refuse, le zoo sera envoye', r[0].startswith('REFUSED|PIPEA|no node'), r)
a, b = pair(); b.L.execute('P:PlumbingRemovePipe(at(1,0,0), at(0,20,30)) NOPIPE = true'); b.g.take(); b.g.recv('PIPEL'); x = b.g.take(); b.L.execute('MPZ.PlumbSync.nSent = tonumber(("%s"):match("%%d+$"))' % x); r = b.g.recv(a.g.recv(x)); b.g.NOPIPE = None; check('... un tuyau que le jeu ne fait pas : pareil', r.startswith('REFUSED|PIPEA|a pipe'), r)
r = []
for t in (0, 5, 10, 15, 80): a.g.NOW = t; r.append(a.g.MPZ.PlumbSync.Repair(1))
check('trois fois en une minute, puis le zoo', r == [True, True, True, False, True], r); a.g.take()
a, b = pair(); was = b.text(); bad = ['PIPEA', 'PIPEA|1|x', 'PIPEA|0|1,2|', 'PIPEA|0|nan,1,1|', 'PIPEA|0||a>b', 'PIPEA|0||1:0,0,0', 'PIPEA|0||>']; b.L.execute('MPZ.PlumbSync.nSent = 0'); r = [b.g.recv(x) for x in bad]; b.g.take()
check('... messages abimes : rien de casse, l\'hote ne prend pas la liste d\'un invite', all(isinstance(x, str) for x in r) and b.text() == was and a.g.recv('PIPEA|0||').startswith('REFUSED') and b.g.recv('PIPEQ|0').startswith('REFUSED') and a.g.recv('PIPEL').startswith('REFUSED'), (r, b.text()))
# what the review of 28/12/2026 found
a, b = pair(); r = [a.g.MPZ.PlumbSync.Repair(1, 'REFUSED|PIPE|ADD|no node at %d:1.00,2.00,3.00' % k) for k in (0, 1, 2)]; check('un filtre ou un lac absent : le zoo ; une jonction : la comparaison', r == [False, False, True], r)
def trio():
    h, g1, g2 = Game(100), Game(5000), Game(9000)
    h.L.execute('MPZ.Link = { Guests = function() return { 1, 2 } end } MPZ.Coop.From = function() return FROM end')
    for g in (g1, g2): g.g.MPZ.sCoopPeer = 'host'
    h.L.execute('place(25,2,10) P:PlumbingAddPipe(at(2,25,10), at(1,50,0))'); pass_on(h, [g1, g2]); return h, g1, g2
h, g1, g2 = trio(); h.g.MPZ.bCoopMute = True; h.L.execute('E.DestroyEntity(at(2,25,10))'); h.g.MPZ.bCoopMute = None
g1.L.execute('P:PlumbingAddPipe(at(2,25,10), at(1,0,0))'); h.g.FROM = 1; r = h.g.recv(g1.g.take()); m = h.g.take(); g1.g.MPZ.PlumbSync.Repair(1, r); r1 = ask(h, g1); r2 = g2.g.recv(m.split(':')[1]), ask(h, g2)
check('trois joueurs, la jonction manque chez l\'hote : les deux invites comparent', m == '2:PIPEL' and r1 == ['OK|PIPEA'] and r2 == ('OK|PIPEL', ['OK|PIPEA']) and h.text() == g1.text() == g2.text(), (r, m, r1, r2, h.text(), g1.text(), g2.text()))
h, g1, g2 = trio(); g1.L.execute('J = E.InstantiatePrefab("PlumbingJunction", nil, {}, package.loaded.TransformQ.FromOrPos(1, V(70,2,70))) WAIT[J] = 1000'); m = g1.g.take(); h.g.recv(m); g1.g.recv('PIPEL'); x = h.g.recv(g1.g.take())
g1.L.execute('local old, n = coroutine.yield, 0 coroutine.yield = function() n = n + 1 if n == 40 then WAIT[J] = nil end return old() end'); r = g1.g.recv(x)
n70 = g1.L.eval('(function() local n = 0 for _, x in pairs(NODE) do if x.kind == 2 and x.v.x == 70 then n = n + 1 end end return n end)()'); check('sa jonction pas encore prete : attendue, pas faite deux fois', r == 'OK|PIPEA' and n70 == 1 and g1.L.eval('NODE[J] ~= nil') and h.text() == g1.text(), (r, n70, h.text(), g1.text()))
def watch(g, *times):
    out = []
    for t in times: g.g.NOW = t; g.L.execute('assert(coroutine.resume(TASK))'); out.append(len(list(g.g.WHOLE)))
    return out
a, b = pair(); b.g.recv('PIPEL'); b.g.take(); check('reponse perdue : le zoo est demande, une fois', watch(b, 1, 44, 46, 200) == [0, 0, 1, 1])
a, b = pair(); b.g.recv('PIPEL'); ask(a, b); check('... comparaison finie : rien', watch(b, 46, 200) == [0, 0])
h, g1, g2 = trio(); h.g.MPZ.PlumbSync.Repair(2, ''); r = watch(h, 1); h.g.MPZ.PlumbSync.Done(2, True); h.g.NOW = 40; h.g.MPZ.PlumbSync.Done(2, True); r += watch(h, 60, 86); check('l\'hote attend la reponse de l\'invite ; une nouvelle question prolonge', r == [0, 0, 1], r)
h, g1, g2 = trio(); h.g.MPZ.PlumbSync.Repair(2, ''); h.L.execute('MPZ.Link.Guests = function() return { 1 } end'); check('... l\'invite est parti : rien', watch(h, 46, 200) == [0, 0])
h, g1, g2 = trio(); h.g.MPZ.PlumbSync.Repair(2, ''); h.g.MPZ.bFrozen = True; r = watch(h, 46, 100); h.g.MPZ.bFrozen = False; r += watch(h, 140, 146); check('... l\'hote est dans le hub : le delai reprend au retour', r == [0, 0, 0, 1], r)
C = open(os.path.join(HERE, 'dev', 'coop.lua'), encoding='utf8').read(); check('la question passe derriere les poses qui attendent', 'local tAct = { PIPE = true, PIPEQ = true,' in C)
K = open(os.path.join(HERE, 'dev', 'link.lua'), encoding='utf8').read(); i = K.index('(c == "PIPEL" or c == "PIPEQ" or c == "PIPEA") then M.tBuf'); check('dans le hub : ces messages sont gardes', 'M.bHubHold and ' in K[i - 20:i] and i < K.index('M.bHubHold and (c == "DRIFT"') < K.index('c == "PIPEQ"', i + 80))
print('%d / %d reussis' % (ok, n)); raise SystemExit(ok != n)
