"""The hour, the season and the weather chosen in the panel of the clock, on two PCs: by the host, by the guest, given back to the clock of the zoo.
    python sky2_test.py   (a game running through the lobby)"""
import time, sys
from tlib import *
for pc in (1, 2):
    if 'session=true' not in val(pc, 'MPZ.Link.State()'): sys.exit('PC%d: no running session' % pc)
H = "api.world.GetScript(api.world.GetActive()):GetHUD()"
SHOW = ("(function() local W=api.world.GetWorldAPIs() local p=W.park local h,m=p:GetApparentTimeOfDay() local o=p:GetApparentTimeOfMonth() "
        "return string.format('%s %02d:%02d %s season=%.1f weather=%s state=%s over=%s panel=%s', p:IsApparentTimeOfDayOverridden() and 'hour chosen' or 'zoo hour', p:IsApparentTimeOfDayOverridden() and tonumber(tostring(h)) or 0, p:IsApparentTimeOfDayOverridden() and tonumber(tostring(m)) or 0, "
        "p:IsApparentTimeOfMonthOverridden() and 'season chosen' or 'zoo season', tonumber(tostring(o:Season()))+tonumber(tostring(o:SeasonProp())), tostring(W.weather:GetHUDData()), tostring(W.weather:GetCurrentStateName()), tostring(W.weather:IsWeatherOverriden()), tostring(HUDX.sSelectedWeather)) end)()").replace('HUDX', H)
def cut(s): return s.split(' state=')[0], s.split('panel=')[-1]
def wait(name, want, sec=20):
    t = time.time()
    while True:
        a, b = both(SHOW)
        good = cut(a) == cut(b) and all(w in a for w in want)
        if good or time.time() - t > sec: print('   PC1', a, '| PC2', b); return check(name, good, '%.0f s' % (time.time() - t))
        time.sleep(1)
def do(pc, code): lua(pc, "local h=%s %s return 1" % (H, code), 4)
wait('at the start: the same', [])
do(1, "h:OnWeatherControl_SliderChange('apparentTime:slider', 1290)"); wait('the host chooses 21:30', ['hour chosen 21:30'])
do(1, "h:OnWeatherControl_Select('rainWeather')"); wait('the host chooses the rain', ['panel=rain'])
do(2, "h:OnWeatherControl_SliderChange('apparentTime:slider', 725)"); wait('the guest chooses 12:05', ['hour chosen 12:05'])
do(2, "h:OnWeatherControl_SeasonsSliderChange(3.5)"); wait('the guest chooses the winter', ['season chosen season=3.5'])
do(2, "h:OnWeatherControl_Select('snowWeather')"); wait('the guest chooses the snow', ['panel=snow'])
time.sleep(12); wait('... the snow of both ten seconds later', ['panel=snow'])
do(2, "h:OnWeatherControl_Select('resetWeather') h:OnWeatherControl_Select('shuffleWeather')"); wait('the guest gives all back to the clock of the zoo', ['zoo hour', 'zoo season', 'panel=shuffle'], 40)
check('no error, nothing refused', both("MPZ.Coop.tStats.nError..' '..MPZ.Coop.tStats.nRefused..' '..tostring(MPZ.SkySync.sErr)") == ('0 0 nil', '0 0 nil'), both("MPZ.Coop.tStats.nError..' '..MPZ.Coop.tStats.nRefused..' '..tostring(MPZ.SkySync.sErr)"))
check('the zoo was not sent', both("tostring(MPZ.Link.tShareAt ~= nil)") == ('false', 'false'))
sys.exit(0 if summary(time.time()) else 1)
