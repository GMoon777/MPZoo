"""What differs between two zoos is put right without sending the zoo again: staff, pinned species, names of the habitats; and how the
other player is doing. In the real game on two PCs.
  python roster2_test.py   (a game running: host PC 1, guest PC 2, through the lobby)"""
import time, sys
from tlib import *
for pc in (1, 2):
    if 'session=true' not in val(pc, 'MPZ.Link.State()'): sys.exit('PC%d: no running session' % pc)
t0 = time.time(); sy = val(2, 'MPZ.Link.nSyncs')
def wait(expr, want, sec):
    """until both games say the same thing, and it is what was asked for"""
    t = time.time(); r = None
    while time.time() - t < sec:
        r = both(expr)
        if r[0] == r[1] and want(r[0]): return True, r
        time.sleep(3)
    return False, r
ROSTER = "(function() local n,g=0,0 for _,e in pairs(MPZ.StaffSync.tByKey) do local ok,b=pcall(MPZ.StaffSync.Gone,e) if ok and b then g=g+1 else n=n+1 end end return n..' '..g end)()"
ALONE = "local M=MPZ.StaffSync local p for _,e in pairs(M.tByKey) do local ok,t=pcall(function() return api.world.GetWorldAPIs().transform:CalculateWorldTransform(e):Pos() end) if ok and t then p=t break end end " \
        "MPZ.Coop.tInject[#MPZ.Coop.tInject+1]='STAFF|HIRE|%s|Keeper|'..string.format('%%.3f,%%.3f,%%.3f',p:GetX(),p:GetY(),p:GetZ())..'|z' return 'ok'"   # (as if the other game had said it: from a task of its own it was never made, 28/12/2026)
ok, r = wait(ROSTER, lambda s: s.split()[0].isdigit(), 60); check('the same staff to begin with', ok, r); n0 = int(r[0].split()[0]) if ok else 0
# hired in one game only, as when the message was lost
lua(1, ALONE % 'hx901', 6); ok, r = wait(ROSTER, lambda s: int(s.split()[0]) == n0 + 1, 150); check('a keeper only the host has is hired by the guest\'s game', ok, r)
lua(2, ALONE % 'gx901', 6); ok, r = wait(ROSTER, lambda s: int(s.split()[0]) == n0 + 1, 150); check('a keeper only the guest has leaves', ok, r)
check('the zoo was not sent for the staff', val(2, 'MPZ.Link.nSyncs') == sy, val(2, 'MPZ.Link.nSyncs'))
# pins and names, by the first habitat of each game's own list
PINS = "(function() local r={} for k,x in pairs(MPZ.SetSync.Pins() or {}) do for s in pairs(x) do r[#r+1]=k..s end end table.sort(r) return #r..' '..table.concat(r,' ') end)()"
NAMES = "(function() return MPZ.SetSync.NamesFrame() end)()"
ok, r = wait(PINS, lambda s: s[:1].isdigit(), 40); check('the same pins to begin with', ok, r); p0 = r[0]
lua(1, "local W=api.world.GetWorldAPIs().habitat for _,h in ipairs(W:GetHabitats()) do local t=W:GetAnimalsInHabitat(h) or {} if t[1] then local s=api.world.GetWorldAPIs().animals:GetSpecies(t[1]) W:SetHabitatSpeciesPinnedStatus(h,s,not W:IsSpeciesPinnedInHabitat(h,s)) return s end end", 5)
ok, r = wait(PINS, lambda s: s != p0, 40); check('a pin clicked by the host is there for the guest', ok, r); p1 = r[0]
lua(2, "MPZ.nPinBack=0 local W=api.world.GetWorldAPIs().habitat for _,h in ipairs(W:GetHabitats()) do local k=MPZ.SetSync.Key(h) for s in pairs((MPZ.SetSync.Pins() or {})[k] or {}) do MPZ.SetSync.tPrev['habitat:SetHabitatSpeciesPinnedStatus'](W,h,s,false) MPZ.nPinBack=MPZ.nPinBack+1 end end return MPZ.nPinBack", 5)
# (what the host has now: an animal that died or left meanwhile took its pin with it)
if p1 != '0 ': ok, r = wait(PINS, lambda s: not s.startswith('0 '), 60); check('pins lost in the guest\'s game come back', ok, r)
ok, r = wait(NAMES, lambda s: s.startswith('NAMES|') and len(s) > 8, 60); check('the habitats have the same names', ok, r)
# how the guest is doing
check('the host sees the guest play', val(1, 'MPZ.Link.Status(1)') == 'p', val(1, 'MPZ.Link.Status(1)'))
time.sleep(20); same_parts('the same parts at the end')
st = both("MPZ.Coop.tStats.nRefused..' '..MPZ.Coop.tStats.nError"); check('nothing refused', st == ('0 0', '0 0'), st)
check('the zoo was never sent', val(2, 'MPZ.Link.nSyncs') == sy, val(2, 'MPZ.Link.nSyncs')); check('both games are up', alive(1) and alive(2))
summary(t0)
