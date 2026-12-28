-- The host's new animals (births, purchases), made in the guest's game without a load. Idea, search of the genes and part of the code: GMoon777
-- (https://github.com/dkdknight/MPZoo/pull/6).
-- The game has no function that gives an animal its GUID. A guest makes one of the same species and sex at the same place, with the same name and
-- looks: a twin. It goes by the host's GUID in every message (MPZ.GuidOf, used by all the modules). Its genes and its age, which no
-- function of the game sets, are written by the library once it has found the animal by all that is known about it (src/mpzgene.c).
-- Births, deaths and sales stay the host's word. A load makes every twin the host's own animal again: the names below end with the session.
--   TWINQ|guid,guid...                      a guest asks for what it needs to make them
--   TWINA|guid~habitat~gender~adult~species~x,y,z~colour~pattern~name;...|guid,...   those the host's game has in a habitat | those not in one yet
--   GENEQ|guid,...                          a guest asks for the genes of the twins it made
--   GENEA|guid~72 genes~age in seconds~12 more;...
-- A guest that brought animals from the hub has the host make them the same way, instead of handing its whole zoo over:
--   NEWA|number|cash|credits|guid~habitat~...;...   what it spent there, its animals (its own GUIDs)
--   GENEX|guid                              the host could not give one of them its genes: the guest hands its zoo over
--   NEWB|number|guid~guid at the host's;...|how many could not be made      it calls them by the host's from then on; one that failed: its zoo is handed over
if MPZ.Twin and MPZ.Twin.Uninstall then pcall(MPZ.Twin.Uninstall) end
local W = api.world.GetWorldAPIs()
local A = W.animals
local T = { tName = {}, tHere = {}, tTry = {}, tWait = {}, tLook = {}, tJobs = {}, tRec = {}, tDone = {}, tAsked = {}, tMade = {}, tFrom = {}, tLost = {}, tBills = {}, nMade = 0, nWritten = 0, nRead = 0 }
MPZ.Twin = T
MPZ.nTwinGen = (MPZ.nTwinGen or 0) + 1
local nGen = MPZ.nTwinGen
T.nTries = 6
T.nKept, T.tKept = 300, {}   -- (those the host keeps in storage: this player could not place them)
local function L(s) MPZ.log("TWIN " .. tostring(s)) end
local function now() return api.time.GetTotalTimeUnscaled() end
local function guest() return MPZ.sCoopPeer ~= nil end

---------------------------------------------------------------- names
-- the name of an animal between the players: its GUID in the host's game (nil: no such animal)
MPZ.GuidOf = function(e)
  local g = A:EntityIDToAnimalGUID(e)
  if g == nil then return nil end
  g = tostring(g)
  return T.tName[g] or g
end
MPZ.GuidShared = function(g) if g == nil then return nil end g = tostring(g) return T.tName[g] or g end   -- a GUID of this game -> the shared one
MPZ.GuidHere = function(g) return T.tHere[g] or g end                                                    -- the shared one -> this game's
T.Name = function(sHere, sShared) T.tName[sHere], T.tHere[sShared] = sShared, sHere end
T.Count = function() local n = 0 for _ in pairs(T.tName) do n = n + 1 end return n end
local function live()   -- shared GUID -> entity, the living ones of the habitats
  local r = {}
  for _, e in pairs(W.animalsDataHelpers:GetAllAnimalEntities(W.animalsDataHelpers.AnimalListType_Habitat) or {}) do
    if A:IsAlive(e) then local g = MPZ.GuidOf(e) if g and g ~= "" then r[g] = e end end
  end
  return r
end

---------------------------------------------------------------- making one
local function num(v) return string.format("%.9g", type(v) == "number" and v or tonumber(tostring(v)) or 0) end
local function text(s) return (tostring(s or ""):gsub("[|~;,%c]", " ")) end
-- nil: not in a habitat, or still in its crate (only what the game lists right now: asking it about an animal that is gone stops it)
T.Describe = function(e, g)
  local ok, s = pcall(function()
    if not e or not A:IsAlive(e) or A:IsAnimalBoxed(e) or A:IsEscaped(e) then return nil end
    local h = A:GetAssignedHabitatEntityID(e)
    local bIn = false
    for _, x in pairs(h and W.habitat:GetAnimalsInHabitat(h) or {}) do if x == e then bIn = true break end end
    local sKey = bIn and MPZ.SetSync and MPZ.SetSync.Key(h)
    local p = sKey and W.transform:CalculateWorldPosition(A:GetAnimalVisual(e))
    if not p or math.abs(p:GetX()) + math.abs(p:GetZ()) <= 1 then return nil end
    return table.concat({ g, sKey, num(A:GetGender(e)), A:GetAgeStatus(e) == 0 and "0" or "1", tostring(A:GetSpecies(e)), string.format("%.3f,%.3f,%.3f", p:GetX(), p:GetY(), p:GetZ()),
      num(A:GetAppearanceColourValue(e)), num(A:GetAppearancePatternValue(e)), text(A:GetName(e)) }, "~")
  end)
  if not ok then L("animal " .. g:sub(1, 8) .. " not described: " .. tostring(s)) return nil end
  return s
end
-- Called by a handler (it waits for the game). -> its entity, its GUID here; nil and why
T.Make = function(s, bNew)   -- bNew: another player's, it gets a name of this game (the host's)
  local g, sKey, sG, sAdult, sSpecies, sPos, sCol, sPat, sName = s:match("^([%w%-]+)~([^~]+)~(%d+)~([01])~([%w_]+)~([^~]+)~([^~]+)~([^~]+)~([^~]*)$")
  if not g then return nil, "not understood" end
  local h = MPZ.SetSync and MPZ.SetSync.Find(sKey)
  if not h then return nil, "no such habitat here" end
  local bHab = false
  for _, x in pairs(W.habitat:GetHabitats() or {}) do if x == h then bHab = true break end end
  if not bHab then return nil, "that is not a habitat here" end
  local x, y, z = sPos:match("^([^,]+),([^,]+),([^,]+)$")
  x, y, z = tonumber(x), tonumber(y), tonumber(z)
  if not x or not y or not z or not (math.abs(x) < 1e5 and math.abs(y) < 1e5 and math.abs(z) < 1e5) then return nil, "no place" end
  local okS, bLand = pcall(function() return A:GetSpeciesPlacementOptions(sSpecies) end)   -- (a species this game does not know must not reach it)
  if not okS or not bLand then return nil, "species " .. sSpecies .. " not in habitats here" end
  local ok, r = pcall(function()
    return W.facilities:CreateAnimalInHabitatAtTransform(h, math.tointeger(tonumber(sG)), math.tointeger(tonumber(sAdult)), sSpecies,
      require("TransformQ").FromOrPos(require("Quaternion").Identity, require("Vector3"):new(x, y, z)))
  end)
  local e, tok = nil, nil
  if ok and type(r) == "table" then e, tok = r.nEntityID, r.completionToken end
  if not e then return nil, "the game did not make it: " .. tostring(r) end
  local n, bHere = 0, false
  while tok ~= nil and n < 600 and not api.entity.HaveRequestsCompleted(tok) do n = n + 1 coroutine.yield() if MPZ.nTwinGen ~= nGen then return nil, "stopped" end end
  for _ = 1, 120 do
    for _, v in pairs(W.animalsDataHelpers:GetAllAnimalEntities() or {}) do if v == e then bHere = true break end end
    if bHere then break end
    coroutine.yield()
    if MPZ.nTwinGen ~= nGen then return nil, "stopped" end
  end
  if not bHere then return nil, "it never came" end
  local sHere = tostring(A:EntityIDToAnimalGUID(e))
  -- (the game's record keeps the look it chose itself, the library finds the animal by that one)
  pcall(function() T.tLook[sHere] = { A:GetAppearancePatternValue(e), A:GetAppearanceColourValue(e) } end)
  if bNew then g = sHere else T.Name(sHere, g) end
  T.tMade[g] = true
  local fName = MPZ.SetSync.tPrev and MPZ.SetSync.tPrev["animals:SetName"] or A.SetName
  if sName ~= "" then pcall(fName, A, e, sName) end
  local okC, errC = pcall(function() A:SetAppearanceColourValue(e, tonumber(sCol)) A:SetAppearancePatternValue(e, tonumber(sPat)) end)
  if not okC then L("its looks could not be given: " .. tostring(errC)) end
  T.nMade = T.nMade + 1
  return e, sHere
end

-- guest: those of tHost (shared GUIDs) this game does not have -> how many can't be made here (the zoo is asked for as before)
T.Ask = function(tHost, mine)
  local r, nNot = {}, 0
  for g in pairs(tHost) do
    if not mine[g] then
      if (T.tTry[g] or 0) >= T.nTries or T.tKept[g] and now() - T.tKept[g] > T.nKept then nNot = nNot + 1
      elseif #r < 5 then T.tTry[g] = (T.tTry[g] or 0) + 1 r[#r + 1] = g end
    end
  end
  if #r > 0 then MPZ.Coop.N.send("TWINQ|" .. table.concat(r, ",")) end
  return nNot
end
MPZ.Coop.H.TWINQ = function(a)
  if guest() then return "REFUSED|TWINQ|guest" end
  local mine, r, w = live(), {}, {}
  for g in tostring(a[2] or ""):gmatch("[^,]+") do
    if #r + #w >= 5 then break end
    local s = mine[g] and T.Describe(mine[g], g)
    if s then r[#r + 1] = s else w[#w + 1] = text(g) end
  end
  return "TWINA|" .. table.concat(r, ";") .. "|" .. table.concat(w, ",")
end
MPZ.Coop.H.TWINA = function(a)
  if not guest() then return "REFUSED|TWINA|host" end
  if MPZ.Drift and MPZ.Drift.Sharing and MPZ.Drift.Sharing() then return "OK|TWINA|0" end
  local n = 0
  for s in tostring(a[2] or ""):gmatch("[^;]+") do
    local g = s:match("^([^~]+)~")
    if g and not live()[g] then
      local e, sWhy = T.Make(s)
      if MPZ.nTwinGen ~= nGen then return "OK|TWINA|stopped" end
      if e then n = n + 1 T.tTry[g], T.tKept[g] = nil, nil end
      L("animal " .. g:sub(1, 8) .. " of the host's " .. (e and "made here, no load" or "could not be made here: " .. tostring(sWhy)))
    end
  end
  for g in tostring(a[3] or ""):gmatch("[^,]+") do T.tTry[g] = math.max(0, (T.tTry[g] or 1) - 1) T.tKept[g] = T.tKept[g] or now() end   -- (in storage or in a crate there: made once it is out)
  if MPZ.Drift then MPZ.Drift.tMine = nil if MPZ.Drift.tBad then MPZ.Drift.tBad.animals = 0 end end
  return "OK|TWINA|" .. n
end

---------------------------------------------------------------- those a guest brought
-- guest: tGuids, what the game had it place. -> false: not for this way (one is in an exhibit, or not in its habitat): its zoo is handed over
T.Give = function(tGuids, nCash, nCc)
  local mine, r, want = live(), {}, {}
  for _, g in ipairs(tGuids or {}) do
    local s = MPZ.GuidShared(g)
    local d = mine[s] and T.Describe(mine[s], s)
    if not d then L("animal " .. s:sub(1, 8) .. " cannot go to the host by itself") return false end
    r[#r + 1] = d want[s] = true
  end
  if #r == 0 or #r > 60 then return false end
  T.tGive = { want = want, id = string.format("%.0f", now() * 1000), t = now(), n = 0 }
  for i = 1, #r, 5 do
    T.tGive.n = T.tGive.n + 1
    MPZ.Coop.N.send(string.format("NEWA|%s-%d|%.0f|%.0f|%s", T.tGive.id, T.tGive.n, i == 1 and (nCash or 0) or 0, i == 1 and (nCc or 0) or 0, table.concat(r, ";", i, math.min(i + 4, #r))))
  end
  L(#r .. " new animal(s) told to the host, its zoo stays as it is")
  return true
end
-- the host did not make them (or never answered): the zoo of this player goes to everybody, as before
local function giveUp(sWhy)
  local bPaid = T.tGive and T.tGive.bPaid
  T.tGive = nil
  L("the host did not make the new animals (" .. sWhy .. "): this zoo is handed over")
  if MPZ.Link and MPZ.Link.GiveFailed then MPZ.Link.GiveFailed(bPaid) end
end
MPZ.Coop.H.NEWA = function(a)
  if guest() then return "REFUSED|NEWA|guest" end
  local k, id, r, nBad = MPZ.Coop.From(), tostring(a[2]), {}, 0
  local sBill = k .. "/" .. id
  if T.tBills[sBill] then return T.tBills[sBill] end
  T.tBills[sBill] = "OK|NEWA"
  local c, cc = tonumber(a[3]) or 0, tonumber(a[4]) or 0
  -- (below 0: spent; above: it sold animals there)
  if c == c and math.abs(c) < 1e9 and c ~= 0 then pcall(function() W.money:SetCash(W.money:GetCash() + c) end) end
  if cc == cc and math.abs(cc) < 1e7 and cc ~= 0 then pcall(function() W.money:SetConservationCredits(W.money:GetConservationCredits() + cc) end) end
  L(string.format("guest %s brought animals: %.0f cash, %.0f credits", tostring(k), c, cc))
  for s in tostring(a[5] or ""):gmatch("[^;]+") do
    local g = s:match("^([^~]+)~")
    local e, sHere = T.Make(s, true)
    if MPZ.nTwinGen ~= nGen then return "OK|NEWA|stopped" end
    if e then r[#r + 1] = g .. "~" .. sHere T.tFrom[sHere] = k
    else nBad = nBad + 1 L("animal " .. tostring(g):sub(1, 8) .. " of guest " .. tostring(k) .. " could not be made here: " .. tostring(sHere)) end
  end
  local sOut = "NEWB|" .. id .. "|" .. table.concat(r, ";") .. "|" .. nBad
  T.tBills[sBill] = sOut
  return sOut
end
MPZ.Coop.H.NEWB = function(a)
  local G = T.tGive
  if not guest() or not G or tostring(a[2]):match("^(.-)%-%d+$") ~= G.id then return "OK|NEWB|late" end
  G.bPaid, G.t = true, now()
  for x, y in tostring(a[3] or ""):gmatch("([^~;]+)~([^~;]+)") do
    if G.want[x] then T.Name(x, y) G.want[x] = nil L("animal " .. x:sub(1, 8) .. " is " .. y:sub(1, 8) .. " at the host's") end
  end
  if (tonumber(a[4]) or 0) > 0 then giveUp(a[4] .. " not made") return "OK|NEWB|given up" end
  if next(G.want) == nil then
    T.tGive = nil
    L("the host has all the new animals, nobody loaded the zoo")
    if MPZ.Link and MPZ.Link.GiveDone then MPZ.Link.GiveDone() end
  end
  if MPZ.Drift then MPZ.Drift.tMine = nil end
  return "OK|NEWB"
end

---------------------------------------------------------------- genes and age
local tLib = { find = MPZ.N.gene_find, state = MPZ.N.gene_state, text = MPZ.N.gene_text, word = MPZ.N.gene_word, put = MPZ.N.gene_put }
local bLib = tLib.find and tLib.state and tLib.text and tLib.word and tLib.put and true or false
T.Ready = function() return bLib and not MPZ.bNoGenes end
-- 72 digits, zeros for the two dozens the game does not show; nil when it shows something else than expected
local function shown(e)
  local t, r = A:GetGenes(e), {}
  if type(t) ~= "table" then return nil end
  for _, k in ipairs({ "tSize", "tLongevity", "tFertility", "tImmunity" }) do
    local s = ""
    for i = 1, 12 do
      local n = type(t[k]) == "table" and ("ABCD"):find(tostring(t[k][i]), 1, true)
      if not n then return nil end
      s = s .. (n - 1)
    end
    r[#r + 1] = s
  end
  return r[1] .. r[2] .. ("0"):rep(12) .. r[3] .. r[4] .. ("0"):rep(12)
end
T.Shown = shown
local function sameGenes(a, b) return a:sub(1, 24) == b:sub(1, 24) and a:sub(37, 60) == b:sub(37, 60) end
-- (the number itself: the game writes it with 7 digits, and by those its animal is not found)
local function bits(v) return string.format("%08x", (string.unpack("<I4", string.pack("<f", type(v) == "number" and v or tonumber(tostring(v)) or 0)))) end
local function ageOf(e) return (tonumber(tostring(A:GetAge(e))) or 0) * 3600 end
-- what the library looks for. A twin was given its looks after it was made: every other try goes by those shown now
local function described(e, nTry)
  local s, t = shown(e), T.tLook[tostring(A:EntityIDToAnimalGUID(e))]
  if not t or nTry % 2 == 1 then t = { A:GetAppearancePatternValue(e), A:GetAppearanceColourValue(e) } end
  return s and string.format("%08x", e) .. "," .. bits(t[1]) .. "," .. bits(t[2]) .. "," .. s .. ";"
end
local function found()
  local n, t = tLib.text(), {}
  for i = 0, (n - 1) // 8 do t[#t + 1] = string.pack("<i8", tLib.word(i)) end
  return table.concat(t):sub(1, n)
end
local function drop(j) for i, x in ipairs(T.tJobs) do if x == j then table.remove(T.tJobs, i) break end end end
local function again(j, sWhy)
  j.n, j.t = j.n + 1, now() + 5 * (j.n + 1)
  if j.n >= 4 then
    L(j.g:sub(1, 8) .. " given up (" .. j.sKind .. "): " .. sWhy)
    drop(j)
    if j.sKind == "write" then T.Lost(j.g) end
  end
end
-- An animal made here that never got its own genes (a new version of the game may keep them another way): a load puts it right, as before.
-- A guest asks for the host's zoo, once per half hour; one a guest brought is right in that guest's zoo only, which is handed over.
T.Lost = function(g)
  if T.tLost[g] or T.tDone[g] or not live()[g] then return end
  T.tLost[g] = true
  if guest() then
    if MPZ.Drift and MPZ.Drift.Ask and now() - (MPZ.nGenesAsked or -1e9) > 1800 then MPZ.nGenesAsked = now() MPZ.Drift.Ask("animals: the genes of a new one could not be copied") end
  elseif T.tFrom[g] then MPZ.Coop.N.send_to(T.tFrom[g], "GENEX|" .. g) end
end
MPZ.Coop.H.GENEX = function(a)
  if not guest() or T.bHanded or not live()[tostring(a[2])] then return "OK|GENEX" end
  T.bHanded = true
  L("the host could not copy the genes of " .. tostring(a[2]):sub(1, 8) .. ": this zoo is handed over")
  if MPZ.Link and MPZ.Link.GiveFailed then MPZ.Link.GiveFailed(true) end
  return "OK|GENEX"
end
T.Job = function(j)
  for _, x in ipairs(T.tJobs) do if x.g == j.g and x.sKind == j.sKind then return end end
  j.n, j.t = 0, 0
  T.tJobs[#T.tJobs + 1] = j
end
local function record(g, e, r) return g .. "~" .. r.sGenes .. "~" .. string.format("%.1f", ageOf(e)) .. "~" .. r.sTail end
-- one search for up to five animals; its result is used in the frame it is seen in, on the game's own thread
T.Step = function()
  if not T.Ready() then return end
  if T.tRun then
    if tLib.state() == 1 then return end
    local tRun, s, mine, i, sOut = T.tRun, found(), live(), 0, {}
    T.tRun = nil
    for _, nA, nB, sGenes, _, sTwelve in s:gmatch("(%x+),(%d+),(%d+),(%d*),([%d%.%-]+),(%x*);") do
      i = i + 1
      local x = tRun[i]
      local j, e = x.j, mine[x.j.g]
      local sNow = e == x.e and shown(e) or nil
      if not sNow then again(j, "the animal is not here")
      elseif nA == "0" or nB == "0" then again(j, "not found (" .. nA .. " records, " .. nB .. " animals)")
      elseif j.sKind == "read" then
        T.tRec[j.g] = { sGenes = sGenes, sTail = sTwelve:sub(-24) }
        T.nRead = T.nRead + 1
        if j.k then sOut[j.k] = (sOut[j.k] and sOut[j.k] .. ";" or "") .. record(j.g, e, T.tRec[j.g]) end
        drop(j)
      else
        local n = tLib.put(i - 1, j.sGenes, math.floor(j.nAge + (now() - j.t0)), j.sTail, math.floor(ageOf(e)), bits(A:GetAppearancePatternValue(e)) .. bits(A:GetAppearanceColourValue(e)))
        local sAfter = shown(e)
        if n and n > 0 and sAfter and sameGenes(sAfter, j.sGenes) then
          T.nWritten = T.nWritten + 1
          T.tDone[j.g] = true
          T.tLook[tostring(A:EntityIDToAnimalGUID(e))] = nil
          L(j.g:sub(1, 8) .. " has the genes and the age of the host's (" .. n .. ")")
          drop(j)
        else again(j, "written in " .. tostring(n) .. " places, not shown") end
      end
    end
    T.sSearch = tostring(s:match("([%d%.]+,%d+)$"))
    L("search: " .. #tRun .. " animal(s), " .. T.sSearch .. " MB, ms")
    for k, x in pairs(sOut) do MPZ.Coop.N.send_to(k, "GENEA|" .. x) end
    return
  end
  if #T.tJobs == 0 then return end
  local t, mine, tRun, s, tBad = now(), nil, {}, "", {}
  for _, j in ipairs(T.tJobs) do
    if #tRun < 5 and t >= j.t then
      mine = mine or live()
      local e = mine[j.g]
      local ok, d = pcall(described, e or 0, j.n)
      if e and ok and d then tRun[#tRun + 1] = { j = j, e = e } s = s .. d else tBad[#tBad + 1] = j end
    end
  end
  for _, j in ipairs(tBad) do again(j, "the animal is not here, or shows no genes") end
  if #tRun > 0 then if tLib.find(s) == 1 then T.tRun = tRun else for _, x in ipairs(tRun) do again(x.j, "no search now") end end end
end
MPZ.Coop.H.GENEQ = function(a)
  if not T.Ready() then return "OK|GENEQ|0" end
  local mine, r, k = live(), {}, MPZ.Coop.From()
  for g in tostring(a[2] or ""):gmatch("[^,]+") do
    if mine[g] and #r < 5 and (not T.tMade[g] or T.tDone[g]) then   -- (one made here that still lacks its own: asked again later)
      if T.tRec[g] then r[#r + 1] = record(g, mine[g], T.tRec[g]) else T.Job({ g = g, sKind = "read", k = k }) end
    end
  end
  if #r > 0 then return "GENEA|" .. table.concat(r, ";") end
  return "OK|GENEQ|0"
end
MPZ.Coop.H.GENEA = function(a)
  if not T.Ready() then return "OK|GENEA|0" end
  local k = MPZ.Coop.From()
  local n = 0
  for s in tostring(a[2] or ""):gmatch("[^;]+") do
    local g, sGenes, sAge, sTail = s:match("^([^~]+)~([0-3]+)~([%d%.]+)~(%x+)$")
    local nAge = tonumber(sAge)
    -- (only a twin made here is ever changed)
    if g and T.tMade[g] and (guest() or T.tFrom[g] == k) and #sGenes == 72 and #sTail == 24 and nAge and nAge < 1e7 and not T.tDone[g] then
      T.Job({ g = g, sKind = "write", sGenes = sGenes, nAge = nAge, t0 = now(), sTail = sTail:lower() })
      n = n + 1
    end
  end
  return "OK|GENEA|" .. n
end
-- asks for those the animals made here still lack: a guest its host, the host the guest that brought them
T.AskGenes = function()
  local mine, r, kTo = live(), {}, nil
  for g in pairs(T.tMade) do
    if #r < 5 and mine[g] and (guest() or T.tFrom[g] and (not kTo or kTo == T.tFrom[g])) and not T.tDone[g] and (T.tAsked[g] or 0) < 12 then
      local bJob = false
      for _, j in ipairs(T.tJobs) do if j.g == g then bJob = true end end
      if not bJob and (T.tAsked[g] or 0) == 11 then T.Lost(g) end
      if not bJob then T.tAsked[g] = (T.tAsked[g] or 0) + 1 r[#r + 1] = g kTo = T.tFrom[g] end
    end
  end
  if #r > 0 then if guest() then MPZ.Coop.N.send("GENEQ|" .. table.concat(r, ",")) else MPZ.Coop.N.send_to(kTo, "GENEQ|" .. table.concat(r, ",")) end end
end
T.State = function() return string.format("twins=%d made=%d read=%d written=%d jobs=%d search=%s", T.Count(), T.nMade, T.nRead, T.nWritten, #T.tJobs, tostring(T.sSearch)) end
MPZ.tTasks[#MPZ.tTasks + 1] = api.task.Spawn(function()
  local tAsk = now() + 10
  while MPZ.nTwinGen == nGen do
    if not MPZ.bFrozen and not (MPZ.Link and MPZ.Link.bHold) then
      local ok, err = pcall(T.Step)
      if not ok and err ~= T.sErr then T.sErr = err T.tRun = nil L("error " .. tostring(err)) end
      if now() >= tAsk then tAsk = now() + 10 if next(T.tMade) then pcall(T.AskGenes) end end
      if T.tGive and now() - T.tGive.t > 60 then giveUp("no answer") end
    end
    if api.task.YieldFrame() then return end
  end
end)
T.Uninstall = function()
  MPZ.nTwinGen = MPZ.nTwinGen + 1
  if MPZ.Coop and MPZ.Coop.H then for _, k in ipairs({ "TWINQ", "TWINA", "GENEQ", "GENEA", "NEWA", "NEWB", "GENEX" }) do MPZ.Coop.H[k] = nil end end
end
return "twin ready, genes " .. (bLib and "yes" or "no")
