-- Game-level link between the games. Loaded once by boot.lua; it survives the loading of a zoo.
-- The host has up to 8 guests (slots 1..8 of the library); a guest has one peer, its host, in slot 1. Every guest talks to
-- the host only: the host answers the one that acted and passes its actions on to the others (coop.lua).
--   * owns the connection (host listens, guest connects and reconnects);
--   * starts the session modules (session.lua) when a zoo is loaded, stops them before the zoo is unloaded;
--   * full synchronisation: the host saves its zoo to a file with the game's own function, sends the file, the guest
--     loads it. Used when a guest joins (even from the main menu), when either side comes back from another world,
--     and on demand (MPZ.Link.Resync()). After it both games hold the same zoo, with the same entity ids.
-- The host only listens to a guest that said HELLO with the same version of the mod and the same password, and only such
-- guests receive anything (the library's "admitted" peers). A full synchronisation goes to every guest at once, so that all
-- the games hold the host's ids again.
-- Messages: HELLO|version|password|size of the game's executable, RESYNC|BEGIN|game mode, FILE|BEGIN|size, <file frames>, FILE|END|size|sent, RESYNC|DONE, RESYNC|FAILED|why,
--           RESYNC|ASK (guest asks for a full synchronisation), BYE|why, KA (sign of life, every 5 s).
-- A link that stays silent for 45 s is closed (cable pulled, game frozen): the guest then tries again, the host listens again.
local global = _G
local api, pcall, tostring, tonumber, coroutine, table, string = global.api, global.pcall, global.tostring, global.tonumber, global.coroutine, global.table, global.string
local MPZ = global.MPZ
local N = MPZ.N
if MPZ.Link and MPZ.Link.nGen then MPZ.Link.nGen = MPZ.Link.nGen + 1 end
local M = { nGen = MPZ.Link and MPZ.Link.nGen or 1, sRole = MPZ.Link and MPZ.Link.sRole, sPeer = MPZ.Link and MPZ.Link.sPeer, nPort = MPZ.Link and MPZ.Link.nPort or 47800,
  bUp = MPZ.Link and MPZ.Link.bUp or false, sState = "idle", tBuf = {}, nSyncs = 0, tReady = nil, tRetry = 0, bPeerHello = MPZ.Link and MPZ.Link.bPeerHello or false,
  tPeers = MPZ.Link and MPZ.Link.tPeers or {} }   -- tPeers[slot] = { bHello, tLastRx }
MPZ.Link = M
local sFileVfs = "/run/MPZoo/sync.bin"
local function sFileOs() return MPZ.sGame .. "MPZoo\\sync.bin" end
local function L(s) MPZ.log("LINK " .. tostring(s)) end
local function now() return api.time.GetTotalTimeUnscaled() end
local function lsm() return api.game.GetEnvironment():RequireInterface("Interfaces.IParkLoadSaveManager") end
local tStream = { ANIM = true, APOS = true, SIM = true, RATING = true, OK = true, REFUSED = true, ERROR = true, PONG = true, PING = true }

-- true when a zoo is loaded, active and no load is pending
local function worldReady()
  local ok, r = pcall(function()
    if api.world.GetActive() ~= "sandbox" then return false end
    if lsm():HasPendingParkLoad() then return false end
    local W = api.world.GetWorldAPIs()
    return W ~= nil and W.park ~= nil and W.placement ~= nil and W.park:GetParkName() ~= nil
  end)
  return ok and r == true
end
M.WorldReady = worldReady
-- The planet hub (animal market, storage, research, conservation...) is shown with the zoo kept loaded in the background:
-- that is not the main menu, the game goes on when the player comes back.
-- Never asked during a world change, nor once the player asked for the main menu: the zoo's world is being unloaded then,
-- and asking about it crashed the game (21/12/2026).
M.InHub = function()
  if MPZ.bLeavingZoo or MPZ.bQuitToMenu then return false end
  local ok, r = pcall(function()
    if api.world.GetActive() == "sandbox" then return false end
    if api.game.IsInWorldSwitch and api.game.IsInWorldSwitch() then return false end
    return api.world.IsLoaded("sandbox") == true
  end)
  return ok and r == true
end

---------------------------------------------------------------- session modules
M.StopSession = function(sWhy)
  if not MPZ.bSession then return end
  L("session stop (" .. tostring(sWhy) .. ")")
  MPZ.bSession = false
  if MPZ.SessionStop then local ok, err = pcall(MPZ.SessionStop) if not ok then L("session stop error " .. tostring(err)) end end
end
local function startSession()
  MPZ.sCoopPeer = M.sRole == "guest" and M.sPeer or nil
  local ok, r = pcall(global.dofile, MPZ.sBase .. "session.lua")
  L("session start -> " .. tostring(ok) .. " " .. tostring(r))
  MPZ.bSession = ok
  return ok
end
-- every world change goes through api.game.RequestTransition: the session is stopped first, because its modules hold
-- objects of the world that is about to be unloaded (a module left running crashed the game on 21/12/2026)
if not MPZ.fnRequestTransition then
  MPZ.fnRequestTransition = api.game.RequestTransition
  global.rawset(api.game, "RequestTransition", function(...)
    MPZ.log("LINK world transition requested: " .. tostring((...)))
    MPZ.bLeavingZoo = true
    if MPZ.Link then
      pcall(MPZ.Link.StopSession, "world transition")
      MPZ.Link.tReady = nil
      if MPZ.Link.sState ~= "loading" then MPZ.Link.bAsked = false end   -- back in a zoo later: ask the host for the current one
    end
    return MPZ.fnRequestTransition(...)
  end)
end
-- The pause menu's "return to the main menu" shows the menu with the zoo kept loaded behind it, as the hub does. Every way
-- back to the main menu (pause menu, end of a scenario, franchise errors...) first calls the game's
-- IBackgroundWorldDataManager:SetupHUDForReturnToStartScreen, the hub never does: watched on that object (it lives as long
-- as the game; a module of the zoo's own would be loaded again with every zoo).
M.WatchQuit = function()
  local ok, bw = pcall(function() return api.game.GetEnvironment():RequireInterface("Interfaces.IBackgroundWorldDataManager") end)
  if not ok or global.type(bw) ~= "table" or (MPZ.fnQuitSeen and global.rawget(bw, "SetupHUDForReturnToStartScreen") == MPZ.fnQuitSeen) then return end
  local fnOrig = bw.SetupHUDForReturnToStartScreen
  if global.type(fnOrig) ~= "function" then return end
  MPZ.fnQuitSeen = function(...)
    MPZ.log("LINK quit to the main menu")
    MPZ.bQuitToMenu = true
    if MPZ.Link then pcall(MPZ.Link.StopSession, "quit to the main menu") MPZ.Link.tReady = nil MPZ.Link.bAsked = false end
    return fnOrig(...)
  end
  global.rawset(bw, "SetupHUDForReturnToStartScreen", MPZ.fnQuitSeen)
end
-- the direct return to the main menu (RequestReturnToStart): the session stops before the zoo is unloaded
if not MPZ.fnRequestReturnToStart and api.game.RequestReturnToStart then
  MPZ.fnRequestReturnToStart = api.game.RequestReturnToStart
  global.rawset(api.game, "RequestReturnToStart", function(...)
    MPZ.log("LINK return to the main menu requested")
    MPZ.bLeavingZoo = true
    if MPZ.Link then pcall(MPZ.Link.StopSession, "return to the main menu") MPZ.Link.tReady = nil MPZ.Link.bAsked = false end
    return MPZ.fnRequestReturnToStart(...)
  end)
end

---------------------------------------------------------------- frames
local function readFrame(n)
  local t = {}
  for i = 0, (n - 1) // 8 do t[#t + 1] = string.pack("<i8", N.word(i)) end
  return table.concat(t):sub(1, n)
end
local function split(s) local a = {} for part in (s .. "|"):gmatch("(.-)|") do a[#a + 1] = part end return a end
local function send(s, sShown) local r = N.send(s) if s:sub(1, 5) ~= "FILE|" then L("send " .. (sShown or s) .. " -> " .. tostring(r)) end return r end
local function sendTo(k, s, sShown) local r = N.send_to(k, s) if s:sub(1, 5) ~= "FILE|" then L("send to " .. k .. " " .. (sShown or s) .. " -> " .. tostring(r)) end return r end
M.SendTo = sendTo
-- the host's guests that said a valid HELLO, in slot order
M.Guests = function() local t = {} for k = 1, 8 do local p = M.tPeers[k] if p and p.bHello then t[#t + 1] = k end end return t end
local function updateUp()
  local nHello, nAny = 0, 0
  for _, p in global.pairs(M.tPeers) do nAny = nAny + 1 if p.bHello then nHello = nHello + 1 end end
  if M.sRole == "host" then M.bUp, M.bPeerHello = nHello > 0, nHello > 0 else M.bUp = nAny > 0 end
end
local function pass(s) return (tostring(s or ""):gsub("[|%c]", "_")) end   -- the password as it travels: one field of a frame

---------------------------------------------------------------- full synchronisation, host side
-- While the guests load the host's zoo, the game is paused for everyone (the host's pause goes to the guests as SPEED); it
-- goes on, at the speed it had, once the last one is ready. A guest never holds the others up: one that crashes or loses
-- its connection is no longer waited for, one that takes longer than nWaitMax seconds is let go (it can come back), and the
-- host can stop waiting at any time (M.StopWaiting).
M.nWaitMax = 180
local function mainHud()
  local ok, h = pcall(function() return api.world.GetScript(api.world.GetActive()):GetHUD() end)
  return ok and global.type(h) == "table" and h.ChangeSimulationSpeedSettings and h or nil
end
M.PauseForSync = function()
  if M.tSpeedBefore then return end
  local h = mainHud()
  if not h then return end
  M.tSpeedBefore = { bPaused = h.bPaused and true or false, nIndex = h.nTimeScaleIndex }
  M.bSpeedOwn = true
  local ok, err = pcall(h.ChangeSimulationSpeedSettings, h, true, h.nTimeScaleIndex)
  M.bSpeedOwn = false
  L("game paused for the synchronisation -> " .. tostring(ok) .. (ok and "" or (" " .. tostring(err))))
end
M.ResumeAfterSync = function()
  local t = M.tSpeedBefore
  M.tSpeedBefore = nil
  if not t then return end
  local h = mainHud()
  if not h then return end
  M.bSpeedOwn = true
  local ok, err = pcall(h.ChangeSimulationSpeedSettings, h, t.bPaused, t.nIndex)
  M.bSpeedOwn = false
  L("game goes on (paused=" .. tostring(t.bPaused) .. ", speed " .. tostring(t.nIndex) .. ") -> " .. tostring(ok) .. (ok and "" or (" " .. tostring(err))))
end
-- who is still loading, for the players (lobby.lua shows it and tells the guests)
local function sayWait(bDone)
  if MPZ.Lobby and MPZ.Lobby.OnWait then
    local tLeft = {} for k in global.pairs(M.tWait or {}) do tLeft[#tLeft + 1] = k end
    global.table.sort(tLeft)
    pcall(MPZ.Lobby.OnWait, tLeft, M.nWaitTotal or #tLeft, bDone)
  end
end
local function syncOver(sWhy)
  M.tWait = nil
  M.sState = "idle" M.bHostSyncing = false
  L("synchronisation over: " .. tostring(sWhy))
  M.ResumeAfterSync()
  sayWait(true)
end
M.StopWaiting = function(sWhy)
  if not M.tWait then return 0 end
  local n = 0
  for k in global.pairs(M.tWait) do n = n + 1 sendTo(k, "BYE|too slow") pcall(N.drop, k) end
  L("stopped waiting for " .. n .. " guest(s): " .. tostring(sWhy))
  M.Events()
  if M.tWait and global.next(M.tWait) == nil then syncOver("no guest left to wait for") end
  return n
end
local function hostSync()
  M.sState = "saving"
  M.bHostSyncing = true
  M.PauseForSync()
  send("RESYNC|BEGIN|" .. tostring(M.GameMode() or ""))   -- the zoo's game mode (Sandbox, Challenge...): the guest's game loads it in the same one
  N.mkdir(MPZ.sGame .. "MPZoo")
  local t0 = now()
  local okS, bOk, sErr = pcall(function() return lsm():SaveParkToFile(sFileVfs) end)   -- yields until the file is written
  local nSize = N.fsize(sFileOs())
  L(string.format("zoo saved -> %s %s %s, %s bytes, %.2f s", tostring(okS), tostring(bOk), tostring(sErr), tostring(nSize), now() - t0))
  if not okS or nSize <= 0 then send("RESYNC|FAILED|host could not save") syncOver("the host could not save") return end
  -- from here every entity of this zoo has the same id in the file: restart the modules so that they forget their id tables
  if MPZ.bSession and not MPZ.bNoRebase then M.StopSession("resync") startSession() end
  M.sState = "sending"
  local n = N.file_send(sFileOs())
  if n < 0 then L("file_send failed") send("RESYNC|FAILED|host could not send") syncOver("the host could not send") return end
  M.tWait = {}   -- the guests that must load it before the game goes on
  for _, k in global.ipairs(M.Guests()) do M.tWait[k] = true end
  M.nWaitTotal = #M.Guests()
  sayWait(false)
  while N.file_progress() > 0 do coroutine.yield() end   -- the session's own polling pushes the file
  M.sState = "waiting for guest"
  M.tWaitStart = now()
  if global.next(M.tWait) == nil then syncOver("every guest left meanwhile") end
  L("file sent, " .. tostring(n) .. " bytes, to " .. #M.Guests() .. " guest(s)")
end
-- host: answers a HELLO or a RESYNC|ASK
M.HostSyncSoon = function() if M.sRole == "host" then M.bWantSync = true end end
M.Resync = function()
  if M.sRole == "host" then M.bWantSync = true return "queued"
  elseif M.sRole == "guest" then return "asked " .. tostring(send("RESYNC|ASK")) end
  return "no link"
end

---------------------------------------------------------------- full synchronisation, guest side
-- the game mode of the zoo being played (Sandbox, Challenge, ...), nil when unknown
M.GameMode = function()
  local ok, s = pcall(function()
    local w = api.world.GetScript(api.world.GetActive())
    local sm = w and w.tEnvironment and w.tEnvironment:RequireInterface("Interfaces.IScenarioManager")
    return sm and sm:GetGameMode()
  end)
  return ok and s or nil
end
local function guestBegin()
  L("resync begins")
  M.bHold = true
  M.tBuf = {}
  M.sState = "receiving"
  M.StopSession("resync")
end
local function guestLoad()
  local nGot = N.file_done()
  if nGot ~= M.nFileSize then L("file incomplete " .. tostring(nGot) .. " / " .. tostring(M.nFileSize)) send("RESYNC|FAILED|file incomplete") M.sState = "idle" M.bHold = false return end
  M.sState = "loading"
  M.tReady = nil
  M.tLoadStart = now()
  if M.sHostMode then   -- the same game mode as the host's zoo
    local okM, err = pcall(function() api.game.GetEnvironment():RequireInterface("Interfaces.INextWorldDataManager"):SetGameMode(M.sHostMode) end)
    L("game mode " .. M.sHostMode .. " -> " .. tostring(okM) .. (okM and "" or (" " .. tostring(err))))
  end
  local ok, a, b = pcall(function() return lsm():RequestLoadParkFromFile(sFileVfs) end)
  L("load requested -> " .. tostring(ok) .. " " .. tostring(a) .. " " .. tostring(b))
  if not ok or a ~= true then send("RESYNC|FAILED|guest could not load: " .. tostring(ok and b or a)) M.sState = "idle" M.bHold = false return end
end
-- the host's guest in slot k answered the synchronisation (DONE, FAILED, or left): the game goes on once every guest did
local function syncAnswered(k)
  if not M.tWait or not M.tWait[k] then return end
  M.tWait[k] = nil
  if global.next(M.tWait) == nil and M.sState == "waiting for guest" then M.nSyncs = M.nSyncs + 1 syncOver("every guest loaded the zoo")
  else
    -- this guest is ready but others are still loading: its game waits paused with the host's
    local h = M.tSpeedBefore and mainHud()
    if h and M.tPeers[k] then sendTo(k, "SPEED|1|" .. tostring(h.nTimeScaleIndex)) end
    sayWait(false)
  end
end
-- a frame that arrives while no session is running, or during a synchronisation; k: the slot of its sender
local function onFrame(s, k)
  local a = split(s)
  local c = a[1]
  k = k or 1
  local p = M.tPeers[k]
  if M.sRole == "host" and not (p and p.bHello) and c ~= "HELLO" then return end   -- nothing is listened to before a valid HELLO
  if c == "HELLO" then
    L("recv HELLO|" .. tostring(a[2]) .. " from " .. k)
    if M.sRole ~= "host" then return end
    local function refuse(sWhy, sErr) sendTo(k, "BYE|" .. sWhy) M.sLastError = sErr pcall(N.drop, k) end
    if a[2] ~= tostring(MPZ.sVersion) then refuse("version " .. tostring(MPZ.sVersion) .. " here, " .. tostring(a[2]) .. " there", "version mismatch: " .. tostring(a[2])) return end
    if (a[3] or "") ~= pass(M.sPassword) then refuse("wrong password", "a guest gave a wrong password") return end
    if MPZ.Lobby and MPZ.Lobby.Full and MPZ.Lobby.Full() then refuse("full", "a guest found the game full") return end
    M.tPeers[k] = M.tPeers[k] or {}
    M.tPeers[k].bHello = true
    N.admit(k, 1)
    updateUp()
    -- the size of the game's executable stands for the game's version: a zoo saved by one version may not load in another
    local sMine = tostring(N.fsize(MPZ.sGame .. "PlanetZoo2.exe"))
    if a[4] and a[4] ~= sMine then L("game versions differ: executable of " .. sMine .. " bytes here, " .. tostring(a[4]) .. " bytes for guest " .. k) end
    if MPZ.Lobby and MPZ.Lobby.OnPeer then pcall(MPZ.Lobby.OnPeer, k, true) end
    M.bWantSync = true
  elseif c == "KA" then return
  elseif c == "LOBBY" or c == "CHAT" then
    if MPZ.Lobby and MPZ.Lobby.OnFrame then local ok, err = pcall(MPZ.Lobby.OnFrame, a, k) if not ok then L("lobby frame error " .. tostring(err)) end end
  elseif c == "BYE" then L("recv " .. s) M.sLastError = a[2]
  elseif c == "RESYNC" then
    L("recv " .. s)
    if a[2] == "BEGIN" and M.sRole == "guest" then M.sHostMode = (a[3] or ""):match("^%a+$") guestBegin()
    elseif a[2] == "ASK" and M.sRole == "host" then M.bWantSync = true
    elseif a[2] == "DONE" and M.sRole == "host" then syncAnswered(k)
    elseif a[2] == "FAILED" and M.sRole == "host" then M.sLastError = a[3] syncAnswered(k)
    elseif a[2] == "FAILED" then M.sState = "idle" M.bHold = false M.sLastError = a[3] end
  elseif c == "FILE" then
    L("recv " .. s)
    if a[2] == "BEGIN" then
      M.nFileSize = tonumber(a[3])
      N.mkdir(MPZ.sGame .. "MPZoo")
      L("receiving into " .. sFileOs() .. " -> " .. tostring(N.file_recv(sFileOs())))
    elseif a[2] == "END" and M.sState == "receiving" then guestLoad() end
  elseif tStream[c] then return   -- streams and answers of the old session: nothing to keep
  elseif M.bHold then M.tBuf[#M.tBuf + 1] = s   -- an action of the host made after its save: replayed after the load
  end
end
M.OnFrame = onFrame
-- peers that arrived or left (the library's events)
local function peerLost(k)
  L("peer " .. k .. " lost")
  M.tPeers[k] = nil
  local bWasUp = M.bUp
  updateUp()
  if M.sRole == "host" then
    syncAnswered(k)
    if MPZ.Lobby and MPZ.Lobby.OnPeer then pcall(MPZ.Lobby.OnPeer, k, false) end
  elseif bWasUp then
    M.bAsked = false
    if M.sState ~= "idle" and M.sState ~= "loading" then M.sState = "idle" M.bHold = false end
  end
end
M.Events = function()
  for i = 1, 32 do
    local e = N.event()
    if not e or e == 0 then break end
    if e > 0 then
      M.tPeers[e] = { tLastRx = now() }
      L("peer " .. e .. " connected")
      updateUp()
      if M.sRole == "guest" then
        M.nTries = 0
        M.bAsked = true
        send("HELLO|" .. tostring(MPZ.sVersion) .. "|" .. pass(M.sPassword) .. "|" .. tostring(N.fsize(MPZ.sGame .. "PlanetZoo2.exe")), "HELLO|" .. tostring(MPZ.sVersion))
      end
    else peerLost(-e) end
  end
end
-- result of a N.poll(), whoever made it (this file or the session's pump): keeps track of the connections
M.Seen = function(n)
  if n >= 0 then local p = M.tPeers[N.from()] if p then p.tLastRx = now() end end
  M.Events()
end

---------------------------------------------------------------- per-frame work
M.Start = function(sRole, sPeer, nPort, sPassword)
  M.sRole, M.sPeer, M.nPort, M.sPassword = sRole, sPeer, nPort or M.nPort, sPassword
  M.bUp = false
  M.tRetry = 0
  M.nTries = 0
  M.bAsked = false
  M.bPeerHello = false
  M.sLastError = nil
  M.tPeers, M.tWait = {}, nil
  if sRole == "host" then L("listen " .. M.nPort .. " -> " .. tostring(N.listen(M.nPort))) end
  return "link " .. tostring(sRole) .. (sPeer and (" -> " .. sPeer) or "")
end
M.Stop = function() M.tSpeedBefore = nil M.StopSession("link stop") M.sRole = nil pcall(N.close) M.bUp = false M.bPeerHello = false M.tPeers = {} M.tWait = nil return "link stopped" end
M.State = function()
  return string.format("link role=%s up=%s state=%s session=%s syncs=%d hold=%s buf=%d err=%s guests=%d", tostring(M.sRole), tostring(M.bUp), M.sState,
    tostring(MPZ.bSession), M.nSyncs, tostring(M.bHold), #M.tBuf, tostring(M.sLastError), #M.Guests())
end
local nGen = M.nGen
M.Tick = function()
  if M.nGen ~= nGen or not M.sRole then return end
  local t = now()
  if MPZ.nTicks % 120 == 0 then M.WatchQuit() end
  -- 0. the hub: the session pauses (its modules work on the zoo's world); back in the zoo, the host sends its zoo again (what
  -- was bought or researched in the hub comes with it) and a guest asks for the host's current one
  local bHub = M.InHub()
  if bHub and not M.bInHub then
    M.bInHub = true
    L("zoo in the background (planet hub)")
    M.StopSession("hub")
    M.bAsked = false
    if M.sRole == "host" and M.bUp then send("LOBBY|AWAY|1") end
    if M.sRole == "guest" and MPZ.Lobby and MPZ.Lobby.GuestInHub then pcall(MPZ.Lobby.GuestInHub) end
  elseif not bHub and M.bInHub then
    M.bInHub = false
    L("back from the planet hub")
    if M.sRole == "host" and M.bUp then send("LOBBY|AWAY|0") end
  end
  -- 1. the zoo: start the session modules once a zoo has been ready for 3 s (never while a guest is receiving / loading one)
  local bReady = worldReady()
  if bReady then MPZ.bLeavingZoo, MPZ.bQuitToMenu = nil, nil end   -- in a zoo again: the hub can be told from the menu again
  if not bReady then M.tReady = nil
  elseif not M.tReady then M.tReady = t end
  local bStable = bReady and (t - M.tReady) > 3
  if M.sState == "loading" then
    if bStable then
      local okF, bFailed = pcall(function() return lsm():GetLastLoadFailed() end)
      L(string.format("zoo loaded in %.1f s, load failed=%s", t - M.tLoadStart, tostring(okF and bFailed)))
      if okF and bFailed == true then
        -- the game could not load the host's zoo (other game version, content this player does not own...): no session on it
        L("the host's zoo could not be loaded")
        M.tBuf = {} M.bHold = false M.sState = "idle"
        send("RESYNC|FAILED|the guest's game could not load the zoo")
        return
      end
      startSession()
      -- the host's actions made after its save are handed to the session, in order
      if MPZ.Coop and MPZ.Coop.tInject then for _, s in global.ipairs(M.tBuf) do MPZ.Coop.tInject[#MPZ.Coop.tInject + 1] = s end end
      L("replaying " .. #M.tBuf .. " buffered frames")
      M.tBuf = {}
      M.bHold = false
      M.sState = "idle"
      M.nSyncs = M.nSyncs + 1
      send("RESYNC|DONE")
    elseif t - M.tLoadStart > 300 then L("load timeout") M.sState = "idle" M.bHold = false send("RESYNC|FAILED|guest load timeout") end
  elseif bStable and not MPZ.bSession and M.sState == "idle" and not M.bHold then
    if M.sRole == "host" then
      startSession()
      if M.bUp and M.bPeerHello then M.bWantSync = true end
    elseif M.sRole == "guest" and M.bUp and not M.bAsked then
      -- a guest never plays a zoo of its own: it asks the host for the current one
      M.bAsked = true
      send("RESYNC|ASK")
    end
  end
  -- 2. the connection
  local bPumpAlive = MPZ.bSession and MPZ.nCoopBeat and (MPZ.nTicks - MPZ.nCoopBeat) < 20
  if M.bHold or not bPumpAlive then
    for i = 1, 200 do
      local n = N.poll()
      M.Seen(n)
      if n < 0 then break end
      local ok, err = pcall(onFrame, readFrame(n), N.from())
      if not ok then L("frame error " .. tostring(err)) end
    end
  end
  -- the guest (re)connects whoever reads the link, session running or not; attempts 5, 10, 20 then every 30 s
  if not M.bUp and M.sRole == "guest" and t >= M.tRetry then
    M.nTries = (M.nTries or 0) + 1
    M.tRetry = t + global.math.min(30, 5 * 2 ^ (M.nTries - 1))
    local r = N.connect(M.sPeer, M.nPort)
    L("connect " .. tostring(M.sPeer) .. ":" .. tostring(M.nPort) .. " -> " .. tostring(r))
  end
  -- sign of life every 5 s; a link silent for 45 s is dead (never judged during a transfer or a load, which stop the game's frames)
  M.Events()
  if M.bUp then
    if t - (M.tKa or 0) > 5 then M.tKa = t N.send("KA") end
    if M.sState == "waiting for guest" and t - (M.tWaitStart or t) > M.nWaitMax then M.StopWaiting("loading took more than " .. M.nWaitMax .. " s") end
  end
  for k, p in global.pairs(M.tPeers) do
    if M.sState ~= "idle" or not p.tLastRx then p.tLastRx = t
    elseif t - p.tLastRx > 45 then
      L("peer " .. k .. " silent for 45 s: its connection is closed")
      if M.sRole == "host" then pcall(N.drop, k) else pcall(N.close) end
      M.Events()
      if M.tPeers[k] then peerLost(k) end
    end
  end
  -- 3. host: run the synchronisation as a coroutine over several frames
  if M.co then
    local ok, err = coroutine.resume(M.co)
    if not ok then L("sync error " .. tostring(err)) syncOver("error") end
    if coroutine.status(M.co) == "dead" then M.co = nil end
  elseif M.bWantSync and M.sRole == "host" and M.bUp and MPZ.bSession and bStable and M.sState == "idle" then
    M.bWantSync = false
    M.co = coroutine.create(hostSync)
  end
end
-- config.lua (written by the launcher) returns { role = "host" | "guest", peer = "address", port = 47800, password = "" }
-- without a role the mod does nothing (the player chose to play alone)
local okC, tC = pcall(global.dofile, MPZ.sBase .. "config.lua")
if okC and global.type(tC) == "table" then MPZ.tConfig = MPZ.tConfig or tC end
if okC and global.type(tC) == "table" and tC.role and not M.sRole then
  return M.Start(tC.role, tC.peer, tonumber(tC.port), tC.password)
end
return "link ready" .. (M.sRole and (" (" .. M.sRole .. ")") or "")
