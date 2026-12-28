"""The track of a ride told piece by piece (dev/trackmsg.lua), without the game: two pretend games whose pieces have other numbers.
What one adds, replaces, removes, moves is the same in the other; a wrong message never reaches the game.      python tracks_test.py"""
import os, sys, lupa
HERE = os.path.dirname(os.path.abspath(__file__)); src = open(os.path.join(HERE, 'dev', 'trackmsg.lua'), encoding='utf8').read()
MOCK = r"""
local nOff, SRC = ...
local function vec(x, y, z) return { x = x, y = y, z = z, GetX = function(s) return s.x end, GetY = function(s) return s.y end, GetZ = function(s) return s.z end } end
local Vector3 = { new = function(_, x, y, z) return vec(x, y, z) end }
package.preload["Vector3"] = function() return Vector3 end
package.preload["TransformQ"] = function() return {} end
local ELS = { std = { [1] = { nDefault = 0 }, [4] = { nDefault = 12 } }, station = { [4] = { nDefault = 16 } }, gate = { [4] = { nDefault = 4 } } }
package.preload["Editors.Track.TrackedRideDatabaseQuery"] = function() return {
  LookupElementParams = function(t, el) return t == "Train" and ELS[el] or {} end,
  BuildTrackResData = function(t) assert(t == "Train", "THE GAME STOPS") return { sStationElementName = "station", tFlexiColourData = { Rail = vec(0.2, 0.2, 0.2) } } end } end
CASHES = 0
local Cost = { new = function() return { Init = function() end, MoneyDeltaToBuildSelection = function(_, s) return -10 * s:GetLength() end, MoneyDeltaToDestroySelection = function(_, s) return 5 * s:GetLength() end,
  MoneyDeltaToReplaceSelection = function(_, a, b) return 10 * a:GetLength() - 10 * b:GetLength() end } end, MoneyDeltaToBuildEntireTrack = function() return -100 end, MoneyDeltaToDestroyEntireTrack = function() return 50 end }
package.preload["Editors.Track.TrackEditCostCalculator"] = function() return Cost end
local function jp(p, r, t) return { p = p, r = r, t = t, GetPos = function(s) return s.p end, GetYawPitchRoll = function(s) return s.r end, GetTwist = function(s) return s.t end, Reversed = function(s) return jp(s.p, s.r, s.t) end } end
local nId, SEC, TRACKS = nOff, {}, {} SECTION = { __eq = function(a, b) return a.id == b.id end }
local function selOf(track, ids) return { track = track, ids = ids, GetTrack = function(s) return s.track end, GetLength = function(s) return #s.ids end, GetSection = function(s, i) return s.ids[i] and setmetatable({ id = s.ids[i] }, SECTION) end,   -- (another object at each call, equal to the last: as the game)
 
  -- (the near end of a selection and its far end; the first end of a piece is the far one, unless the selection goes backwards)
  GetEndIndex = function(s) return s.bRev and 1 or 2 end,
  GetSelectionStartJoinPoint = function(s) return s.bRev and SEC[s.ids[1]].a or SEC[s.ids[1]].b end, GetSelectionEndJoinPoint = function(s) return s.bRev and SEC[s.ids[#s.ids]].b or SEC[s.ids[#s.ids]].a end } end
local function new(track, a, b, el, params, col) assert(ELS[el], "THE GAME STOPS") nId = nId + 1 SEC[nId] = { track = track, a = a, b = b, el = el, params = params, col = col and col.Rail or vec(0.2, 0.2, 0.2) } return selOf(track, { nId }) end
local function known(x) return assert(SEC[type(x) == "table" and x.id or x], "THE GAME STOPS") end
local function add(sel) for i = #sel.ids, 1, -1 do table.insert(sel.track.list, sel.ids[i]) end end
local function del(sel) for _, x in ipairs(sel.ids) do local n for i, y in ipairs(sel.track.list) do if y == x then n = i end end assert(n, "THE GAME STOPS") table.remove(sel.track.list, n) end end
api = { track = { PreviewAdd = 1, PreviewReplace = 2,
  CreateHolder = function(t) return { type = t, list = {}, at = "0" } end, GetRideType = function(t) return t.type end,
  GetTrackEntity = function(t) return t.e end, GetTrackHolder = function(e) for _, t in ipairs(TRACKS) do if t.e == e then return t end end end,
  IsStationElement = function(t, el) assert(ELS[el] and t.e, "THE GAME STOPS") return el == "station" end, IsFlexibleElement = function(_, el) assert(ELS[el], "THE GAME STOPS") return el == "std" end,
  GetElementName = function(x) return known(x).el end, GetTrackParams = function(x) local s, b = known(x), false for _, t in ipairs(TRACKS) do for _, y in ipairs(t.list) do b = b or y == x.id end end assert(b, "THE GAME STOPS: not in the world yet") return s.params end,
  CreateSelectionOfSingleSection = function(x) error("THE GAME STOPS: a piece is not an object of the world") end,
  CreateSelectionOfWholeTrack = function(t) local r = {} for i = #t.list, 1, -1 do r[#r + 1] = t.list[i] end return selOf(t, r) end,
  ReverseSelection = function(s) local r = {} for i = #s.ids, 1, -1 do r[#r + 1] = s.ids[i] end local n = selOf(s.track, r) n.bRev = true return n end,
  -- (as the game: moved along the track, forwards; longer or shorter at its far end; a selection not on a track yet moves in itself)
  NewSelection = function(s, nMove, nMore) local l, at = s.track.list, nil
    for i, x in ipairs(l) do if x == s.ids[1] then at = i end end
    if not at then l = {} for i = #s.ids, 1, -1 do l[#l + 1] = s.ids[i] end at = #l end
    local r, d = {}, s.bRev and -1 or 1 for k = 0, #s.ids + nMore - 1 do r[#r + 1] = l[at + d * (nMove - k)] end return selOf(s.track, r) end,
  CreateJoinPoint = function(p, r, t) return jp(p, r, t) end,
  CreateSelection = function(t, a, b, el, p, c) return new(t, a, b, el, p, c) end, CreateStation = function(t, a, b, el, _, p, c) return new(t, a, b, el, p, c) end,
  CreateSpecial = function(t, j, el, _, p, c) return new(t, j[1], j[2], el, p, c) end,
  GetSelectionMaterialCustomisationData = function(s) return { Rail = { { bIsPattern = false, vColour = known(s.ids[1]).col } } } end,
  GetMaterialFlexiColourForTrack = function() return { Rail = { {} } } end, GetMaterialFlexiColourForCarsOnTrack = function() return { Wagon = { {} } } end,
  SetMaterialFlexiColourForTrack = function(h, t, k, v) assert(k == "Rail", "THE GAME STOPS") h[#h + 1] = function() for _, x in ipairs(t.list) do SEC[x].col = v end end end,
  SetSelectionMaterialColourForSemanticTag = function(h, s, k, v) assert(k == "Rail", "THE GAME STOPS") h[#h + 1] = function() for _, x in ipairs(s.ids) do SEC[x].col = v end end end,
  SetMaterialFlexiColourForCarsOnTrack = function(h, t, k, b, v) assert(k == "Wagon", "THE GAME STOPS") h[#h + 1] = function() t.car = (b and "p" or "c") .. v.x end end,
  SetPatternTextureForCarsOnTrack = function() end, GetElementTransformToMatchPoint = function() return {} end, GetElementJoinPointsForTransform = function() return {} end,
  AddSelectionImmeditate = function(s) add(s) end,
  AddSelection = function(h, s) h[#h + 1] = function() add(s) end end, RemoveSelection = function(h, s) h[#h + 1] = function() del(s) end end,
  ReplaceSelection = function(h, a, b) h[#h + 1] = function() del(a) add(b) end end,
  AddAndMoveTrack = function(h, c, t) h[#h + 1] = function() nId = nId + 1 t.e, t.at = nId, c.at TRACKS[#TRACKS + 1] = t end end,
  MoveTrack = function(h, c, t) h[#h + 1] = function() t.at = c.at end end,
  RemoveHolder = function(h, t) h[#h + 1] = function() for i, x in ipairs(TRACKS) do if x == t then table.remove(TRACKS, i) end end end end },
  world = { GetWorldAPIs = function() return { park = {}, rides = { GetStationsForRide = function(_, e) return { e } end }, ridestation = { HasEntranceGate = function(_, e) return GATE_IN end, HasExitGate = function() end }, gameterrain = { SetTerrainEditOpCollisionFlags = function() end }, trackedrides = { NotifyTrackedRideOfTrackEdit = function() end, RequestRemoveNormalTrainsOnTrackedRide = function(_, _, b) TRAINS_OFF = b end,
    RequestRemoveNormalTrainsOnTrackedRide_IsPending = function() return false end } } end } }
MPZ = { log = function() end, SetSync = { RideKey = function(e) local t = api.track.GetTrackHolder(e) return t and t.at or nil end, RideAt = function(k) for _, t in ipairs(TRACKS) do if t.at == k then return t.e end end end } }
assert(load(SRC))()
local tHier, bRemote = {}, false
UNDO = MPZ.TrackMsg.Hook(tHier, function() return bRemote end, function(c) return c.at:gsub(" ", "|") .. "|0|0|0|0|1|0|1" end)
local function hier() return { GetTerrainEditOperation = function() end, AddCashDelta = function(_, n) CASHES = CASHES + n end, CreateCompositeObject = function() return { at = "?", SetCompositeOriginToOBBCentre = function() end } end } end
local function run(h) for _, f in ipairs(h) do f() end end
local X = { newHier = hier, wait = function(f) for _ = 1, 50 do if f() then return end end error("never") end, move = api.track.MoveTrack, rigid = function(t) for i = 1, 10 do if not tonumber(t[i]) then return false end end return true end,
  applyMove = function(c, t) c.at = t[1] .. " " .. t[2] .. " " .. t[3] end, setXform = function(c, t) c.at = t[1] .. " " .. t[2] .. " " .. t[3] end, commit = function(h) if REFUSE then return false end run(h) return true end }
function player(f) local h = hier() tHier[h] = {} f(h) local t = tHier[h].tTrack if t.comp then t.sAt = t.comp.at:gsub(" ", "|") .. "|0|0|0|0|1|0|1" t.sMove = t.sAt:gsub("|", ",") end run(h) return MPZ.TrackMsg.Text(t) end
local HANDLE = { TRACK = "Track", RIDE = "Ride", RIDEDEL = "Remove", RIDEMOVE = "Move", RIDECOL = "Colour", RPRINT = "Same", RFIX = "Fix" }
function recv(s) local a = {} for p in (s .. "|"):gmatch("(.-)|") do a[#a + 1] = p end bRemote = true local ok, r = pcall(MPZ.TrackMsg[HANDLE[a[1]]], a, X) bRemote = false return ok and r or "ERROR " .. tostring(r) end
function P(x, y, z, t) return jp(vec(x, y, z), vec(0.1, 0, 0), t or 0) end
function G(v) return string.format("%.6g", v) end
function print_() local r = {} for _, t in ipairs(TRACKS) do local n = {} for _, x in ipairs(t.list) do local s = SEC[x] local q = {} for k, v in pairs(s.params) do q[#q + 1] = k .. "=" .. G(v) end table.sort(q) n[#n + 1] = s.el .. G(s.a.p.x) .. ">" .. G(s.b.p.x) .. ":" .. G(s.b.t) .. "c" .. G(s.col.x) .. table.concat(q, ",") end r[#r + 1] = t.at .. " " .. (t.car or "") .. " " .. table.concat(n, " ") end return table.concat(r, " / ") end
K = api.track
VEC = vec
function T() return TRACKS[#TRACKS] end
"""
def game(off): L = lupa.LuaRuntime(unpack_returned_tuples=True); L.eval('function(s, ...) return assert(load(s))(...) end')(MOCK, off, src); return L
ok = n = 0
def check(name, cond, info=''):
    global ok, n; n += 1; ok += bool(cond); print(('PASS ' if cond else 'FAIL ') + name + ('' if cond else '   ' + str(info)[:600]))
A, B = game(100), game(900)
def play(me, other, name, code):
    m = me.eval('player')(me.eval('function(h) %s end' % code)); m, why = m if isinstance(m, tuple) else (m, None); r = other.eval('recv')(m) if m else why
    check(name, m and r.startswith('OK') and A.eval('print_()') == B.eval('print_()'), (m, r, A.eval('print_()'), B.eval('print_()'))); return m
play(A, B, 'a station placed', 'local t=K.CreateHolder("Train") K.AddSelectionImmeditate(K.CreateStation(t,P(0,1,0),P(16.123456789,1,0),"station",{},{[4]=16})) local c=h.CreateCompositeObject() c.at="5.5 2 7" K.AddAndMoveTrack(h,c,t)')
play(B, A, 'a piece added by the other player, with its curve and its twist', 'K.AddSelection(h,K.CreateSelection(T(),P(16.123456789,1,0),P(28.1,1.5,0,0.25),"std",{[1]=0.333333333,[4]=12.5}),1,true,false)')
play(A, B, 'two pieces in one change', 'K.AddSelection(h,K.CreateSelection(T(),P(28.1,1.5,0),P(40,1,0),"std",{[1]=0,[4]=12}),1,false,false) K.AddSelection(h,K.CreateSpecial(T(),{P(40,1,0),P(44,1,0)},"gate",{},{[4]=4}),1,false,false)')
play(A, B, 'a piece replaced', 'local x=K.CreateSelectionOfWholeTrack(T()) x=K.NewSelection(x,1-3,1-4) K.ReplaceSelection(h,x,K.CreateSelection(T(),P(16.123456789,1,0),P(28.1,1.5,0),"std",{[1]=0.5,[4]=12.5}),2,false)')
play(A, B, 'a piece replaced, taken backwards: the same way round in the other game', 'local x=K.CreateSelectionOfWholeTrack(T()) x=K.NewSelection(x,0,1-4) local r=K.ReverseSelection(x) r.bRev=true K.ReplaceSelection(h,r,r,2,false)')
play(B, A, 'the colour of the track', 'K.SetMaterialFlexiColourForTrack(h,T(),"Rail",VEC(0.9,0.1,0))')
play(A, B, 'the colour of one piece', 'K.SetSelectionMaterialColourForSemanticTag(h,K.NewSelection(K.CreateSelectionOfWholeTrack(T()),-1,-3),"Rail",VEC(0.5,0.1,0))')
play(A, B, 'the colour of the trains', 'K.SetMaterialFlexiColourForCarsOnTrack(h,T(),"Wagon",false,VEC(0.4,0.1,0))')
play(B, A, 'a new piece keeps the colour it was given', 'K.AddSelection(h,K.CreateSelection(T(),P(44,1,0),P(50,1,0),"std",{[1]=0,[4]=12},{Rail=VEC(0.7,0,0)}),1,false,false)')
play(B, A, '... and goes', 'K.RemoveSelection(h,K.NewSelection(K.CreateSelectionOfWholeTrack(T()),0,-4))')
play(A, B, 'three pieces', 'for i = 0, 2 do K.AddSelection(h,K.CreateSelection(T(),P(50+i*5,1,0),P(55+i*5,1,0),"std",{[1]=0,[4]=12}),1,false,false) end')
play(B, A, '... removed in one go', 'K.RemoveSelection(h,K.NewSelection(K.CreateSelectionOfWholeTrack(T()),0,3-K.CreateSelectionOfWholeTrack(T()):GetLength()))')
play(B, A, 'two pieces in a row removed', 'local x=K.CreateSelectionOfWholeTrack(T()) K.RemoveSelection(h,K.NewSelection(x,-1,-2))')
play(A, B, 'three pieces again', 'for i = 0, 2 do K.AddSelection(h,K.CreateSelection(T(),P(70+i*5,1,0),P(75+i*5,1,0),"std",{[1]=0,[4]=12}),1,false,false) end')
t3 = [x for x in A.eval('MPZ.TrackMsg.Whole("5.5 2 7")').split('|')[2].split(';') if x.split('!')[2].split(',')[0] in ('70', '75', '80')]; t3.sort(key=lambda x: x.split('!')[2]); gone = lambda *p: 'TRACK|5.5 2 7|D~0~' + ';'.join(p)
q = B.eval('print_()'); r = B.eval('recv')(gone(t3[0], t3[2], t3[1].replace('!75,', '!500,'))); check('pieces that do not follow one another, one of them unknown here: refused, nothing touched', len(t3) == 3 and r.startswith('REFUSED|TRACK') and B.eval('print_()') == q, r)
r = [x.eval('recv')(gone(t3[0], t3[2])) for x in (A, B)]; check('... all known: gone in one change', r == ['OK|TRACK'] * 2 and A.eval('print_()') == B.eval('print_()') and 'std75>80' in B.eval('print_()') and 'std70' not in B.eval('print_()') and 'std80' not in B.eval('print_()'), (r, B.eval('print_()')))   # (a random game played twice, 28/12/2026: refused)
r = [x.eval('recv')(gone(t3[1])) for x in (A, B)]; check('... the last one goes', r == ['OK|TRACK'] * 2 and 'std75' not in B.eval('print_()'), r)
play(A, B, 'the ride moved', 'local c=h.CreateCompositeObject() K.MoveTrack(h,c,T()) c.at="6 2 8"')
p = A.eval('MPZ.TrackMsg.Print(T())'); B.execute('GATE_IN = true'); check('... a missing gate is seen', B.eval('recv')('RPRINT|6 2 8|' + p).startswith('REFUSED')); B.execute('GATE_IN = false')
check('the print of the track: the same here, another one is refused', B.eval('recv')('RPRINT|6 2 8|' + p).startswith('OK') and B.eval('recv')('RPRINT|6 2 8|9,9').startswith('REFUSED'))
q = B.eval('print_()'); good = 'F!std!1,1,1,0,0,0,0!2,1,1,0,0,0,0!!'; col = 'RIDECOL|6 2 8|'
bad = ['TRACK|6 2 8|' + x for x in ('', 'Z~0~' + good, 'A~00~', 'A~00~' + good.replace('std', 'unknown'), 'A~00~' + good.replace('F!', 'T!'), 'A~00~' + good.replace('!1,', '!nan,', 1), 'A~00~' + good.replace('!1,', '!1e30,', 1), 'A~00~' + good.replace('!1,', '!', 1),
       'A~00~' + good[:-1] + '1=nan!', 'A~00~' + good[:-1] + 'x=1!', 'A~00~' + good + 'Rail=2,0,0', 'A~00~' + ';'.join([good] * 401), 'D~0~' + good, 'R~0~' + good + '~' + good, 'D~0~zz')] + ['TRACK|none|A~00~' + good, 'RIDE|Rocket|1,1,1,0,0,0,0,0,0,1|' + good, 'RIDE|Train|1,1|' + good, 'RIDE|Train|1,1,1,0,0,0,0,0,0,1|' + good, 'RIDEDEL|none', 'RIDEMOVE|none|1', 'RIDEMOVE|6 2 8|1,x', 'RPRINT|none|1', col + 'T|Rail|2,0,0|', col + 'T|Rail|nan,0,0|', col + 'T|Other|0,0,0|', col + 'S|Rail|0,0,0|' + good, col + 'X|Rail|0,0,0|', 'RIDECOL|none|T|Rail|0,0,0|', 'TRACK', 'RIDE']
r = [B.eval('recv')(x) for x in bad]
check('wrong messages: refused, nothing reaches the game', all(x.startswith('REFUSED') for x in r) and B.eval('print_()') == q, [(x[:60], y) for x, y in zip(bad, r) if not y.startswith('REFUSED')])
check('... and the trains may run again', not B.eval('TRAINS_OFF'))
# a track that came out otherwise in one game: only the pieces that differ are changed
PR = 'MPZ.TrackMsg.Print(T())'; LEN = '#T().list'
def broken(name, code, touched):
    B.execute('KEEP = {} for _, x in ipairs(T().list) do KEEP[x] = true end'); B.eval('player')(B.eval('function(h) %s end' % code)); d = A.eval(PR) != B.eval(PR); B.execute('STAY = {} for _, x in ipairs(T().list) do STAY[x] = true end'); r = B.eval('recv')(A.eval('MPZ.TrackMsg.Whole("6 2 8")'))
    n = B.eval('(function() local n = 0 for _, x in ipairs(T().list) do if not STAY[x] then n = n + 1 end STAY[x] = nil end for _ in pairs(STAY) do n = n + 1 end return n end)()'); check(name, d and r == 'OK|RFIX' and A.eval(PR) == B.eval(PR) and n == touched, (r, d, n, B.eval('print_()'), A.eval('print_()')))
play(A, B, 'three more pieces', 'K.AddSelection(h,K.CreateSelection(T(),P(28.1,1.5,0),P(40,1,0),"std",{[1]=0,[4]=12}),1,false,false) K.AddSelection(h,K.CreateSpecial(T(),{P(40,1,0),P(44,1,0)},"gate",{},{[4]=4}),1,false,false) K.AddSelection(h,K.CreateSelection(T(),P(44,1,0),P(60,1,0),"std",{[1]=0,[4]=16}),1,false,false)')
broken('RFIX : un morceau perdu chez l\'autre est refait, lui seul', 'K.RemoveSelection(h,K.NewSelection(K.CreateSelectionOfWholeTrack(T()),0,-4))', 1)
broken('... un morceau de trop est retire', 'K.AddSelection(h,K.CreateSelection(T(),P(60,1,0),P(70,1,0),"std",{[1]=0,[4]=12}),1,false,false)', 1)
broken('... un morceau autrement courbe est remplace', 'local x=K.CreateSelectionOfWholeTrack(T()) x=K.NewSelection(x,-1,-4) K.ReplaceSelection(h,x,K.CreateSelection(T(),P(40,1,0),P(44,1,0),"std",{[1]=0.7,[4]=12}),2,false)', 2)
broken('... une couleur aussi', 'K.SetSelectionMaterialColourForSemanticTag(h,K.NewSelection(K.CreateSelectionOfWholeTrack(T()),0,-4),"Rail",VEC(0.1,0.1,0.8))', 2)
r = B.eval('recv')(A.eval('MPZ.TrackMsg.Whole("6 2 8")')); check('... rien ne differe : rien n\'est touche', r == 'OK|RFIX')
B.execute('GATE_IN = true'); r = [B.eval('recv')(A.eval('MPZ.TrackMsg.Whole("6 2 8")'))]; B.execute('GATE_IN = false'); q = B.eval('print_()'); w = A.eval('MPZ.TrackMsg.Whole("6 2 8")')
r += [B.eval('recv')(x) for x in (w.replace('6 2 8', 'none', 1), 'RFIX|6 2 8||9,9|-', 'RFIX|6 2 8|zz|9,9|-', w.replace('T!station!0,', 'T!station!3,'), w.replace('!std!', '!unknown!'))]; B.execute('REFUSE = true'); r.append(B.eval('recv')(w.replace('!60,', '!61,'))); B.execute('REFUSE = false')
check('... une entree qui manque, une gare, un message abime, un refus du jeu : refuse, le zoo sera envoye', all(x.startswith('REFUSED|RFIX') for x in r) and B.eval('print_()') == q and not B.eval('TRAINS_OFF'), r)
m = A.eval('player')(A.eval('function(h) K.RemoveHolder(h,T()) end')); r = B.eval('recv')(m[0] if isinstance(m, tuple) else m); check('the ride removed', r == 'OK|RIDEDEL' and A.eval('print_()') == B.eval('print_()') == '', r)
# who puts whom right, and when (coop.lua)
co = open(os.path.join(HERE, 'dev', 'coop.lua'), encoding='utf8').read(); i = co.index('for sK, sF in pairs({ TRACK = "Track"'); j = co.index('-- A ride put right so is another change there than here'); L = lupa.LuaRuntime(unpack_returned_tuples=True)
L.execute('''NOW, LOG, SAME, RES, nFrom, H = 0, {}, false, {}, 1, {} local function note(s) LOG[#LOG + 1] = s end
api = { time = { GetTotalTimeUnscaled = function() return NOW end }, track = { GetTrackHolder = function(e) return e end } }
HD = { nLater = 0, leaveTrack = function() note("close") return true end, rideDone = function() end, trackLater = function() return function() note("print") end end, uncovered = function() note("ZOO") end, tell = function(k, s) note("tell " .. k .. " " .. s) end }
local at = { ["10.12,2,7"] = 1, ["10.13,2,7"] = 1 }   -- (the same ride, rounded otherwise in the other game)
MPZ = { Coop = { tInject = {} }, SetSync = { RideAt = function(s) return at[s] end, RideKey = function(e) return e and "10.12,2,7" end }, TrackMsg = { FixDone = function() return SAME end, Whole = function(s) return "RFIX|" .. s end } }
for _, k in ipairs({ "Track", "Ride", "Remove", "Move", "Gate", "Colour", "Same", "Fix" }) do MPZ.TrackMsg[k] = function() note(k) return RES[k] or "OK|" .. (k == "Fix" and "RFIX" or k) end end
function acquire() note("take") end function release() note("give") end function wait() end function idle() end function strokeEnd() end function L() end
function SEEN() local s = table.concat(LOG, ",") LOG = {} return s end ''' + co[i:j])
A2 = 'RFIX|10.13,2,7|x|1,1|0,0|0'.split('|'); rfix = lambda: L.eval('function(...) return H.RFIX({ ... }) end')(*A2); seen = lambda: L.eval('SEEN()')
L.execute('RES.Track = "REFUSED|TRACK|pieces" H.TRACK({ "TRACK", "10.13,2,7", "x" }) RES.Track = nil HD.tRideMine["10.12,2,7"] = 1 SEEN()'); r = [rfix(), seen(), rfix(), seen()]
check('RFIX : un morceau pose depuis le refus n\'est pas retire, l\'autre redit sa voie ensuite', r[0] == 'REFUSED|RFIX|later|10.13,2,7' and r[1] == '' and r[2] == 'OK|RFIX' and r[3] == 'take,give,close,take,Fix,print', r)   # (closed with its preview given back: held, the editor and this waited for each other)
L.execute('SAME = true'); r = [rfix(), seen()]; check('... la voie est deja la meme : l\'editeur reste ouvert', r == ['OK|RFIX', 'take'], r); L.execute('SAME = false')
r = [L.eval('HD.rideFix(1, "10.13,2,7")'), rfix(), L.eval('HD.fixOut(1, "10.12,2,7")')]; check('... deux reparations qui se croisent : celle de l\'hote, meme si la place est arrondie autrement', r == [True, "REFUSED|RFIX|the host's first", True], r)
r = [[L.eval('HD.rideFix(1, "10.13,2,7", true)') for _ in range(12)], L.eval('(HD.fixAnswered(1))')]; q = []
for _ in range(6): q.append(L.eval('HD.rideFix(1, "10.13,2,7")')); L.execute('HD.fixAnswered(1)')
check('... "plus tard" ne compte pas comme un echec, cinq echecs oui', all(r[0]) and q == [True] * 4 + [False] * 2, (r, q))
L.execute('SEEN() nFrom = 0 H.RFIXTELL({ "RFIXTELL", "1", "nowhere" })'); check('... le manege a ete demoli entre-temps : rien', seen() == '')
L.execute('nFrom = 1 HD.tFixSent = {} REAL = HD.leaveTrack HD.leaveTrack = function() HD.tRideMine["10.12,2,7"] = 9 return true end'); r = rfix(); L.execute('HD.leaveTrack = REAL SEEN()'); check('... une derniere piece se pose quand l\'editeur se ferme : plus tard', r == 'REFUSED|RFIX|later|10.13,2,7', r)
L.execute('RES.Fix = "REFUSED|RFIX|no such ride"'); r = rfix(); L.execute('RES.Fix = nil'); check('... un refus dit de quel manege', r == 'REFUSED|RFIX|no such ride|10.13,2,7', r)
rule = next(l for l in co.split('\n') if 'HD.rideGone(a[4]) then' in l); ANS = L.eval('function(k, w) local a = { "REFUSED", k, w, "10.13,2,7" } %s return a[2] end' % rule.strip())
r = [ANS('RFIX', 'later')]; L.execute('H.RIDEDEL({ "RIDEDEL", "10.13,2,7" })'); r.append(ANS('RFIX', 'later')); L.execute('RideAt0 = MPZ.SetSync.RideAt MPZ.SetSync.RideAt = function() end'); r += [ANS('RFIX', 'later'), ANS('TRACK', 'x')]; L.execute('HD.tRideGone = {}'); r.append(ANS('RFIX', 'later'))
check('... un manege demoli pendant que sa reparation etait en route : le zoo n\'est pas envoye ; inconnu sans demolition : il l\'est', r == ['RFIX', 'RFIX', 'gone', 'gone', 'RFIX'], r)
# the tool of the ways in and out, with one in hand, on the ride another player changes (the real HD.leaveTrack)
i = co.index('HD.leaveTrack = function'); j = co.index('\n-- once a change of a track is done', i)
def hand(nDown, bStays=False, nUndo=None, nMsg=1):
    L = lupa.LuaRuntime(unpack_returned_tuples=True); L.execute("""HD, NOW, CLOSED = { tUndoAsk = {} }, 0, nil function L() end MODE = { rideStationEntity = 5, bRestoreOldModelOnCancel = true }
local M = { GetModeHelperEntity = function() return 1 end, SetNewMode = function() if MODE and MODE.rideStationEntity and not MODE.bDidCommitPreview then BAD = true end CLOSED = NOW MODE = nil end } function require() return M end
api = { time = { GetTotalTimeUnscaled = function() return NOW / 30 end }, world = { GetWorldAPIs = function() return { ModeHelperComponent = { GetCurrentMode = function() return MODE end }, rides = { GetStationsForRide = function() return { 5 } end } } end }, track = { GetTrackEntity = function() end } }
MPZ = { SetSync = { RideAt = function(s) return s == "here" and 1 or nil end } } """ + co[i:j])
    f, r = 0, []
    for _ in range(nMsg):
        L.execute('R = nil C = coroutine.create(function() R = tostring(HD.leaveTrack("here")) end)')
        while L.eval('R') is None and f < 3000:
            if f == nDown: L.execute('MODE = nil' if bStays else 'MODE.bDidCommitPreview = true')
            if f == nUndo: L.execute('HD.tUndoAsk[1] = {}')
            L.execute('NOW = NOW + 1 assert(coroutine.resume(C))'); f += 1
        r.append(L.eval('R'))
    return r, f, L.eval('BAD')
r = [hand(200), hand(200, True), hand(99999), hand(99999, nMsg=6)]
check("une entree de manege dans la main du joueur : attendue, puis l'outil est ferme ; dix secondes au plus, meme a 30 images par seconde", r[0][0] == r[1][0] == ['true'] and 200 <= r[0][1] < 210 and 200 <= r[1][1] < 210 and r[2][0] == ['false'] and 290 < r[2][1] < 310 and not any(x[2] for x in r), r)
check("... six changements de suite : dix secondes en tout, pas soixante", r[3][0] == ['false'] * 6 and r[3][1] < 320, r[3])
r = hand(99999, nUndo=50); check("... il la rend (son annulation attend) : on lui laisse la place tout de suite", r[0] == ['false'] and r[1] < 55, r)
print('%d / %d reussis' % (ok, n)); sys.exit(0 if ok == n else 1)
