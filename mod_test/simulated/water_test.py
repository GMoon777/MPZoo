"""Offline test: water placed by two players at once. On 27/12/2026 another player's water went in one millisecond after the host had clicked: the host's
was dropped though the others had it, and its water tool waited for it for ever, so that no window opened any more. The tool here does what the game's
water tool does (one lake preview for the whole game; it waits for its click before anything else, and can't be closed meanwhile). Three players with the
real link.lua, coop.lua, driftsync.lua and heal.lua.    python water_test.py"""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__)); sys.argv = sys.argv[:1]
src = open(os.path.join(HERE, 'partfix_test.py'), encoding='utf-8').read().split('DRIFT = open(')[0]
exec(src)
CODE = [open(os.path.join(DEV, f + '.lua'), encoding='utf-8').read() for f in ('driftsync', 'heal')]
MOCK += r'''
local rawtype, VMT = type, getmetatable(V:new(1, 2, 3))   -- (a place is a type of its own in the game, and is sent as one)
type = function(x) if rawtype(x) == "table" and (VMT and getmetatable(x) == VMT or not VMT and x.GetX and x.x) then return "vector3" end return rawtype(x) end
W.gameterrain = any()
local GT, PV, STALE = W.gameterrain, nil, 0
BADS, NLAKE = {}, 5000
local function bad(s) BADS[#BADS + 1] = s end
local function lakes() PARK.lakes = PARK.lakes or {} return PARK.lakes end
local function free(v) for _, l in pairs(lakes()) do if math.abs(l.x - v:GetX()) < 6 and math.abs(l.z - v:GetZ()) < 6 then return false end end return not (NOWATER and NOWATER(v:GetX(), v:GetZ())) end
for k, f in pairs({
  PreviewLakeAddition = function(_, v) if PV then bad("a lake asked while another is shown") end PV = { v = v, at = nFrame + 12 } end,
  ResetPreviewLakeAddition = function() PV = nil end, CancelPreviewLakeAddition = function() PV = nil end,
  IsPreviewLakeAdditionDoneOrInProgress = function() return PV ~= nil end,
  IsPreviewLakeAdditionDone = function() return PV ~= nil and nFrame >= PV.at end,
  IsPreviewLakeAdditionCommitableInTheory = function() return PV ~= nil and nFrame >= PV.at and free(PV.v) end,
  IsPreviewLakeAdditionCommitableInPractice = function() return PV ~= nil and nFrame >= PV.at and free(PV.v) end,
  CreateLakeAddOperationFromLakePreview = function() return { h = { t = {} }, pv = PV } end,
  CreateLakeRemoveOperation = function(_, id) if not lakes()[id] then bad("a lake emptied that is gone") end return { h = { t = {} }, tDel = { id } } end,
  AddLakeRemoveToChangeList = function(_, cl, id) cl.tDel[#cl.tDel + 1] = id end,
  GetAllLakes = function() local r = {} for id in pairs(lakes()) do r[#r + 1] = id end table.sort(r) return r end,
  GetLakeFillPoint = function(_, id) local l = lakes()[id] return V:new(l.x, 0, l.z) end, GetLakeSurfaceLevel = function() return 0 end,
}) do rawset(GT, k, f) end
local pv0, cm0, cn0 = U.PreviewChangeList, U.CommitPreview, U.CanCommitPreview
U.PreviewChangeList = function(cl)
  if cl.pv and cl.pv ~= PV then bad("a preview made from a lake that is not worked out any more") end
  for _, id in ipairs(cl.tDel or {}) do if not lakes()[id] then bad("a preview that empties a lake that is gone") end end
  return pv0(cl)
end
U.CanCommitPreview = function(pt) local b = cn0(pt) if b and pt.cl.pv and not free(pt.cl.pv.v) then return false end return b end
U.CanCommitPreviewApprox = U.CanCommitPreview
U.CommitPreview = function(pt)
  local cl = pt.cl
  if cl.pv then NLAKE = NLAKE + 1 lakes()[NLAKE] = { x = cl.pv.v:GetX(), z = cl.pv.v:GetZ() } end
  for _, id in ipairs(cl.tDel or {}) do lakes()[id] = nil end
  return cm0(pt)
end
function water() local r = {} for _, l in pairs(lakes()) do r[#r + 1] = math.floor(l.x) .. "," .. math.floor(l.z) end table.sort(r) return table.concat(r, " ") end
-- the water tool: TerrainEditMode:AdvanceWaterEdit and TryCommitWaterPreviews of the game, in short
X, STUCK, NCLICK = nil, 0, 0   -- X: where the mouse is
local tok, pt, at
function water_tool()
  local u = api.undo
  if LOADING then tok, pt, at = nil, nil, nil return end
  if tok ~= nil then if u.IsOperationComplete(tok) then tok, STUCK = nil, 0 else STUCK = STUCK + 1 return end end
  if u.IsBusy() then return end
  if not X then if TOOLOPEN then GT:CancelPreviewLakeAddition() if pt then tok = u.CancelPreview(pt) pt = nil end at, TOOLOPEN, MODE = nil, nil, "Select" end return end
  TOOLOPEN, MODE = true, "Terrain"
  if CLICK and pt then
    if not u.CanCommitPreview(pt) or GT:IsPreviewLakeAdditionCommitableInPractice() then   -- (as written in the game: "not known yet" lets a click through)
      CLICK, NCLICK = nil, NCLICK + 1
      tok = u.CommitPreview(pt) GT:ResetPreviewLakeAddition() pt = nil u.Checkpoint({})
      return
    end
  end
  if at ~= X then GT:CancelPreviewLakeAddition() if pt then tok = u.CancelPreview(pt) pt = nil end at = X return end
  if pt == nil then
    if not GT:IsPreviewLakeAdditionDoneOrInProgress() then GT:PreviewLakeAddition(V:new(X, 0, 5), "Lake", "s", "u", 1)
    elseif GT:IsPreviewLakeAdditionCommitableInTheory() then local cl = GT:CreateLakeAddOperationFromLakePreview(false) if cl ~= nil then tok, pt = u.PreviewChangeList(cl) end end
  end
end
local fr0 = frame
function frame(dt) fr0(dt) water_tool() end
'''
def drill(G, frames, loads):
    for L in G.values():
        L.execute('MPZ.bAutoLoad = nil MPZ.Lobby.SAID = {}')
        for c in CODE: L.execute(c)
        L.execute('function lamp(x) edit("P", "lamp", x, 400) end')
    water = lambda k: G[k].eval('water()')
    same = lambda: water(0) == water(1) == water(2)
    stuck = lambda: [L.eval('STUCK') for L in G.values()]
    bads = lambda: [str(x) for L in G.values() for x in L.globals().BADS.values()] + [str(x) for L in G.values() for x in L.globals().CRASHES.values()]
    said = lambda k, s: sum(s in str(x) for x in G[k].globals().MPZ.LOG.values())
    hold = lambda k, x: G[k].execute('X = %s' % x)
    click = lambda k: G[k].execute('CLICK = true')
    free = lambda: [hold(k, 'nil') for k in G]
    l0 = loads(); frames(300)
    hold(0, 100); frames(60); click(0); frames(20); free(); frames(300)
    check('one water: in the three zoos', same() and water(0) == '100,5', [water(k) for k in G])
    # both at once, the other player's 0 to 14 frames before or after the click
    nb = 0
    for i in range(15):
        a, b = 200 + 40 * i, 220 + 40 * i
        hold(0, a); hold(1 + i % 2, b); frames(70)
        click(1 + i % 2); frames(i); click(0); frames(12 if i % 3 else 200)
        if max(stuck()) > 400: nb += 1
        free(); frames(260)
    w = [water(k).split() for k in G]
    check('two waters at once, fifteen times: both are there, in the three zoos', same() and len(w[0]) == 31, [len(x) for x in w])
    check('... no tool waits any more', stuck() == [0, 0, 0] and nb == 0, stuck())
    check('... the game was never given the preview of a lake that is not worked out any more', not bads(), bads()[:4])
    # a lamp in the middle of it: the water in hand is given back
    n0 = len(water(0).split())
    for i in range(6):
        hold(0, 1000 + 40 * i); frames(60); G[1].globals().lamp(1000 + 10 * i); frames(3 * i); click(0); frames(60); free(); frames(260)
    check('water placed while somebody puts down lamps', same() and len(water(0).split()) == n0 + 6 and stuck() == [0] * 3 and not bads(), (len(water(0).split()) - n0, stuck(), bads()[:4]))
    # the same place
    n0 = len(water(0).split()); hold(0, 1400); hold(1, 1402); frames(70); click(1); click(0); frames(200); free(); frames(900)
    check('two waters in the same place: one of them, the same everywhere', same() and len(water(0).split()) == n0 + 1 and stuck() == [0] * 3, ([water(k).split()[-3:] for k in G], stuck()))
    # one the host's game refuses
    G[0].execute('NOWATER = function(x) return x > 1500 and x < 1600 end'); s0 = said(0, 'REFUSED|LAKE'); n0 = water(0)
    hold(1, 1550); frames(60); click(1); frames(20); free(); frames(2500)
    check('water the host refuses: gone at its player too', same() and water(0) == n0, [water(k).split()[-3:] for k in G])
    check('... refused once or twice, not for minutes', said(0, 'REFUSED|LAKE') - s0 <= 2, said(0, 'REFUSED|LAKE') - s0)
    check('... and its player is told', any('water' in str(x) for x in G[1].globals().MPZ.Lobby.SAID.values()), [str(x) for x in G[1].globals().MPZ.Lobby.SAID.values()])
    # one a guest refuses, for good
    G[2].execute('NOWATER = function(x) return x > 1600 and x < 1700 end'); m0 = said(0, ': lakes: 1 missing')
    hold(0, 1650); frames(60); click(0); frames(20); free(); frames(6000)
    check('water a guest can\'t take: three tries, then silence', said(0, ': lakes: 1 missing') - m0 <= 4, said(0, ': lakes: 1 missing') - m0)
    # the same lake emptied by two players at once
    G[0].execute('NOWATER = nil'); G[2].execute('NOWATER = nil')
    bin_ = '''function empty(x)
  MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
    local u, GT = api.undo, api.world.GetWorldAPIs().gameterrain
    for _, id in ipairs(GT:GetAllLakes()) do if GT:GetLakeFillPoint(id):GetX() == x then
      local cl = GT:CreateLakeRemoveOperation(id)
      local wt, pt = u.PreviewChangeList(cl)
      while pt == nil do coroutine.yield() wt, pt = u.PreviewChangeList(cl) end
      while not u.IsOperationComplete(wt) do coroutine.yield() end
      for _ = 1, 40 do u.CanCommitPreview(pt) coroutine.yield() end
      if u.CanCommitPreview(pt) then wt = u.CommitPreview(pt) else wt = u.CancelPreview(pt) end
      EMPTIED = 0
      while wt ~= nil and not u.IsOperationComplete(wt) do EMPTIED = EMPTIED + 1 coroutine.yield() end
      EMPTIED = true
      return
    end end
  end)
end'''
    for L in G.values(): L.execute(bin_)
    G[0].globals().empty(100); G[1].globals().empty(100); frames(600)
    check('the same lake emptied by two at once: gone once, nobody waits', '100,5' not in water(0).split() and '100,5' not in water(1).split() and '100,5' not in water(2).split() and [G[k].eval('EMPTIED') for k in (0, 1)] == [True, True] and not bads(), ([G[k].eval('EMPTIED') for k in (0, 1)], bads()[:3]))
    # an action that never comes back: the tool is let go
    G[0].execute('SLOT = { fnDone = function() return false end }'); t = 0
    while not G[0].eval('api.undo.IsOperationComplete(SLOT)') and t < 4000: frames(10); t += 10
    check('a wait that would never end is over after less than a minute', 100 < t < 1500, t)
    check('nobody loaded', loads() == l0, (l0, loads()))
    check('no crash', not bads(), bads()[:4])
for seed in range(1, 9): run(seed, 0, 0, 0, 0)
print('%d / %d' % (sum(RES), len(RES))); sys.exit(0 if all(RES) else 1)
