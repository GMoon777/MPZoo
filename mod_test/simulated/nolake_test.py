"""Offline test: a brush on the ground beside a lake this game does not have. The ground is changed as the game's tool does it where there is no lake; with
the lake there nothing is different; the brushes that change the lake alone are still refused. The real terAdd of coop.lua.    python nolake_test.py"""
import os, sys, lupa
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
src = open(os.path.join(HERE, 'dev', 'coop.lua'), encoding='utf8').read()
def cut(a, b): i = src.index(a); return src[i:src.index(b, i)]
code = cut('HD.tLakeBrush = ', '\nH.TERRAIN = ')
L = lupa.LuaRuntime(unpack_returned_tuples=True)
run = L.execute(r'''
local HD, tStats, tPkgMade, tTrk, LAKE, CALLS = {}, {}, {}, {}, nil, {}
local function L() end
local function show(...) local t = {} for i = 1, select("#", ...) do t[i] = tostring((select(i, ...))) end CALLS[#CALLS + 1] = table.concat(t, " ") end
local function lakeNear(s) return LAKE end
local function decList(s) local t, n = {}, 0 for x in (s .. "~"):gmatch("(.-)~") do n = n + 1 if x == "z" then t[n] = nil elseif x == "b1" then t[n] = true elseif x == "b0" then t[n] = false else t[n] = x end end return t, n end
local gt = { SetTerrainEditOpGridRenderingEnabled = function() end, CreatePinchPointTracker = function() return "tracker" end }
local tGtPrev = setmetatable({ SetTerrainEditOpCollisionFlags = function(_, _, ...) show("flags", ...) end, SetTerrainEditOpAssociatedLake = function(_, _, id) show("lake", id) end },
  { __index = function(_, k) return function(_, _, ...) show(k, ...) end end })
local h = { GetFullUndoChangeList = function() end, GetTerrainEditOperation = function() end }
''' + code + r'''
return function(s, nLake)
  LAKE, CALLS = nLake, {}
  local a = {} for x in (s .. "|"):gmatch("(.-)|") do a[#a + 1] = x end
  local r = HD.terAdd(a, h, true)
  return tostring(r) .. " // " .. table.concat(CALLS, " / ")
end''')
ok = n = 0
def check(name, got, want):
    global ok, n; n += 1; ok += got == want; print(('PASS ' if got == want else 'FAIL ') + name + ('' if got == want else '\n   got  ' + got + '\n   want ' + want))
F = 'TERRAIN|b1~b0~b0~b0~b0~i2~b1|'
S = F + 'AddSmoothBrushWithLakeSupportToChangeList|i57~V~n3~i2|h|1:87,7,-294|87,7,-294|'
check('the lake is there: as told', run(S, 9), 'nil // flags true false false false false i2 true / lake 9 / AddSmoothBrushWithLakeSupportToChangeList 9 V n3 i2')
check('no lake here: the ground is changed without it', run(S, None), 'nil // flags true false false false false i2 false / AddSmoothBrushWithLakeSupportToChangeList nil V n3 i2')
P = F + 'AddPushPullWithLakeSupportToChangeList|utracker~i57~V~n3~i2|h|2:87,7,-294:T|87,7,-294|'
check('a brush with the tracker of the lake: neither of them', run(P, None), 'nil // flags true false false false false i2 false / AddPushPullWithLakeSupportToChangeList nil nil V n3 i2')
check('... and with the lake there, both', run(P, 9), 'nil // flags true false false false false i2 true / lake 9 / AddPushPullWithLakeSupportToChangeList tracker 9 V n3 i2')
check('a brush that never minded a lake: untouched', run('TERRAIN|b1~b0~b0~b0~b0~i0~b0|AddSmoothBrushWithLakeSupportToChangeList|z~V~n3~i2|h|||', None), 'nil // flags true false false false false i0 false / AddSmoothBrushWithLakeSupportToChangeList nil V n3 i2')
E_ = run(F + 'AddExpandLakeBrushToChangeList|i57~V~n3|h|1:87,7,-294|87,7,-294|', None)
check('a brush that changes the lake alone: refused, as before', E_.split(' //')[0], 'REFUSED|TERRAIN|no lake at 87,7,-294')
print('%d / %d' % (ok, n)); sys.exit(0 if ok == n else 1)
