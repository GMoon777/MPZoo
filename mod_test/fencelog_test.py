"""The steps of the game's fence tool in the log (fencelog.lua): the calls, their arguments and results are untouched. No game.
  python fencelog_test.py"""
import os, sys, lupa.lua53 as lupa
HERE = os.path.dirname(os.path.abspath(__file__)); RES = []
def check(n, c, i=''): RES.append(bool(c)); print('%s %-92s %s' % ('PASS' if c else 'FAIL', n, '' if c else str(i)[:400]), flush=True)
L = lupa.LuaRuntime(unpack_returned_tuples=True)
L.execute(r'''
NOW, LOG, CALLS = 0, {}, {}
MPZ = { log = function(s) LOG[#LOG + 1] = s end }
api = { time = { GetTotalTimeUnscaled = function() return NOW end } }
U = { OpenAndSelect = function(...) CALLS[#CALLS + 1] = select("#", ...) return true, nil, 7, nil end }
E = { _SetSelectedSmoothness = function(self, n) CALLS[#CALLS + 1] = n return not BUSY end, _SetMultiSelect = function(self, t) self.tMultiSelect = t end,
  TransitionIn = function() error("the game's own error") end, DeletePanel = function(self, o) coroutine.yield("waits") return "gone" end }
E._SelectAllFromSelected = function(self) self:_SetMultiSelect({ tPanels = { [1] = true, [2] = true }, tRoofs = { [5] = true } }) end
FIRST = {} for k, f in pairs(E) do FIRST[k] = f end FIRSTU = U.OpenAndSelect
local tM = { ["Helpers.HabitatBoundaryUtils"] = U, ["Editors.HabitatBoundary.HabitatBoundaryEditMode"] = E }
require = function(s) return tM[s] end
I = setmetatable({ oSelectedPanel = {} }, { __index = E })
''')
src = open(os.path.join(HERE, 'dev', 'fencelog.lua'), encoding='utf8').read(); load = lambda: L.eval('function(s) return assert(load(s, "fencelog"))() end')(src)
log = lambda: list(L.eval('LOG').values()); clear = lambda: L.execute('LOG = {}')
check('it starts, and leaves out what this version of the game does not have', load() == 'fencelog ready: 6', log())
r = L.eval('table.pack(U.OpenAndSelect(12, nil, nil))')
check('the results come back whole, the arguments too (nil ones counted)', r['n'] == 4 and r[3] == 7 and L.eval('CALLS[1]') == 3, dict(r))
check('a line before, a line after', log() == ['FENCETOOL open 12', 'FENCETOOL open done'], log()); clear()
L.execute('I:_SelectAllFromSelected()')
check('select all: from what, and what is selected', log() == ['FENCETOOL select all from one Panel', 'FENCETOOL selected panels=2 posts=0 gates=0 pillars=0 roofs=1', 'FENCETOOL selected done', 'FENCETOOL select all done'] or
      log() == ['FENCETOOL select all from one Panel', 'FENCETOOL selected panels=2 posts=0 gates=0 pillars=0 roofs=1', 'FENCETOOL selected done', 'FENCETOOL select all from done'], log()); clear()
L.execute('BUSY = true for i = 1, 100 do NOW = NOW + 0.016 R = I:_SetSelectedSmoothness(1) end')
check('called on every frame: one line, every call made, its answer kept', len(log()) == 2 and L.eval('#CALLS') == 101 and L.eval('R') is False, log()); clear()
L.execute('I:_SetSelectedSmoothness(0.5)')
check('another value is written at once', log()[0] == 'FENCETOOL smoothness 0.5 on panels=2 posts=0 gates=0 pillars=0 roofs=1', log()); clear()
ok, e = L.eval('pcall(I.TransitionIn, I, { oPanel = {} }, "place")')
check("an error of the game stays the game's, and shows as a call that did not come back", not ok and "the game's own error" in str(e) and log() == ['FENCETOOL tool in Panel place'], (e, log())); clear()
L.execute('CO = coroutine.create(function() return I:DeletePanel({}) end) _, A = coroutine.resume(CO) _, B = coroutine.resume(CO)')
check('a call that waits goes on waiting', L.eval('A') == 'waits' and L.eval('B') == 'gone', log())
load(); L.execute('MPZ.FenceLog.Uninstall()')
check("the game's own functions are back once the session stops, even started twice", L.eval('(function() for k, f in pairs(FIRST) do if E[k] ~= f then return false end end return U.OpenAndSelect == FIRSTU end)()'))
print('%d / %d' % (sum(RES), len(RES))); sys.exit(0 if all(RES) else 1)
