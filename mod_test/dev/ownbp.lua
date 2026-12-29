-- A blueprint of the player: one saved in the game, or taken from the Workshop. The other players do not have its file, and the game does not say
-- where it is: the message named no blueprint at all, or the last one of the game that was placed (another building in the other zoos). Once it
-- is placed, what it made is saved by the game's own function (BlueprintSaveUIMode) into a small file, this file is sent, and the others put it
-- down moved by nothing: every part, fence and lake ends where it is here.
--   BPFILE|name|part|of|base64      then BLUEPRINT|@name|...   (coop.lua)
-- What the game's function cannot be given is not described: M.Tell says why, and the zoo is shared as before.
local L = MPZ.log
local W, N = api.world.GetWorldAPIs(), MPZ.N
local M = { tIn = {}, nOut = 0 }
local OLD = MPZ.OwnBp
if OLD and OLD.Uninstall then pcall(OLD.Uninstall) end
MPZ.OwnBp = M
local PART, MAX = 30000, 80   -- characters of a message, messages of a file (1.8 MB: the largest blueprint of the game makes 0.1 MB)
local sVfs = "/run/MPZoo/"
local function sOs(s) return MPZ.sGame .. "MPZoo\\" .. s end

-- is it a file every player has? (sPath nil: a save or the Workshop)
M.IsOwn = function(sPath) return sPath == nil or tostring(sPath):sub(1, #sVfs) == sVfs end

-- Which blueprint the tool is about to load, and what its card says it holds. Pieces of path alone are the one thing that cannot be found again
-- among those of the zoo.
local okB, B = pcall(require, "Editors.Blueprint.BlueprintPlacementMode")
local prevNew = okB and type(B) == "table" and rawget(B, "CreateNew")
M.Hook = function(fnClear)
  if type(prevNew) ~= "function" then L("own blueprints: the game's tool was not found") return end
  rawset(B, "CreateNew", function(self, ...)
    fnClear()
    M.nPaths = nil
    pcall(function()
      local t
      if self.tWorkshopBlueprint then t = api.usercontent.GetItemMetadata(self.tWorkshopBlueprint.itemToken)
      elseif self.tLocalBlueprint then t = api.save.GetSaveMetadata(self.tLocalBlueprint.saveToken) end
      M.nPaths = t and t.tBlueprint and tonumber(t.tBlueprint.nPathCount)
    end)
    return prevNew(self, ...)
  end)
end
M.Uninstall = function() M.bEnd = true if type(prevNew) == "function" then rawset(B, "CreateNew", prevNew) end end

local function list(f) local r = {} for _, e in pairs(f() or {}) do r[e] = true end return r end
local function places()
  return { h = list(function() return W.facilities:GetAllHabitatsEntityIDs() end), r = list(function() return W.rides:GetAllRides() end) }
end
-- before the blueprint is made: what it adds is found by comparing
M.Before = function(sPath)
  local t = places()
  t.nPaths = sPath and 0 or M.nPaths
  return t
end

-- a habitat it made, with what came with it: what stood there before is in the other zoos already (the game's own function takes all that stands
-- in a habitat: BlueprintSaveHelper.AddHabitatToSaveSelection). -> why not, or nil
local function habitat(sel, e, tNew, tG)
  local HB = W.habitatboundary
  local tParts, tGroups, tChunks = W.habitat:GetHabitatContentsForBlueprint(e)
  if tChunks and #tChunks > 0 then return "there are paths in its habitat" end   -- (its own, or older ones: the game does not say)
  sel:AddEntityID(e)
  local nRoof = HB:GetRoof(e)
  if nRoof ~= nil then sel:AddEntityID(nRoof) end
  for p in pairs(HB:GetBoundaryObjectsForHabitat(W.habitat:GetHabitatIDFromEntityID(e)).tAttachableProps) do sel:AddEntityID(p:EntityID()) end
  for _, id in ipairs(tParts or {}) do if tNew[id] then W.scenery:AddSceneryToBlueprintSelection(id, sel) end end
  for _, g in ipairs(tGroups or {}) do if tG[g] then W.scenery:AddGroupToBlueprintSelection(g, sel, true) end end
end

local function idle() return not (MPZ.Link and MPZ.Link.sRole) or MPZ.Link.sState == "idle" end
-- the file of what was made, as text. tNew: number of each new part -> its name. nil and why
local function read(tNew, tB, fnGroup)
  if tB.nPaths == nil then return nil, "what it holds is not known" end
  if tB.nPaths > 0 then return nil, "it holds paths" end
  if MPZ.bFrozen or not idle() then return nil, "the zoo is being shared" end
  local ws = W.worldserialisation
  local sel, tG, tId, n = ws:CreateSaveSelection(), {}, {}, 0
  for id in pairs(tNew) do tId[#tId + 1] = id end
  table.sort(tId)
  for _, id in ipairs(tId) do
    local g = fnGroup(id)
    if not g then W.scenery:AddSceneryToBlueprintSelection(id, sel) n = n + 1
    elseif not tG[g] then tG[g] = true W.scenery:AddGroupToBlueprintSelection(g, sel) n = n + 1 end
  end
  local tA = places()
  for e in pairs(tA.h) do if not tB.h[e] then local sNo = habitat(sel, e, tNew, tG) if sNo then return nil, sNo end n = n + 1 end end
  for e in pairs(tA.r) do if not tB.r[e] then sel:AddEntityID(e) n = n + 1 end end
  if n == 0 then return nil, "nothing new was found" end
  ws:RequestSaveBlueprintToFile(sVfs .. "bpout.bin", sel, true)
  local nF, bDone, bOk, sErr = 0, false, nil, nil
  repeat
    if api.task.YieldFrame() or M.bEnd then return nil, "the session is over" end   -- (nothing is asked of a zoo the player has left)
    if MPZ.bFrozen or not idle() then return nil, "the zoo is being shared" end
    nF = nF + 1
    bDone, bOk, sErr = ws:HasSaveToFileCompleted()
  until bDone or nF > 1200
  if not bDone or not bOk then return nil, "the game did not save it: " .. tostring(sErr) end
  local nLen = N.blob_load(sOs("bpout.bin"))
  if nLen <= 0 or nLen > PART * MAX then return nil, "its file cannot be sent (" .. tostring(nLen) .. ")" end
  local t = {}
  for i = 0, (nLen - 1) // 8 do t[#t + 1] = string.pack("<i8", N.big_word(i)) end
  return table.concat(t):sub(1, nLen), n
end
-- after it was made (waits: from a task). The name the file goes by, or nil and why
M.Tell = function(tNew, tB, fnGroup, fnOut)
  M.bSaving = true   -- (a zoo is not saved meanwhile, link.lua: the game has one answer for both, and this zoo would hold what is told after it)
  local ok, s, sWhy = pcall(read, tNew, tB, fnGroup)
  M.bSaving = false
  if not ok then L("own blueprint: " .. tostring(s)) return nil, "an error, see the log of the game that placed it" end
  if not s then return nil, sWhy end
  M.nOut = M.nOut + 1
  local sName = string.format("%x-%x", math.floor(api.time.GetTotalTimeUnscaled() * 1000) % 0xFFFFFFF, M.nOut)
  local nOf = (#s - 1) // PART + 1
  for i = 1, nOf do fnOut("BPFILE|" .. sName .. "|" .. i .. "|" .. nOf .. "|" .. s:sub((i - 1) * PART + 1, i * PART)) end
  L("own blueprint: " .. tostring(sWhy) .. " thing(s) saved, " .. #s .. " characters sent in " .. nOf)
  return "@" .. sName
end

-- a part of a file arrives, in order
M.Take = function(a, k)
  local sName, i, nOf = tostring(a[2]), math.tointeger(tonumber(a[3])), math.tointeger(tonumber(a[4]))
  if not sName:find("^%x+%-%x+$") or #sName > 40 or not i or not nOf or i < 1 or i > nOf or nOf > MAX or #tostring(a[5]) > PART or tostring(a[5]):find("[^%w+/=]") then return "REFUSED|BPFILE|not a part of a blueprint" end
  local t = M.tIn[k] or {}   -- (a guest gets everybody's from the host, one between the other: the last four are kept)
  M.tIn[k] = t
  local x
  for j, y in ipairs(t) do if y.sName == sName then x = y if i == 1 then table.remove(t, j) end break end end
  if i == 1 then x = { sName = sName, nOf = nOf } t[#t + 1] = x if #t > 4 then table.remove(t, 1) end end
  if not x or x.nOf ~= nOf or #x ~= i - 1 then return "REFUSED|BPFILE|out of order" end
  x[i] = a[5]
  return "OK|BPFILE|" .. i
end
-- the file "@name" of player k, written here: its path for the game, or nil
M.File = function(sName, k)
  local x
  for _, y in ipairs(M.tIn[k] or {}) do if "@" .. y.sName == sName then x = y end end
  if not x or #x ~= x.nOf then return nil end
  if N.blob_save(sOs("bpin.bin"), table.concat(x)) ~= 1 then return nil end
  return sVfs .. "bpin.bin"
end
return M
