-- which world API owns each "list all ..." function, and what it returns
local W = api.world.GetWorldAPIs()
local names = { "GetAllFacilityEntityIDs", "GetAllShopEntityIDs", "GetAllToiletEntityIDs", "GetAllStaffBuildingEntityIDs", "GetAllVendingMachineEntityIDs",
  "GetAllHabitatsEntityIDs", "GetHabitats", "GetAllExhibitEntityIDs", "GetAllPowerProducerEntityIDs", "GetAllWaterTreatmentEntityIDs", "GetParkEntrances",
  "GetAllEducationSourceEntities", "GetAllAnimalEntities", "GetAnimalsInPark", "GetAllStaffEntities", "GetHabitatIDFromEntityID", "GetEntityIDFromHabitatID",
  "GetParkZoneStableIDFromEntityID", "GetTemperatureModifersInHabitat", "GetShopInventoryEntityID", "GetAllRides", "GetAllAttractions", "GetAllStations" }
local r = {}
for _, n in ipairs(names) do
  for k, t in pairs(W) do
    if type(t) == "table" or type(t) == "userdata" then
      local ok, f = pcall(function() return t[n] end)
      if ok and type(f) == "function" then
        local s = k .. ":" .. n
        if n:sub(1, 6) == "GetAll" or n == "GetHabitats" or n == "GetParkEntrances" or n == "GetAnimalsInPark" then
          local ok2, l = pcall(f, t)
          if ok2 and type(l) == "table" then
            local m, first = 0, nil
            for kk, vv in pairs(l) do m = m + 1 first = first or (tostring(kk) .. "=" .. tostring(vv)) end
            s = s .. "=" .. m .. "(" .. tostring(first) .. ")"
          else s = s .. "=?" .. tostring(l):sub(1, 40) end
        end
        r[#r + 1] = s
      end
    end
  end
end
table.sort(r)
return table.concat(r, " ")
