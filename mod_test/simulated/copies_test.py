"""Offline test: several things copied at once. What a copy looks like is read on the things it is a copy of, never on the copies: those are not in the zoo
until they are placed, and on 27/12/2026 the host's game most likely stopped when it was asked about four of them. Here the game counts every such question.
The one exception, tried 55 times in the real game: the colours of a new part whose preview is made and shown.
Three players with the real link.lua, coop.lua and partset.lua.    python copies_test.py"""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__)); sys.argv = sys.argv[:1]
src = open(os.path.join(HERE, 'partfix_test.py'), encoding='utf-8').read().split('DRIFT = open(')[0]
exec(src)
PARTSET = open(os.path.join(DEV, 'partset.lua'), encoding='utf-8').read()
# BAD: the questions the real game may not survive: about a part that is not in the zoo, or about number -1
MOCK += r'''
BAD, FLEXI = {}, 0
local function ask(s, id) if type(id) ~= "number" or id <= 0 or id >= 0xffffffff or not PARK.parts[id] then BAD[#BAD + 1] = s .. " " .. tostring(id) return false end return true end
local P0 = W.placement.GetPartResourceName
W.placement.GetPartPresentedResourceName = function(a, id) if ask("name", id) then return P0(a, id) end end
W.placement.HasCommittedData = function(_, id) if type(id) ~= "number" or id <= 0 or id >= 0xffffffff then BAD[#BAD + 1] = "committed " .. tostring(id) end return PARK.parts[id] ~= nil end
W.scenery = any() W.scenery_signage = any() W.scenery_lights = any() W.scenery_flexicolour = any()
W.scenery.IsSignPart = function(_, id) ask("sign", id) return false end
W.scenery.IsLightPart = function(_, id) ask("light", id) return false end
W.scenery.CreateBuildingPartSet = function() return { Add = function(s, id) s.id = id end } end
local function shown(id) if CUR_PT and nFrame >= CUR_PT.at then for _, c in ipairs(CUR_PT.cl.h.t) do if c.id == id then return true end end end return false end
W.scenery_flexicolour.GetFlexiColourForPartSet = function(_, s) if not shown(s.id) then ask("colours", s.id) FLEXI = FLEXI + 1 end return {} end
W.scenery_group = any()
W.scenery_group.TryGetBuildingGroupForPart = function(_, id) if not PARK.parts[id] then return NOGROUP end end
HM.CloneExistingParts = function(h, set)
  local t, from = {}, {}
  for _, id in ipairs(set) do local c = h:CreateNewPart(P0(nil, id), 0) t[#t + 1] = c if not NOTABLE then from[c.id] = id end end
  return t, not NOTABLE and from or nil
end
function dup(ids, dx)   -- a selection copied and placed, as the game's tool does it
  local t = {} for id in ids:gmatch("%d+") do t[#t + 1] = tonumber(id) end
  local h = W.editors:CreateUndoOperationsHierarchy()
  local os = h:StartEditingParts_Scenery((h:CloneExistingParts(t, 0)))
  for i, o in ipairs(os) do o:SetTransform({ q = { GetF = function() return V:new(0, 0, 1) end, GetU = function() return V:new(0, 1, 0) end }, v = V:new(dx + i * 6, 0, dx) }) end
  MODE = "Tool" T9 = { cl = h:GetFullUndoChangeList() }
end
'''
def drill(G, frames, loads):

    for L in G.values(): L.execute(PARTSET)
    frames(300)
    zoo = lambda k: G[k].eval('zoo()').split()
    same = lambda: zoo(0) == zoo(1) == zoo(2)
    bad = lambda: [str(x) for L in G.values() for x in L.globals().BAD.values()]
    ids = lambda k: ' '.join(str(i) for i in sorted(G[k].globals().PARK.parts.keys())[:4])
    log = lambda k, s: sum(s in str(x) for x in G[k].globals().MPZ['LOG'].values())
    n0, l0 = len(zoo(0)), loads()
    for L in G.values(): L.execute('BAD = {} NOGROUP = -1')
    G[0].globals().dup(ids(0), 700); frames(300)
    check('the host copies four things: in every zoo', same() and len(zoo(0)) == n0 + 4, [len(zoo(k)) for k in (0, 1, 2)])
    check('... their colours were read, on the originals', G[0].globals().FLEXI == 4, G[0].globals().FLEXI)
    check('... the game was never asked about a part that is not there yet, nor about number -1', not bad(), bad()[:6])
    check('... the log says it was a copy, before the game was asked', log(0, 'the first one a copy') == 1)
    G[1].globals().dup(ids(1), 800); frames(300)
    check('a guest copies four things: in every zoo', same() and len(zoo(0)) == n0 + 8 and not bad(), ([len(zoo(k)) for k in (0, 1, 2)], bad()[:6]))
    for i in range(6): G[i % 3].globals().dup(ids(i % 3), 900 + 60 * i); frames(120)
    frames(200); check('six more, from all three in turn', same() and len(zoo(0)) == n0 + 32 and not bad(), ([len(zoo(k)) for k in (0, 1, 2)], bad()[:6]))
    G[0].execute('NOTABLE = true PARTNAME = true'); G[0].globals().dup(ids(0), 1500); frames(300)
    check('without the list of originals nothing is asked about the colours', not [b for b in bad() if not b.startswith('name')], bad()[:6])
    check('nobody loaded', loads() == l0, (l0, loads()))
run(1, 0, 0, 0, 0)
print('%d / %d' % (sum(RES), len(RES))); sys.exit(0 if all(RES) else 1)
