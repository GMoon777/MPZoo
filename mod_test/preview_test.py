"""The preview of an open tool across a restart of the session, without the game. The game allows one preview at a time; when
another player's action arrives, coop.lua cancels the tool's preview, applies the action and previews the tool's change
again: the game then knows that preview by another name than the one the tool holds. Checked here with a pretend undo
system: what the session leaves when it stops, what the next one takes back, and that an action of another player never
waits for ever behind a preview nobody knows.   Run: python preview_test.py"""
import os, sys, re, lupa
HERE = os.path.dirname(os.path.abspath(__file__))
src = open(os.path.join(HERE, 'dev', 'coop.lua'), encoding='utf8').read()
blk = src[src.index('local tAlias = setmetatable({}, weakK)'):src.index('-- the safety net: a change this file cannot describe')]
m = re.search(r'^\s*MPZ\.tPrevLeft = \(tLoc and[^\n]*\n[^\n]*$', src, re.M)   # (what Uninstall leaves for the next session)
L = lupa.LuaRuntime(unpack_returned_tuples=True)
L.execute("""
MPZ = {}
OPEN, NEXT, STALE, COMMITS = nil, 0, 0, 0
RAW = {
  PreviewChangeList = function(cl) if OPEN then return nil, nil end NEXT = NEXT + 1 OPEN = "T" .. NEXT return "w", OPEN end,
  CancelPreview = function(pt) if pt == OPEN then OPEN = nil else STALE = STALE + 1 end return "w" end,
  CanCommitPreview = function(pt) if pt == OPEN then return true end return nil end,
  CanCommitPreviewApprox = function(pt) if pt == OPEN then return true end return nil end,
  GetCommitFailReasons = function(pt) return {} end,
  IsPreviewingChangeList = function() return OPEN ~= nil end,
  CommitPreview = function(pt) if pt == OPEN then OPEN = nil COMMITS = COMMITS + 1 end return "w" end,
}
undo = {}
WORLD = "zoo 1"
HD = {}
api = { world = { GetActive = function() return 1 end, GetScript = function() return WORLD end }, undo = { IsOperationComplete = function() return true end } }
-- a session of coop.lua: the part of the file that minds the tool's preview, as it is
function session()
  for k, f in pairs(RAW) do undo[k] = f end   -- (what Uninstall puts back)
  local weakK = { __mode = "k" }
  local function L(s) end
  local tStats = {}
  local bRemote = false
  local prevPreview, prevCommit = undo.PreviewChangeList, undo.CommitPreview
  local function afterPreview(cl, wt, pt, ...) return wt, pt, ... end
  local function clearUncovered() end
""" + blk + """
  -- another player's action: the preview is taken, something is previewed and committed, the tool gets its own back.
  -- Returns the number of frames it took, or nil when it never ended.
  ACTION = function()
    local co = coroutine.create(function()
      acquire()
      local wt, pt = prevPreview("peer")
      if pt == nil then error("the peer action could not preview") end
      prevCommit(pt)
      release()
    end)
    for i = 1, 3000 do
      bRemote = true
      local ok, err = coroutine.resume(co)
      bRemote = false
      if not ok then return "error " .. tostring(err) end
      if coroutine.status(co) == "dead" then return i end
      if TOOLASKS then undo.CanCommitPreview(TOOLASKS) end   -- (an open tool asks about its preview at every frame)
    end
    return nil
  end
  STOP = function() """ + (m.group(0).strip() if m else '') + """ end
end
""")
g = L.globals(); ok = n = 0
def check(name, cond, info=''):
    global ok, n; n += 1; ok += bool(cond); print(('PASS ' if cond else 'FAIL ') + name + ('' if cond else '   ' + str(info)))
def lua(s): return L.eval(s)
def reset(): L.execute('OPEN, STALE, COMMITS, TOOLASKS = nil, 0, 0, nil MPZ.tPrevLeft = nil')
# 1. one session: the tool's preview is taken away and given back under another name, the tool still gets its answers
reset(); g.session()
w, t1 = lua('undo.PreviewChangeList("cl1")'); L.execute('TOOLASKS = "%s"' % t1)
r = g.ACTION(); real = lua('OPEN')
check('an action of another player ends while the tool holds a preview', isinstance(r, int), r)
check('the tool has a preview again, known to the game by another name', real is not None and real != t1, (t1, real))
check('the tool still gets the answer about its preview', lua('undo.CanCommitPreview("%s")' % t1) is True)
# 2. the host: the session restarts (the zoo is sent again), the tool stays open; then another player's action arrives
g.STOP(); left = lua('MPZ.tPrevLeft and (tostring(MPZ.tPrevLeft.ptReal) .. "/" .. tostring(MPZ.tPrevLeft.ptTool))')
check('the session that stops leaves both names of the tool\'s preview', left == '%s/%s' % (real, t1), left)
g.session()
check('the next session knows the tool\'s preview again', lua('undo.CanCommitPreview("%s")' % t1) is True)
r = g.ACTION()
check('host: after the restart, an action of another player does not wait for ever behind that preview', isinstance(r, int), 'never ended' if r is None else r)
check('host: the real preview was cancelled, nothing was asked of a name the game does not know', lua('STALE') == 0, lua('STALE'))
L.execute('undo.CancelPreview("%s")' % t1); w, t2 = lua('undo.PreviewChangeList("cl2")')
check('host: the tool that moves afterwards gets a new preview', t2 is not None and lua('OPEN') == t2 and lua('undo.CanCommitPreview("%s")' % t2) is True, t2)
L.execute('TOOLASKS = "%s"' % t2); r = g.ACTION()
check('host: and the actions of the others go on', isinstance(r, int), r)
# 3. the guest: the session stops before a load, the tool is told to close: it cancels the name it holds, the preview stays
reset(); g.session()
w, t1 = lua('undo.PreviewChangeList("cl1")'); L.execute('TOOLASKS = "%s"' % t1); g.ACTION(); real = lua('OPEN')
g.STOP(); L.execute('for k, f in pairs(RAW) do undo[k] = f end undo.CancelPreview("%s")' % t1)
check('guest: the closed tool could not take its preview away (the game knows it by another name)', lua('OPEN') == real and real != t1, (t1, real))
check('guest: what the session left names the preview the game still shows (link.lua cancels it before the load)', lua('MPZ.tPrevLeft and MPZ.tPrevLeft.ptReal') == real, lua('MPZ.tPrevLeft and MPZ.tPrevLeft.ptReal'))
L.execute('if MPZ.tPrevLeft then undo.CancelPreview(MPZ.tPrevLeft.ptReal) end')
check('guest: cancelled by that name, nothing is previewed any more', lua('OPEN') is None)
# 4. no peer action before the restart, and the tool made a new preview while the session was stopped: learnt as before
reset(); g.session()
w, t1 = lua('undo.PreviewChangeList("cl1")'); g.STOP()
L.execute('for k, f in pairs(RAW) do undo[k] = f end undo.CancelPreview("%s")' % t1); w, t2 = lua('undo.PreviewChangeList("cl2")')
g.session(); L.execute('TOOLASKS = "%s"' % t2); r = g.ACTION()
check('a preview made while the session was stopped is learnt when the tool asks about it', isinstance(r, int), 'never ended' if r is None else r)
check('... and nothing was cancelled by a name the game does not know', lua('STALE') == 0, lua('STALE'))
# 5. the host's tool, disturbed before the restart, moves while no session runs: it lets go of a name the game does not know,
#    then asks for a new preview for ever; the next session takes the real one away and the tool gets its preview
reset(); g.session()
w, t1 = lua('undo.PreviewChangeList("cl1")'); L.execute('TOOLASKS = "%s"' % t1); g.ACTION(); g.STOP()
L.execute('TOOLASKS = nil for k, f in pairs(RAW) do undo[k] = f end undo.CancelPreview("%s")' % t1)
check('host: with no session, the moved tool gets no preview', lua('(undo.PreviewChangeList("cl2"))') is None)
g.session(); got = None
for i in range(5):
    r = lua('{undo.PreviewChangeList("cl2")}'); got = r[2]
    if got: break
check('host: with the next session it gets one again', got is not None and lua('OPEN') == got, got)
L.execute('TOOLASKS = "%s"' % got); r = g.ACTION(); check('host: and the actions of the others go on', isinstance(r, int), r)
# 6. another zoo was opened since: what was left is not touched
reset(); g.session(); w, t1 = lua('undo.PreviewChangeList("cl1")'); L.execute('TOOLASKS = "%s"' % t1); g.ACTION(); g.STOP()
L.execute('TOOLASKS = nil for k, f in pairs(RAW) do undo[k] = f end OPEN = nil WORLD = "zoo 2"'); w, t3 = lua('undo.PreviewChangeList("cl3")')
g.session(); L.execute('TOOLASKS = "%s"' % t3); r = g.ACTION()
check('another zoo: the names of the zoo before are forgotten, nothing waits', isinstance(r, int) and lua('STALE') == 0 and lua('MPZ.tPrevLeft') is None, (r, lua('STALE')))
# 7. nothing in hand across the restart
reset(); g.session(); g.STOP(); g.session(); r = g.ACTION()
check('no tool open: nothing is left, nothing waits', lua('MPZ.tPrevLeft') is None and isinstance(r, int), r)
# 8. the same tool, never disturbed, across the restart: its preview is known under its own name
reset(); g.session(); w, t1 = lua('undo.PreviewChangeList("cl1")'); g.STOP(); g.session(); L.execute('TOOLASKS = "%s"' % t1); r = g.ACTION()
check('a tool never disturbed, across the restart: the action of another player ends', isinstance(r, int) and lua('STALE') == 0, (r, lua('STALE')))
print('%d / %d reussis' % (ok, n)); sys.exit(0 if ok == n else 1)
