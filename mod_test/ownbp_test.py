"""The blueprints of a player's own (dev/ownbp.lua), two simulated games and the library's own text of a file. No game.   python ownbp_test.py"""
import base64, os, sys
import lupa.lua53 as lupa
HERE = os.path.dirname(os.path.abspath(__file__)); ok = n = 0
def check(name, cond, info=''):
    global ok, n; n += 1; ok += bool(cond); print(('PASS ' if cond else 'FAIL ') + name + ('' if cond else '   ' + str(info)[:300]))
MOCK = r'''
LOG, SEL, SAVED, FRAMES, HAB, RID, NOW, FAIL = {}, {}, nil, 0, { [900] = 900 }, {}, 12.5, nil
FILES = {}
TOOL = { CreateNew = function(self) LOADED = (LOADED or 0) + 1 return "made", self end }
package.preload["Editors.Blueprint.BlueprintPlacementMode"] = function() return TOOL end
api = { world = { GetWorldAPIs = function() return W end }, time = { GetTotalTimeUnscaled = function() return NOW end }, task = { YieldFrame = function() FRAMES = FRAMES + 1 return CANCEL end },
  save = { GetSaveMetadata = function(t) return t.meta end }, usercontent = { GetItemMetadata = function(t) return t.meta end } }
INHAB, INGRP, CHUNKS = {}, {}, {}
W = { habitat = { GetHabitatContentsForBlueprint = function() return INHAB, INGRP, CHUNKS end, GetHabitatIDFromEntityID = function(_, e) return e + 1 end },
  habitatboundary = { GetRoof = function(_, e) return ROOF end, GetBoundaryObjectsForHabitat = function(_, h) return { tAttachableProps = { [{ EntityID = function() return h * 10 end }] = true } } end }, facilities = { GetAllHabitatsEntityIDs = function() return HAB end }, rides = { GetAllRides = function() return RID end },
  scenery = { AddGroupToBlueprintSelection = function(_, g) SEL[#SEL + 1] = "g" .. g end, AddSceneryToBlueprintSelection = function(_, p) SEL[#SEL + 1] = "p" .. p end },
  worldserialisation = { CreateSaveSelection = function() SEL = {} return { AddEntityID = function(_, e) SEL[#SEL + 1] = "e" .. e end } end,
    RequestSaveBlueprintToFile = function(_, s, sel, b) SAVED, FRAMES = s, 0 FILES["C:\\g\\MPZoo\\" .. s:match("[^/]+$")] = CONTENT end, HasSaveToFileCompleted = function() return FRAMES > 2, not FAIL, FAIL end } }
MPZ = { log = function(s) LOG[#LOG + 1] = s end, sGame = "C:\\g\\", N = { blob_load = function(p) BIG = FILES[p] and B64(FILES[p]) or "" return #BIG end,
  big_word = function(i) return (string.unpack("<i8", (BIG:sub(i * 8 + 1, i * 8 + 8) .. ("\0"):rep(8)):sub(1, 8))) end, blob_save = function(p, s) local x = UNB64(s) if not x then return 0 end FILES[p] = x return 1 end } }
'''
def game(content=b'[Darwin-Blueprint][COMP]' + bytes(range(256)) * 200):
    L = lupa.LuaRuntime(unpack_returned_tuples=True, encoding='latin-1'); g = L.globals()
    g.B64 = lambda s: base64.b64encode(s.encode('latin-1')).decode(); g.CONTENT = content.decode('latin-1')
    def un(s):
        d = base64.b64decode(s, validate=True); return d.decode('latin-1') if d.startswith(b'[Darwin-Blueprint]') else None
    g.UNB64 = un; L.execute(MOCK); L.eval('function(s) return assert(load(s, "ownbp"))() end')(open(os.path.join(HERE, 'dev', 'ownbp.lua'), encoding='utf8').read())
    L.execute('M, CLEARED = MPZ.OwnBp, 0 OLDNEW = TOOL.CreateNew M.Hook(function() CLEARED = CLEARED + 1 end) SENT = {} OUT = function(s) SENT[#SENT + 1] = s end GROUP = function(id) return id < 20 and 7 or nil end')
    return L
A, B = game(), game()
check('un plan du jeu n\'est pas un plan personnel', A.eval('M.IsOwn(nil) and not M.IsOwn("/run/Blueprints/Shops/x.blueprint")'))
A.execute('R = { TOOL.CreateNew({ tLocalBlueprint = { saveToken = { meta = { tBlueprint = { nPathCount = 0 } } } } }) }')
check('l\'outil charge un plan : le nom du precedent est oublie, l\'outil fait son travail', A.eval('CLEARED == 1 and LOADED == 1 and R[1] == "made"'))
A.execute('TB = M.Before(nil) HAB[901] = 901 RID[1] = 55 F, WHY = M.Tell({ [12] = "a", [11] = "b", [30] = "c" }, TB, GROUP, OUT)')
check('ce qu\'il a pose est choisi : batiment une fois, piece seule, enclos et manege nouveaux', A.eval('table.concat(SEL, " ")') == 'g7 p30 e901 e9020 e55', A.eval('table.concat(SEL, " ")'))
sent = list(A.eval('SENT').values()); check('le fichier part en plusieurs messages', len(sent) == 3 and all(len(x) < 30100 for x in sent) and A.eval('F').startswith('@'), (len(sent), A.eval('F')))
g = B.globals(); take = B.eval('function(s, k) local a = {} for p in (s .. "|"):gmatch("(.-)|") do a[#a + 1] = p end return M.Take(a, k) end')
r = [take(x, 2) for x in sent]; p = B.eval('function(s, k) return M.File(s, k) end')(A.eval('F'), 2)
check('chez l\'autre : le meme fichier, a l\'octet pres', r == ['OK|BPFILE|1', 'OK|BPFILE|2', 'OK|BPFILE|3'] and p == '/run/MPZoo/bpin.bin' and B.eval('FILES["C:\\\\g\\\\MPZoo\\\\bpin.bin"] == CONTENT'), (r, p))
fl = B.eval('function(s, k) return M.File(s, k) end')
check('le fichier d\'un autre joueur, ou un autre nom : non', fl(A.eval('F'), 3) is None and fl('@1-1', 2) is None)
two = lambda n, i: 'BPFILE|a-%d|%d|2|%s' % (n, i, base64.b64encode(b'[Darwin-Blueprint]').decode())
r = [take(two(n, i), 1) for n, i in ((1, 1), (2, 1), (1, 2), (2, 2))]; check('trois joueurs : deux plans qui arrivent meles par l\'hote', all(x.startswith('OK') for x in r) and [len(list(B.eval('M.tIn[1]').values()))] == [2], r)
r = [take('BPFILE|b-%d|1|1|AAAA' % i, 1) for i in range(9)]; check('... quatre au plus sont gardes', B.eval('#M.tIn[1]') == 4)
B.execute('M.tIn = {}'); take(sent[0], 1); check('un morceau manque : refuse, et pas de fichier', take(sent[2], 1).startswith('REFUSED') and fl(A.eval('F'), 1) is None)
for bad in ('BPFILE|..\\x|1|1|AAAA', 'BPFILE|1-1|1|999|AAAA', 'BPFILE|1-1|0|1|AAAA', 'BPFILE|1-1|1|1|AA%A', 'BPFILE|1-1|1|1|' + 'A' * 30001, 'BPFILE|1-1'):
    check('message faux refuse : ' + bad[:30], take(bad, 1).startswith('REFUSED|BPFILE'))
take('BPFILE|1-1|1|1|' + base64.b64encode(b'MZ' + b'x' * 40).decode(), 1); check('un fichier qui n\'est pas un plan n\'est pas ecrit', fl('@1-1', 1) is None)
def why(setup):
    L = game(); L.execute('M.nPaths = 0 ' + setup + ' TB = TB or M.Before(nil) F, WHY = M.Tell(NEW or { [30] = "c" }, TB, GROUP, OUT)'); return L.eval('F'), L.eval('WHY'), L.eval('#SENT')
for name, s, w in (('des chemins dans le plan', 'M.nPaths = 2', 'paths'), ('contenu inconnu', 'M.nPaths = nil', 'not known'), ('le jeu n\'enregistre pas', 'FAIL = "disk"', 'disk'), ('le zoo est en cours de partage', 'MPZ.Link = { sRole = "host", sState = "saving" }', 'being shared'),
                   ('joueur au hub', 'MPZ.bFrozen = true', 'being shared'), ('rien de nouveau', 'NEW = {}', 'nothing new'), ('fichier trop grand', 'CONTENT = CONTENT:rep(60)', 'cannot be sent')):
    f, y, k = why(s); check(name + ' : rien n\'est envoye, la raison est dite', f is None and w in str(y) and k == 0, (f, y, k))
L = game(); L.execute('M.nPaths = 0 TB = M.Before(nil) HAB[901] = 901 ROOF = 77 INHAB, INGRP = { 30, 31 }, { 7, 8 } F, WHY = M.Tell({ [12] = "a", [30] = "c" }, TB, GROUP, OUT)')
s = L.eval('table.concat(SEL, " ")'); check('un enclos pose sur des arbres deja la : seul ce qui est nouveau part', s == 'g7 p30 e901 e77 e9020 p30 g7', s)
f, y, k = why('TB = M.Before(nil) HAB[901] = 901 CHUNKS = { 5 }'); check('des chemins dans son enclos : le zoo est partage', f is None and 'paths' in y and k == 0, (f, y))
f, y, k = why('api.task.YieldFrame = function() FRAMES = FRAMES + 1 ON = M.bSaving if FRAMES == 2 then M.Uninstall() W = nil end end'); check('le joueur quitte le zoo pendant l\'enregistrement : le jeu n\'est plus appele', f is None and 'over' in y and k == 0, (f, y, k))
f, y, k = why('MPZ.Link = { sRole = "guest", sState = "idle" } api.task.YieldFrame = function() FRAMES = FRAMES + 1 if FRAMES == 2 then MPZ.Link.sState = "receiving" end end'); check('un zoo arrive pendant l\'enregistrement : rien n\'est envoye', f is None and 'shared' in y and k == 0, (f, y, k))
L = game(); L.execute('M.nPaths = 0 api.task.YieldFrame = function() FRAMES = FRAMES + 1 ON = M.bSaving end TB = M.Before(nil) F = M.Tell({ [30] = "c" }, TB, GROUP, OUT)'); check('le partage du zoo attend la fin de l\'enregistrement', L.eval('ON == true and M.bSaving == false'))
f, y, k = why('GROUP = function() error("C:\\\\Users\\\\Someone\\\\x.lua:3: bad") end'); check('une erreur : aucun dossier de ce PC dans la raison', f is None and 'Users' not in y and k == 0, y)
A.execute('M.Uninstall()'); check('session finie : l\'outil du jeu est remis', A.eval('TOOL.CreateNew == OLDNEW'))
print('%d / %d reussis' % (ok, n)); sys.exit(0 if ok == n else 1)
