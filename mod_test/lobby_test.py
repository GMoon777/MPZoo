"""Checks of the lobby (dev/lobby.lua) without the game: one Lua state per player, the two linked by lists of frames.
Hosting from a save, joining by address, names, ready, chat, start, closing, refusals. Run: python lobby_test.py"""
import os, sys, lupa
HERE = os.path.dirname(os.path.abspath(__file__))
ENV = r'''
SNET, MYID = {}, "76561190000000001"
NOW, AT_MENU, OUT, PUSH, PAGE, LOADED, STEAM, INVITE = 0, true, {}, {}, {}, nil, {}, ""
RETURNS = 0
local hudZ = { saveAgent = { OnPauseMenu_ReturnToStartScreen = function(self, h, bNoSave) if bNoSave then RETURNS = RETURNS + 1 AT_MENU = true end end } }
api = { world = { GetActive = function() return 'sandbox' end, GetScript = function() return { GetHUD = function() return hudZ end } end }, game = { RequestReturnToStart = function() RETURNS = RETURNS + 100 AT_MENU = true end }, localisation = { GetLocalisedText = function(k) return k == "Cancel" and "Annuler" or "" end }, time = { GetTotalTimeUnscaled = function() return NOW end } }
local cur, big = "", ""
local function word(s, i) s = s:sub(i * 8 + 1, i * 8 + 8) s = s .. string.rep("\0", 8 - #s) return (string.unpack("<i8", s)) end
HUD = { tAvailableSaves = { "a", "b", "c" }, LoadZoo = function(self, id, mode) LOADED = id .. "/" .. mode return true end,
  parkLoadSaveManager = { GetFlatSaveDataTableForSave = function(self, tok, i)
    return { uiParkName = "[FrontEndMenu_SaveParkName:Name=|Zoo " .. tok .. "|]", uiSaveName = "save " .. i, date = "[FrontEndMenu_LoadDate:TimeString=|10:00 01/01/2027|]",
             sGameMode = i == 3 and "Franchise" or "Sandbox", sSaveType = "zoo", nAnimalCount = i, nGuestCount = 10 * i } end } }
package.loaded["StartScreen.Shared.BaseStartScreenMode"] = { GetCurrentMode = function() if not AT_MENU then error("no menu") end return { startScreenHUD = HUD } end }
MPZ = { log = function(s) LOGS = (LOGS or "") .. s .. "\n" end, sVersion = "1.0", tConfig = { port = 47800, password = "" }, bSession = false,
  N = { text = function(k) cur = (k == 2) and "" or "192.168.0.10,127.0.0.1" return #cur end, text_word = function(i) return word(cur, i) end,
        file_write = function() return 1 end, send = function(s) OUT[#OUT + 1] = s return #s end,
        js_push = function(s) PUSH[#PUSH + 1] = s return 1 end,
        js_take = function() big = table.concat(PAGE, "\30") PAGE = {} return #big end, big_word = function(i) return word(big, i) end,
        steam = function(k, s) STEAM[#STEAM + 1] = k .. ":" .. tostring(s or "") if k == 1 then big = "Steam Nom" return #big end
          if k == 6 then big = INVITE INVITE = "" return #big end return 1 end,
        steamnet = function(k, a) SNET[#SNET + 1] = k .. ":" .. tostring(a or "") if k == 5 then big = MYID return #big end if k == 2 then return 55555 end if k == 3 then return 3 end return 1 end },
  Link = { sState = "idle", bUp = false,
    Start = function(r, p, n, pw) local K = MPZ.Link K.sRole, K.sPeer, K.nPort, K.sPw, K.sLastError, K.bPeerHello = r, p, n, pw, nil, false return "started" end,
    Stop = function() MPZ.Link.sRole = nil MPZ.Link.bUp = false return "stopped" end, Resync = function() RESYNC = true return "asked" end } }
'''
def player():
    L = lupa.LuaRuntime(unpack_returned_tuples=True)
    L.execute(ENV)
    L.execute(open(os.path.join(HERE, 'dev', 'menu.lua'), encoding='utf8').read().replace('return "menu ready"', ''))
    L.execute(open(os.path.join(HERE, 'dev', 'lobby.lua'), encoding='utf8').read().replace('return "lobby ready"', ''))
    L.execute('''function ticks(n, dt) for i = 1, n do NOW = NOW + (dt or 0.02) MPZ.Lobby.Tick() end end
      function ui(...) PAGE[#PAGE + 1] = table.concat({ ... }, "\\31") ticks(1) end
      function recv(s) local a = {} for p in (s .. "|"):gmatch("(.-)|") do a[#a + 1] = p end MPZ.Lobby.OnFrame(a) end
      function state() return MPZ.Lobby.Json(MPZ.Lobby.State()) end''')
    return L
ok = n = 0
def check(name, cond, info=''):
    global ok, n; n += 1; ok += bool(cond); print(('PASS ' if cond else 'FAIL ') + name + ('' if cond else '   ' + str(info)))
def pump(a, b):
    """delivers what each player sent to the other one"""
    for src, dst in ((a, b), (b, a)):
        out = list(src.eval('OUT').values()); src.execute('OUT = {}')
        for f in out: dst.globals().recv(f)
    return

H, G = player(), player()
J = H.eval('MPZ.Lobby.Json')
check('json : textes echappes, listes, tables triees', H.eval('MPZ.Lobby.Json({ b = "a\\"b</script>\\n", a = { 1, 2 }, c = true, d = { bList = true } })') == '{"a":[1,2],"b":"a\\"b\\u003c/script>\\n","c":true,"d":[]}',
      H.eval('MPZ.Lobby.Json({ b = "a\\"b</script>\\n", a = { 1, 2 }, c = true, d = { bList = true } })'))
check('pseudo : celui de Steam par defaut', H.eval('MPZ.Lobby.Name()') == 'Steam Nom')
H.globals().ui('open')
saves = [p for p in H.eval('PUSH').values() if p.startswith('MPZ.saves(')]
check('ouverture : sauvegardes envoyees a la page, textes du jeu traduits en clair', len(saves) == 1 and '"park":"Zoo a"' in saves[0] and '"date":"10:00 01/01/2027"' in saves[0] and 'FrontEndMenu' not in saves[0], saves)
check('sauvegardes : une franchise s\'heberge en defi ou en bac a sable', '"as":["Challenge","Sandbox"],"auto":false,"date":"10:00 01/01/2027","guests":30,"i":3,"mode":"Franchise","ok":true' in saves[0])
check('sauvegardes : un bac a sable s\'heberge tel quel', '"as":["Sandbox"],"auto":false,"date":"10:00 01/01/2027","guests":10,"i":1,"mode":"Sandbox"' in saves[0])
H.globals().ui('name', '  Hôte<b>|x  '); check('pseudo : nettoye et garde', H.eval('MPZ.Lobby.Name()') == 'Hôtebx' and H.eval('MPZ.tConfig.name') == 'Hôtebx', H.eval('MPZ.Lobby.Name()'))
H.globals().ui('host', '9'); check('heberger une sauvegarde inconnue : refuse', H.eval('MPZ.Link.sRole') is None and 'introuvable' in H.eval('MPZ.Lobby.sError'))
H.globals().ui('host', '2', ' secret '); H.globals().ticks(20)
st = H.globals().state()
check('heberger : salon ouvert, lien hote, zoo choisi', H.eval('MPZ.Link.sRole') == 'host' and '"phase":"lobbyHost"' in st and '"save":"Zoo b"' in st and '"addrs":["192.168.0.10"]' in st, st)
check('heberger : presence Steam avec le code Steam puis l\'adresse', '3:+mpzoo_connect steam:76561190000000001,192.168.0.10:47800' in list(H.eval('STEAM').values()), list(H.eval('STEAM').values()))
check('heberger : ecoute aussi par le reseau Steam, sur le port du lien', '1:47800' in list(H.eval('SNET').values()) and '"steamid":"76561190000000001"' in H.globals().state())
check('heberger : rien n\'est charge avant le lancement', H.eval('LOADED') is None)
check('heberger : mot de passe choisi, garde, donne au lien', H.eval('MPZ.tConfig.password') == 'secret' and H.eval('MPZ.Link.sPw') == 'secret' and '"hostpass":"secret"' in H.globals().state())
# the guest joins
G.globals().ui('name', 'Invité'); G.globals().ui('join', 'pas une adresse', '')
check('rejoindre : adresse invalide refusee', G.eval('MPZ.Link.sRole') is None and 'valide' in G.eval('MPZ.Lobby.sError'))
G.globals().ui('join', '192.168.0.10:47811', 'secret'); G.globals().ticks(20)
check('rejoindre : lien invite, port, mot de passe, adresse gardee', G.eval('MPZ.Link.sRole .. MPZ.Link.sPeer .. MPZ.Link.nPort .. MPZ.Link.sPw') == 'guest192.168.0.1047811secret'
      and G.eval('MPZ.tConfig.last') == '192.168.0.10:47811' and '"phase":"connecting"' in G.globals().state())
check('rejoindre : le mot de passe de l\'invite n\'est pas garde comme celui d\'hote', G.eval('MPZ.tConfig.password') == '')
H.execute('MPZ.Link.bUp = true MPZ.Link.bPeerHello = true'); G.execute('MPZ.Link.bUp = true'); G.globals().ticks(20); pump(G, H); H.globals().ticks(20); pump(H, G); G.globals().ticks(20)
sh, sg = H.globals().state(), G.globals().state()
check('salon, hote : voit l\'invite, pas pret', '{"host":false,"me":false,"name":"Invité","ready":false,"up":true}' in sh, sh)
check('salon, invite : voit l\'hote et le zoo', '"phase":"lobbyGuest"' in sg and '"name":"Hôtebx"' in sg and '"save":"Zoo b"' in sg, sg)
H.globals().ui('start'); check('lancer : refuse tant que l\'invite n\'est pas pret', H.eval('LOADED') is None and 'prêt' in H.eval('MPZ.Lobby.sError'))
G.globals().ui('ready', '1'); pump(G, H); H.globals().ticks(20)
check('pret : vu par l\'hote', '"name":"Invité","ready":true' in H.globals().state())
G.globals().ui('chat', '  salut | <b>toi</b>\n' + 'x' * 400); pump(G, H)
last = list(H.eval('PUSH').values())[-1]
check('discussion : recue, sans barre ni saut de ligne, 300 caracteres au plus', last.startswith('MPZ.chat({"kind":"msg","me":false,"name":"Invité","text":"salut   \\u003cb>toi\\u003c/b> xxx') and len(last) < 400, last[:120])
H.globals().recv('CHAT|<i>Mal|a|b'); last = list(H.eval('PUSH').values())[-1]
check('discussion : pseudo d\'un autre nettoye, texte recolle', '"name":"iMal"' in last and '"text":"a b"' in last, last)
H.globals().ui('start'); pump(H, G); H.globals().ticks(20); G.globals().ticks(20)
check('lancer : l\'hote charge sa sauvegarde en bac a sable', H.eval('LOADED') == 'userPark_2/Sandbox' and '"phase":"starting"' in H.globals().state())
check('lancer : l\'invite attend le zoo', '"phase":"starting"' in G.globals().state())
for P in (H, G): P.execute('AT_MENU = false MPZ.bSession = true'); P.globals().ticks(20)
pump(H, G)
check('en jeu : les deux en partie', '"phase":"game"' in H.globals().state() and '"phase":"game"' in G.globals().state() and '"where":"game"' in G.globals().state())
G.globals().ui('resync'); check('resynchroniser : demande au lien', G.eval('RESYNC') is True)
# the host goes back to the main menu: the game is closed for both
H.execute('AT_MENU = true MPZ.bSession = false'); H.globals().ticks(300); pump(H, G); G.globals().ticks(20)
check('hote revenu au menu : partie fermee, presence Steam retiree', H.eval('MPZ.Link.sRole') is None and '"phase":"none"' in H.globals().state() and '5:' in list(H.eval('STEAM').values())[-4:])
check('invite : prevenu, lien arrete', G.eval('MPZ.Link.sRole') is None and 'fermé' in G.eval('MPZ.Lobby.sError'))
check('invite : ramene au menu principal', G.eval('RETURNS') == 1)
G.execute('MPZ.Menu.bPage = true'); G.globals().ticks(70)
check('invite au menu : fenetre rouverte avec la raison', 'MPZ.open(true)' in list(G.eval('PUSH').values()) and 'fermé' in G.eval('MPZ.Lobby.sError'))
G.globals().ui('open', 'keep'); check('fenetre rouverte : le message reste', 'fermé' in G.eval('MPZ.Lobby.sError'))
G.globals().ui('open'); check('fenetre ouverte par le joueur : message efface', G.eval('MPZ.Lobby.sError') is None)
check('hote revenu au menu : il n\'est pas renvoye une seconde fois', H.eval('RETURNS') == 0)
# refusals and lost connections
G.execute('AT_MENU = true MPZ.bSession = false'); G.globals().ui('join', '10.0.0.1', ''); G.execute('MPZ.Link.sLastError = "wrong password"'); G.globals().ticks(20)
check('mot de passe refuse : message clair, retour au menu', G.eval('MPZ.Link.sRole') is None and 'mot de passe' in G.eval('MPZ.Lobby.sError'))
G.globals().ui('join', '10.0.0.1', ''); G.execute('MPZ.Link.sLastError = "version 1.0 here, 0.9 there"'); G.globals().ticks(20)
check('versions differentes : message clair', 'même version' in G.eval('MPZ.Lobby.sError'))
G.globals().ui('join', '10.0.0.1', ''); G.globals().ticks(100, 0.5)
check('hote injoignable : abandon apres 40 s avec un message', G.eval('MPZ.Link.sRole') is None and 'Connexion impossible à 10.0.0.1' in G.eval('MPZ.Lobby.sError'), G.eval('MPZ.Lobby.sError'))
G.execute('INVITE = "192.168.0.10:47800,25.1.2.3:47800"'); G.globals().ticks(80)
check('invitation Steam acceptee : rejoint la premiere adresse, fenetre ouverte', G.eval('MPZ.Link.sRole .. MPZ.Link.sPeer') == 'guest192.168.0.10' and 'MPZ.open()' in list(G.eval('PUSH').values()))
G.globals().ticks(20, 0.5)
check('invitation : adresse suivante essayee si la premiere ne repond pas', G.eval('MPZ.Link.sPeer') == '25.1.2.3', G.eval('MPZ.Link.sPeer'))
G.globals().ui('leave'); check('quitter : lien arrete', G.eval('MPZ.Link.sRole') is None)
G.execute('SNET = {}'); G.globals().ui('join', 'steam:76561190000000002, 192.168.0.10:47800', '')
check('code Steam : tunnel vers l\'hote, lien vers le port local', '2:76561190000000002' in list(G.eval('SNET').values()) and G.eval('MPZ.Link.sPeer .. ":" .. MPZ.Link.nPort') == '127.0.0.1:55555'
      and G.eval('MPZ.tConfig.last') == 'steam:76561190000000002' and 'par Steam' in G.globals().state())
G.globals().ticks(10)
check('code Steam : le tunnel est pompe a chaque image', list(G.eval('SNET').values()).count('3:') >= 10)
G.globals().ticks(70, 0.5)
check('Steam sans reponse : l\'adresse est essayee ensuite', G.eval('MPZ.Link.sPeer') == '192.168.0.10', G.eval('MPZ.Link.sPeer'))
G.globals().ui('leave'); G.globals().ticks(2)
check('quitter : tunnel Steam ferme', '4:' in list(G.eval('SNET').values()) and not G.eval('MPZ.Lobby.bSteamNet'))
G.execute('MPZ.N.steamnet = nil'); G.globals().ui('join', 'steam:76561190000000002', '')
check('sans Steam : message clair', 'Steam' in (G.eval('MPZ.Lobby.sError') or ''))
# a link started by config.lua (launcher command line, automatic tests) keeps the old behaviour
H.execute('MPZ.Link.Start("host", nil, 47800, "") AT_MENU = true'); H.globals().ticks(40); H.execute('AT_MENU = false MPZ.bSession = true'); H.globals().ticks(40); H.execute('AT_MENU = true MPZ.bSession = false'); H.globals().ticks(400)
H2 = player(); H2.globals().ui('host', '3', '', 'Challenge'); H2.execute('MPZ.Link.bUp = true MPZ.Link.bPeerHello = true'); H2.globals().ticks(20); H2.globals().ui('start')
check('franchise en defi : chargee en mode defi', H2.eval('LOADED') == 'userPark_3/Challenge', H2.eval('LOADED'))
check('lien lance par config.lua : pas de salon, jamais ferme par le retour au menu', H.eval('MPZ.Link.sRole') == 'host')
print('%d / %d reussis' % (ok, n)); sys.exit(0 if ok == n else 1)
