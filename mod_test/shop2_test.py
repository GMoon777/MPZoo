"""Two PCs: what a player sets in a shop (price of an item, item sold or not, extras, same prices everywhere), with the calls
the game's shop window makes.  python shop2_test.py   (a game running: host PC 1, guest PC 2, through the lobby)"""
import time, sys
from tlib import *
for pc in (1, 2):
    if 'session=true' not in val(pc, 'MPZ.Link.State()'): sys.exit('PC%d: no running session' % pc)
# the shops by the key every game gives them; the first one, its inventory, the first item and the first item with an extra
W = """local W=api.world.GetWorldAPIs() local F=W.facilities local t={} for _,e in pairs(F:GetAllShopEntityIDs() or {}) do local k=MPZ.SetSync.Key(e) if k then t[#t+1]={k,e} end end table.sort(t,function(a,b) return a[1]<b[1] end)
local inv,items,it,ex,nx if t[1] then inv=F:GetShopInventoryEntityID(t[1][2]) items=F:GetShopInventory(inv) or {} for _,d in ipairs(items) do it=it or d if not ex and d.tExtras and #d.tExtras>0 then ex=d for i in pairs(d.tExtras) do nx=nx or i end end end end """
def fn(s): return "(function() %s return %s end)()" % (W, s)
def do(pc, s): r = lua(pc, W + s + ' return "ok"', 5)[0]; time.sleep(3); return r == 'ok' or print('   PC%d %s' % (pc, r))
def same(name, expr, ok):
    t = time.time(); a, b = both(expr)
    while not (a == b and ok(a)) and time.time() - t < 15: time.sleep(2); a, b = both(expr)
    return check(name, a == b and ok(a), (a[:80], b[:80]))
INFO = fn("#t..' boutiques, '..tostring(items and #items)..' articles, premier='..tostring(it and it.sItem)..' avec supplement='..tostring(ex and ex.sItem)")
print('   ', both(INFO)); a, b = both(INFO); check('memes boutiques dans les deux jeux', a == b and not a.startswith('0 '), (a, b))
if a.startswith('0 ') or 'LUA ERROR' in a: print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES))); sys.exit(1)
print('    champs', val(1, fn("(function() local r={} for k,v in pairs(it or {}) do r[#r+1]=tostring(k)..'='..tostring(v) end table.sort(r) return table.concat(r,' ') end)()"))[:400])
STATE = fn("(function() local r={} for _,d in ipairs(items) do local x='' for i,e in pairs(d.tExtras or {}) do x=x..(e.bUsed and '+' or '-') end r[#r+1]=tostring(d.nShopInventoryIndex)..':'..tostring(d.bSold)..':'..string.format('%.2f', tonumber(d.nPrice) or -1)..':'..x end return tostring(F:GetShopInventorySync(inv))..' '..table.concat(r,' ') end)()")
s0 = val(1, STATE); print('    etat', s0[:200])
do(1, "F:SetShopItemPrice(inv, it.nShopInventoryIndex, (tonumber(it.nPrice) or 5) + 1.5)"); same('prix change par l\'hote', STATE, lambda s: s != s0)
s1 = val(1, STATE); do(2, "F:SetShopItemPrice(inv, it.nShopInventoryIndex, (tonumber(it.nPrice) or 5) + 0.5)"); same('prix change par l\'invite', STATE, lambda s: s != s1)
s2 = val(1, STATE); do(2, "F:SetShopItemSold(inv, it.nShopInventoryIndex, not it.bSold)"); same('article retire de la vente par l\'invite', STATE, lambda s: s != s2)
s3 = val(1, STATE); do(1, "F:SetShopItemSold(inv, it.nShopInventoryIndex, not it.bSold)"); same('... remis par l\'hote', STATE, lambda s: s != s3)
if 'supplement=nil' not in a:
    s4 = val(1, STATE); do(1, "F:SetShopItemExtraUsed(inv, ex.nShopInventoryIndex, nx, not ex.tExtras[nx].bUsed)"); same('supplement change par l\'hote', STATE, lambda s: s != s4)
    s5 = val(1, STATE); do(2, "F:SetShopItemExtraUsed(inv, ex.nShopInventoryIndex, nx, not ex.tExtras[nx].bUsed)"); same('supplement change par l\'invite', STATE, lambda s: s != s5)
else: print('    (aucun article avec supplement dans la premiere boutique : non essaye)')
s6 = val(1, STATE); do(2, "F:SetShopInventorySync(inv, not F:GetShopInventorySync(inv))"); same('prix lies entre boutiques : change par l\'invite', STATE, lambda s: s.split()[0] != s6.split()[0])
check('aucune erreur, aucun refus, les jeux tiennent', alive(1) and alive(2) and all(x.split('/')[1:] == ['0', '0'] for x in both(STATS)), both(STATS))
print('%d / %d reussis' % (sum(1 for r in RES if r[1]), len(RES)))
