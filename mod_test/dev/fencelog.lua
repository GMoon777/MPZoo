-- What a player does with the game's fence tool, written in the log before the game does it and once it is done. Nothing is changed: a game that
-- stops there leaves no error behind, only its last line (a report of 30/12/2026, a double click on the net fence of an aviary, said nothing more).
--   FENCETOOL open 12345 ...            the call begins
--   FENCETOOL open done                 it came back; without this line, the game stopped in it, or soon after the last "done"
-- A tool held open calls some of these on every frame until the game takes the change: the same line is written once in two seconds.
if MPZ.FenceLog and MPZ.FenceLog.Uninstall then pcall(MPZ.FenceLog.Uninstall) end
local M = { tBack = {}, tLast = {} }
MPZ.FenceLog = M
local function L(s) MPZ.log("FENCETOOL " .. s) end
local function count(t) local n = 0 if type(t) == "table" then for _ in pairs(t) do n = n + 1 end end return n end
-- (only reads what the tool holds itself: a function of the game called here could be the one that stops it)
local function sel(t)
  if type(t) ~= "table" then return "nothing" end
  return string.format("panels=%d posts=%d gates=%d pillars=%d roofs=%d", count(t.tPanels), count(t.tControlPosts), count(t.tAttachableProps), count(t.tRoofPillars), count(t.tRoofs))
end
local function held(self)
  if self.tMultiSelect ~= nil then return sel(self.tMultiSelect) end
  for _, k in ipairs({ "oSelectedPanel", "oSelectedControlPost", "oSelectedAttachableProp", "oSelectedRoofPillar", "nSelectedRoofEntityID" }) do if self[k] ~= nil then return "one " .. k:gsub("^%l+Selected", "") end end
  return "nothing"
end
local function args(...) local t = {} for i = 1, select("#", ...) do local v = select(i, ...) local s = type(v) if s == "number" or s == "string" or s == "boolean" then t[#t + 1] = tostring(v) end end return table.concat(t, " ") end
local function wrap(t, sName, sSay, fnText)
  local prev = t[sName]
  if type(prev) ~= "function" then return end
  local raw = rawget(t, sName)
  local function mine(...)
    local ok, s = pcall(fnText, ...)
    s = sSay .. " " .. (ok and tostring(s) or "?")
    local n = api.time.GetTotalTimeUnscaled()
    local l = M.tLast[sSay]
    local bSay = not (l and l.s == s and n - l.n < 2)
    if not bSay then return prev(...) end
    M.tLast[sSay] = { s = s, n = n }
    L(s)
    local r = table.pack(prev(...))
    L(sSay .. " done")
    return table.unpack(r, 1, r.n)
  end
  rawset(t, sName, mine)
  M.tBack[#M.tBack + 1] = function() if rawget(t, sName) == mine then rawset(t, sName, raw) end end
end
local U, E = require("Helpers.HabitatBoundaryUtils"), require("Editors.HabitatBoundary.HabitatBoundaryEditMode")
wrap(U, "OpenAndSelect", "open", function(n) return tostring(n) end)
wrap(E, "TransitionIn", "tool in", function(_, t, sMode)
  local s = "nothing"
  for k in pairs(type(t) == "table" and t or {}) do s = k:gsub("^[on](%u)", "%1") end
  return s .. " " .. tostring(sMode)
end)
wrap(E, "TransitionOut", "tool out", function(self) return held(self) end)
wrap(E, "_SelectAllFromSelected", "select all from", function(self) return held(self) end)
wrap(E, "_SetMultiSelect", "selected", function(_, t) return sel(t) end)
for k, s in pairs({ _SwapSelectedType = "kind", _SetSelectedSmoothness = "smoothness", _SetSelectedHeightAngles = "height angles", _SetSelectedWindowDists = "window", _SetSelectedPanelMode = "panel mode",
  _SetSelectedHabitatWallSetting = "habitat wall", _ChangeSelectedPillars = "pillars", _ChangeSelectedRoofs = "roofs", SetSelectedSectionType = "section", DeleteMultiSelection = "delete all",
  DeletePost = "delete post", DeletePanel = "delete panel", DeleteAttachableProp = "delete gate", DeleteRoofPillar = "delete pillar", DeleteRoof = "delete roof" }) do
  wrap(E, k, s, function(self, ...) return args(...) .. " on " .. held(self) end)
end
M.Uninstall = function()
  for i = #M.tBack, 1, -1 do M.tBack[i]() end
  M.tBack = {}
end
return "fencelog ready: " .. #M.tBack
