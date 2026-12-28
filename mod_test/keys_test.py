"""How things are named between the games, pinned species and the names of the habitats (dev/setsync.lua), without the game: a host and a guest
whose objects have other numbers, listed in another order.   Run: python keys_test.py"""
import os, sys, lupa
HERE = os.path.dirname(os.path.abspath(__file__)); SRC = open(os.path.join(HERE, 'dev', 'setsync.lua'), encoding='utf8').read()
MOCK = r'''
local nOff, bGuest = ...
NOW, OUT, CO, LOGS, PINNED, TITLE, CALLS = 0, {}, {}, {}, {}, {}, {}
local function vec(x) return { GetX = function() return x end, GetY = function() return 0 end, GetZ = function() return 0 end } end
-- at 10: habitat A, its shop and the shop's store, all at one place; at 20: habitat B
local A, B, SHOP, STORE = nOff + (bGuest and 4 or 1), nOff + 2, nOff + 3, nOff + (bGuest and 1 or 4)
local AT = { [A] = 10, [B] = 20, [SHOP] = 10, [STORE] = 10 }
NAME = { [A] = "A", [B] = "B", [SHOP] = "SHOP", [STORE] = "STORE" } ID = { A = A, B = B, SHOP = SHOP, STORE = STORE }
TITLE[A], TITLE[B] = bGuest and "Habitat 2" or "Habitat 1", bGuest and "Habitat 1" or "Habitat 2"
LIST = bGuest and { B, A } or { A, B }
local function free(o) return setmetatable(o or {}, { __index = function(_, k) if k:find("^Get") then return function() return {} end end end }) end
W = setmetatable({ transform = { CalculateWorldPosition = function(_, e) return vec(AT[e]) end },
  facilities = free({ GetAllHabitatsEntityIDs = function() return LIST end, GetAllShopEntityIDs = function() return { SHOP } end, GetShopInventoryEntityID = function() return STORE end }),
  habitat = free({ GetHabitats = function() return LIST end, FillAquarium = function(_, e) CALLS[#CALLS + 1] = "fill " .. NAME[e] end,
    IsSpeciesPinnedInHabitat = function(_, e, s) return PINNED[NAME[e] .. s] == true end,
    SetHabitatSpeciesPinnedStatus = function(_, e, s, b) CALLS[#CALLS + 1] = "pin" if not REFUSES then PINNED[NAME[e] .. s] = b or nil end end }) }, { __index = function(t, k) local v = free() rawset(t, k, v) return v end })
api = { world = { GetWorldAPIs = function() return W end }, time = { GetTotalTimeUnscaled = function() return NOW end, GetTotalTime = function() return NOW end },
  ui2 = { GetEntityName = function(e) return TITLE[e] end, SetEntityName = function(e, s) TITLE[e] = s end },
  database = { GetPreparedStatementInstance = function(a) return a end, BindComplete = function() end, Step = function() end, GetAllResults = function(a) return a == "Animals" and { { "Lynx" }, { "Otter" } } or {} end },
  task = { Spawn = function(f) CO[#CO + 1] = coroutine.create(f) return #CO end, YieldFrame = function() coroutine.yield() return false end } }
MPZ = { log = function(s) LOGS[#LOGS + 1] = s end, sCoopPeer = bGuest and "host" or nil, tTasks = {}, Coop = { H = {}, N = { send = function(s) OUT[#OUT + 1] = s return #s end } } }
function step() NOW = NOW + 0.25 for _, c in ipairs(CO) do if coroutine.status(c) == "suspended" then assert(coroutine.resume(c)) end end end
function recv(s) local a = {} for p in (s .. "|"):gmatch("(.-)|") do a[#a + 1] = p end local h = MPZ.Coop.H[a[1]] return h and h(a) end
function pins() local r = {} for k in pairs(PINNED) do r[#r + 1] = k end table.sort(r) return table.concat(r, " ") end
function titles() return TITLE[A] .. " / " .. TITLE[B] end
function calls() local s = table.concat(CALLS, ",") CALLS = {} return s end
function pin(h, s, b) W.habitat:SetHabitatSpeciesPinnedStatus(ID[h], s, b) end
'''
ok = n = 0
def check(name, cond, info=''):
    global ok, n; n += 1; ok += bool(cond); print(('PASS ' if cond else 'FAIL ') + name + ('' if cond else '   ' + str(info)))
def game(off, guest):
    L = lupa.LuaRuntime(unpack_returned_tuples=True); L.eval('function(s, a, b) assert(load(s))(a, b) end')(MOCK, off, guest); L.execute(SRC); return L
H, G = game(100, False), game(700, True)
def run(sec, lose=()):
    for _ in range(int(sec * 4)):
        for a, b in ((H, G), (G, H)):
            a.execute('step()'); out = list(a.eval('OUT').values()); a.execute('OUT = {}')
            for m in out:
                if not m.startswith(tuple(lose) or ('\0',)): b.globals().recv(m)
both = lambda f: (H.eval(f), G.eval(f))
for x in ('A', 'B', 'SHOP', 'STORE'):
    k, k2 = both('MPZ.SetSync.Key(ID.%s)' % x); check('un nom par objet, le meme dans les deux jeux, meme au meme endroit : ' + x, k == k2 and G.eval('function(k) return NAME[MPZ.SetSync.Find(k)] end')(k) == x, (k, k2))
H.execute('W.habitat:FillAquarium(ID.B)'); run(1); check('remplir l\'aquarium : fait chez l\'autre', G.globals().calls() == 'fill B', G.eval('LOGS[#LOGS]'))
run(6); check('les habitats portent les noms de l\'hote', both('titles()') == ('Habitat 1 / Habitat 2',) * 2, both('titles()'))
G.execute('api.ui2.SetEntityName(ID.B, "Loutres 100% | a=b;c")'); run(1); w = H.eval('titles()'); run(40); check('un nom tape par l\'invite reste, dans les deux jeux', both('titles()')[0] == both('titles()')[1] and 'Loutres' in both('titles()')[0], (w, both('titles()')))
H.execute('pin("A", "Lynx", true)'); run(1); check('epingle : passe aussitot', both('pins()') == ('ALynx',) * 2, both('pins()'))
run(20); G.execute('PINNED = {}'); run(30); check('epingle perdue chez l\'invite : elle revient sans rechargement', both('pins()') == ('ALynx',) * 2, both('pins()'))
H.execute('pin("B", "Otter", true)'); run(1, lose=('SET|',)); run(40); check('epingle dont le message s\'est perdu : elle arrive', both('pins()') == ('ALynx BOtter',) * 2, both('pins()'))
G.execute('pin("A", "Lynx", false)'); run(60); check('epingle retiree par l\'invite : elle ne revient pas', both('pins()') == ('BOtter',) * 2, both('pins()'))
H.execute('PINNED = {} CO = {}'); H.execute(SRC); run(40); check('zoo recharge chez l\'hote : ses epingles sont remises', both('pins()') == ('BOtter',) * 2, both('pins()'))
G.execute('PINNED = {} REFUSES = true CALLS = {}'); run(200); c = G.globals().calls().count('pin'); check('un jeu qui refuse l\'epingle : trois essais, pas davantage', 1 <= c <= 3, c)
# three players, two of whom send an animal each to a habitat picked by its name, at the same moment
ANIM = open(os.path.join(HERE, 'dev', 'animalsync.lua'), encoding='utf8').read(); T3 = [game(100, False), game(700, True), game(1300, True)]
for i, L in enumerate(T3):
    L.execute('''package.preload["Vector3"] = function() return {} end WENT = {} local base = %d
      W.animalsDataHelpers = { GetAllAnimalEntities = function() return { base + 1, base + 2 } end }
      W.animals = setmetatable({ EntityIDToAnimalGUID = function(_, e) return e == base + 1 and "lynx" or "otter" end, ClaimBoxing = function() return true end,
        AttemptRequestToTransportAnimalToTarget = function(_, e, h) assert(NAME[h], "no such habitat") WENT[#WENT + 1] = (e == base + 1 and "lynx" or "otter") .. ">" .. NAME[h] return true end }, getmetatable(W.habitat))
      function sendTo(n, s) for e, t in pairs(TITLE) do if t == s then W.animals:AttemptRequestToTransportAnimalToTarget(base + n, e, 1) return end end error("no habitat called " .. s) end
      function went() table.sort(WENT) return table.concat(WENT, " ") end''' % (5000 + 900 * i)); L.execute(ANIM)
def run3(sec):
    for _ in range(int(sec * 4)):
        for L in T3: L.execute('step()')
        for i, L in enumerate(T3):
            out = list(L.eval('OUT').values()); L.execute('OUT = {}')
            for m in out:
                for j, o in enumerate(T3):
                    if j != i and (i == 0 or j == 0 or m.startswith(('SET|', 'ANIMAL|'))): o.globals().recv(m)   # (the host sends on what a guest did)
run3(25); t = [L.eval('titles()') for L in T3]; check('trois joueurs : les memes noms d\'habitats', t == ['Habitat 1 / Habitat 2'] * 3, t)
T3[1].globals().sendTo(1, 'Habitat 1'); T3[2].globals().sendTo(2, 'Habitat 2'); run3(1); w = [L.eval('went()') for L in T3]
check('... et chaque animal va dans l\'habitat choisi par son nom, dans les trois jeux', w == ['lynx>A otter>B'] * 3, w)
print('%d / %d reussis' % (ok, n)); sys.exit(0 if ok == n else 1)
