-- Test: a blueprint really saved by the player (its save and its card), then placed by the game's own tool. MPZ.tOwn = { sStep, own (parts), hab }.
-- "save": the parts MPZ.Solo.own become the save "MPZ essai". "open": the tool opens it. "click": it is put down where the tool shows it.
-- "remove": this save, and no other, is removed.
local W, T = api.world.GetWorldAPIs(), MPZ.tOwn
local function S(s) MPZ.sOwn = tostring(s) MPZ.log("OWN " .. tostring(s)) end
if T.sStep == "save" then
  local sel, tG = W.worldserialisation:CreateSaveSelection(), {}
  for id in pairs(MPZ.Solo.own) do
    local g = MPZ.Coop.Own.group(id)
    if not g then W.scenery:AddSceneryToBlueprintSelection(id, sel) elseif not tG[g] then tG[g] = true W.scenery:AddGroupToBlueprintSelection(g, sel) end
  end
  local b = require("Helpers.SaveMetadataBuilder"):new()
  b:SetIsBlueprint(true) b:SetName("MPZ essai") b:SetDescription("essai") b:SetPathCount(0) b:AddTag("Blueprint")
  S("saving")
  api.save.RequestSave(api.player.GetGameOwner(), { type = api.save.GetIdentForSaveID(api.save.ID_Blueprint), customname = "MPZ essai", selection = sel, metadata = b.tMetadata,
    oncomplete = function(t) MPZ.oOwnTok = t.exception == nil and t.save or nil S("SAVED " .. tostring(MPZ.oOwnTok ~= nil) .. " " .. tostring(t.exception)) end })
elseif T.sStep == "open" then
  local mcr = require("Editors.Blueprint.ModeChangeRequestBlueprintPlacement"):new()
  mcr:Init() mcr:PlaceLocalBlueprint(MPZ.oOwnTok) mcr:PerformModeChange()
  S("asked")
elseif T.sStep == "click" then
  MPZ.hOwn = api.task.Spawn(function()
    local ok, err = pcall(function()
      local m
      for _ = 1, 900 do m = W.ModeHelperComponent:GetCurrentMode(require("Editors.Shared.BaseEditMode").GetModeHelperEntity()) if m and m.previewToken and m.cMoveObject then break end api.task.YieldFrame() end
      if not (m and m.previewToken) then S("ERROR no tool") return end
      m:_OnTryCommitCheck(m.cMoveObject)
      local b for _ = 1, 600 do b = api.undo.CanCommitPreview(m.previewToken) if b ~= nil then break end api.task.YieldFrame() end
      if not b then local r = {} for k, v in pairs(api.undo.GetCommitFailReasons(m.previewToken) or {}) do if v then r[#r + 1] = tostring(k) end end S("REFUSED " .. table.concat(r, ",")) return end
      local p = m.cMoveObject:GetPosition()
      m.bReadyForCommit = true
      S("CLICKED " .. string.format("%.1f %.1f %.1f", p:GetX(), p:GetY(), p:GetZ()))
    end)
    if not ok then S("ERROR " .. tostring(err)) end
  end)
elseif T.sStep == "remove" then
  if MPZ.oOwnTok and api.save.GetSaveCustomName(MPZ.oOwnTok) == "MPZ essai" then api.save.RequestDelete(MPZ.oOwnTok, {}) MPZ.oOwnTok = nil S("REMOVED") else S("ERROR not this save") end
end
return MPZ.sOwn
