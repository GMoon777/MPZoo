-- Player settings on things of the zoo, replicated as they are made, in both directions:
--   SET|api|fn|target|args
-- One table (tCalls) lists the functions of the game that a player's click ends in. The first argument names the target:
--   "e" = entity id of a facility, habitat, exhibit... (sent as the place where it stands, see toPeer below),
--   "a" = animal entity (sent as its GUID), "-" = no target (whole zoo),
--   "j" = subject of a staff call (vet for an animal, mechanic for a building...): the job type, its second argument, says which,
--   "l" = number of a running loan (each game has its own; sent as the name of the loan's offer, one loan per offer).
-- The other arguments are sent as they are (numbers, booleans, strings, flat tables of those).
-- A function that the game itself calls in a loop would flood the link: it is switched off after 30 sends in 5 s.
if MPZ.SetSync and MPZ.SetSync.Uninstall then pcall(MPZ.SetSync.Uninstall) end
local W = api.world.GetWorldAPIs()
local A = W.animals
local M = { tPrev = {}, nSent = 0, nRecv = 0, nNotSent = 0, tOff = {}, tRate = {} }
MPZ.SetSync = M
local bApply = false
local function L(s) MPZ.log("SET " .. tostring(s)) end
local tCalls = {
  facilities = { SetOpen = "e", SetShopItemPrice = "e", SetShopItemSold = "e", SetShopInventorySync = "e", SetShopRadioDisabled = "e" },
  habitat = { SetThermostatTemperature = "e", SetThermostatEnabled = "e", SetFoodGrade = "e", SetupHabitatSpeciesFoodGrade = "e",
    SetSpeciesContraceptiveSetting = "e", CallKeeperToInspectHabitat = "e", CallKeeperToRefillHabitat = "e", CallVetToHabitat = "e",
    CallMechanicToHabitat = "e", SetAquariumAutoLightsSettings = "e" },
  weather = { SetModifierTargetTemperature = "e", SetModifierRadius = "e", SetModifierEnabled = "e" },
  park = { SetWaterTemperatureRegulatorTemperature = "e", SetWaterTemperatureRegulatorRadius = "e", SetUtilityActive = "e",
    SetSpawnPointOpen = "e", SetSalinity = "e", SetPondFilterTargetTemperature = "e", SetParkOpenForGuests = "-",
    SetParkEntranceChildTicketPrice = "-", SetParkEntranceAdultTicketPrice = "-" },
  exhibits = { SetExhibitTargetTemperature = "e", SetExhibitTargetHumidity = "e", SetExhibitSalinity = "e", SetExhibitIsOpen = "e",
    SetWaterCustomisationUseNatural = "e", SetWaterCustomisationFogging = "e", SetWaterCustomisationColour = "e", CallKeeperToExhibit = "e" },
  education = { SetSpeakerRadius = "e", SetEducationSourceSpecies = "e", SetEducationSourceContentTypeIndex = "e" },
  animals = { SetName = "a", SetUsingContraceptive = "a", RequestCancelTransport = "a", SetOverpopulationLimit = "-",
    SetOverpopulationAutomationEnabled = "-", SetOverpopulationRemovalPriority = "-", SetOverpopulationProcessingRule = "-",
    SetOverpopulationExemption = "-", SetOverpopulationDescending = "-", SetSpeciesGenderStorageTag = "-", SetSpeciesGenderColourmorphExempt = "-" },
  habitatboundary = { SetRoofStatus = "e" },
  attractions = { OpenAttraction = "e", CloseAttraction = "e", SetAnimalTalkMonth = "e", CallJanitorToDomeEntrance = "e" },
  rides = { OpenRide = "e", CloseRide = "e", SetTicketPrice = "e" },
  staff = { RequestJob = "j", WithdrawalJob = "j" },
  money = { TakeLoanOffer = "-", RepayLoan = "l", CompletePaidLoan = "l", SetLoanRepaymentAmount = "l" },
}
local function encScalar(v)
  local ty = type(v)
  if ty == "number" then return "n" .. string.format("%.9g", v) end
  if ty == "boolean" then return v and "b1" or "b0" end
  if ty == "string" then return "s" .. v:gsub("[|~;=]", "/") end
  if ty == "nil" then return "z" end
  return nil
end
local function enc(v)
  if type(v) ~= "table" then return encScalar(v) end
  local r = {}
  for k, x in pairs(v) do
    local sk, sx = encScalar(k), encScalar(x)
    if not sk or not sx then return nil end
    r[#r + 1] = sk .. "=" .. sx
  end
  table.sort(r)
  return "t" .. table.concat(r, ";")
end
local function decScalar(s)
  local c, r = s:sub(1, 1), s:sub(2)
  if c == "n" then return tonumber(r) end
  if c == "b" then return r == "1" end
  if c == "s" then return r end
  return nil
end
local function dec(s)
  if s:sub(1, 1) ~= "t" then return decScalar(s) end
  local t = {}
  for sk, sx in s:sub(2):gmatch("([^;=]+)=([^;]*)") do local k = decScalar(sk) if k ~= nil then t[k] = decScalar(sx) end end
  return t
end
local function animalByGuid(sGuid)
  for _, id in pairs(W.animalsDataHelpers:GetAllAnimalEntities() or {}) do
    if tostring(A:EntityIDToAnimalGUID(id)) == sGuid then return id end
  end
end
-- Entity ids are not the same in the two games (a zoo loaded twice gets other ids, seen 21/12/2026), so an object is
-- named by where it stands: "x,y,z#rank" among the objects the game can list (facilities, habitats, exhibits, staff
-- buildings, power, water treatment, entrances, shop inventories, temperature modifiers).
-- An object that is in none of these lists is not sent.
local T = W.transform
local tLists = { { "facilities", "GetAllFacilityEntityIDs" }, { "facilities", "GetAllHabitatsEntityIDs" }, { "facilities", "GetAllExhibitEntityIDs" },
  { "facilities", "GetAllShopEntityIDs" }, { "facilities", "GetAllToiletEntityIDs" }, { "facilities", "GetAllStaffBuildingEntityIDs" },
  { "facilities", "GetAllVendingMachineEntityIDs" }, { "park", "GetAllPowerProducerEntityIDs" }, { "park", "GetAllWaterTreatmentEntityIDs" },
  { "park", "GetParkEntrances" }, { "habitat", "GetHabitats" }, { "tours", "GetAllStops" } }   -- not the education sources: some of them walk
local tMap, tKeyOf, tMapTime = nil, nil, -10
local function posKey(e)
  local ok, p = pcall(function() return T:CalculateWorldPosition(e) end)
  if not ok or not p then return nil end
  return string.format("%.2f,%.2f,%.2f", p:GetX(), p:GetY(), p:GetZ())
end
local function rebuild()
  local seen, all = {}, {}
  local function add(e) if type(e) == "number" and not seen[e] then seen[e] = true all[#all + 1] = e end end
  for _, l in ipairs(tLists) do
    local o = W[l[1]]
    local ok, t = pcall(function() return o[l[2]](o) end)
    if ok and type(t) == "table" then for _, e in pairs(t) do add(e) end end
  end
  -- children the lists do not give. Each function is only ever called on the kind of object the game calls it on:
  -- a wrong kind crashed both games (21/12/2026).
  local okS, tShops = pcall(function() return W.facilities:GetAllShopEntityIDs() end)
  if okS and type(tShops) == "table" then
    for _, e in pairs(tShops) do local ok, inv = pcall(function() return W.facilities:GetShopInventoryEntityID(e) end) if ok then add(inv) end end
  end
  local okH, tHabs = pcall(function() return W.habitat:GetHabitats() end)
  if okH and type(tHabs) == "table" then
    for _, h in pairs(tHabs) do
      local ok, t = pcall(function() return W.habitat:GetTemperatureModifersInHabitat(h) end)
      if ok and type(t) == "table" then for _, m in pairs(t) do if type(m) == "table" then add(m.nEntityID) end end end
    end
  end
  table.sort(all)
  tMap, tKeyOf = {}, {}
  local tAt = {}
  for _, e in ipairs(all) do
    local k = posKey(e)
    if k then
      tAt[k] = (tAt[k] or 0) + 1
      local sKey = k .. "#" .. tAt[k]
      tMap[sKey] = e
      tKeyOf[e] = sKey
    end
  end
  tMapTime = api.time.GetTotalTimeUnscaled()
end
local function fresh() if not tMap or api.time.GetTotalTimeUnscaled() - tMapTime > 2 then rebuild() end end
local function toPeer(e) fresh() local k = tKeyOf[e] if not k then rebuild() k = tKeyOf[e] end return k end
local function fromPeer(sKey) fresh() local e = tMap[sKey] if not e then rebuild() e = tMap[sKey] end return e end
M.Key, M.Find = toPeer, fromPeer
M.Keys = function() rebuild() local r = {} for k in pairs(tMap) do r[#r + 1] = k end table.sort(r) return #r .. ":" .. table.concat(r, " ") end
-- running loans: number <-> name of the offer
local function loans() local ok, t = pcall(function() return W.money:GetActiveLoansList() end) return ok and type(t) == "table" and t or {} end
local function loanName(n) for _, l in pairs(loans()) do if l.nActiveLoanID == n then return l.sLoanOfferID end end end
local function loanId(s) for _, l in pairs(loans()) do if l.sLoanOfferID == s then return l.nActiveLoanID, l.nDebtRemaining end end end
-- a call to the staff about an animal names it by its GUID ("g..."), any other by the place where it stands ("p...")
local function animalJob(n)
  for _, s in ipairs({ "AnimalFuneral", "AnimalTranquilisation", "AnimalTransport" }) do if n ~= nil and W.staff["JobType_" .. s] == n then return true end end
  return false
end
local function jobTarget(x, n)
  if animalJob(n) then local g = A:EntityIDToAnimalGUID(x) return g and "g" .. tostring(g) end
  local k = toPeer(x) return k and "p" .. k
end
local function flood(sName)
  local t, r = api.time.GetTotalTime(), M.tRate[sName]
  if not r or t - r.t0 > 5 then M.tRate[sName] = { t0 = t, n = 1 } return false end
  r.n = r.n + 1
  if r.n > 30 then M.tOff[sName] = true L("SWITCHED OFF " .. sName .. ": called in a loop by the game") return true end
  return false
end
for sApi, t in pairs(tCalls) do
  local o = W[sApi]
  for sFn, sKind in pairs(t) do
    local sName = sApi .. ":" .. sFn
    local prev = o and o[sFn]
    if type(prev) ~= "function" then L("no function " .. sName)
    else
      M.tPrev[sName] = prev
      rawset(o, sFn, function(self, ...)
        local sMsg
        if not bApply and not M.tOff[sName] and not flood(sName) then
          local ok, r = pcall(function(n, ...)
            local a, i0, sTarget = {}, 1, "-"
            if sKind ~= "-" then
              local x = (...)
              i0 = 2
              if sKind == "a" then sTarget = A:EntityIDToAnimalGUID(x) elseif sKind == "l" then sTarget = loanName(x) elseif sKind == "j" then sTarget = jobTarget(x, (select(2, ...))) else sTarget = toPeer(x) end
              if sTarget == nil then M.nNotSent = M.nNotSent + 1 L("NOT SENT " .. sName .. ": no shared name for " .. tostring(x)) return nil end
            end
            for i = i0, n do
              local s = enc((select(i, ...)))
              if not s then M.nNotSent = M.nNotSent + 1 L("NOT SENT " .. sName .. ": argument " .. i .. " is a " .. type((select(i, ...)))) return nil end
              a[#a + 1] = s
            end
            return "SET|" .. sApi .. "|" .. sFn .. "|" .. tostring(sTarget) .. "|" .. table.concat(a, "~")
          end, select("#", ...), ...)
          if ok then sMsg = r else L("record error " .. sName .. " " .. tostring(r)) end
        end
        local tR = table.pack(prev(self, ...))
        if sMsg then
          M.nSent = M.nSent + 1
          L("send " .. sMsg .. " -> " .. tostring(MPZ.Coop.N.send(sMsg)))
        end
        return table.unpack(tR, 1, tR.n)
      end)
    end
  end
end
MPZ.Coop.H.SET = function(a)
  M.nRecv = M.nRecv + 1
  local sApi, sFn, sTarget = tostring(a[2]), tostring(a[3]), a[4]
  local sKind = tCalls[sApi] and tCalls[sApi][sFn]
  local prev = M.tPrev[sApi .. ":" .. sFn]
  if not sKind or not prev then return "REFUSED|SET|" .. sFn .. "|not allowed" end
  local t, n = {}, 0
  if sKind == "a" then
    local x = animalByGuid(sTarget)
    if not x then return "REFUSED|SET|" .. sFn .. "|unknown animal " .. tostring(sTarget) end
    n = 1 t[1] = x
  elseif sKind == "e" then
    local x = fromPeer(sTarget)
    if not x then return "REFUSED|SET|" .. sFn .. "|no object at " .. tostring(sTarget) end
    n = 1 t[1] = x
  elseif sKind == "j" then
    local c, s = tostring(sTarget):sub(1, 1), tostring(sTarget):sub(2)
    local nJob = dec((a[5] or ""):match("^[^~]*"))
    local x
    if animalJob(nJob) then x = c == "g" and animalByGuid(s) or nil else x = c == "p" and fromPeer(s) or nil end   -- never a building's job on an animal, or the reverse
    if not x then return "REFUSED|SET|" .. sFn .. "|no subject " .. tostring(sTarget) end
    -- as the game's screens: asked once, called off only while it exists
    local okJ, bHas = pcall(function() return W.staff:DoesJobTypeExistOnSubject(x, nJob) end)
    if okJ and (bHas and true or false) == (sFn == "RequestJob") then return "OK|SET|" .. sFn .. "|nothing to do" end
    n = 1 t[1] = x
  elseif sKind == "l" then
    local x, nDebt = loanId(sTarget)
    if not x then return "REFUSED|SET|" .. sFn .. "|no running loan " .. tostring(sTarget) end
    -- as the game's screen: a loan is closed once repaid, and repaid while something is due (each game repays at its own pace)
    if sFn ~= "SetLoanRepaymentAmount" and type(nDebt) == "number" and (sFn == "CompletePaidLoan") ~= (nDebt <= 0) then
      if sFn == "RepayLoan" then return "OK|SET|" .. sFn .. "|repaid already" end
      pcall(M.tPrev["money:RepayLoan"], W.money, x)   -- closed at the other player's: what is left here is due now
      x, nDebt = loanId(sTarget)
      if not x or type(nDebt) == "number" and nDebt > 0 then return "REFUSED|SET|" .. sFn .. "|still due" end
    end
    n = 1 t[1] = x
  end
  if a[5] and a[5] ~= "" then for part in (a[5] .. "~"):gmatch("(.-)~") do n = n + 1 t[n] = dec(part) end end
  -- two players who take the same loan at once: it was taken here already
  if sFn == "TakeLoanOffer" and loanId(t[1]) then return "REFUSED|SET|" .. sFn .. "|already running" end
  bApply = true
  local ok, r = pcall(prev, W[sApi], table.unpack(t, 1, n))
  bApply = false
  if not ok then return "ERROR|SET|" .. sFn .. "|" .. tostring(r) end
  return "OK|SET|" .. sFn .. "|" .. tostring(sTarget)
end
-- Loans. Each game works out its own offers (seen 22/12/2026: 4 950 000 here, 4 250 000 there, for the same offer) and pays back at its
-- own pace, so the host sends its offers and its running loans, and the guest follows:
--   LOANS|offer=amount;...|name;name...      every 10 s, and as soon as something changed
local tOdd = {}   -- the guest's loans that differ from the host's: put right when they still do in the next message
MPZ.Coop.H.LOANS = function(a)
  if not MPZ.sCoopPeer or MPZ.bNoSimApply then return "OK|LOANS" end
  local m, tOn, tOdd2 = W.money, {}, {}
  for _, l in pairs(loans()) do tOn[l.sLoanOfferID] = l end
  local tAmount, tHost = {}, {}
  for s, n in (a[2] or ""):gmatch("([^=;]+)=([^;]+)") do tAmount[s] = tonumber(n) end
  for s in (a[3] or ""):gmatch("[^;]+") do tHost[s] = true end
  for _, o in pairs(m:GetLoanOffersList() or {}) do
    local n = tAmount[o.sNameID]
    if n and n > 0 and n ~= o.nTotalLoan and not tOn[o.sNameID] then m:ScenarioOverrideLoanOfferAmount(o.sNameID, n) end
  end
  bApply = true
  local ok, err = pcall(function()
    for s in pairs(tHost) do
      if not tOn[s] and tAmount[s] then
        if tOdd[s] then L("loan " .. s .. " runs in the host's zoo: taken here") m:TakeLoanOffer(s) else tOdd2[s] = true end
      end
    end
    for s, l in pairs(tOn) do
      if not tHost[s] then
        if tOdd[s] then
          L("loan " .. s .. " is over in the host's zoo: closed here")
          if (l.nDebtRemaining or 0) > 0 then m:SetCash(math.max(tonumber(tostring(m:GetCash())) or 0, l.nDebtRemaining * 1.5)) m:RepayLoan(l.nActiveLoanID) end   -- the host's cash comes back within a second
          local x = loanId(s)
          if x then m:CompletePaidLoan(x) end
        else tOdd2[s] = true end
      end
    end
  end)
  bApply = false
  tOdd = tOdd2
  if not ok then return "ERROR|LOANS|" .. tostring(err) end
  return "OK|LOANS"
end
M.LoansFrame = function()
  local r, t = {}, {}
  for _, o in pairs(W.money:GetLoanOffersList() or {}) do r[#r + 1] = o.sNameID .. "=" .. string.format("%.9g", o.nTotalLoan) end
  for _, l in pairs(loans()) do t[#t + 1] = l.sLoanOfferID end
  table.sort(r) table.sort(t)
  return "LOANS|" .. table.concat(r, ";") .. "|" .. table.concat(t, ";")
end
MPZ.nSetGen = (MPZ.nSetGen or 0) + 1
local nGen = MPZ.nSetGen
if not MPZ.sCoopPeer and W.money and W.money.GetLoanOffersList then
  MPZ.tTasks = MPZ.tTasks or {}
  MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
    local tNext, tFull, sLast = 0, 0, ""
    while MPZ.nSetGen == nGen do
      local t = api.time.GetTotalTimeUnscaled()
      if t >= tNext and not MPZ.bFrozen then
        tNext = t + 2
        local ok, s = pcall(M.LoansFrame)
        if ok and (s ~= sLast or t >= tFull) then sLast, tFull = s, t + 10 MPZ.Coop.N.send(s) end
      end
      if api.task.YieldFrame() then return end
    end
  end)
end
M.State = function()
  local off = {}
  for k in pairs(M.tOff) do off[#off + 1] = k end
  return string.format("setsync sent=%d recv=%d notsent=%d off=%s", M.nSent, M.nRecv, M.nNotSent, table.concat(off, ","))
end
M.Uninstall = function()
  MPZ.nSetGen = (MPZ.nSetGen or 0) + 1
  MPZ.Coop.H.LOANS = nil
  for sName, prev in pairs(M.tPrev) do local sApi, sFn = sName:match("([^:]+):(.+)") rawset(W[sApi], sFn, prev) end
  MPZ.Coop.H.SET = nil
end
local n = 0
for _ in pairs(M.tPrev) do n = n + 1 end
return "setsync ready, " .. n .. " functions"
