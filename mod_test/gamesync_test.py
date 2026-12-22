"""Checks of dev/gamesync.lua without the game: a host and two guests with a small imitation of the game's marketing and challenge
managers (as their own Lua code works). Run: python gamesync_test.py"""
import os, sys, lupa
HERE = os.path.dirname(os.path.abspath(__file__))
co = open(os.path.join(HERE, 'dev', 'coop.lua'), encoding='utf8').read()
SER = co[co.index('-- deep value <-> text for nested tables'):co.index('MPZ.CoopSer = {')]
MOCK = """
local nOff, sPeer = ...
NOW, OUT, LOGS, CASH = 0, {}, {}, 0
f9 = function(x) return string.format('%.9g', x) end
Vector3 = nil
MPZ = { log = function(s) LOGS[#LOGS + 1] = s end, sCoopPeer = sPeer, Coop = { H = {}, N = { send = function(s) OUT[#OUT + 1] = s return #s end } } }
LION = nOff + 1
-- marketing, as Managers/MarketingManager.lua
MK = { tCurrentCampaignStates = {}, tMarketingData = { Tier1AnimalMarketing = 1, Tier2AnimalMarketing = 1 } }
local MC = { __index = {} } setmetatable(MK, MC)
local C = MC.__index
C.GetAvailableCampaigns = function(self) return {} end C.GetCurrentCampaigns = function(self) return self.tCurrentCampaignStates end
C.StartMarketingCampaign = function(self, s, n, tier, slot) assert(n == LION, 'not an animal') assert(self.tCurrentCampaignStates['lion_marketing'] == nil, 'twice') self.tCurrentCampaignStates['lion_marketing'] = { nMarketingTier = tier, bAutoRenew = true, nTargetAnimal = n } end
C.CancelMarketingCampaign = function(self, id) assert(self.tCurrentCampaignStates[id]) self.tCurrentCampaignStates[id] = nil end C.CompleteMarketingCampaign = C.CancelMarketingCampaign
C.ChangeTierForMarketingCampaign = function(self, id, n) self.tCurrentCampaignStates[id].nMarketingTier = n end C.SetAutoRenewState = function(self, id, b) self.tCurrentCampaignStates[id].bAutoRenew = b end
-- challenges, as Components/ChallengeManager.lua
local Ch = {} Ch.__index = Ch Ch._NAME = 'challenges.breed'
Ch.new = function(self) return setmetatable({}, Ch) end Ch.Init = function(self, w, e, t) assert(w == 'apis' and e == 'env') self.nHave, self.nWant, self.nReward = t.nHave, t.nWant, t.nReward end
Ch.GetSave = function(self) return { nHave = self.nHave, nWant = self.nWant, nReward = self.nReward } end Ch.IsComplete = function(self) return self.nHave >= self.nWant end Ch.Shutdown = function() end Ch.GetReward = function(self) return self.nReward end
CM = {} CM.__index = CM
CM._AddChallenge = function(self, o) assert(self.tChallenges[self.nNextChallengeID] == nil) self.tChallenges[self.nNextChallengeID] = o self.nNextChallengeID = self.nNextChallengeID + 1 end
CM._RemoveChallenge = function(self, n) assert(self.tChallenges[n] ~= nil) self.tChallenges[n] = nil end CM._UpdateChallengesUI = function(self) UI = (UI or 0) + 1 end
CM._AwardOrDiscardChallenge = function(self, n) local o = self.tChallenges[n] if not o then return end if o:IsComplete() then CASH = CASH + o:GetReward() end self:_RemoveChallenge(n) end
CM.GenerateChallenge = function(self) local o = Ch:new() o:Init('apis', 'env', { nHave = 0, nWant = 3, nReward = 1000 }) self:_AddChallenge(o) end
CM.Advance = function(self) if FAIL then local n = FAIL FAIL = nil self:_AwardOrDiscardChallenge(n) end if self.bSpawn then self.bSpawn = nil self:GenerateChallenge() end end
cmgr = setmetatable({ tChallenges = {}, nNextChallengeID = 1, bEnabled = true, tChallengeCoolDownTimers = {}, tChallengeTypes = { ['challenges.breed'] = Ch }, tWorldAPIs = 'apis', tWorldEnvironment = 'env' }, CM)
click = cmgr._AwardOrDiscardChallenge      -- the panel keeps the function it got when the zoo was loaded
package.preload['Components.ChallengeManager'] = function() return CM end
local W = { wildterritory = { DeleteWildTerritory = function() DEL = (DEL or 0) + 1 return 'ret' end }, animals = { EntityIDToAnimalGUID = function(_, e) return e == LION and 'lion' or nil end }, animalsDataHelpers = { GetAllAnimalEntities = function() return { LION } end } }
api = { world = { GetWorldAPIs = function() return W end, GetActive = function() return 'sandbox' end, GetScript = function() return { tEnvironment = { RequireInterface = function(_, s) assert(s == 'Interfaces.IMarketingManager') return MK end } } end },
  time = { GetTotalTimeUnscaled = function() return NOW end }, task = { Spawn = function(f) TASK = coroutine.create(f) return TASK end, YieldFrame = function() coroutine.yield() return false end } }
function recv(m) local a = {} for p in (m .. '|'):gmatch('(.-)|') do a[#a + 1] = p end return MPZ.Coop.H[a[1]](a) end
function tick() NOW = NOW + 1.1 cmgr:Advance() local ok, e = coroutine.resume(TASK) if not ok then error(e) end end
function take() local r = OUT OUT = {} return table.concat(r, '\\n') end
function show() local r = {} for n, o in pairs(cmgr.tChallenges) do r[#r + 1] = n .. ':' .. o.nHave .. '/' .. o.nWant end table.sort(r) return table.concat(r, ' ') end
"""
def game(off, peer=None):
    L = lupa.LuaRuntime(unpack_returned_tuples=True)
    src = MOCK + SER + 'MPZ.CoopSer = { ser = ser, deser = deser }\n' + open(os.path.join(HERE, 'dev', 'gamesync.lua'), encoding='utf8').read()
    L.eval('function(s, ...) return assert(load(s))(...) end')(src, off, peer); return L
ok = n = 0
def check(name, cond, info=''):
    global ok, n; n += 1; ok += bool(cond); print(('PASS ' if cond else 'FAIL ') + name + ('' if cond else '   ' + str(info)))
H, A, B = game(1000), game(5000, 'host'), game(9000, 'host'); ALL = [H, A, B]; R = []
def pump(rounds=4):
    for _ in range(rounds):
        for g in ALL: g.globals().tick()
        h, a, b = ([m for m in g.globals().take().split('\n') if m] for g in ALL)
        for m in h: R.extend(g.globals().recv(m) for g in (A, B))
        for who, ms, other in ((A, a, B), (B, b, A)):
            for m in ms:
                r = H.globals().recv(m); R.append(r)
                if m.startswith('MARKET') and r.startswith('OK'): R.append(other.globals().recv(m))   # coop.lua's forward()
def mk(): return [g.eval('MPZ.GameSync.Market()') for g in ALL]
def ch(): return [g.globals().show() for g in ALL]
def same(x): return x[0] == x[1] == x[2]
A.execute('MK:StartMarketingCampaign("Tier1AnimalMarketing", LION, 1)'); pump(); check('campagne lancee par un invite : chez les trois', same(mk()) and mk()[0].startswith('1 '), mk())
H.execute('MK:ChangeTierForMarketingCampaign("lion_marketing", 2)'); B.execute('MK:SetAutoRenewState("lion_marketing", false)'); pump(); check('niveau et reconduction changes', same(mk()) and ':2:false' in mk()[0], mk())
A.execute('MK:CancelMarketingCampaign("lion_marketing")'); B.execute('MK:CancelMarketingCampaign("lion_marketing")'); pump(); check('annulee par deux joueurs au meme instant', same(mk()) and mk()[0].startswith('0') and not [r for r in R if r.startswith('ERROR')], (mk(), R[-4:]))
H.execute('MK:StartMarketingCampaign("Tier1AnimalMarketing", LION, 1)'); A.execute('MK:StartMarketingCampaign("Tier2AnimalMarketing", LION, 2)'); pump(); check('meme animal choisi par deux joueurs : une seule campagne, sans erreur', all(x.startswith('1 ') for x in mk()) and not [r for r in R if r.startswith('ERROR')], mk())
check('animal ou campagne inconnus : refuses', H.globals().recv('MARKET|START|tigre|Tier1AnimalMarketing|1|').startswith('REFUSED') and B.globals().recv('MARKET|START|lion|Nimp|1|')[:2] in ('RE',))
A.execute('cmgr.bSpawn = true'); pump(); check('un invite ne cree pas de defi lui-meme', ch() == ['', '', ''], ch())
H.execute('cmgr.bSpawn = true'); pump(); check('defi cree par l\'hote : le meme partout', same(ch()) and ch()[0] == '1:0/3', ch())
H.execute('cmgr.bSpawn = true'); pump(); check('deuxieme defi, meme numero partout', same(ch()) and '2:0/3' in ch()[1], ch())
A.execute('FAIL = 1'); pump(); check('defi rate seulement chez un invite : l\'hote decide, il reste', same(ch()) and '1:0/3' in ch()[1], ch())
A.execute('cmgr.tChallenges[1].nHave = 3'); pump(8); H.execute('NOW = NOW + 40'); pump(); check('fini seulement chez un invite : remis comme chez l\'hote', ch()[1].startswith('1:0/3'), ch())
H.execute('cmgr.tChallenges[1].nHave = 3'); pump(); check('fini chez l\'hote : fini partout', same(ch()) and '1:3/3' in ch()[2], ch())
B.execute('click(cmgr, 1)'); pump(); check('recompense prise par un invite : payee une fois, par l\'hote ; retire partout', same(ch()) and '1:' not in ch()[0] and H.eval('CASH') == 1000 and A.eval('CASH') == 0, (ch(), H.eval('CASH')))
H.execute('cmgr.tChallenges[2].nHave = 3'); pump(); A.execute('click(cmgr, 2)'); B.execute('click(cmgr, 2)'); pump(); check('recompense prise par deux invites au meme instant : payee une seule fois', H.eval('CASH') == 2000 and ch() == ['', '', ''], (H.eval('CASH'), ch()))
H.execute('cmgr.bSpawn = true'); pump(); H.execute('FAIL = 3'); pump(); check('defi rate chez l\'hote : retire partout', ch() == ['', '', ''], ch())
check('texte abime : refuse sans rien casser', A.globals().recv('CHAL|LIST|t4:zz').startswith(('REFUSED', 'OK')) and ch()[1] == '')
A.execute('MPZ.Link = { ShareZoo = function(s) SHARED = s end } RET = api.world.GetWorldAPIs().wildterritory:DeleteWildTerritory(5)'); check('territoire sauvage supprime : le zoo sera partage', 'wild' in (A.eval('SHARED') or '') and A.eval('RET') == 'ret' and A.eval('DEL') == 1)
A.execute('MPZ.GameSync.Uninstall() MK:CancelMarketingCampaign("lion_marketing") cmgr.bSpawn = true cmgr:Advance()'); check('session finie : le jeu retrouve ses fonctions', A.globals().take() == '' and ch()[1] != '')
check('aucune erreur', not [r for r in R if r.startswith('ERROR')], [r for r in R if r.startswith('ERROR')][:3])
print('%d / %d reussis' % (ok, n)); sys.exit(0 if ok == n else 1)
