"""Checks of skysync.lua without the game: the hour, the season and the weather chosen in the panel of the clock by the host, by a guest,
by two players at once, at the start of a session, with bad messages. Run: python sky_test.py"""
import os, lupa
HERE = os.path.dirname(os.path.abspath(__file__)); SRC = open(os.path.join(HERE, 'dev', 'skysync.lua'), encoding='utf8').read()
class Game:
    def __init__(s, peer):
        s.L = lupa.LuaRuntime(unpack_returned_tuples=True); s.g = s.L.globals(); s.g.PEER = peer
        s.L.execute("""NOW, SENT, DAY, YEAR, OVER = 0, {}, nil, nil, "none"
        local P = { IsApparentTimeOfDayOverridden = function() return DAY ~= nil end, IsApparentTimeOfMonthOverridden = function() return YEAR ~= nil end,
          GetApparentTimeOfDay = function() local m = math.floor((DAY or 0.4) * 1440) return m // 60, m % 60, 0, 0 end,
          GetApparentTimeOfMonth = function() local v = (YEAR or 0.1) * 4 return { Season = function() return v // 1 end, SeasonProp = function() return v % 1 + 0.004 end } end,
          OverrideApparentTimeOfDay = function(_, b, v) if b then DAY = v else DAY = nil end end,
          OverrideApparentTimeOfMonthFromYearProp = function(_, b, v) YEAR = v end, OverrideApparentTimeOfMonth = function(_, b) YEAR = nil end }
        HUD = { sSelectedWeather = "shuffle" }
        function HUD:_UpdateApparentTimeOverride() if self.bApparentEnabled then P:OverrideApparentTimeOfDay(true, (self.nApparentHour * 60 + self.nApparentMinute + 0.5) / 1440) else P:OverrideApparentTimeOfDay(false) end end
        function HUD:_UpdateApparentSeasonOverride() if self.bApparentSeasonEnabled then P:OverrideApparentTimeOfMonthFromYearProp(true, self.nApparentSeason / 4) else P:OverrideApparentTimeOfMonth(false) end end
        function HUD:OnWeatherControl_Select(s) if s == "resetWeather" then self.bApparentEnabled = false self.bApparentSeasonEnabled = false self:_UpdateApparentTimeOverride() self:_UpdateApparentSeasonOverride() else self.sSelectedWeather = s:gsub("Weather$", "") OVER = self.sSelectedWeather end end
        function HUD:OnWeatherControl_SliderChange(_, n) self.bApparentEnabled = true self.nApparentHour, self.nApparentMinute = n // 60, n % 60 self:_UpdateApparentTimeOverride() end
        function HUD:OnWeatherControl_SeasonsSliderChange(n) self.bApparentSeasonEnabled = true self.nApparentSeason = n self:_UpdateApparentSeasonOverride() end
        TASKS = {}
        api = { world = { GetWorldAPIs = function() return { park = P } end, GetActive = function() return 1 end, GetScript = function() return { GetHUD = function() return HUD end } end },
          time = { GetTotalTimeUnscaled = function() return NOW end }, task = { Spawn = function(f) return coroutine.create(f) end, YieldFrame = coroutine.yield } }
        MPZ = { log = function() end, sCoopPeer = PEER, tTasks = TASKS, SimSync = { nWeather = 3 }, Coop = { H = {}, N = { send = function(s) SENT[#SENT + 1] = s end } } }
        function frames(n) for i = 1, n do NOW = NOW + 0.05 for _, t in ipairs(TASKS) do if coroutine.status(t) ~= "dead" then local ok, e = coroutine.resume(t) if not ok then error(e) end end end end end
        function recv(s) local a = {} for p in (s .. "|"):gmatch("(.-)|") do a[#a + 1] = p end return MPZ.Coop.H[a[1]](a) end
        function take() local r = SENT SENT = {} return table.concat(r, " ") end
        function show() return string.format("%s %s %s", DAY and math.floor(DAY * 1440) or "-", YEAR and string.format("%.1f", YEAR * 4) or "-", HUD.sSelectedWeather) end""")
        s.L.execute(SRC)
def net(host, guests, sec, late=0):
    """the games side by side; late: messages of the guests take that many steps"""
    q = []
    for i in range(int(sec / 0.05)):
        for x in [host] + guests: x.g.frames(1)
        for m in host.g.take().split():
            for x in guests: x.g.recv(m)
        for x in guests: q += [(i + late, m) for m in x.g.take().split()]
        while q and q[0][0] <= i: host.g.recv(q.pop(0)[1])
def shows(*g): return [x.g.show() for x in g]
ok = n = 0
def check(name, cond, info=''):
    global ok, n; n += 1; ok += bool(cond); print(('PASS ' if cond else 'FAIL ') + name + ('' if cond else '   ' + str(info)))
def three(): return Game(None), Game('ip'), Game('ip')
h, a, b = three(); h.g.HUD.OnWeatherControl_SliderChange(h.g.HUD, 'x', 1205); a.g.HUD.OnWeatherControl_SliderChange(a.g.HUD, 'x', 300); net(h, [a, b], 1)
check('a session starts: everybody has the hour of the host', shows(h, a, b) == ['1205 - shuffle'] * 3, shows(h, a, b))
h.g.HUD.OnWeatherControl_SeasonsSliderChange(h.g.HUD, 2.5); h.g.HUD.OnWeatherControl_Select(h.g.HUD, 'snowWeather'); net(h, [a, b], 1)
check('the host chooses a season and a weather', shows(h, a, b) == ['1205 2.5 snow'] * 3, shows(h, a, b))
a.g.HUD.OnWeatherControl_SliderChange(a.g.HUD, 'x', 61); net(h, [a, b], 1); check('a guest chooses the hour', shows(h, a, b) == ['61 2.5 snow'] * 3, shows(h, a, b))
a.g.HUD.OnWeatherControl_Select(a.g.HUD, 'rainWeather'); net(h, [a, b], 1); check('a guest chooses the weather: it is the one of the host too', shows(h, a, b) == ['61 2.5 rain'] * 3 and h.g.OVER == 'rain', shows(h, a, b))
check('... and its own game takes the weather of the host again', a.g.MPZ.SimSync.nWeather is None and a.g.MPZ.SimSync.tHold is not None)
b.g.HUD.OnWeatherControl_Select(b.g.HUD, 'resetWeather'); net(h, [a, b], 2); check('a guest gives the hour and the season back to the clock of the zoo', shows(h, a, b) == ['- - rain'] * 3, shows(h, a, b))
for m in range(0, 1400, 20): a.g.HUD.OnWeatherControl_SliderChange(a.g.HUD, 'x', m); net(h, [a, b], 0.05, 6); back = a.g.show().split()[0] != str(m); 
check('a slider that moves is never pulled back by what is on its way', not back); net(h, [a, b], 3)
check('... and all have its last place', shows(h, a, b) == ['1380 - rain'] * 3, shows(h, a, b))
h.g.HUD.OnWeatherControl_SliderChange(h.g.HUD, 'x', 100); a.g.HUD.OnWeatherControl_SliderChange(a.g.HUD, 'x', 200); b.g.HUD.OnWeatherControl_SliderChange(b.g.HUD, 'x', 300); net(h, [a, b], 8, 2)
check('three players at once: the same in the end', len(set(shows(h, a, b))) == 1, shows(h, a, b))
h, a, b = three(); net(h, [a, b], 1); a.g.HUD.OnWeatherControl_Select(a.g.HUD, 'snowWeather'); b.g.HUD.OnWeatherControl_SliderChange(b.g.HUD, 'x', 777); net(h, [a, b], 4)
check('one guest chooses the snow while another sets the hour: both are kept', shows(h, a, b) == ['777 - snow'] * 3, shows(h, a, b))
for x in (h, a, b): x.g.take()
net(h, [a, b], 1); h.g.frames(300); a.g.frames(300); m = h.g.take().split(); check('nothing changes: the host says it every 5 s, a guest nothing', len(m) in (2, 3, 4) and a.g.take() == '', m)
bad = ['SKY', 'SKY|x|1|rain', 'SKY|5000|1|rain', 'SKY|10|9|rain', 'SKY|10|1|frogs', 'SKY|nan|1|rain', 'SKY|10|1', 'SKY|=|=|=x']; was = h.g.show()
check('bad messages are refused and change nothing', all(str(h.g.recv(s)).startswith('REFUSED') for s in bad) and h.g.show() == was)
h.g.MPZ.SkySync.Uninstall(); h.g.HUD.OnWeatherControl_SliderChange(h.g.HUD, 'x', 700); h.g.frames(200); check('the session stops: nothing is sent any more', h.g.take() == '')
print('%d / %d reussis' % (ok, n))
