# Changelog

## 0.4.0 (2026-12-21) - multiplayer menu in the game

- Main menu: a new **Multiplayer** card opens a dialog: host a game, join a game, stop.
  The host reads there the address to give; the guest joins the address copied to the clipboard (nothing to type in the
  game) or the last address used.
- Launcher, as in MPFever: it updates itself from the GitHub releases (checked at each start, size and SHA-256 of the
  download verified, `autoupdate=0` or `ask` in `%APPDATA%\MPZoo\launcher.ini`), installs and updates the mod in the
  game by itself, and has one button, **Play Planet Zoo 2**. Hosting and joining are now chosen in the game only.
- The card is added to the menu's interface page by a short script, run through the public API of the JavaScript engine
  shipped with the game (`v8.dll`). No file of the game is modified, and its executable is not touched.
- If the card cannot be added (after a game update, for instance), the same dialog opens from the **Sandbox** card.

## 0.3.0 (2026-12-21) - first release with a launcher

- Launcher (`MPZoo.exe`): finds the game, installs / uninstalls the mod, host / join / play alone, optional password,
  starts the game through Steam, shows the session's status.
- Joining needs no shared save any more: the host's zoo is saved, sent and loaded by the guest, who only waits on the
  main menu. The same transfer repairs any lasting difference between the two zoos.
- Drift watch: parts, animals and staff are compared every 10 s; births and deaths are decided by the host's game only.
- Replicated: objects, buildings, blueprints, paths (all tools, demolition), barriers, terrain brushes, undo / redo,
  pause and speed, clock, season, weather, money, conservation credits, staff (hire, fire, move, salary, training,
  research, work zones), prices and other settings of facilities / habitats / exhibits, animal actions (name, sale, release,
  quarantine, contraception), rating and reputation, target number of guests.
- Known limits: two players; guests (visitors) are simulated by each game; market and storage are not replicated action
  by action; tested in sandbox mode.
- The guest reconnects by itself after a network cut; a link that stays silent for 45 s is closed and reopened.
