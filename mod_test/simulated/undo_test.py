"""Offline test: Ctrl+Z takes back only what that player made. On 27/12/2026 a guest kept it pressed for seven seconds: 31 steps, among them six walls of the
host and six rocks of the other guest. Three players with the real link.lua, coop.lua, driftsync.lua and heal.lua.    python undo_test.py"""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__)); sys.argv = sys.argv[:1]
src = open(os.path.join(HERE, 'partfix_test.py'), encoding='utf-8').read().split('DRIFT = open(')[0]
exec(src)
CODE = [open(os.path.join(DEV, f + '.lua'), encoding='utf-8').read() for f in ('driftsync', 'heal')]
# a brush of the terrain tool: each dab is a thing that stands there, so that the zoos can be compared
MOCK += '''
W.gameterrain = any()
rawset(W.gameterrain, "AddAttractBrushToChangeList", function(_, h, x, z)
  h.t[#h.t + 1] = { kind = "P", s = "dab", id = newId(), v = V:new(x, 0, z) }
end)
local des0 = HM.DestroyExistingPart
HM.DestroyExistingPart = function(h, id) local c = des0(h, id) c.v, c.q = W.transform:CalculateWorldPosition(id), { GetF = function() return V:new(0, 0, 1) end, GetU = function() return V:new(0, 1, 0) end } return c end
rawset(W.editors, "CreateTerrainUndoOperationsHierarchy", W.editors.CreateUndoOperationsHierarchy)
-- the money, as measured in the game: one message for each change made, taken back or done again, in their order, some frames later. A tree costs 50, and
-- taking one away costs 500; everything else costs 100 and gives them back
CASH, MSG, fnMsg = 100000, {}, nil
W.money = { GetCash = function() return CASH end, SetCash = function(_, v) CASH = v end, HasUnlimitedCash = function() return false end, GetConservationCredits = function() return 0 end, SetConservationCredits = function() end,
  GetHUDData = function() return 0, 0, 0, false end }
api.messaging = { MsgType_CashSpentMessage = 7, RegisterReceiver = function(n, f) if n == 7 then fnMsg = f end end, UnregisterReceiver = function() end }
local function price(s, k) local bTree = tostring(s):find("tree") ~= nil if k == "P" then return bTree and -50 or -100 elseif k == "D" then return bTree and -500 or 100 end return 0 end
local function pay(n) CASH = CASH + n if NOMSG then return end MSG[#MSG + 1] = { at = nFrame + math.random(1, 6), n = n } end
local com0, un0, re0 = U.CommitPreview, U.Undo, U.Redo
U.CommitPreview = function(pt) local n = 0 for _, c in ipairs(pt.cl.h.t) do n = n + price(c.s or PARK.parts[c.id], c.kind) end local w = com0(pt) OPENSTEP.tCost = OPENSTEP.tCost or {} table.insert(OPENSTEP.tCost, n) pay(n) return w end
U.Undo = function() local w = un0() local e = REDO[#REDO] for _, n in ipairs(e and e.tCost or {}) do pay(-n) end return w end
U.Redo = function() local w = re0() local e = UNDO[#UNDO] for _, n in ipairs(e and e.tCost or {}) do pay(n) end return w end
function money() while MSG[1] and MSG[1].at <= nFrame do local m = table.remove(MSG, 1) if fnMsg then fnMsg({ { nDelta = m.n, bAccumulate = false } }) end end end
local frame0 = frame
function frame(dt) frame0(dt) money() end
'''
def drill(G, frames, loads):
    for L in G.values():
        L.execute('MPZ.bAutoLoad = nil MPZ.Lobby.SAID = {}')
        for c in CODE: L.execute(c)
        # one change by hand, as the game's tool makes it: "P" place, "M" move, "D" delete
        L.execute('''function make(sKind, sName, x, z, id)
  MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
    local W, u = api.world.GetWorldAPIs(), api.undo
    local h = W.editors:CreateUndoOperationsHierarchy()
    local V3 = require("Vector3")
    if sKind == "D" then h:StartEditingParts_Scenery({ h:DestroyExistingPart(id) }) elseif sKind == "S" then h:StartEditingPart_Scenery(h:EditExistingPart(id, 0, 0)):SetScale(z, {}) else   -- (as every tool of the game: SceneryEditHelper)

      local c = sKind == "P" and h:CreateNewPart(sName, 0) or h:EditExistingPart(id, 0, 0)
      h:StartEditingPart_Scenery(c):SetTransform({ q = { GetF = function() return V3:new(0, 0, 1) end, GetU = function() return V3:new(0, 1, 0) end }, v = V3:new(x, 0, z) })
    end
    local cl = h:GetFullUndoChangeList()
    local wt, pt = u.PreviewChangeList(cl)
    while pt == nil do coroutine.yield() wt, pt = u.PreviewChangeList(cl) end
    while not u.IsOperationComplete(wt) do coroutine.yield() end
    while u.CanCommitPreview(pt) == nil do coroutine.yield() end
    wt = u.CommitPreview(pt)
    while not u.IsOperationComplete(wt) do coroutine.yield() end
    u.Checkpoint({})
  end)
end
function stroke(x0, n)   -- the button held for n dabs: one step for undo
  MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
    local W, u = api.world.GetWorldAPIs(), api.undo
    for i = 0, n - 1 do
      local h = W.editors:CreateTerrainUndoOperationsHierarchy()
      W.gameterrain:AddAttractBrushToChangeList(h, x0 + i, 5)
      local cl = h:GetFullUndoChangeList()
      local wt, pt = u.PreviewChangeList(cl)
      while pt == nil do coroutine.yield() wt, pt = u.PreviewChangeList(cl) end
      while not u.IsOperationComplete(wt) do coroutine.yield() end
      while u.CanCommitPreview(pt) == nil do coroutine.yield() end
      wt = u.CommitPreview(pt)
      while not u.IsOperationComplete(wt) do coroutine.yield() end
      for _ = 1, 3 do coroutine.yield() end
    end
    u.Checkpoint({})
  end)
end
PRESSED = 0   -- (as the game's tools: the presses are counted, each is done and waited for)
function press(s)
  PRESSED = PRESSED + 1
  if PRESSED > 1 then return end
  MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
    while PRESSED > 0 do
      while api.undo.IsBusy() or api.undo.IsPreviewingChangeList() do coroutine.yield() end
      local wt = api.undo[s]()
      while not api.undo.IsOperationComplete(wt) do coroutine.yield() end
      coroutine.yield()
      PRESSED = PRESSED - 1
    end
  end)
end''')
    zoo = lambda k: G[k].eval('zoo()').split()
    said = lambda k: [str(s) for s in G[k].globals().MPZ.Lobby.SAID.values()]
    same = lambda: zoo(0) == zoo(1) == zoo(2)
    has = lambda x: [any(';%d.0000;' % x in p for p in zoo(k)) for k in G]
    def put(k, *a): G[k].globals().make(*a); frames(60)
    def press(k, n=1, s='Undo', gap=3):
        for _ in range(n): G[k].globals().press(s); frames(gap)
        frames(200)
    l0 = loads(); frames(300); z0 = zoo(0)
    put(2, 'P', 'tree', 501, 1)
    for i in range(6): put(0, 'P', 'lamp', 510 + i, 1)
    for i in range(6): put(1, 'P', 'rock', 520 + i, 1)
    check('all of it stands in the three zoos', same() and len(zoo(0)) == len(z0) + 13)
    press(2, 40)
    check('a guest keeps Ctrl+Z pressed: nothing of the others goes', all(has(x) == [True] * 3 for x in list(range(510, 516)) + list(range(520, 526))) and len(zoo(0)) == len(z0) + 12, len(zoo(0)) - len(z0))
    check('... its own piece goes, in the three zoos', has(501) == [False] * 3 and same())
    check('... and it is told why nothing more is taken back', any('Undo' in s for s in said(2)), said(2))
    press(0, 40)
    check('the host does the same: only the six lamps go', all(has(x) == [False] * 3 for x in range(510, 516)) and all(has(x) == [True] * 3 for x in range(520, 526)) and same())
    press(1, 2); check('the last one who built takes back two', [has(x)[0] for x in range(520, 526)] == [True] * 4 + [False] * 2 and same())
    R4 = [True] * 4 + [False] * 2; rocks = lambda: [has(x)[0] for x in range(520, 526)]
    press(1, 1, 'Redo'); check('... redo brings one back, and nothing else happens', rocks() == [True] * 5 + [False] and same(), rocks())
    press(1, 1, 'Redo'); press(1, 1); press(1, 1); check('... the other one too, and undo takes them away again', rocks() == R4 and same(), rocks())
    put(1, 'P', 'rock', 530, 1); press(1, 1); a = has(530); press(1, 1, 'Redo'); check('undo and redo of the last change work as ever', a == [False] * 3 and has(530) == [True] * 3 and same())
    seen = []
    for w in ('Undo', 'Redo') * 4: press(1, 1, w); seen.append(has(530)[0] == has(530)[1] == has(530)[2] == (w == 'Redo') and same())
    check('... eight times in turn, one press each', all(seen), seen)
    press(1, 1); press(0, 5, 'Redo'); check('redo of another player does not bring it back', has(530) == [False] * 3 and same())
    # steps with somebody else's on top: reversed by themselves
    part = lambda k, x: next((id for id, t in G[k].eval('PARK.parts').items() if ';%d.0000;' % x in t), None)
    at = lambda k, id: str(G[k].eval('PARK.parts')[id])
    i0 = G[2].eval('(function() for id, s in pairs(PARK.parts) do if s:find("bench") then return id end end end)()'); a0 = at(2, i0)
    n0 = len(zoo(0)); put(2, 'M', None, 540, 1, i0); put(0, 'P', 'lamp', 541, 1); press(2, 6)
    check('a move with somebody\'s piece on top of it is taken back, and the piece stays', has(540) == [False] * 3 and at(2, i0) == a0 and has(541) == [True] * 3 and same(), (at(2, i0), a0))
    press(2, 1, 'Redo'); check('... redo moves it again', has(540) == [True] * 3 and same())
    press(2, 1); check('... and undo back', has(540) == [False] * 3 and at(2, i0) == a0 and same())
    for k in (0, 1, 2):   # deleted: the host, a guest, the other one
        o = (k + 1) % 3; x = 555 + k
        put(o, 'P', 'tree', x, 1); put(k, 'D', None, 0, 0, part(k, x)); put(o, 'P', 'lamp', 551 + k, 1); gone = has(x)
        press(k, 1); check('player %d: a deletion with another one\'s piece on top is taken back' % k, gone == [False] * 3 and has(x) == [True] * 3 and has(551 + k) == [True] * 3 and same(), (gone, has(x)))
        put(o, 'M', None, x + 100, 1, part(o, x)); check('... the piece put back is the same one for everybody: another player moves it', has(x + 100) == [True] * 3 and has(x) == [False] * 3 and same(), (has(x), has(x + 100)))
        press(k, 1, 'Redo'); check('... redo does not delete what somebody has moved since', has(x + 100) == [True] * 3 and same())
        press(o, 1); check('... who takes its move back, and nothing else', has(x) == [True] * 3 and has(541) == [True] * 3 and same(), (has(x), has(x + 100)))
    size = lambda x: [float(G[k].eval('SCALE and SCALE[%d] or 1' % part(k, x))) for k in (0, 1, 2)]
    # (with a colour behind the size in the message: that undo ended in an error, 4 of 4 in the real game, 29/12/2026)
    for g in G.values(): g.execute('PS0 = MPZ.PartSet MPZ.PartSet = setmetatable({ Text = function() return "|FC1,2,3" end }, { __index = function() return function() end end })')
    for k in (0, 1):
        put(k, 'P', 'plant', 570 + k, 1); put(k, 'S', None, 0, 1.5, part(k, 570 + k)); put(2, 'P', 'lamp', 574 + k, 1); w = [size(570 + k)]
        press(k, 1); w.append(size(570 + k)); press(k, 1, 'Redo'); w.append(size(570 + k)); press(k, 1); w.append(size(570 + k))
        check('player %d: a part made larger, undo, redo, undo with another one\'s piece on top: the same size for everybody' % k, w == [[1.5] * 3, [1] * 3, [1.5] * 3, [1] * 3] and has(574 + k) == [True] * 3 and same(), w)
        press(k, 1, 'Redo'); put(2, 'S', None, 0, 2.0, part(2, 570 + k)); press(k, 1)
        check('... another player made it larger still: it stays', size(570 + k) == [2.0] * 3, size(570 + k))
    for g in G.values(): g.execute('MPZ.PartSet = PS0')
    # what it costs: nothing in all once it is taken back, its price once it is there again (the money is the host's)
    cash = lambda: G[0].eval('CASH')
    for k in (0, 1, 2):
        o = (k + 1) % 3; w = []
        put(o, 'P', 'tree', 580 + k, 1); put(o, 'P', 'bench', 584 + k, 1); frames(60); c0 = cash()
        put(k, 'D', None, 0, 0, part(k, 580 + k)); frames(40); c1 = cash(); put(o, 'P', 'lamp', 588 + k, 1); frames(40); c2 = cash()
        for s in ('Undo', 'Redo', 'Undo', 'Redo', 'Undo'): press(k, 1, s); frames(100); w.append(cash() - c2)
        check('player %d: a deleted tree costs 500 once, however often it is taken back and done again' % k, c1 - c0 == -500 and w == [500, 0, 500, 0, 500], (c1 - c0, w))
        put(k, 'D', None, 0, 0, part(k, 584 + k)); put(o, 'P', 'lamp', 592 + k, 1); frames(60); c2 = cash(); w = []
        for s in ('Undo', 'Redo', 'Undo'): press(k, 1, s); frames(100); w.append(cash() - c2)
        check('... a bench gives its 100 back and takes them again', w == [-100, 0, -100] and same(), w)
        put(o, 'P', 'bench', 596 + k, 1); put(k, 'D', None, 0, 0, part(k, 596 + k)); put(o, 'P', 'lamp', 1596 + k, 1); frames(60); c2 = cash(); w = []
        for i, s in enumerate(('Undo', 'Redo', 'Undo', 'Redo')):
            G[k].execute('NOMSG = %s' % ('true' if i == 0 else 'nil')); press(k, 1, s); frames(200); w.append(cash() - c2)
        check('... also when the game says nothing about the cost of the undo', w == [-100, 0, -100, 0] and same(), w)
    put(1, 'P', 'rock', 560, 1); i1 = part(1, 560); put(1, 'M', None, 561, 1, i1); put(1, 'M', None, 562, 1, i1); put(1, 'D', None, 0, 0, i1); put(0, 'P', 'lamp', 563, 1)
    w = []
    for x in (562, 561, 560, None): press(1, 1); w.append([has(q) for q in (560, 561, 562)] == [[q == x] * 3 for q in (560, 561, 562)] and same())
    check('placed, moved twice, deleted, then somebody builds: four undos, one step each', all(w), w)
    w = []
    for x in (560, 561, 562, None): press(1, 1, 'Redo'); w.append([has(q) for q in (560, 561, 562)] == [[q == x] * 3 for q in (560, 561, 562)] and same())
    check('... and four redos', all(w), w)
    put(1, 'P', 'rock', 564, 1); put(0, 'M', None, 565, 1, part(0, 564)); press(1, 1)
    check('placed by one, moved by another since: it stays where that one put it', has(565) == [True] * 3 and same(), has(565))
    check('... and its player is told', any('Undo' in s for s in said(1)))
    put(2, 'P', 'tree', 542, 1); press(2, 1); check('... the next change of that player is taken back as usual', has(542) == [False] * 3 and has(541) == [True] * 3 and same())
    put(2, 'M', None, 543, 1, i0); press(2, 1); check('a move is taken back when nothing came after it', has(543) == [False] * 3 and at(2, i0) == a0 and same())
    # the brush
    dabs = lambda a, b: [sum(has(x)[k] for x in range(a, b)) for k in (0, 1, 2)]
    G[2].globals().stroke(700, 12); frames(400); check('a stroke of twelve dabs arrives', dabs(700, 712) == [12] * 3 and same(), dabs(700, 712))
    press(2, 1); check('... and one undo takes all of it back, everywhere', dabs(700, 712) == [0] * 3 and same(), dabs(700, 712))
    press(2, 1, 'Redo'); check('... and redo brings it back', dabs(700, 712) == [12] * 3 and same(), dabs(700, 712))
    G[2].globals().stroke(720, 12); frames(30); put(0, 'P', 'lamp', 740, 1); put(1, 'P', 'rock', 741, 1); frames(500)
    check('two others build in the middle of a stroke', dabs(720, 732) == [12] * 3 and has(740) == has(741) == [True] * 3 and same())
    press(2, 10); check('... its player keeps Ctrl+Z pressed: the lamp and the rock stay', has(740) == has(741) == [True] * 3)
    frames(3000); check('... the zoos are the same', same(), [set(zoo(0)) ^ set(zoo(k)) for k in (1, 2)])
    put(0, 'P', 'lamp', 742, 1); G[2].globals().stroke(750, 8); frames(400); G[1].globals().stroke(760, 8); frames(400); put(0, 'P', 'lamp', 743, 1)
    press(2, 31); check('the evening of 27/12: strokes and lamps, 31 undos of a guest, the lamps stay', has(742) == has(743) == [True] * 3 and dabs(760, 768) == [8] * 3 and same(), (has(742), has(743), dabs(760, 768)))
    G[1].globals().stroke(770, 10); G[2].globals().stroke(790, 10); frames(900); check('two paint at once', dabs(770, 780) == dabs(790, 800) == [10] * 3, (dabs(770, 780), dabs(790, 800)))
    press(1, 5); press(2, 5); frames(3000); check('... and both undo: the three zoos are the same, nothing else is gone', same() and has(743) == [True] * 3, [set(zoo(0)) ^ set(zoo(k)) for k in (1, 2)])
    # something put right in the background on top of a player's last change (as the guest's game takes it: a step nobody made)
    fix = lambda k: (G[k].execute('''MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
      local HD, u = MPZ.Coop.HD, api.undo
      HD.nWho = 1 HD.accOf(1) OPENSTEP = {} HD.fnMark({}) HD.step("~") HD.nWho = nil end)'''), frames(30))
    put(2, 'P', 'tree', 545, 1); fix(2); fix(2); press(2, 1); check('a repair on top of a player\'s last change: one undo takes the change back', has(545) == [False] * 3 and same(), has(545))
    press(2, 1, 'Redo'); check('... one redo brings it back', has(545) == [True] * 3 and same(), has(545))
    put(0, 'P', 'lamp', 546, 1); fix(1); press(0, 1); check('... on top of another player\'s, at a guest: that player\'s undo is done there too', has(546) == [False] * 3 and has(545) == [True] * 3 and same(), has(546))
    # ... the ground, which goes in by another way: the message of a real stroke, marked as a repair
    msg = [w[2] for w in WIRE if w[2].startswith('TERRAIN|') and 'i750' in w[2]][0].split('|')
    def ground(k, x):
        m = (msg + [''] * 9)[:9]; m[3] = m[3].replace('750', str(x), 1); m[7], m[8] = '', 'fix'
        G[0].globals().MPZ.Coop.HD.toPeer(k, '|'.join(m)); G[0].globals().MPZ.Coop.HD.toPeer(k, 'CKPT'); frames(60)
    put(2, 'P', 'tree', 547, 1); n = len(zoo(2)); ground(2, 777); check('the ground is put right at a guest', len(zoo(2)) == n + 1, (len(zoo(2)) - n, msg))
    press(2, 1); check('... on top of its last change: undo takes the change back', has(547) == [False] * 3 and same(), has(547))
    press(2, 1, 'Redo'); check('... redo brings it back, and the repair (unless the game forgot it when it filled the tank: the look in the background gives it again)', has(547) == [True] * 3 and len(zoo(2)) == n + (0 if G[2].eval('REFILLS') else 1), (has(547), len(zoo(2)) - n))
    press(2, 1); check('... undo once more', has(547) == [False] * 3 and same(), has(547))
    # taken back by a guest whose piece is not on top any more at the host (the message crossed the other's)
    step = lambda x, name: [str(s) for s in G[1].eval('(function() local r = {} for _, e in ipairs(MPZ.Coop.HD.tHist) do for _, s in ipairs(e.t) do r[#r + 1] = s end end return r end)()').values() if name in str(s) and ' %d' % x in str(s)][-1]
    er = lambda: sum('reply ERROR' in str(x) for x in G[0].globals().MPZ.LOG.values())
    put(1, 'P', 'rock', 548, 1); s1 = step(548, 'rock'); put(2, 'P', 'tree', 549, 1); s2 = step(549, 'tree'); put(0, 'P', 'lamp', 550, 1); e0 = er()
    G[1].globals().MPZ.Coop.N.send('UNDO|' + s2); frames(60); check('a guest can\'t take back the piece of another one', has(549) == [True] * 3 and same(), has(549))
    G[1].globals().MPZ.Coop.N.send('UNDO|' + s1); frames(60); check('its own, with others\' on top at the host: gone there and at the third player at once', [has(548)[k] for k in (0, 2)] == [False] * 2 and has(549) == has(550) == [True] * 3 and er() == e0, (has(548), er() - e0))
    frames(1500)
    # two at the same moment
    for i in range(12):
        G[0].globals().make('P', 'lamp', 560 + i, 1); G[2].globals().make('P', 'tree', 580 + i, 1); frames(25)
        G[2].globals().press('Undo'); frames(12)
        G[0].globals().make('P', 'lamp', 600 + i, 1); G[1].globals().press('Undo'); frames(60)
    frames(3000)
    check('undo pressed while the others place: no lamp of the host is missing', all(has(x) == [True] * 3 for x in list(range(560, 572)) + list(range(600, 612))), [x for x in list(range(560, 572)) + list(range(600, 612)) if has(x) != [True] * 3])
    check('... the three zoos are the same', same(), [set(zoo(0)) ^ set(zoo(k)) for k in (1, 2)])
    check('nobody loaded, nobody was told to synchronise', loads() == l0 and not any('ynchronis' in s for k in G for s in said(k)), (l0, loads()))
    if G[0].eval('GHOSTS'): check('the game had added steps of its own', all(L.eval('GHOSTS') > 10 for L in G.values()), [L.eval('GHOSTS') for L in G.values()])
    check('no crash', not any(list(L.globals().CRASHES.values()) for L in G.values()), [list(L.globals().CRASHES.values()) for L in G.values()])
# (27/12/2026, a blueprint with a habitat: 3 frames after our mark one more step, its table empty)
GHOST = '''local mark2, nGhostAt = U.Checkpoint, nil
GHOSTS = 0
U.Checkpoint = function(t)
  local b = OPENSTEP and OPENSTEP[1] and not OPENSTEP[1].a
  mark2(t)
  if b then nGhostAt = nFrame + 3 end
end
local frame1 = frame
function frame(dt) frame1(dt) if nGhostAt and nFrame >= nGhostAt and not CUR_PT and not OPENSTEP then nGhostAt = nil UNDO[#UNDO + 1] = { t = {} } REDO = {} GHOSTS = GHOSTS + 1 end end
'''
REFILL = '''REFILLS = true local redo2 = U.Redo
U.Redo = function(...) local b = REDO[#REDO] and REDO[#REDO][1] and not REDO[#REDO][1].a local wt = redo2(...) if b then nGhostAt = nFrame + 3 end return wt end
'''
M0 = MOCK
for sMode, extra in (('the game keeps the owner with the step', ''), ('... and marks empty steps too', 'local mark1 = U.Checkpoint U.Checkpoint = function(t) if not OPENSTEP then OPENSTEP = {} end mark1(t) end\n'),
                     ('the game adds a nameless step of its own after a placement, a few frames later', GHOST),
                     ('... and again by itself after a redo, with nothing left to do again', GHOST + REFILL),
                     ('the game does not give it back', 'U.GetCheckpointData = function() end U.GetUndoneCheckpointData = function() end\n')):
    print('--', sMode); MOCK = M0 + extra; run(1, 0, 0, 0, 0)
print('%d / %d' % (sum(RES), len(RES))); sys.exit(0 if all(RES) else 1)
