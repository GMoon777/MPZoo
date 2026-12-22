-- test: edits placed parts as the game's own panels do (BaseEditMode.RequestSceneryPartEdit): MPZ.tPartTest = { ids = {...}, fn = function(obj, i, W) end, bComposite }
local t = MPZ.tPartTest
MPZ.sPartTest = "running"
MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
  local ok, err = pcall(function()
    local Y, W, U = api.task.YieldFrame, api.world.GetWorldAPIs(), api.undo
    for _, id in ipairs(t.ids) do if W.placement:GetPartResourceName(id) == nil then error("no part " .. tostring(id)) end end
    local clh, tok, c, objs = W.editors:CreateUndoOperationsHierarchy(), api.entity.CreateRequestCompletionToken(), {}, {}
    if t.sMany then   -- as the selection tool and the brush do: the plural functions
      if t.sMany == "brush" then for i = 1, 3 do c[i] = clh:CreateNewPart(t.sName, tok) end
      else local set = W.scenery:CreateBuildingPartSet() for _, id in ipairs(t.ids) do set:Add(id) end c = t.sMany == "clone" and clh:CloneExistingParts(set, tok) or clh:EditExistingParts(set, tok) end
    else for i, id in ipairs(t.ids) do c[i] = t.bClone and clh:CloneExistingPart(id, 0, tok) or clh:EditExistingPart(id, 0, tok) end end
    while not api.entity.HaveRequestsCompleted(tok) do Y() end
    if t.sMany then objs = clh:StartEditingParts_Scenery(c) else for i, x in ipairs(c) do objs[i] = clh:StartEditingPart_Scenery(x) end end
    if t.bComposite then
      local comp = clh:CreateCompositeObject({})
      clh:AddPartsToCompositeObject(comp, objs)
      t.fn(comp, 0, W)
    else for i, o in ipairs(objs) do t.fn(o, i, W) end end
    while U.IsPreviewingChangeList() do Y() end
    local cl = clh:GetFullUndoChangeList()
    local wt, pt = U.PreviewChangeList(cl)
    while wt == nil or pt == nil do Y() wt, pt = U.PreviewChangeList(cl) end
    while not U.IsOperationComplete(wt) do Y() end
    local b, n = U.CanCommitPreview(pt), 0
    while b == nil and n < 600 do Y() n = n + 1 b = U.CanCommitPreview(pt) end
    if not b then local r = {} for k, v in pairs(U.GetCommitFailReasons(pt) or {}) do if v then r[#r + 1] = tostring(k) end end U.CancelPreview(pt) error("refused: " .. table.concat(r, ",")) end
    wt = U.CommitPreview(pt)
    while not U.IsOperationComplete(wt) do Y() end
    U.Checkpoint({})
    MPZ.nLanPart = objs[1]:GetPlacementPartID()
  end)
  MPZ.sPartTest = ok and "done" or tostring(err)
  MPZ.log("PARTTEST " .. MPZ.sPartTest)
end)
return "queued"
