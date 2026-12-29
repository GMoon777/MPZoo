"""Offline test: the colours of new parts. The game keeps the last colour used on each kind of part and gives it to every new part of that kind when its
preview is shown, over what was set before (measured in the real game 27/12/2026). So the three zoos must agree on every colour, those nobody chose too.
Three players with the real link.lua, coop.lua and partset.lua.    python colour_test.py"""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__)); sys.argv = sys.argv[:1]
src = open(os.path.join(HERE, 'partfix_test.py'), encoding='utf-8').read().split('DRIFT = open(')[0]
exec(src)
PARTSET = open(os.path.join(DEV, 'partset.lua'), encoding='utf-8').read()
MOCK += r'''
VV = V
USUAL, MEM, COL, BAD, SHOWN = { Wood = V:new(0.482, 0.376, 0.251), Metal = V:new(0.5, 0.5, 0.5) }, {}, {}, {}, {}
local function round(v) if not v.GetX then v = V:new(v.x, v.y, v.z) end   -- (a colour of a message is a plain table here)
  local function f(x) return math.floor(x * 255 + 0.5) / 255 end return V:new(f(v:GetX()), f(v:GetY()), f(v:GetZ())) end
local function kind(s) return s:find("^solo") and s .. "/" or (s:gsub("%d", "")) end   -- (solo1 and solo2: names alike, a memory each)
O.SetColour = function(o, tag, v) local c = o.c c.col = c.col or {} c.col[tag] = round(v) if c.shown and not c.nOf then MEM[kind(c.s) .. tag] = c.col[tag] end end
O.ResetCustomisation = function(o, tag) local c = o.c c.col = c.col or {} c.col[tag] = nil if c.shown and not c.nOf then MEM[kind(c.s) .. tag] = nil end end
W.scenery_puppets.HasPartsRequiringUpdate = function() return nFrame < (WAITS or 0) end
-- (a copy comes in the colours of its original, and neither shows nor changes what the game remembers: real game, 29/12/2026)
HM.CloneExistingPart = function(h, id) local c = h:CreateNewPart(PARK.parts[id]:gsub(";.*", ""), 0) c.nOf = id return c end
local prev0, can0, com0 = U.PreviewChangeList, U.CanCommitPreview, U.CommitPreview
U.PreviewChangeList = function(cl)
  local w, pt = prev0(cl)
  if pt then WAITS = pt.at + 2
    pt.show = function() if pt.done then return end pt.done = true
      for _, c in ipairs(cl.h.t) do if c.kind ~= "D" then c.shown = true SHOWN[c.id] = c
        if c.nOf then c.col = {} for k, v in pairs(COL[c.nOf] or {}) do c.col[k] = v end elseif c.kind == "P" and KEEPS and c.col0 then c.col = c.col0 elseif c.kind == "P" then c.col = {} for tag in pairs(USUAL) do c.col[tag] = MEM[kind(c.s) .. tag] end else local t = c.col or {} c.col = {} for k, v in pairs(COL[c.id] or {}) do c.col[k] = v end for k, v in pairs(t) do c.col[k] = v end end
      end end end
  end
  return w, pt
end
U.IsOperationComplete = function(t) local b = t == nil or t == 0 or nFrame >= t.at if b and CUR_PT and nFrame >= CUR_PT.at and CUR_PT.show then CUR_PT.show() end return b end
U.CanCommitPreview = function(pt) if pt and pt == CUR_PT and pt.show and nFrame >= pt.at + 2 then pt.show() elseif pt and pt == CUR_PT then return nil end return can0(pt) end
U.CanCommitPreviewApprox = U.CanCommitPreview
local gone0 = U.CancelPreview
U.CancelPreview = function(pt) for _, c in pairs(SHOWN) do c.col0 = c.col end SHOWN = {} return gone0(pt) end
U.CommitPreview = function(pt) if pt and pt.show then pt.show() end SHOWN = {} for _, c in ipairs(pt.cl.h.t) do COL[c.id] = c.col end return com0(pt) end
W.scenery = any() W.scenery_signage = any() W.scenery_lights = any() W.scenery_flexicolour = any()
W.scenery.IsSignPart = function() return false end W.scenery.IsLightPart = function() return false end
W.scenery.CreateBuildingPartSet = function() return { Add = function(s, id) s.id = id end } end
W.scenery_flexicolour.GetFlexiColourForPartSet = function(_, s)
  local c = SHOWN[s.id]
  if type(s.id) ~= "number" or not c and not PARK.parts[s.id] or c and nFrame < (WAITS or 0) then BAD[#BAD + 1] = tostring(s.id) return {} end
  local col, r = c and c.col or COL[s.id] or {}, {}
  for tag, v in pairs(USUAL) do r[tag] = { { vColour = col[tag] or v, vDefaultColour = v } } end
  return r
end
-- a new part by this player: before = colours set before it is shown, after = while it is shown (as the game's own menu does)
function build(s, x, before, after)
  local h = W.editors:CreateUndoOperationsHierarchy()
  local o = h:StartEditingPart_Scenery(h:CreateNewPart(s, 0))
  o:SetTransform({ q = { GetF = function() return V:new(0, 0, 1) end, GetU = function() return V:new(0, 1, 0) end }, v = V:new(x, 0, 5) })
  local function put(t) for tag, r in pairs(t or {}) do if r == 0 then o:ResetCustomisation(tag) else o:SetColour(tag, V:new(r, 0.2, 0.8)) end end end
  put(before)
  MODE = "Tool" T8 = { cl = h:GetFullUndoChangeList(), f = function() put(after) end }
end
function copyOf(x0, x)
  local id for k, s in pairs(PARK.parts) do if s:find(";" .. string.format("%.4f", x0) .. ";", 1, true) then id = k end end
  local h = W.editors:CreateUndoOperationsHierarchy()
  local o = h:StartEditingPart_Scenery(h:CloneExistingPart(id, 0))
  o:SetTransform({ q = { GetF = function() return V:new(0, 0, 1) end, GetU = function() return V:new(0, 1, 0) end }, v = V:new(x, 0, 5) })
  MODE = "Tool" T8 = { cl = h:GetFullUndoChangeList(), f = function() end }
end
function many(t)   -- several parts in one go: { kind, place, colour of the wood: nil = as shown, 0 = the usual one }
  local h, os = W.editors:CreateUndoOperationsHierarchy(), {}
  for i, x in ipairs(t) do
    os[i] = h:StartEditingPart_Scenery(h:CreateNewPart(x[1], 0))
    os[i]:SetTransform({ q = { GetF = function() return V:new(0, 0, 1) end, GetU = function() return V:new(0, 1, 0) end }, v = V:new(x[2], 0, 5) })
  end
  MODE = "Tool" T8 = { cl = h:GetFullUndoChangeList(), f = function() for i, x in ipairs(t) do if x[3] == 0 then os[i]:ResetCustomisation("Wood") elseif x[3] then os[i]:SetColour("Wood", V:new(x[3], 0.2, 0.8)) end end end }
end
local frame2 = frame
function frame(dt)
  frame2(dt)
  if T8 then
    if not T8.pt then local _, pt = api.undo.PreviewChangeList(T8.cl) T8.pt = pt
    elseif api.undo.CanCommitPreview(T8.pt) then
      if not T8.said then T8.said = true T8.f() elseif not HOLD then api.undo.CommitPreview(T8.pt) T8 = nil MODE = "Select" api.undo.Checkpoint({}) end
    end
  end
end
function colours()
  local t = {}
  for id, s in pairs(PARK.parts) do local c = COL[id]
    if s:find(";5.0000$") then for tag, u in pairs(USUAL) do local v = c and c[tag] or u t[#t + 1] = string.format("%s=%s:%.2f/%.2f/%.2f", (s:gsub(";.*", "@" .. s:match(";([%d%-%.]+);"))), tag, v:GetX(), v:GetY(), v:GetZ()) end end
  end
  table.sort(t) return table.concat(t, " ")
end
function where(x) for id, s in pairs(PARK.parts) do if s:find(";" .. string.format("%.4f", x) .. ";", 1, true) then return COL[id] and COL[id].Wood and string.format("%.2f", COL[id].Wood:GetX()) or "usual" end end end
'''
def drill(G, frames, loads):
    for L in G.values(): L.execute(PARTSET)
    frames(300)
    col = lambda k: G[k].globals().colours()
    same = lambda: col(0) == col(1) == col(2) and col(0) != ''
    at = lambda x: [str(G[k].globals()['where'](x)) for k in (0, 1, 2)]
    def build(k, s, x, before='nil', after='nil'):
        G[k].execute('build("%s", %d, %s, %s)' % (s, x, before, after)); frames(120)
    build(0, 'leaf', 2001, after='{ Wood = 0.1 }')
    check('the host colours a part: the same in every zoo', same() and at(2001) == ['0.10'] * 3, at(2001))
    build(0, 'leaf', 2002)
    check('the next one, no colour chosen: the remembered one, in every zoo', same() and at(2002) == ['0.10'] * 3, at(2002))
    build(1, 'leaf', 2003, after='{ Wood = 0.9 }')
    check('a guest colours one', same() and at(2003) == ['0.90'] * 3, at(2003))
    build(2, 'rock', 2004); build(2, 'rock', 2005, after='{ Metal = 0.4 }'); build(1, 'rock', 2006)
    check('another kind of part, usual colours and one tag of two', same(), (at(2004), at(2005), at(2006)))
    G[1].execute('MEM["fernWood"] = VV:new(0.7, 0.2, 0.8)'); build(0, 'fern', 2007)
    check('one player remembers a colour the others never saw: theirs does not come through', same() and at(2007) == ['usual'] * 3, at(2007))
    G[2].execute('MEM["bushWood"] = VV:new(0.3, 0.2, 0.8)'); build(2, 'bush', 2008)
    check('... and is sent when that player builds', same() and at(2008) == ['0.30'] * 3, at(2008))
    build(0, 'leaf', 2009, after='{ Wood = 0 }')
    check('set back to the usual colour by hand', same() and at(2009) == ['usual'] * 3, at(2009))
    build(1, 'leaf', 2010, before='{ Wood = 0.6 }')
    check('set before it was shown: whatever the game shows its player, the others see', same(), at(2010))
    for i in range(24): G[i % 3].execute('build("%s", %d, nil, %s)' % (('leaf', 'rock', 'bush')[i % 3 if i < 12 else (i // 2) % 3], 2100 + i, ('nil', '{ Wood = 0.%d }' % (1 + i % 9), '{ Metal = 0.%d }' % (1 + i % 8))[i % 3 if i % 2 else (i // 3) % 3])); frames(3 if i % 4 else 90)
    frames(600)
    check('twenty-four in a row by all three, some at the same moment', same(), (sorted(set(col(0).split()) ^ set(col(1).split())), sorted(set(col(0).split()) ^ set(col(2).split()))))
    for L in G.values(): L.execute('MEM = {} MPZ.PartSet.Fresh()')
    build(0, 'fern', 2201, after='{ Wood = 0.1 }'); build(1, 'fern', 2202, after='{ Wood = 0.9 }'); build(2, 'fern', 2203); build(0, 'fern', 2204); build(1, 'fern', 2205)
    check('each player goes on in the colour this player used last, not in that of another one', same() and [at(x)[0] for x in (2203, 2204, 2205)] == ['usual', '0.10', '0.90'], [at(x) for x in (2203, 2204, 2205)])
    G[0].execute('MEM["pineWood"] = VV:new(0.4, 0.2, 0.8)'); build(1, 'pine', 2211); build(0, 'oak', 2212); build(0, 'pine', 2213)
    check('... another kind of part gets nothing of it', same() and at(2212) == ['usual'] * 3 and at(2213) == ['0.40'] * 3, (at(2212), at(2213)))
    def many(k, *t): G[k].execute('many({ %s })' % ', '.join('{ "%s", %d, %s }' % x for x in t)); frames(150)
    # several parts of another player in one message, each in its own colour: 5 of 33 went wrong in the real game (29/12/2026)
    fresh = lambda: [L.execute('MEM = {} MPZ.PartSet.Fresh()') for L in G.values()]
    x = 3000; wrong = []
    for own in (0, 0.1):
        for cs in ((0.8, 0), (0, 0.8), (0.8, 0, 0.9, 0), (0.8, 0.9), (0.9, 0.1), (0.8, 'nil', 0.9, 'nil')):
            for me, other in ((0, 1), (1, 0), (1, 2)):
                fresh(); x += 20; build(me, 'fern', x, after='{ Wood = %s }' % own)
                many(other, *(('fern', x + 1 + i, c) for i, c in enumerate(cs))); build(me, 'fern', x + 10); build(me, 'fern', x + 11)
                want = 'usual' if own == 0 else '0.10'
                if not same() or at(x + 10) != [want] * 3 or at(x + 11) != [want] * 3: wrong.append((own, cs, me, other, at(x + 10), at(x + 11), same()))
    check('several parts of another player in one message: this player goes on in the own colour (36 cases)', not wrong, (len(wrong), wrong[:4]))
    wrong = []
    for chosen in (0.8, 0.9, 0.3, 0):   # this player chooses a colour another one used just before; nothing of before comes back over it
        for me, other in ((0, 1), (1, 2)):
            fresh(); x += 20; build(me, 'fern', x, after='{ Wood = 0.1 }'); many(other, ('fern', x + 1, 0.8), ('fern', x + 2, 0.9)); build(other, 'fern', x + 3, after='{ Wood = 0.8 }')
            build(me, 'fern', x + 4, after='{ Wood = %s }' % chosen); build(other, 'bush', x + 5, after='{ Wood = 0.8 }'); build(other, 'rock', x + 6, after='{ Wood = 0.9 }'); build(me, 'fern', x + 7); build(other, 'fern', x + 8, after='{ Wood = 0.4 }'); build(me, 'fern', x + 9)
            want = ['%.2f' % chosen if chosen else 'usual'] * 3
            if not same() or [at(x + i) for i in (4, 7, 9)] != [want] * 3: wrong.append((chosen, me, other, [at(x + i) for i in (4, 7, 9)]))
    check('... and in the colour chosen last, whatever others used', not wrong, (len(wrong), wrong[:4]))
    fresh(); build(0, 'fern', 3901, after='{ Wood = 0.1 }'); build(1, 'fern', 3902, after='{ Wood = 0.8 }'); many(0, ('fern', 3903, 'nil'), ('fern', 3904, 'nil'), ('fern', 3905, 'nil'))
    check('several parts of this player at once: all in the own colour', same() and all(at(3903 + i) == ['0.10'] * 3 for i in range(3)), [at(3903 + i) for i in range(3)])
    # copies: in the colours of their original, and the next own part still has the own colour
    wrong = []
    x += 5000
    for own, theirs in ((0, 0.8), (0.1, 0.8), (0.1, 0), (0, 0)):
        for me, other in ((0, 1), (1, 0), (1, 2)):
            fresh(); x += 20; build(me, 'fern', x, after='{ Wood = %s }' % own); build(other, 'fern', x + 1, after='{ Wood = %s }' % theirs)
            for a, b in ((x, x + 2), (x + 1, x + 3)): G[me].execute('copyOf(%d, %d)' % (a, b)); frames(120)
            build(me, 'fern', x + 4); build(other, 'fern', x + 5); f = lambda c: ['%.2f' % c if c else 'usual'] * 3
            if not same() or [at(x + i) for i in range(6)] != [f(own), f(theirs), f(own), f(theirs), f(own), f(theirs)]: wrong.append((own, theirs, me, other, [at(x + i) for i in range(6)]))
    check('a copy has the colours of its original, and the next own part the own colour', not wrong, (len(wrong), wrong[:3]))
    # names alike but for the number: some share one memory in the game, some do not, and nothing says which
    import random
    wrong, tried = [], 0
    for seed in range(12):
        q = random.Random(seed); fresh(); x += 40; kin = ('solo', 'leaf')[seed % 2]; own = {}; me, other = ((0, 1), (1, 0), (1, 2))[seed % 3]; hist = []
        for i in range(16):
            n = q.randint(1, 3); s = '%s%d' % (kin, n); key = s if kin == 'solo' else kin; w = q.random()
            if w < 0.45: c = q.choice((0.2, 0.3, 0.8, 0.9, 0)); many(other, (s, x + i, c), *([('%s%d' % (kin, q.randint(1, 3)), x + i + 500000, q.choice((0.8, 0.9)))] if q.random() < 0.4 else [])); hist.append(('other', s, c))
            elif w < 0.65: c = q.choice((0.1, 0.4, 0.5, 0.6)); build(me, s, x + i, after='{ Wood = %s }' % c); own[key] = c; hist.append(('me', s, c))
            else:
                build(me, s, x + i); tried += 1; want = '%.2f' % own[key] if own.get(key) else 'usual'; hist.append(('me', s, want, at(x + i)[0]))
                if at(x + i) != [want] * 3: wrong.append((seed, hist[-6:])); break
        if not same(): wrong.append((seed, 'not the same'))
    check('names alike, with one memory for all or one each: %d own pieces, all in the own colour' % tried, not wrong, (len(wrong), wrong[:3]))
    # a piece in hand while another player's of the same kind arrives
    G[0].execute('MPZ.bNoHandWait = true HOLD = true build("bush", 2301, nil, { Wood = 0.7 })'); frames(60)
    build(1, 'bush', 2302, after='{ Wood = 0.2, Metal = 0.2 }'); G[0].execute('HOLD = nil'); frames(200)
    check('the piece in hand keeps its colour while one of another player arrives', same() and at(2301) == ['0.70'] * 3 and at(2302) == ['0.20'] * 3, (at(2301), at(2302)))
    # ... shown again in its own colour by itself: the game goes on remembering the other player's (real game, 29/12/2026)
    for L in G.values(): L.execute('KEEPS = true')
    wrong = []
    for i, own in enumerate((0.7, 0)):
        fresh(); y = 30000 + 20 * i; build(1, 'fern', y, after='{ Wood = 0.8 }')
        G[0].execute('MPZ.bNoHandWait = true HOLD = true build("fern", %d, nil, { Wood = %s })' % (y + 1, own)); frames(60)
        build(1, 'fern', y + 2, after='{ Wood = 0.2 }'); G[0].execute('HOLD = nil'); frames(200); build(0, 'fern', y + 3); build(0, 'fern', y + 4)
        want = ['%.2f' % own if own else 'usual'] * 3
        if not same() or [at(y + j) for j in (1, 3, 4)] != [want] * 3: wrong.append((own, [at(y + j) for j in (1, 3, 4)]))
    check('... and the next ones after it have the own colour too', not wrong, wrong)
    b = [str(x) for L in G.values() for x in L.globals().BAD.values()]
    check('the game was only asked about parts it shows or has', not b, b[:5])

run(1, 0, 0, 0, 0)
print('%d / %d' % (sum(RES), len(RES))); sys.exit(0 if all(RES) else 1)
