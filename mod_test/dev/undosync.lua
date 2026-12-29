-- Which steps an undo takes back, so that it is the same ones in every game.
-- The game undoes the last step of its own stack. Two players acting at the same moment have their two steps in another order in
-- each game: "undo the last step" then took back another step there than here (long test of 26/12/2026: 21 undos out of 145).
-- Here every change has a name, the same in every game: "<game>:<number>", given by the game whose player made it, sent with it.
-- This file remembers which names each step of this game holds, and counts, for each name, how many times it was undone or done again:
-- an odd number is a change that is undone, an even one a change that is there. An undo tells the names and their numbers, and
-- the higher number is the last word, in whatever order the messages come. Each game then undoes or does again as many steps
-- as it takes (Next); what it had to take back with them is told to the others in turn (Told), which do the same.
-- Nothing here calls the game: coop.lua does.     Tested without the game: undosync_test.py
local M = {}
local U = {}
U.__index = U
M.nKeep = 6000   -- names remembered (those still in a step always are)

function M.New(sMe)
  return setmetatable({ sMe = sMe, nLast = 0, nMark = 0, tSteps = {}, tUndone = {}, tOpen = nil, tN = {}, tMade = {}, tQuiet = {}, tOrder = {}, tKind = {}, tLoose = {}, tMend = {}, tNo = {}, tTop = {}, tPast = {}, tStay = {}, tGone = {}, tWrong = {} }, U)
end

-- the name of a change this player makes
function U:Key()
  self.nLast = self.nLast + 1
  local k = self.sMe .. ":" .. self.nLast
  self:Heard(k)
  return k
end

-- the player and the number in a name
local function who(k)
  local g, n = k:match("^(.*):(%d+)$")
  if not n or #n > 9 then return nil end
  return g, math.tointeger(tonumber(n))
end
local function known(self, k)
  if self.tN[k] then return end
  self.tN[k] = 0
  local g, n = who(k)
  if g and n > (self.tTop[g] or 0) then self.tTop[g] = n end
  local t = self.tOrder
  t[#t + 1] = k
  if #t > M.nKeep then
    -- (the older half goes, but for what a step still holds)
    local tHeld, r = {}, {}
    for _, l in ipairs({ self.tSteps, self.tUndone, { self.tOpen } }) do for _, st in ipairs(l) do for x in pairs(st.t) do tHeld[x] = true end end end
    for i, x in ipairs(t) do
      if i > #t // 2 or tHeld[x] then r[#r + 1] = x else self.tN[x], self.tMade[x], self.tQuiet[x], self.tKind[x], self.tLoose[x], self.tMend[x], self.tNo[x], self.tStay[x], self.tGone[x] = nil, nil, nil, nil, nil, nil, nil, nil, nil end
    end
    self.tOrder = r
  end
end

-- How the stack of the game behaves (tried in the game, 26/12/2026): a change belongs to the open step until Checkpoint closes it. Checkpoint
-- makes a step even of nothing, and empties what could be done again. Undo and Redo, while a step is open, both take away what is
-- in it for good: it cannot be done again. 49 steps can be undone.
M.nSteps = 49
-- a change of these names was made in this game (committed): it is in the step that is open
function U:Made(tKeys)
  self.tOpen = self.tOpen or { t = {} }
  for _, k in ipairs(tKeys) do known(self, k) self.tMade[k] = true self.tOpen.t[k] = true end
end
-- a change of that name (k) had nothing left to do here: the change kHere had done it already. The step that holds kHere holds both now
function U:Join(k, kHere)
  known(self, k)
  for _, st in ipairs({ self.tOpen or false, table.unpack(self.tSteps) }) do
    if st and st.t[kHere] then
      st.t[k] = true self.tMade[k] = true
      st.tJoin = st.tJoin or {} st.tJoin[k], st.tJoin[kHere] = true, true   -- (one thing done by two players: ownundo.lua)
      return true
    end
  end
  self.tMade[k] = true   -- (that step is gone: an undo of k is refused, so that the zoo is shared)
  return false
end
-- a message of that name came, whether or not it changed anything in this game
function U:Heard(k) known(self, k) end
-- this game could not make it, or not all of it: its player may take it back, then do it again; it cannot be done again here
function U:Refused(k) known(self, k) self.tNo[k] = true end
-- a change of this player the others neither have nor need (what the game adds by itself): never told
function U:Quiet(k) known(self, k) self.tQuiet[k] = true end

-- the step is closed (Checkpoint): the game makes one even when nothing was changed since the last. Returns its mark, which coop.lua leaves
-- in the game's own step: see Check. bRide: a ride was changed in it
function U:Mark(bRide)
  self.nMark = self.nMark + 1
  local st, t = self.tOpen or { t = {} }, self.tSteps
  st.n, st.bRide = self.sMe .. "#" .. self.nMark, bRide or nil
  t[#t + 1] = st
  if #t > M.nSteps then table.remove(t, 1) end
  self:Lost(self.tUndone, false)
  self.tOpen, self.tUndone = nil, {}
  return st.n
end
-- Is the last step of the game the one known here? The game forgets its oldest steps, and all of them with the zoo.
-- n: the mark found in the game's last step (nil: none). Steps above it are gone from the game.
function U:Check(n)
  if self.tOpen then return true end
  local t = self.tSteps
  if not t[#t] then return true end   -- (nothing here can be undone: the last step of the game is one it keeps only for its name)
  if t[#t].n == n then return true end
  for i = #t, 1, -1 do
    if t[i].n == n then for j = #t, i + 1, -1 do t[j] = nil end return true end
  end
  self.tSteps, self.tUndone = {}, {}
  return false
end

local function odd(self, k) return (self.tN[k] or 0) % 2 == 1 end
-- The game undid (or did again) its last step. Returns the names in it whose number changed (those the others are told), then all the names in
-- it (another player's undo changed their numbers before), and what was done of them: a step still open is always undone.
function U:Took(sWhat)
  local st = self.tOpen
  if st then self.tOpen, sWhat = nil, "UNDO"
  elseif sWhat == "UNDO" then
    st = table.remove(self.tSteps)
    if st then self.tUndone[#self.tUndone + 1] = st end
  else
    st = table.remove(self.tUndone)
    if st then self.tSteps[#self.tSteps + 1] = st end
  end
  if not st then return nil end
  local r, rAll = {}, {}
  for k in pairs(st.t) do
    rAll[#rAll + 1] = k
    if odd(self, k) ~= (sWhat == "UNDO") then self.tN[k] = (self.tN[k] or 0) + 1 r[#r + 1] = k end
  end
  table.sort(r) table.sort(rAll)
  return r, rAll, sWhat
end

-- In a career, the game forgets all its steps at the end of some stages (api.undo.ClearHistory; 39 places in 4 of the 18 levels, the first one
-- above all): nothing older can be undone or done again. Each
-- game does it when its own story gets there, seconds apart: a Ctrl+Z in between asked the others for a step they had not got any more, and
-- the zoo was sent. The first game that forgets tells the others up to which number of each player: what is older is settled for everybody.
-- An undo that crosses that word is taken back by the game that did it (Told: "it stays as it is").
M.nStay = 5      -- how many times the same change is answered so
M.nAhead = 100   -- (a change just made may be told after that word)
function U:Past(k) local g, n = who(k) return g ~= nil and n <= (self.tPast[g] or 0) end
local function anyPast(self, st) for k in pairs(st.t) do if self:Past(k) then return true end end return false end
-- the game forgot its steps. Returns what the others are told, "player~number,...", or nil when they know it already
function U:Cleared()
  self:Lost(self.tSteps, true)
  self:Lost(self.tUndone, false)
  for _, st in ipairs(self.tSteps) do for k in pairs(st.t) do self.tGone[k] = true end end
  self.tSteps, self.tUndone = {}, {}
  local r = {}
  for g, n in pairs(self.tTop) do if n > (self.tPast[g] or 0) then self.tPast[g] = n r[#r + 1] = g .. "~" .. n end end
  table.sort(r)
  return r[1] and table.concat(r, ",") or nil
end
-- These steps are gone while an undo (or a redo) another player asked for was under way: a change in them whose number says "undone" and that is
-- still there stays there, and the other way round. bBroken: a part of it only was undone, nothing here can put that right
function U:Lost(tList, bUndone)
  for _, st in ipairs(tList) do
    for k in pairs(st.t) do
      if ((self.tN[k] or 0) % 2 == 1) == bUndone and not self.tWrong[k] then
        self.tWrong[k] = true
        for _, x in ipairs(bUndone and self.tUndone or self.tSteps) do if x.t[k] then self.bBroken = true end end
      end
    end
  end
  for k in pairs(self.tWrong) do
    if self.tWrong[k] == true then self.tN[k] = (self.tN[k] or 0) + 1 self.tWrong[k] = "said" end
  end
end
-- the names of those, which the others have to hear about, and whether one is broken
function U:Wrong()
  local r, b = {}, self.bBroken == true
  for k in pairs(self.tWrong) do r[#r + 1] = k end
  self.tWrong, self.bBroken = {}, nil
  table.sort(r)
  return r, b
end
-- another game forgot its steps. Returns what is new in it, in the same form, or nil. What makes no sense in it is left out
function U:PastTold(sText)
  local r, i = {}, 0
  for s in tostring(sText):gmatch("[^,]+") do
    i = i + 1
    if i > 1000 then break end
    local g, n = s:match("^(%w+)~(%d+)$")
    if g and #n <= 9 and self.tTop[g] then   -- (a player this game never heard of has nothing here to undo)
      n = math.min(math.tointeger(tonumber(n)), g == self.sMe and self.nLast or self.tTop[g] + M.nAhead)
      if n > (self.tPast[g] or 0) then self.tPast[g] = n r[#r + 1] = g .. "~" .. n end
    end
  end
  return r[1] and table.concat(r, ",") or nil
end
-- would what this player asks take back (or do again) something settled? The game of this player may still have that step
function U:Settled(sWhat)
  if self.tOpen then return false end
  local t = sWhat == "UNDO" and self.tSteps or self.tUndone
  return t[#t] ~= nil and anyPast(self, t[#t])
end
U.StepPast = anyPast

-- "name~number,..." of these names; nil when there is nothing the others have to know
function U:Text(tKeys)
  local r = {}
  for _, k in ipairs(tKeys) do if not self.tQuiet[k] then r[#r + 1] = k .. "~" .. self.tN[k] end end
  return r[1] and table.concat(r, ",") or nil
end

-- may a step that has to be undone for this message hold a change of a ride? (the track editor is closed first)
function U:Ride(sText)
  local t = {}
  for k in tostring(sText or ""):gmatch("([^,]+)~%d+") do t[k] = true end
  local bRide = false
  for i = #self.tSteps, 1, -1 do
    bRide = bRide or self.tSteps[i].bRide == true
    for k in pairs(self.tSteps[i].t) do if t[k] or odd(self, k) then if bRide then return true end end end
  end
  return false
end

local function has(l, k) for _, st in ipairs(l) do if st.t[k] then return true end end return false end
-- is that change in a step of this game, and would something settled, that nobody asks to undo, go with it?
local function under(self, k, tAsk)
  local bHere = false
  for _, st in ipairs(self.tSteps) do
    bHere = bHere or st.t[k] == true
    if bHere then for x in pairs(st.t) do if not tAsk[x] and not odd(self, x) and self:Past(x) then return true, true end end end
  end
  return bHere, false
end
-- What another game tells. Returns false when one of the names was never heard of here (this game loaded the zoo since), or is there
-- but in no step any more: it cannot be done here. Else true, and what this game has to say in return: a change that cannot
-- be done again here (something else was made since) stays undone for everybody, and one that is settled (Cleared) stays as it is.
-- bBack: it must be undone here or not at all (a change another game could not make)
function U:Told(sText, bBack)
  local t, tBack, tAsk, tStay = {}, {}, {}, {}
  for s in tostring(sText):gmatch("[^,]+") do
    local k, n = s:match("^(.+)~(%d+)$")
    n = math.tointeger(tonumber(n))
    if not k or not n or n > 1000000 then return false end
    t[#t + 1] = { k = k, n = n }
    tAsk[k] = true
  end
  if not t[1] then return false end
  for _, x in ipairs(t) do
    local nMe = self.tN[x.k]
    if not nMe then return false end
    if x.n > nMe and x.n % 2 == 1 and nMe % 2 == 0 and self.tMade[x.k] and not (self.tOpen and self.tOpen.t[x.k]) then
      local bHere, bUnder = under(self, x.k, tAsk)
      if bUnder or (not bHere or self.tGone[x.k]) and self:Past(x.k) then   -- (tGone: a part of it was forgotten, the rest does not go alone)
        if bBack or (self.tStay[x.k] or 0) >= M.nStay then return false end
        tStay[x.k] = true
      elseif not bHere then return false end
    end
  end
  for _, x in ipairs(t) do
    local nMe = self.tN[x.k]
    if x.n > nMe then
      self.tN[x.k] = x.n
      if tStay[x.k] then self.tStay[x.k], self.tN[x.k] = (self.tStay[x.k] or 0) + 1, x.n + 1 tBack[#tBack + 1] = x.k end
      -- (a step is open: this player is in the middle of something, which a redo would take away)
      if x.n % 2 == 0 and nMe % 2 == 1 and (self.tNo[x.k] or self.tMade[x.k] and (self.tOpen or not has(self.tUndone, x.k))) then
        self.tN[x.k] = x.n + 1
        tBack[#tBack + 1] = x.k
      end
    end
  end
  return true, tBack
end
-- What this game must do now, one step at a time: "UNDO", "REDO", or nil when each step is as its names say.
function U:Next()
  local function any(st, bOdd) for k in pairs(st.t) do if odd(self, k) == bOdd then return true end end return false end
  if self.tOpen and any(self.tOpen, true) then return "UNDO" end
  for _, st in ipairs(self.tSteps) do if any(st, true) then return "UNDO" end end
  for _, st in ipairs(self.tUndone) do if any(st, false) then return "REDO" end end
  return nil
end
-- How many steps have to be undone here to take that change back, when nothing but its own player's work goes with it: nil when another player
-- built in one of them, when a ride is in one, when more than four changes would go, or while this player is in the middle of something.
-- (a change that came as several messages is in several steps, and each of what goes with it may be as well: down to the lowest)
function U:Above(sKey)
  local sWho, t = tostring(sKey):match("^(.*):"), self.tSteps
  if self.tOpen or not sWho then return nil end
  local tGo, nGo, i, nLow = { [sKey] = true }, 1, #t, nil
  while i >= 1 do
    for k in pairs(t[i].t) do if tGo[k] then nLow = i break end end
    if nLow == i then
      for j = i, #t do
        if t[j].bRide then return nil end
        for k in pairs(t[j].t) do
          if k:match("^(.*):") ~= sWho then return nil end
          if not tGo[k] then tGo[k], nGo = true, nGo + 1 i = 0 end
        end
      end
      if nGo > 4 then return nil end
      if i == 0 then i, nLow = #t + 1, nil end   -- (more goes with it: looked for from the top again)
    end
    i = i - 1
  end
  return nLow and #t - nLow + 1
end
-- May these changes ("name~number,...") be undone here without anything else going with them? True as well when none of them was made here
function U:Only(sText)
  local t, nLow = {}, nil
  for k in tostring(sText or ""):gmatch("([^,]+)~%d+") do t[k] = true end
  for i, st in ipairs(self.tSteps) do for k in pairs(st.t) do if t[k] and not odd(self, k) then nLow = nLow or i end end end
  local bOpen = false
  if self.tOpen then for k in pairs(self.tOpen.t) do bOpen = bOpen or t[k] == true end end
  if not nLow and not bOpen then return true end
  for i = nLow or #self.tSteps + 1, #self.tSteps do
    local st = self.tSteps[i]
    if st.bRide then return false end
    for k in pairs(st.t) do if not t[k] then return false end end
  end
  if self.tOpen then for k in pairs(self.tOpen.t) do if not t[k] then return false end end end
  return true
end
-- Two games that ask each other for opposite things could go on for ever, one undoing what the other does again (seen in the
-- simulation, three players). Past a few answers (coop.lua counts them) nothing more is done again: only undos are left, and they come to
-- an end. Returns the names that stay undone.
function U:Down()
  local r = {}
  for _, st in ipairs(self.tUndone) do
    for k in pairs(st.t) do if not odd(self, k) then self.tN[k] = (self.tN[k] or 0) + 1 r[#r + 1] = k end end
  end
  return r
end
MPZ.UndoSync = M
return M
