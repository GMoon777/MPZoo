"""A tool of the game taken in hand while a long series of actions of another player is being applied. On 25/12/2026 the game
of the guest stopped there: the tool of the blueprints asks for a preview, was answered "nothing" (busy), and asked the game
whether that "nothing" was complete. The game's own tools are opened here, several times, while the series is applied.
    python busytool_test.py [pc that has the tool] [x] [z]     (the series is put in its queue as if another player sent it)"""
import sys, time
from tlib import *
from water_test import ground
BP = """local ok,err=pcall(function() local M=require('Editors.Blueprint.ModeChangeRequestBlueprintPlacement') local m=M:new() m:Init()
 m:PlaceBlueprintFromPath('/run/Blueprints/HabitatProps/SHL_Rock_Small_01.blueprint') m:PerformModeChange() end) return tostring(ok)..' '..tostring(err)"""
PLANT = """local ok,err=pcall(function() local M=require('Editors.Scenery.ModeChangeRequestScenery') local mcr=M:new() mcr:Init()
 mcr:StartPlacingNewOnTerrainProp('Plant_Candelabra_Aloe_Medium_01', nil, false) mcr:PerformModeChange() end) return tostring(ok)..' '..tostring(err)"""
PREV = "tostring(api.undo.IsPreviewingChangeList())..' waiting='..#MPZ.Coop.tInject..' tickets='..tostring(MPZ.Coop.tStats.nTicket or 0)"
a = sys.argv[1:]; pc = int(a[0]) if a else 2; x, z = (float(a[1]), float(a[2])) if len(a) > 2 else (200.0, -20.0)
if 'session=true' not in val(pc, 'MPZ.Link.State()'): sys.exit('PC%d: no running session' % pc)
y = float(ground(pc, x, z)); N, FL = 160, 'b1~b0~b0~b0~b0~i0~b0'
# (a player who never speaks is dropped after 45 s, and its messages with it: this one is never late)
PEER = "if not MPZ.Link.tPeers[1] then MPZ.Link.tPeers[1]={bHello=true, tLastRx=1e12} MPZ.bFakePeer=true end "
def series(what):
    """N edits of the ground one after the other (never put together), or the steps they made undone, done again, and so on (undone at the end)"""
    if what == 'edits':
        code = (PEER + "MPZ.bNoTerBatch=true local q=MPZ.Coop.tInject for i=1,%d do local v=string.format('v%%.3f,%%.3f,%%.3f',%s+(i%%40)*0.5,%s,%s) "
                "q[#q+1]='TERRAIN|%s|AddPushPullWithLakeSupportToChangeList|z~z~'..v..'~n6~n-0.05~i0|h|||' if i%%4==0 then q[#q+1]='CKPT' end end return 'ok'" % (N, x, y, z, FL))
    else: code = PEER + "local q=MPZ.Coop.tInject for r=1,9 do for i=1,%d do q[#q+1]=(r%%2==1) and 'UNDO' or 'REDO' end end return 'ok'" % (N // 4)
    return lua(pc, code, 4)[0]
def left():
    r = val(pc, '#MPZ.Coop.tInject'); return int(r) if r.isdigit() else -1
def drain(sec=90):
    t = time.time()
    while time.time() - t < sec:
        n = left()
        if n <= 0: return n
        time.sleep(1.5)
    return left()
for what in ('edits', 'undos'):
    r = series(what); n = 0; ok = True
    for i in range(8):
        busy = left()
        if busy <= 0: break
        r1 = lua(pc, PLANT if i % 4 == 2 else BP, 3)[0]; time.sleep(0.9)
        n += 1; ok = alive(pc); print('   %s: tool %d opened with %d messages waiting: %s | %s' % (what, i + 1, busy, r1, val(pc, PREV) if ok else 'THE GAME STOPPED'), flush=True)
        if not ok: break
    check('a tool taken in hand %d times while %s of another player are applied: the game holds' % (n, what), ok and n > 1)
    if not ok: break
    d = drain(); check('%s: all applied, nothing waits behind the tool' % what, d == 0, d); time.sleep(3)
    check('%s: the tool has its preview afterwards' % what, val(pc, 'tostring(api.undo.IsPreviewingChangeList())') == 'true', val(pc, PREV))
if alive(pc):
    check('no message refused, no error', val(pc, "tostring(MPZ.Coop.tStats.nError)") == '0', val(pc, "'errors '..MPZ.Coop.tStats.nError..' refused '..MPZ.Coop.tStats.nRefused"))
    lua(pc, "pcall(function() require('Editors.Shared.BaseEditMode').GetModeHelperEntity() end) MPZ.bNoTerBatch=nil if MPZ.bFakePeer then MPZ.Link.tPeers[1]=nil MPZ.bFakePeer=nil end return 1", 3)
sys.exit(0 if summary(time.time()) else 1)
