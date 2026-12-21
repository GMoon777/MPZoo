-- "Report a problem", from the button of the session panel or from the launcher (file report.ask): every player's log ends
-- up in this PC's report folder, then the launcher makes one file of it and sends it.
-- Each game cleans its own log before it leaves the PC (mpz_report in mpzoo.c: no address, Steam ID, account name or chat).
-- A guest talks to the host only, so the host gathers for it. The other players are told, and a player may keep its log:
-- reportshare = false in config.lua.
-- Messages: REPORT|ASK|id (a guest asks the host), REPORT|BUSY|id, REPORT|WANT|id|who (the host asks a guest for its log),
--   REPORT|NO|id (that player keeps it), REPORT|END|id|bytes (its log was sent just before), REPORT|NEXT|id|name (the host
--   passes on that player's log, which follows), REPORT|DONE|id|name~state;... (the host passed on everything),
--   REPORT|WAIT|id (the host still gathers).
local global = _G
local api, pcall, tostring, tonumber, pairs, ipairs, string, table = global.api, global.pcall, global.tostring, global.tonumber,
  global.pairs, global.ipairs, global.string, global.table
local MPZ = global.MPZ
local N = MPZ.N
local R = MPZ.Report or {}
MPZ.Report = R
R.nWait = 45          -- seconds without news from the players still expected
R.nLong = 120         -- and at most this long in all
R.nEvery = 60         -- the host does not gather for guests more often than this
local function L(s) MPZ.log("REPORT " .. tostring(s)) end
local function T(fr, en) return MPZ.Menu.T(fr, en) end
local function now() return api.time.GetTotalTimeUnscaled() end
local function link() return MPZ.Link end
local function cfg() return MPZ.Menu.Config() end
local function clean(s) return (tostring(s or ""):gsub("[|~;%c]", " "):sub(1, 40)) end
local function say(sFr, sEn) if MPZ.Lobby and MPZ.Lobby.Announce then pcall(MPZ.Lobby.Announce, sFr, sEn, true) end end
local function shares() return cfg().reportshare ~= false end
local function nameOf(k) local p = MPZ.Lobby and MPZ.Lobby.tPeers and MPZ.Lobby.tPeers[k] return p and p.sName or ("guest " .. tostring(k)) end
local function myName() return MPZ.Lobby and MPZ.Lobby.Name and MPZ.Lobby.Name() or "player" end
-- what must not be in this game's log when it leaves: an address given by name, the password
local function hide()
  local K = link()
  for _, s in ipairs({ K.sPeer or "", K.sPassword or "", cfg().password or "", cfg().last or "" }) do
    s = tostring(s):gsub("^steam:", ""):gsub(":%d+$", "")
    if #s >= 4 and not s:find("^%d+%.%d+%.%d+%.%d+$") and not s:find("^%d+$") then N.report(8, s) end
  end
end

-- players.txt, written last: the launcher takes the report when it appears. One line per player: file|name|state
local function finish()
  local q = R.q
  R.q = nil
  local t = { "id|" .. q.id, "me|" .. clean(myName()) .. "|" .. (link().sRole or "alone"), "phase|" .. tostring(MPZ.Lobby and MPZ.Lobby.sPhase) }
  for _, e in ipairs(q.tList) do t[#t + 1] = (e.nFile and ("player_" .. e.nFile .. ".log") or "-") .. "|" .. clean(e.sName) .. "|" .. e.sState end
  local ok, r = pcall(N.report, 5, table.concat(t, "\n") .. "\n")
  L("ready: " .. table.concat(t, " ; ") .. " -> " .. tostring(ok and r))
  R.sState = "ready"
  R.tReady = now()
  say("Le rapport est prêt : le launcher MPZoo ouvre la fenêtre d'envoi (lancez MPZoo.exe s'il est fermé).",
    "The report is ready: the MPZoo launcher opens the window to send it (start MPZoo.exe if it is closed).")
end
-- the host has everything it could get for a guest: passes it on, one log after the other (called until it is done)
local function passOn()
  local q = R.q
  local K, g = link(), q.nFor
  if not q.tGive then
    hide()
    q.tGive = { { sName = myName(), nFile = 0, sState = shares() and "ok" or "kept" } }
    for _, e in ipairs(q.tList) do q.tGive[#q.tGive + 1] = e end
    q.nGive = 0
  end
  if N.report(7, g) == 1 then return end   -- one is on its way
  q.nGive = q.nGive + 1
  local e = q.tGive[q.nGive]
  if e then
    if e.nFile and e.sState == "ok" then
      K.SendTo(g, "REPORT|NEXT|" .. q.id .. "|" .. clean(e.sName))
      if (N.report(4, g, e.nFile, "REPORT|END|" .. q.id) or -1) < 0 then e.sState = "unreadable" K.SendTo(g, "REPORT|END|" .. q.id .. "|-1") end
    end
    return
  end
  R.q = nil
  N.report(1, 1)
  local t = {}
  for i, x in ipairs(q.tGive) do t[i] = clean(x.sName) .. "~" .. x.sState end
  K.SendTo(g, "REPORT|DONE|" .. q.id .. "|" .. table.concat(t, ";"))
  L("passed on to " .. nameOf(g) .. ": " .. table.concat(t, " "))
end
-- asks every guest (but nFor) for its log
local function askGuests(q)
  local K = link()
  for _, k in ipairs(K.Guests()) do
    if k ~= q.nFor then
      local n = #q.tList + 1 + (q.nFor and 8 or 0)   -- 9 to 16: gathered for a guest, never mixed with this player's own report
      q.tList[#q.tList + 1] = { k = k, sName = nameOf(k), nFile = n, sState = "no answer", bWait = true }
      N.report(2, k, n)
      K.SendTo(k, "REPORT|WANT|" .. q.id .. "|" .. clean(q.sWho))
    end
  end
end
local function newId() R.nSeq = (R.nSeq or 0) + 1 return string.format("%d-%d", global.math.floor(now()), R.nSeq) end

-- this player reports a problem
R.Start = function(sFrom)
  if not N.report then return "no library" end
  if R.q then
    if not R.q.nFor then return "already gathering" end
    R.bAgain = true   -- the host is gathering for a guest: its own report comes right after
    return "queued"
  end
  local K = link()
  R.sState = "gathering"
  R.q = { id = newId(), tList = {}, t0 = now(), tLast = now(), sWho = myName() }
  N.report(1)
  L("asked by " .. tostring(sFrom) .. ", role " .. tostring(K.sRole))
  if K.sRole == "host" and #K.Guests() > 0 then
    say("Rapport de problème : je rassemble les journaux de tous les joueurs…", "Problem report: gathering every player's log…")
    askGuests(R.q)
  elseif K.sRole == "guest" and K.bUp then
    say("Rapport de problème : je rassemble les journaux de tous les joueurs…", "Problem report: gathering every player's log…")
    R.q.bRemote = true   -- the host gathers
    N.send("REPORT|ASK|" .. R.q.id)
  end
  return "gathering"
end

R.OnFrame = function(a, k)
  local K, c, id, q = link(), a[2], a[3], R.q
  if K.sRole == "host" then
    if c == "ASK" then
      if q or (R.tServed and now() - R.tServed < R.nEvery) then K.SendTo(k, "REPORT|BUSY|" .. clean(id)) return end
      R.tServed = now()
      N.report(1, 1)
      R.q = { id = clean(id), nFor = k, tList = {}, t0 = now(), tLast = now(), sWho = nameOf(k) }
      L("asked by guest " .. k)
      say(nameOf(k) .. " prépare un rapport de problème : le journal du mod de chaque joueur y est joint (sans adresse ni discussion).",
        nameOf(k) .. " is preparing a problem report: every player's mod log goes with it (no address, no chat).")
      askGuests(R.q)
    elseif q and id == q.id and (c == "END" or c == "NO") then
      for _, e in ipairs(q.tList) do
        if e.k == k and e.bWait then
          local n = N.report(3, k)
          e.bWait = false
          if c == "NO" then e.sState, e.nFile = "kept", nil
          elseif not n or n <= 0 then e.sState, e.nFile = "unreadable", nil
          else e.sState = "ok" end
          q.tLast = now()
        end
      end
    end
  elseif K.sRole == "guest" then
    if c == "WANT" then
      if not shares() then N.send("REPORT|NO|" .. clean(id)) return end
      hide()
      say(clean(a[4]) .. " prépare un rapport de problème : votre journal du mod y est joint (sans adresse ni discussion).",
        clean(a[4]) .. " is preparing a problem report: your mod log goes with it (no address, no chat).")
      local n = N.report(4, 1, 0, "REPORT|END|" .. clean(id))
      if (n or -1) < 0 then N.send("REPORT|END|" .. clean(id) .. "|-1") end
      L("this log sent to the host, " .. tostring(n) .. " bytes")
    elseif q and q.bRemote and id == q.id then
      q.tLast = now()
      if c == "NEXT" then
        local n = #q.tList + 1
        if n > 8 then return end
        q.tList[n] = { sName = clean(a[4]), nFile = n, sState = "no answer" }
        N.report(2, 1, n)
      elseif c == "END" then
        local e, n = q.tList[#q.tList], N.report(3, 1)
        if e then if n and n > 0 then e.sState = "ok" else e.sState, e.nFile = "unreadable", nil end end
      elseif c == "DONE" then
        -- the players whose log did not come
        for x in (tostring(a[4] or "") .. ";"):gmatch("([^;]*);") do
          local sName, sState = x:match("^(.-)~(.+)$")
          local bHave = sState == "unreadable"   -- said already, by its END
          for _, e in ipairs(q.tList) do if e.sName == sName and e.sState == sState then bHave = bHave and "yes" end end
          if sName and sState ~= "ok" and bHave ~= "yes" then q.tList[#q.tList + 1] = { sName = clean(sName), sState = clean(sState) } end
        end
        finish()
      elseif c == "BUSY" then
        q.tList[#q.tList + 1] = { sName = "host", sState = "busy with another report" }
        finish()
      end
    end
  end
end

R.Tick = function()
  R.nTick = (R.nTick or 0) + 1
  if R.nTick % 30 ~= 0 or not N.report then return end
  if N.report(6) == 1 then L("the launcher asks for a report -> " .. tostring(R.Start("launcher"))) end
  local q, K = R.q, link()
  if not q then
    if R.bAgain then R.bAgain = false R.Start("queue") end
    return
  end
  local bLeft = false
  for _, e in ipairs(q.tList) do
    if e.bWait and not (K.tPeers and K.tPeers[e.k]) then e.bWait = false e.sState, e.nFile = "left", nil pcall(N.report, 3, e.k) q.tLast = now() end
    if e.bWait then bLeft = true end
  end
  if q.bRemote and K.bUp and now() - q.tLast <= R.nWait + 15 then return end   -- the host waits nWait itself
  if q.bRemote then q.tList[#q.tList + 1] = { sName = "host", sState = K.bUp and "no answer" or "connection lost" } pcall(N.report, 3, 1) finish() return end
  if q.nFor and not K.tPeers[q.nFor] then L("the guest that asked left") R.q = nil N.report(1, 1) return end
  if q.nFor and now() - (q.tTold or q.t0) > 10 then q.tTold = now() K.SendTo(q.nFor, "REPORT|WAIT|" .. q.id) end
  if bLeft and now() - q.tLast <= R.nWait and now() - q.t0 <= R.nLong then return end
  for _, e in ipairs(q.tList) do if e.bWait then e.bWait = false e.nFile = nil pcall(N.report, 3, e.k) end end
  if q.nFor then passOn() else finish() end
end
return "report ready"
