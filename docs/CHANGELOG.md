# Changelog

## 0.4.0 (2026-12-21) - multiplayer menu in the game

- Main menu: clicking the **Sandbox** card opens a « Multiplayer » dialog: play alone, host a game, join a game, stop.
  The host reads there the address to give; the guest joins the address copied to the clipboard (nothing to type in the
  game), the last address used or the one set in the launcher. The launcher is still there to install the mod, and can
  still choose host / join before starting the game.
- The cards of the main menu themselves cannot be extended by a mod (they belong to the game's interface page), hence
  the dialog on an existing card.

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
