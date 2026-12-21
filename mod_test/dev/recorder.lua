-- Records the game's change-list calls (construction commands) into dev\out.log. Passes every return value through untouched.
if MPZ.bRecorder then return "recorder already installed" end
local select, unpack = select, table.unpack or unpack
local function dump(v, depth, seen)
  local t = type(v)
  if t == "table" then
    if seen[v] then return "<cycle>" end
    if depth > 5 then return "{...}" end
    seen[v] = true
    local parts, n = {}, 0
    for k, x in pairs(v) do
      n = n + 1
      if n > 40 then parts[#parts + 1] = "..." break end
      parts[#parts + 1] = (type(k) == "string" and k or ("[" .. tostring(k) .. "]")) .. "=" .. dump(x, depth + 1, seen)
    end
    seen[v] = nil
    return "{" .. table.concat(parts, ", ") .. "}"
  elseif t == "string" then return string.format("%q", v)
  else return tostring(v) end
end
MPZ.dump = function(v) return dump(v, 0, {}) end
local function list(n, ...)
  local t = {}
  for i = 1, n do t[i] = dump((select(i, ...)), 0, {}) end
  return table.concat(t, " | ")
end
local tSeenMeta = {}
local function describe(v)
  if type(v) ~= "userdata" then return end
  local mt = getmetatable(v)
  if mt == nil or tSeenMeta[mt] then return end
  tSeenMeta[mt] = true
  MPZ.log("USERDATA metatable of " .. tostring(v) .. " : " .. dump(mt, 0, {}))
end
local undo = api.undo
MPZ.tUndoOrig = MPZ.tUndoOrig or {}
MPZ.tUndoCount = {}
local tQuiet = { PreviewChangeList = true, CanCommitPreview = true, IsOperationComplete = true }
for _, name in ipairs({ "PreviewChangeList", "CommitPreview", "CancelPreview", "Checkpoint", "Undo", "Redo", "CanCommitPreview" }) do
  local orig = MPZ.tUndoOrig[name] or undo[name]
  MPZ.tUndoOrig[name] = orig
  MPZ.tUndoCount[name] = 0
  local function after(nArgs, sArgs, ...)
    local c = MPZ.tUndoCount[name] + 1
    MPZ.tUndoCount[name] = c
    if not tQuiet[name] or c <= 3 or c % 300 == 0 then
      MPZ.log("UNDO " .. name .. " #" .. c .. " args(" .. nArgs .. ")=" .. sArgs .. " -> (" .. select("#", ...) .. ") " .. list(select("#", ...), ...))
    end
    return ...
  end
  rawset(undo, name, function(...)
    local n = select("#", ...)
    for i = 1, n do describe((select(i, ...))) end
    return after(n, list(n, ...), orig(...))
  end)
end
MPZ.bRecorder = true
return "recorder v2 installed"
