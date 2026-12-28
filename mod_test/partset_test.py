"""Checks of dev/partset.lua without the game: settings recorded on one game's edit objects and made again on the other's, through the
real text form of coop.lua (read from the file). Run: python partset_test.py"""
import os, sys, lupa
HERE = os.path.dirname(os.path.abspath(__file__))
co = open(os.path.join(HERE, 'dev', 'coop.lua'), encoding='utf8').read()
SER = co[co.index('-- deep value <-> text for nested tables'):co.index('MPZ.CoopSer = {')]
MOCK = """
local nOff = ...
LOGS, CALLS = {}, {}
local rawtype = type
local VM = { __index = { GetX = function(v) return v.x end, GetY = function(v) return v.y end, GetZ = function(v) return v.z end } }
function vec(x, y, z) return setmetatable({ x = x, y = y, z = z }, VM) end
type = function(v) if rawtype(v) == 'table' and getmetatable(v) == VM then return 'vector3' end return rawtype(v) end
Vector3 = { new = function(_, x, y, z) return vec(x, y, z) end }
package.preload['Vector2'] = function() return Vector3 end
f9 = function(x) return string.format('%.9g', x) end
local function show(v) if type(v) == 'vector3' then return string.format('(%g,%g,%g)', v.x, v.y, v.z) end if type(v) == 'table' then local r = {} for k, x in pairs(v) do r[#r + 1] = tostring(k) .. '=' .. show(x) end table.sort(r) return '{' .. table.concat(r, ',') .. '}' end return tostring(v) end
local function log(s, obj, ...) assert(rawtype(obj) == 'table' and obj.id, 'called without an edit object: the game would crash') local a = {} for i = 1, select('#', ...) do a[i] = show((select(i, ...))) end CALLS[#CALLS + 1] = obj.id - nOff .. ' ' .. s .. '(' .. table.concat(a, ', ') .. ')' end
local OM = {} OM.__index = OM
OM.SetColour = function(self, tag, v) log('SetColour', self, tag, v) end
OM.GetPlacementPartID = function(self) return self.id end
OM.ResetCustomisation = function(self, tag) log('Reset', self, tag) end
function newObj(id) return setmetatable({ id = nOff + id }, OM) end
local function api_(name, ...) local t = {} for _, f in ipairs({ ... }) do t[f] = function(_, obj, ...) log(f, obj, ...) end end return t end
W = { scenery_signage = api_('s', 'SetTextOnSign', 'SetFontOnSign', 'SetAnimalMemorialName'), scenery_lights = api_('l', 'SetLightState'), facilities = api_('f', 'SetPerkOnStaffBuildingMoveObject'),
  scenery = api_('sc', 'SetPartSwapperSelectedPrefab'), scenery_guests = api_('g', 'SetUseSeatingOnly', 'AddSeatingArea', 'RemoveSeatingArea', 'SetAdvertTargetData', 'SetVistaPointFocusEntityID', 'SetVistaPointFocusSceneryPart') }
W.scenery_guests.AdvertTarget_Shop, W.scenery_guests.AdvertTarget_Habitat, W.scenery_guests.AdvertTarget_Exhibit = 1, 2, 3
W.scenery.IsSignPart = function(_, id) return id == nOff + 50 or id == nOff + 7 or id == nOff + 9 end W.scenery.IsLightPart = function(_, id) return id == nOff + 7 end W.scenery_signage.GetTextOnSign = function() return 'Singes' end W.scenery_signage.GetFontOnSign = function() return 'Arial' end
W.scenery.CreateBuildingPartSet = function() return { Add = function(self, id) self.id = id end } end
W.scenery_flexicolour = { GetFlexiColourForPartSet = function(_, set) assert(set.id == nOff + 50) return { Wood = { { vColour = vec(1, 0.5, 0) } }, Cloth = { { bIsPattern = true, vColour = vec(1, 1, 1) } } } end }
api = { world = { GetWorldAPIs = function() return W end } }
MPZ = { log = function(s) LOGS[#LOGS + 1] = s end, Coop = { Exists = function(id) return id ~= nil and id > nOff and id < nOff + 100 end },
  SetSync = { Key = function(e) return e > nOff and 'place' .. (e - nOff) or nil end, Find = function(s) local n = tonumber(s:match('^place(%d+)$')) return n and n + nOff end } }
off = nOff
function start(id, nFrom) local p = { obj = newObj(id), nFrom = nFrom } MPZ.PartSet.Hook(p.obj) MPZ.PartSet.Started(p) if nFrom then MPZ.PartSet.FromCopy(p, nFrom) end return p end
function pid(id) return '<' .. id .. '>' end
function calls() local r = table.concat(CALLS, '; ') CALLS = {} return r end
"""
def game(off):
    L = lupa.LuaRuntime(unpack_returned_tuples=True)
    src = MOCK + SER + 'MPZ.CoopSer = { ser = ser, deser = deser }\n' + open(os.path.join(HERE, 'dev', 'partset.lua'), encoding='utf8').read()
    L.eval('function(s, n) return assert(load(s))(n) end')(src, off); return L
ok = n = 0
def check(name, cond, info=''):
    global ok, n; n += 1; ok += bool(cond); print(('PASS ' if cond else 'FAIL ') + name + ('' if cond else '   ' + str(info)))
A, B = game(1000), game(5000)
def send(p='P', obj=7):
    """what A's commit sends for that part, applied to B's edit object: (what A's game was asked, what B's was, the text)"""
    mine = A.globals().calls(); s = A.eval('MPZ.PartSet.Text(%s, pid)' % p)
    if not s: return mine, '', s
    _, ids, sets = s.split('|')
    ids = ','.join(str(int(x.strip('<>')) + 4000) for x in ids.split(',') if x)   # the other game's numbers
    B.globals().IDS, B.globals().SETS = ids, sets
    B.execute('MPZ.PartSet.Apply(newObj(%d), IDS, SETS)' % obj); return mine, B.globals().calls(), s
A.execute('P = start(7)'); check('piece simplement deplacee : message inchange', send()[2] == '')
A.execute('W.scenery_signage:SetTextOnSign(P.obj, "Lions | été ~ 1=2;3") W.scenery_signage:SetFontOnSign(P.obj, "Arial")'); a, b, s = send()
check('texte et police, avec des signes reserves', a == b and 'Lions | été ~ 1=2;3' in b and 'Arial' in b, (a, b, s))
A.execute('P = start(7) P.obj:SetColour("Wood", vec(1, 0.25, 0)) P.obj:SetColour("Wood", vec(0, 0.5, 1)) P.obj:SetColour("Metal", vec(0.1, 0.1, 0.1)) P.obj:ResetCustomisation("Metal")'); a, b, s = send()
check('couleurs : la derniere de chaque sorte, une seule fois', b == '7 SetColour(Wood, (0,0.5,1)); 7 Reset(Metal)', b)
A.execute('P, Q = start(7), start(8) local comp = newObj(0) MPZ.PartSet.Hook(comp) MPZ.PartSet.Joined(comp, { P.obj, Q.obj }) comp:SetColour("Wood", vec(1, 1, 1))'); A.globals().calls()
check('plusieurs pieces recolorees ensemble : chacune recoit la couleur', send('P')[1] == '7 SetColour(Wood, (1,1,1))' and send('Q', 8)[1] == '8 SetColour(Wood, (1,1,1))')
A.execute('P = start(9, off + 50)'); b = send('P', 9)[1]; check('copie d\'un panneau du zoo : couleur, texte et police', b == '9 SetTextOnSign(Singes); 9 SetFontOnSign(Arial); 9 SetColour(Wood, (1,0.5,0))', b)
A.execute('P = start(7) W.scenery_lights:SetLightState(P.obj, 2) W.facilities:SetPerkOnStaffBuildingMoveObject(P.obj, 3) W.scenery:SetPartSwapperSelectedPrefab(P.obj, "Front", "A") W.scenery:SetPartSwapperSelectedPrefab(P.obj, "Back", "B") W.scenery:SetPartSwapperSelectedPrefab(P.obj, "Front", "C")'); a, b, s = send()
check('lumiere, avantage, facades : la derniere de chaque', b == '7 SetLightState(2); 7 SetPerkOnStaffBuildingMoveObject(3); 7 SetPartSwapperSelectedPrefab(Back, B); 7 SetPartSwapperSelectedPrefab(Front, C)', b)
A.execute('P = start(7) W.scenery_guests:RemoveSeatingArea(P.obj, off + 19) W.scenery_guests:AddSeatingArea(P.obj, off + 20) W.scenery_guests:AddSeatingArea(P.obj, off + 21) W.scenery_guests:SetUseSeatingOnly(P.obj, true) W.scenery_guests:SetVistaPointFocusEntityID(P.obj, off + 60)'); a, b, s = send()
check('sieges et point de vue : numeros de l\'autre jeu', b == '7 RemoveSeatingArea(5019); 7 AddSeatingArea(5020); 7 AddSeatingArea(5021); 7 SetUseSeatingOnly(true); 7 SetVistaPointFocusEntityID(5060)', (b, s))
A.execute('P = start(7) W.scenery_guests:SetAdvertTargetData(P.obj, { { nTargetType = 1, nTargetID = off + 30 }, { nTargetType = 2, nTargetID = off + 61 }, { nTargetType = 3, nTargetID = off + 31 } })'); a, b, s = send()
check('cibles d\'un panneau publicitaire', b == '7 SetAdvertTargetData({1={nTargetID=5030,nTargetType=1},2={nTargetID=5061,nTargetType=2},3={nTargetID=5031,nTargetType=3}})', b)
A.execute('P = start(7) W.scenery_guests:AddSeatingArea(P.obj, off + 500) W.scenery_signage:SetFontOnSign(P.obj, "X")'); a, b, s = send(); check('piece visee absente chez l\'autre : ce reglage seul est laisse', b == '7 SetFontOnSign(X)', b)
bad = B.eval('MPZ.CoopSer.ser({ { "scenery_signage", "Evil", 1, { "x" } }, { "os", "exit", 0, {} }, { "scenery_lights", "SetLightState", 99999999, { 1 } } })'); B.globals().SETS = bad; B.execute('MPZ.PartSet.Apply(newObj(7), "", SETS)'); b = B.globals().calls()
check('fonction hors de la liste : jamais appelee', b.count('(') == 1 and 'SetLightState(1' in b, b)
for junk in ('t9:', 'zzz', 't1:i1;s5:ab'):
    B.globals().SETS = junk; r = B.eval('select(2, pcall(MPZ.PartSet.Apply, newObj(7), "", SETS))')
check('message abime : rien n\'est appele', B.globals().calls() == '')
B.execute('W.scenery_flexicolour.GetFlexiColourForPartSet = function() return {} end P = start(12, off + 7)'); b = B.eval('MPZ.PartSet.Text(P, pid)'); check('copie d\'une piece reglee par un autre joueur : garde ses reglages', 'SetLightState' in b and 'SetPartSwapperSelectedPrefab' in b, b)
A.execute('P = start(7) W.scenery_lights:SetLightState(P.obj, 2)'); a, b, s = send('P', 8); check('lumiere reglee sur une piece qui n\'en est pas une : jamais appele', b == '', b)
A.execute('W.scenery_signage:SetTextOnSign(newObj(3), "autre") P = start(7)'); check('objet inconnu du mod : ignore', send()[2] == '')
A.execute("""KEY = nil MPZ.Coop.KeyNow = function() return KEY end
function SWAP(sKey, v) KEY = sKey local p = { obj = newObj(11) } MPZ.PartSet.Hook(p.obj) MPZ.PartSet.Started(p) W.scenery:SetPartSwapperSelectedPrefab(p.obj, 'Slot', v) MPZ.PartSet.Text(p, pid) STEP = STEP or {} STEP[sKey] = MPZ.PartSet.Changed() KEY = nil end
function BACK(sDone, t) for i = 1, #t do MPZ.PartSet.Undone(STEP[t[sDone == 'UNDO' and #t + 1 - i or i]], sDone == 'UNDO') end end
function NOWIS() local q = {} W.scenery_flexicolour.GetFlexiColourForPartSet = function() return {} end MPZ.PartSet.FromCopy(q, off + 11) for _, x in ipairs(q.tSets or {}) do if x.sKey:find('Swapper') then return tostring(x.v[4][2]) end end return 'not known' end""")
r = []
for c in ("SWAP('a:1', 'X')", "SWAP('a:2', 'Y')", "BACK('UNDO', {'a:2'})", "BACK('REDO', {'a:2'})", "BACK('UNDO', {'a:1', 'a:2'})", "BACK('REDO', {'a:1', 'a:2'})"): A.execute(c); r.append(A.eval('NOWIS()'))
check('a setting the game does not give back, after an undo and a redo', r == ['X', 'Y', 'X', 'Y', 'not known', 'Y'], r)
A.execute('MPZ.PartSet.Uninstall() P.obj:SetColour("Wood", vec(0, 0, 0))'); check('session finie : plus rien n\'est releve', A.eval('P.tSets') is None)
print('%d / %d reussis' % (ok, n)); sys.exit(0 if ok == n else 1)
