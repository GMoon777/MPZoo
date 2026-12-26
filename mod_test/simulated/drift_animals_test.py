"""A guest's animals the host does not have (dev/driftsync.lua, dev/anim.lua), the game closed.   python drift_animals_test.py"""
import os, sys
from lupa.lua53 import LuaRuntime
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); L = LuaRuntime(); L.globals().DEV = os.path.join(HERE, 'dev') + '/'
L.execute(r'''
local mt = {} local function any() return setmetatable({}, mt) end
mt.__index = function(t, k) if type(k) ~= "string" then return nil end local v = any() rawset(t, k, v) return v end mt.__call = function() return nil end
NOW, Z, GONE, SHARED, WENT = 100, {}, {}, 0, {}
local W = any()
W.animalsDataHelpers = { AnimalListType_Habitat = 1, GetAllAnimalEntities = function() local r = {} for g in pairs(Z) do r[#r + 1] = g end return r end }
W.animals = setmetatable({ EntityIDToAnimalGUID = function(_, e) return e end, RemoveAnimal = function(_, e) Z[e] = nil GONE[#GONE + 1] = e end, IsAlive = function() return true end,
  IsEscaped = function() return false end, IsAnimalBoxed = function() return false end, GetAnimalVisual = function(_, e) return e end, GetSpecies = function() return "s" end, GetDeadAnimalGUIDsForUI = function() return {} end }, mt)
W0 = W
W.habitat = setmetatable({ GetHabitats = function() return { 1 } end, GetAnimalsInHabitat = function() return W.animalsDataHelpers.GetAllAnimalEntities() end, IsAquarium = function() return false end }, mt)
local V = {} V.__index = V V.new = function(_, x, y, z) return setmetatable({ x = x, y = y, z = z }, V) end V.GetX = function(v) return v.x end V.GetY = function(v) return v.y end V.GetZ = function(v) return v.z end
V.__sub = function(a, b) return V:new(a.x - b.x, 0, a.z - b.z) end V.Length = function(v) return (v.x ^ 2 + v.z ^ 2) ^ .5 end
W.transform = { CalculateWorldPosition = function(_, e) return Z[e] == "unmade" and V:new(0, 0, 0) or V:new(50, 0, 50) end }
W.navigationrequests = { TravelTo = function(_, e) WENT[#WENT + 1] = e end, SetDesiredLocomotionState = function() end }
W.navigationworld = { GetNavigationModeFilter = function() return 1 end, GetAreaCostsFilterID = function() return 1 end }
package.preload["Vector3"] = function() return V end
local real = require require = function(s) if s == "Vector3" then return real(s) end return any() end
api = any() api.world = { GetWorldAPIs = function() return W end } api.time = { GetTotalTimeUnscaled = function() return NOW end, GetTotalTime = function() return NOW end }
api.task = { Spawn = function() return 1 end, YieldFrame = function() return true end }
MPZ = { tTasks = {}, log = function() end, sCoopPeer = "host", Coop = { H = {}, HD = {}, N = { send = function(s) end }, tInject = {} }, Link = { sRole = "guest", tNew = {}, ShareZoo = function() SHARED = SHARED + 1 end, Resync = function() end, Auto = function() MPZ.Link.Resync() end } }
local function run(f) local h = assert(io.open(DEV .. f, "rb")) local s = h:read("a") h:close() return assert(load(s, f))() end
run("driftsync.lua") run("anim.lua")
function list(...) MPZ.Coop.H.DRIFTA({ "DRIFTA", table.concat({ ... }, ","), "" }) end
function keys(t) local r = {} for k in pairs(t) do r[#r + 1] = k end table.sort(r) return table.concat(r, " ") end''')
ok = n = 0
def check(name, c, more=''):
    global ok, n; n += 1; ok += bool(c); print(('PASS ' if c else 'FAIL ') + name + ('' if c else '   ' + str(more)))
zoo = lambda: L.eval('keys(Z)')
L.execute('Z = { a = 1, hare1 = 1, hare2 = 1 } MPZ.Link.tNew = { hare1 = true, hare2 = true } list("a", "hare1")')
check('an animal this player brought and the host lacks is kept', zoo() == 'a hare1 hare2', zoo()); check('... and the zoo is shared again', L.eval('SHARED') == 1, L.eval('SHARED'))
L.execute('list("a", "hare1") NOW = NOW + 61 list("a", "hare1") NOW = NOW + 61 list("a", "hare1")'); check('... again a minute later, not more often', L.eval('SHARED') == 2, L.eval('SHARED'))
L.execute('for _ = 1, 40 do NOW = NOW + 100 list("a", "hare1") end'); check('... and it goes on trying, less and less often', 7 <= L.eval('SHARED') <= 10 and zoo() == 'a hare1 hare2', L.eval('SHARED'))
L.execute('Z.gone = 1 list("a", "hare1", "hare2")'); check('an animal that left the host\'s zoo still goes', zoo() == 'a hare1 hare2', zoo())
L.execute('Z = { a = 1, hare1 = "unmade" } NOW = NOW + 10 MPZ.Coop.H.ANIM({ "ANIM", "1", "a,1,2,3;hare1,1,2,3" })')
check('an animal whose body is not made yet is not steered', L.eval('table.concat(WENT, " ")') == 'a', L.eval('table.concat(WENT, " ")'))
# animals still being delivered at the host: one load once all are there, not one for each
L.execute('MPZ.bLoadForAnimals = true MPZ.bNoTwins = true ASKED = 0 MPZ.Link.tNew = {} MPZ.Link.Resync = function() ASKED = ASKED + 1 end Z = { a = 1 } MPZ.Link.tTook = { b = 1 } MPZ.Link.OnTheirWay = function() return 0 end')
L.execute('function host(z) local mine = Z Z = z local s = MPZ.Coop.H.DRIFTQ() Z = mine local t = {} for x in (s .. "|"):gmatch("(.-)|") do t[#t + 1] = x end MPZ.Coop.H.DRIFTA(t) end')
L.execute('for _ = 1, 5 do NOW = NOW + 20 host({ a = 1, b = 1 }) end'); check('animals still on their way at the host: its zoo is not asked for yet', L.eval('ASKED') == 0, L.eval('ASKED'))
L.execute('MPZ.Link.tTook = {} NOW = NOW + 20 host({ a = 1, b = 1, c = 1 })'); check('... all there: asked for once', L.eval('ASKED') == 1, L.eval('ASKED'))
L.execute('Z = { a = 1, b = 1, c = 1 } host(Z) MPZ.Link.OnTheirWay = function() return 1 end for _ = 1, 20 do NOW = NOW + 20 host({ a = 1, b = 1, c = 1, d = 1 }) end'); check('... a crate that never opens: asked for after five minutes', L.eval('ASKED') >= 2, L.eval('ASKED'))
# since gm21: told, not loaded
L.execute('''MPZ.bLoadForAnimals = nil MPZ.bNoTwins = true ASKED = 0 SAID = {} MPZ.Link.OnTheirWay = function() return 0 end MPZ.Lobby = { Announce = function(_, s) SAID[#SAID + 1] = s end }
  Z = { a = 1, old = 1 } for _ = 1, 10 do NOW = NOW + 20 host({ a = 1, b = 1, c = 1 }) end''')
check('new animals of the host: the player is told once, nothing is loaded', L.eval('ASKED') == 0 and L.eval('#SAID') == 1 and '2 of the host' in L.eval('SAID[1]'), (L.eval('ASKED'), L.eval('#SAID')))
check('... one the host no longer has goes all the same', zoo() == 'a', zoo())
L.execute('NOW = NOW + 20 host({ a = 1, b = 1, c = 1, d = 1 })'); check('... one more: told again', L.eval('#SAID') == 2, L.eval('#SAID'))
# the staff differs: its list is asked for, the zoo never
L.execute('''ASKED = 0 SENT = {} MPZ.Link.Auto = function() ASKED = ASKED + 1 end MPZ.Link.Resync = MPZ.Link.Auto MPZ.Coop.N.send = function(s) SENT[#SENT + 1] = s end
  MPZ.Drift.tMine = { parts = "1/1", animals = "0/0", staff = "4/7", zones = "0/0", exhibits = "0/0" }
  function drift(s) MPZ.Coop.H.DRIFT({ "DRIFT", "1/1", "0/0", s, "0/0", "0/0", "1" }) end drift("4/7") FIRST = table.concat(SENT, " ") SENT = {}
  for _ = 1, 3 do NOW = NOW + 10 drift("4/7") end CALM = #SENT for _ = 1, 12 do NOW = NOW + 10 drift("5/9") end''')
check('the staff list is looked at once after a load', L.eval('FIRST') == 'STAFFQ' and L.eval('CALM') == 0, (L.eval('FIRST'), L.eval('CALM')))
check('a lasting difference of the staff: the list again, never the zoo', L.eval('ASKED') == 0 and L.eval('table.concat(SENT, " ")') == 'STAFFQ STAFFQ', (L.eval('ASKED'), L.eval('table.concat(SENT, " ")')))
# the host's new animals are made here, under the host's GUID (two zoos: HZ the host's, GZ this one)
L.execute('''MPZ.bNoTwins = nil MPZ.Link.tNew = {} NEXT, MADE, NAMES, SAID, NOGO = 0, {}, {}, {}, false
  HZ, GZ, BOXED = { a = 1, meerkat = 1 }, { a = 1 }, {} Z = GZ
  local A = W0.animals A.IsAnimalBoxed = function(_, e) return BOXED[e] or false end A.GetAssignedHabitatEntityID = function() return 7 end A.GetGender = function() return 1 end
  A.GetAgeStatus = function() return 2 end A.GetSpecies = function() return "Meerkat" end A.GetAppearanceColourValue = function() return 0.25 end A.GetAppearancePatternValue = function() return 0.5 end
  A.GetName = function() return "Zu~ri" end A.SetName = function(_, e, s) NAMES[e] = s end A.SetAppearanceColourValue = function(_, e, v) NAMES[e] = NAMES[e] .. " " .. v end A.SetAppearancePatternValue = A.SetAppearanceColourValue
  W0.facilities = { CreateAnimalInHabitatAtTransform = function(_, h, g, ad, sp, t) if NOGO then return nil end NEXT = NEXT + 1 local e = "local" .. NEXT Z[e] = 1 MADE[#MADE + 1] = h .. " " .. g .. " " .. ad .. " " .. sp return { nEntityID = e } end }
  MPZ.SetSync = { Key = function(h) return "key" .. h end, Find = function(k) return k == "key7" and 8 or nil end }
  local function split(s) local t = {} for x in (s .. "|"):gmatch("(.-)|") do t[#t + 1] = x end return t end
  function call(z, s) local bHost = z == HZ Z = z local tw, peer = MPZ.tTwin, MPZ.sCoopPeer if bHost then MPZ.tTwin, MPZ.sCoopPeer = nil, nil end
    local a = split(s) local co = coroutine.wrap(function() return MPZ.Coop.H[a[1]](a) or "" end) local r = co() if bHost then MPZ.tTwin, MPZ.sCoopPeer = tw, peer end Z = GZ return r end
  MPZ.Coop.N.send = function(s) QUEUE[#QUEUE + 1] = s end QUEUE = {}
  function round() NOW = NOW + 20 QUEUE = { "DRIFTQ" } while #QUEUE > 0 do local r = call(HZ, table.remove(QUEUE, 1)) if r:find("^%u+A|") then call(GZ, r) end end end''')
L.execute('round()'); check('a new animal of the host is made here: same species, sex, place', L.eval('table.concat(MADE, ";")') == '8 1 1 Meerkat' and L.eval('MPZ.tTwin.local1') == 'meerkat', L.eval('table.concat(MADE, ";")'))
check('... with its name and colours, nothing loaded or said', L.eval('NAMES.local1') == 'Zu ri 0.25 0.5' and L.eval('ASKED') == 0 and L.eval('#SAID') == 0, L.eval('NAMES.local1'))
L.execute('for _ = 1, 5 do round() end'); check('... once only, and it stays', L.eval('#MADE') == 1 and zoo() == 'a local1', zoo())
L.execute('WENT = {} MPZ.Coop.H.ANIM({ "ANIM", "1", "a,1,2,3;meerkat,1,2,3" })'); check('... it walks where the host\'s walks', L.eval('table.concat(WENT, " ")') in ('a local1', 'local1 a'), L.eval('table.concat(WENT, " ")'))
L.execute('HZ.lemur = 1 BOXED.lemur = true round() round()'); check('one still in its crate is not made yet', L.eval('#MADE') == 1 and L.eval('#SAID') == 0, L.eval('#MADE'))
L.execute('BOXED.lemur = nil round()'); check('... out of it: made', L.eval('#MADE') == 2 and L.eval('#SAID') == 0, L.eval('#MADE'))
L.execute('HZ.meerkat = nil round()'); check('sold at the host: its twin goes too', zoo() == 'a local2', zoo())
L.execute('NOGO = true HZ.panda = 1 for _ = 1, 12 do round() end'); check('one this game can\'t make: told once', L.eval('#SAID') == 1 and '1 of the host' in L.eval('SAID[1]') and zoo() == 'a local2', L.eval('#SAID'))
print('%d / %d' % (ok, n)); sys.exit(ok != n)
