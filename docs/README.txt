MPZoo - two players in the same Planet Zoo 2 zoo
================================================

MPZoo is a free and open mod (GPL-3.0). It is neither made nor endorsed by Frontier Developments.
Each player must own Planet Zoo 2 on Steam: the mod bypasses no protection and changes no file of
the game. PC (Windows) only.

INSTALL
-------
1. Extract the whole archive wherever you like (not into the game folder).
2. Start MPZoo.exe. The launcher finds Planet Zoo 2 by itself (otherwise: "Browse...") and installs
   the mod on its own. Three items are copied into the game folder:
     mpzoo.dll, the MPZoo folder, and the Win64\ovldata\MPZoo folder.
   "Uninstall" removes them all. Your saves are never touched.
3. At each start, the launcher looks for a new MPZoo version on GitHub, installs it and updates the
   mod in the game. To prevent it: autoupdate=0 in %APPDATA%\MPZoo\launcher.ini
   (autoupdate=ask: ask first).
Both players need the same version of MPZoo and the same version of the game.

PLAY
----
1. Click "Play Planet Zoo 2" in the launcher (or start the game from Steam).
2. On the game's main menu, click the "Multiplayer" card. (If the card is missing, the same dialog
   opens from the "Sandbox" card.)
  - The host (whose zoo is played) chooses "Host a game", reads there the address to give to the
    guest, closes the dialog, then loads their zoo as usual.
  - The guest copies the address they received (Ctrl+C) before opening the dialog: the button
    "Join <address>" appears (nothing to type in the game). The last address used is offered too.
    They then STAY ON THE MAIN MENU: the host's zoo arrives and loads by itself (20 to 40 seconds).
    The clipboard is only read when this dialog opens, and only to look for an address in it.
Port and password (optional): file MPZoo\config.lua in the game folder, for example
  return { port = 47800, password = "secret" }   -- the same password on both sides

Over the Internet: the host forwards TCP port 47800 on their router to their PC, or both players
use a private network (ZeroTier, Tailscale, Radmin VPN, Hamachi...) and the guest types the host's
address on that network. Windows may ask to allow the game through the firewall.

WHAT IS SHARED
--------------
  - Building: objects, buildings, blueprints, paths, barriers, terrain, deletion, undo/redo.
  - Time: pause, speed, date, season, weather.
  - Money and conservation credits.
  - Staff: hiring, firing, moving, salary, training, research, work zones.
  - Settings: prices, open/closed, heaters, food, contraception, and so on.
  - Animals: positions, names, selling, release, quarantine. Births and deaths are decided by the
    host's game.
  - Zoo rating and reputation, target number of guests.
The mod keeps checking that both zoos are identical. When it sees a difference (a birth on the host,
for example), the host's zoo is sent to the guest again, whose game then shows the loading screen for
a few seconds: this is normal.

KNOWN LIMITS (version 0.3)
--------------------------
  - Two players (one host, one guest).
  - Guests (visitors) are simulated by each game: their number follows the same target, but they are
    not the same people at the same place.
  - The animal market, storage and research are best used by the host: what the host does there
    reaches the guest through the resynchronisation.
  - Only the host saves the shared zoo. When the guest leaves the zoo (menu, hub), co-op is paused
    for them and resumes when they come back.
  - Tested in sandbox mode. The other modes are not validated yet.
  - When the connection drops, the guest reconnects by itself and receives the host's zoo again.
    A guest who went back to the main menu only has to load any zoo: the host's replaces it at once.
  - After a game update the mod may stop working until it is updated too.

IF SOMETHING GOES WRONG
-----------------------
The launcher shows the session's status. The full log is the file MPZoo\out.log in the game folder
("Open the mod folder"): attach it to any report on https://github.com/dkdknight/MPZoo/issues
To play without the mod: "Play alone", or "Uninstall".
