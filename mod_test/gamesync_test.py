"""Checks of dev/gamesync.lua without the game: a host and two guests with a small imitation of the game's marketing manager
(as its own Lua code works). Run: python gamesync_test.py"""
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
OPT = 'none' SOM = { ApplyOptionValues = function(sm, money, t, preset) assert(sm == 'scenario' and money == 'money') OPT = preset .. ' ' .. t.nMoneyAmount .. ' ' .. tostring(t.bUnlimitedCash) .. ' ' .. t.sX RULES = nil return 'prompt' end }
package.preload['Windows.SandboxOptionsMenu'] = function() return SOM end
MPZ.Drift = { GuestRules = function() RULES = 'set' end }
local W = { money = 'money', wildterritory = { DeleteWildTerritory = function() DEL = (DEL or 0) + 1 return 'ret' end }, animals = { EntityIDToAnimalGUID = function(_, e) return e == LION and 'lion' or nil end }, animalsDataHelpers = { GetAllAnimalEntities = function() return { LION } end } }
api = { world = { GetWorldAPIs = function() return W end, GetActive = function() return 'sandbox' end, GetScript = function() return { tEnvironment = { RequireInterface = function(_, s) if s == 'Interfaces.IScenarioManager' then return 'scenario' end assert(s == 'Interfaces.IMarketingManager') return MK end } } end },
  time = { GetTotalTimeUnscaled = function() return NOW end }, task = { Spawn = function(f) TASK = coroutine.create(f) return TASK end, YieldFrame = function() coroutine.yield() return false end } }
function recv(m) local a = {} for p in (m .. '|'):gmatch('(.-)|') do a[#a + 1] = p end return MPZ.Coop.H[a[1]](a) end
function tick() NOW = NOW + 1.1  end
function take() local r = OUT OUT = {} return table.concat(r, '\\n') end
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
                if m.startswith(('MARKET', 'OPTIONS')) and r.startswith('OK'): R.append(other.globals().recv(m))   # coop.lua's forward()
def mk(): return [g.eval('MPZ.GameSync.Market()') for g in ALL]
def same(x): return x[0] == x[1] == x[2]
A.execute('MK:StartMarketingCampaign("Tier1AnimalMarketing", LION, 1)'); pump(); check('campagne lancee par un invite : chez les trois', same(mk()) and mk()[0].startswith('1 '), mk())
H.execute('MK:ChangeTierForMarketingCampaign("lion_marketing", 2)'); B.execute('MK:SetAutoRenewState("lion_marketing", false)'); pump(); check('niveau et reconduction changes', same(mk()) and ':2:false' in mk()[0], mk())
A.execute('MK:CancelMarketingCampaign("lion_marketing")'); B.execute('MK:CancelMarketingCampaign("lion_marketing")'); pump(); check('annulee par deux joueurs au meme instant', same(mk()) and mk()[0].startswith('0') and not [r for r in R if r.startswith('ERROR')], (mk(), R[-4:]))
H.execute('MK:StartMarketingCampaign("Tier1AnimalMarketing", LION, 1)'); A.execute('MK:StartMarketingCampaign("Tier2AnimalMarketing", LION, 2)'); pump(); check('meme animal choisi par deux joueurs : une seule campagne, sans erreur', all(x.startswith('1 ') for x in mk()) and not [r for r in R if r.startswith('ERROR')], mk())
check('animal ou campagne inconnus : refuses', H.globals().recv('MARKET|START|tigre|Tier1AnimalMarketing|1|').startswith('REFUSED') and B.globals().recv('MARKET|START|lion|Nimp|1|')[:2] in ('RE',))
A.execute('X = SOM.ApplyOptionValues("scenario", "money", { nMoneyAmount = 12.5, bUnlimitedCash = false, sX = "a|b" }, "Custom")'); pump(); o = [g.eval('OPT') for g in ALL]; check('options de bac a sable changees par un invite : les memes partout', o == ['Custom 12.5 false a|b'] * 3 and A.eval('X') == 'prompt', o)
check('... et l\'hote garde les naissances et les deces', all(g.eval('RULES') == 'set' for g in ALL)); check('options abimees : refusees', H.globals().recv('OPTIONS|x|t1:').startswith('REFUSED'))
A.execute('MPZ.Link = { ShareZoo = function(s) SHARED = s end } RET = api.world.GetWorldAPIs().wildterritory:DeleteWildTerritory(5)'); check('territoire sauvage supprime : le zoo sera partage', 'wild' in (A.eval('SHARED') or '') and A.eval('RET') == 'ret' and A.eval('DEL') == 1)
A.execute('MPZ.Link.ArrivalsTaken = function() return "Bob" end SHARED = nil RET = api.world.GetWorldAPIs().wildterritory:DeleteWildTerritory(5)'); check('... pas pendant qu\'un autre fait venir des animaux', A.eval('SHARED') is None and A.eval('RET') is None and A.eval('DEL') == 1)
A.execute('MPZ.GameSync.Uninstall() MK:CancelMarketingCampaign("lion_marketing")'); check('session finie : le jeu retrouve ses fonctions', A.globals().take() == '')
check('aucune erreur', not [r for r in R if r.startswith('ERROR')], [r for r in R if r.startswith('ERROR')][:3])
print('%d / %d reussis' % (ok, n)); sys.exit(0 if ok == n else 1)
