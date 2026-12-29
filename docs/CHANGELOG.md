# Changelog

## 0.5.13-gm49 - the water of a tank after an undo (fork, not released yet)

- **Undo of tank walls while others build could lose a lake beside them.** The wall can only come back with the water in its way taken away. All the water near the fences was taken, although an open lake is seldom
  in the way, and the game did not always allow it again. It is taken away one after the other now, the tanks first, and only as much as is needed. Water that is missing is made once every wall stands.
  - The game fills a closed tank by itself, with new water that is colder at first and warms up while the zoo runs.
- When the wall was refused even without the water, the tank stayed empty for everybody, with the message that nothing had changed (2 of 2 in the real game). The game takes that step back itself now, and
  the other players only hear of the water once the wall stands.
- **Undo of a moved, turned or resized object did nothing** when others had built since and the object had a colour or another setting (4 of 4 in the real game). The size was read together with everything behind it, which
  ended the undo in an error that only the log showed. An undo that ends like that tells its player now, too.
- **Doing the deletion of a tank wall again gave no money, and the next undo took its price once more** (3 of 3 in the real game, 599,400 for a whole tank). The game does not say what the undo cost when water is
  in the way. The mod left the money alone then, but did not note it, and took the refund that came next for one too many.
  - Taking the water away costs nothing and the game says nothing about it: the price of the fence was noted for the water, and so counted as not known. It is counted now, and an undo costs nothing in all.
- **A guest's game stopped (crash to desktop) when it deleted a fence with a panel that has no post**, in the first seconds after it joined (3 of 3 in the real game). Such panels are left in zoos played with an old
  version. The host put them right about 12 seconds after it had sent the zoo; now it does so before it saves the zoo for a guest.
- **Your next object had another colour than the one you used last**, after others had placed several of the same kind, or in place of the colour you had just chosen (5 of 33 in the real game). The game remembers one colour for each
  kind of object, whoever placed it. The mod notes your own and gives it back; it kept one note for every part it saw, and old ones came back later. Now it notes what the game remembers for each object by name, finds out from what the game shows which names share a colour, and leaves copies alone. One case can't be told apart: two objects named alike, one of them only just used, after the other player went back to the usual colour.

## 0.5.13-gm48 - a guest in the planet hub when the zoo is sent (fork)

- **A guest's game stopped (crash to desktop) when the host's zoo was announced while that player was in the planet hub.** The host waits for players it knows are there, so it took bad timing.
  The mod ended its session at once, and gave back the message it listens to for money. That belongs to the zoo's world, and in the hub another one is active: the game stopped there, 4 of 4 in the real game.
  - A guest in the hub now tells the host, keeps its session, and gets the zoo once it is back. Nobody else waits or loads.
  - A session that ends in the hub for another reason leaves that message alone.
  - In the real game since, with scripted players on the other side: 10 of 10 fine as a guest, 9 of 9 as the host, 6 of 6 when the session ended in the hub.

## 0.5.13-gm47 - guests lose the sound of animals and visitors (fork)

- **A guest's game runs at the ordinary speed now, except when its clock is more than three seconds off the host's**, and then only at speeds the game itself knows (half, 1x, 2x, 5x). Before, its speed was changed a
  little every second, for as long as the session lasted. The game's sound has a state for each speed of its own and for no other, and two guests lost the sound of the animals and the visitors again and again until
  they loaded the zoo; the host's speed is never touched and it kept its sound. The original 0.5.13 does the same. **Measured in the real game since: this was not the cause.** With such
  speeds for 10 minutes, as a host and as a guest, and over trips to the planet hub, the sound stayed. The cause is still being looked for.
- Every 30 seconds the log says how fast the game runs, how far a guest's clock is off, and which tool and camera are open.
- gm46 was packed without its version number and showed "?" instead. It played as it should; the number is back, and a test looks at it.

## 0.5.13-gm46 - the track editor no longer locks up (fork)

- **A piece of ride track put down while another player's change was being made could lock the whole game**: the handles stayed on the screen, no click and no Escape did anything, and only a restart helped. It
  happened to the host on 28 December. The original 0.5.13 has the same fault. The click now waits for the other player's change, and the piece is placed after it.
- Should the game's track editor stop for any other reason, it is closed by itself within a second, with a message, and the reason is written in the log.
- Tried in the real game, one host and two scripted guests: 5 of 5 clicks in that moment lock the editor with gm45, 51 of 51 do not with this fix.

## 0.5.13-gm45 - 0.5.13 and the three-player fixes in one version (fork)

- **Everything of 0.5.10 to 0.5.13 is in** (below), with the fork's fixes. Where both did the same job, one of the two stays:
  - Undo is the fork's: your own changes only, one after the other. The original's "press again to undo the last action, even if it is another player's" is left out on purpose:
    it takes away what somebody else built.
  - Repairs without a load are the fork's, which put paths, ground, lakes, pipes and fences right as well as objects and tracks. The zoo is sent only when that did not help, and to that player only.
  - New from the original: births, deaths and purchases in the exhibits with their genes and age, animals dead at the host kept for their memorial, a construction another game refuses taken back in the game
    that made it, staff trained to the host's level, the shop of a vendor, marketing campaigns, reports with fewer private details.
- **Eight faults the author of MPZoo found in our code are fixed**: a player who lost the connection in the hub counted as still there; orders the host gives itself were taken from any player; in a career the
  same animals could be given twice without being paid; the list of living animals left out copies; two players with the same name threw each other out; the list of animals received was never emptied;
  one deleted object was not found again by its place; an action refused once was sent again though it had been undone.
- **An exhibit animal that died at the host** was given back to it as a new one when a guest had not been told about it yet. It dies at the guests too now.
- `heal.lua` was missing from the files a release is made of.
- Only simulated so far, none of it tried in the real game: 61 sets of tests, among them 240 games with trips to the hub, more than 500 random games of three and 80 with everybody on the same objects.

## 0.5.13 - a refused construction no longer reloads the zoo

- **A path, fence, hole or blueprint that another player's game refuses** (a slope a little too steep there, a place that is taken) is undone in the game that made it, and its player is told to build it again a little differently. Before, the whole zoo was sent to everybody.
  - What another player built is never undone with it. When somebody built since, or when the same game refuses a third construction within five minutes, the zoo is sent as before.
- A blueprint that failed in the other game was missing there, and nobody was told.
- When two games judge a path differently, the log now holds the ground both of them stand on.

## 0.5.12 - births and purchases without a reload, who is doing what

Much of this version comes from the sessions of three players of [GMoon777](https://github.com/GMoon777), who wrote these fixes and gave
them to MPZoo ([pull request 6](https://github.com/dkdknight/MPZoo/pull/6)). Thank you!

- **A birth, a death or a sale in the host's zoo no longer makes the guests load it again.** Until now each birth sent the whole zoo to every
  guest. Their games now make the new animal themselves: same species, sex, place, name, colours, genes and age. When a game cannot make it,
  the zoo is sent as before. An animal the host keeps in storage reaches the others once it is in a habitat. (idea and search of the genes
  by GMoon777)
- **Animals a guest brings from the hub reach the host, then the others, the same way**, once they are all in their habitat or their exhibit.
  The price is taken once every one of them is there with its genes. An animal still in its crate is waited for. The host may take its time to place its own.
- **An animal that gets out no longer makes a guest load the zoo.** When its copy finds no way out in a guest's game, it stays inside there
  until the host's is caught: both are then in their crate.
- **An object that is not the same in two zoos is put right alone.** One bench that got lost on the way, or that one game refused, made the guest
  load the host's zoo again. Now the guest compares what stands in each square of its zoo with the host's, and only what differs is
  made, moved or taken away. The zoo is sent as before when that does not help: a missing shop or other facility, more than 300 objects,
  an object the game refuses three times. What differs on the ground, in the water or the paths still needs a load.
- **So is the track of a transport ride**: when it is not the same in another player's game, that game is told the whole track and changes only
  the pieces that differ. The zoo is sent as before for a station, or a way in or out, that is missing.
- **Fixed: pieces of a track taken away in one go on both sides of a gap** were refused by the other players' games.
- **Ctrl+Z takes back what you did yourself, not what another player built since.** Objects you placed, moved, painted or removed are put back
  alone, unless another player changed the same ones; money then comes back as for a demolition. When it cannot be done alone (ground, water, paths, rides, shops), MPZoo tells you first,
  and nothing happens: press again to undo the last action, even if it is another player's. (idea of GMoon777)
- **Ctrl+Z of the host on something built before a guest joined** no longer sends the zoo again when only objects are concerned.
- **Births, deaths and sales in the host's exhibits come without a load too**, with the same genes, colours, age and
  lifespan. Colonies have none of those that the game shows: they are made as the game makes them.
- **Fixed: the whole zoo could be sent again, every two and a half minutes, after somebody was hired.** When the staff differs, the guest's
  game now asks for the host's list and puts its own right: who is missing is hired, who is one too many leaves, at no cost. The zoo is only
  sent when that did not help. (GMoon777) Somebody hired again that way is trained up to the level the host's has.
- **Fixed: a path one of the games refused to build was missing there to the end, and nobody was told.** That game now tries once more; if it
  still cannot, the zoo is sent. A blueprint, a shop or an object is tried twice too, and a water pipe waits two seconds for a filter that is not there yet.
- **New: the shop a vendor is assigned to** is sent. (GMoon777)
- **New: the pinned species of the habitats are compared**: a pin lost when a zoo was loaded comes back. (GMoon777)
- **New: a habitat or an exhibit has the same name for everybody**, the host's: each game numbered its own, and "Habitat 1" could be another
  one for another player. (GMoon777)
- **New: the list of players tells how each one is doing**: playing, loading the zoo, in the hub, not answering. When somebody goes, the
  chat says why: left, connection broken, no answer for 45 seconds, loading that took too long. The host also reads who could not join, and
  why, with both versions of MPZoo. (GMoon777)
- **New: Escape closes the MPZoo window or panel**, and nothing else with the same press. (GMoon777)
- **Stop waiting asks for a second click**: it disconnects the players still loading. (GMoon777)
- **Fixed: "Exit to desktop" during a session** left the connections open while the game was closing, and could end on a black screen.
  Everything is stopped first. (GMoon777)
- **Fixed: a setting could reach the wrong object** when two of them stand at the same place (a shop and its stock). (GMoon777)
- **Fixed: a ready-made building could face another way in another player's game**, or have two of its identical parts taken one for the
  other: moving one of them moved the other one there. (GMoon777)
- **Fixed: a fence with a panel that has lost a post** could stop the session without a word, and the zoo was then sent again and again.
  (GMoon777)
- **Fixed: two players who demolish the same thing at the same moment**: the rest of their selection goes all the same, nothing is refused,
  and undone by either of them it comes back for everybody. (idea of GMoon777)
- **Fixed: a game could stop when several objects were copied at once.** (GMoon777)
- **Fixed: a path in a player's hand while another player's path or ground arrived across it** was placed on the ground of before: the ground
  under it was not the same in the two games. It is worked out again before it is placed.
- **A water pipe one game refused no longer sends the zoo**: the guest compares its water network with the host's and changes only what differs.
- A fence another game refuses is tried a second time there, half a second later: somebody may only have been passing.
- **The log tells each time the zoo is sent again, why, and how many times per hour of play**: a problem report now shows what to correct first.
- The button that fills an aquarium and the unlimited conservation credits are shared too. (GMoon777)

## 0.5.11 - reports sent in one click

- **Report a problem sends the report by itself**: a GitHub issue is opened for you, with the logs, no GitHub account needed. It is public,
  and nothing is sent before you agree to it. When the service cannot be reached, the report is finished by hand as before.
- The account name is taken out of Linux and Steam Deck paths too in the logs of a report.
- Nothing else changes in the game since 0.5.10, but every player needs the same version.

## 0.5.10 - Ctrl+Z when two players build at the same moment

- **Fixed: when two players built at the very same moment, the next Ctrl+Z or Ctrl+Y could take back another change in each game**
  (plants there, a brush stroke here), and the zoos differed from then on. Each change now has a name, the same in every game, and an
  undo says which changes it takes back: every game takes back those, whatever their order, without the zoo being sent. A change of
  another player made in the same instant as a Ctrl+Z can go with it, then in every game alike; Ctrl+Y brings both back.
  Tried on two PCs: plants and brush strokes made at the same moment, then undone and done again from each side, the same parts and the
  same ground each time, the zoo never sent. Every player needs this version: it does not play with 0.5.9.
- **Fixed: several pieces of track removed or replaced at once** were never found in the other players' games, and the whole zoo was sent
  again each time.

## 0.5.9-gm44 - the way to the planet hub, reused numbers, undo while others build (fork)

- **A game could stop taking what the others build after a trip to the planet hub.** It left while another player's change was half made, and that change stayed open for ever.
  Leaving waits for the change now (20 seconds at most), and nothing is begun or finished while the zoo is in the background.
- **Objects got mixed up after a trip to the hub.** The game gives the number of a deleted object to a new one, and messages about the old one hit the new one.
  Each game now keeps account of which object a number means for each player.
- **A player given the zoo again could lose what was just built, or have it twice.** The host reads all of that player's messages before it saves, and what is in the file is not played again.
- **What the host puts down is made in the order it is told.** It was made after messages that were still waiting, and could stand in the host's zoo alone.
- **Undo and redo of your own moves, deletions, buildings of objects and fences work when others have built since.** Paths, ground and water still can't be undone then.
- **An animal sent twice from the hub goes to its new habitat, and one taken out of storage no longer stands there twice.** Known: this is remembered within one session only.
- **Habitat names stay the host's**: a guest's game gave a name up after three tries, and two habitats could end up with each other's.
- **Lakes refused by a guest's game** have the ground under them put right first, then come again. Ground beside a missing lake is changed all the same.
- New objects keep the colours of the player who placed them. A path is laid with the settings of the player who drew it.
- The log says which habitat the game offered and chose when animals are sent.
- Tried in the real game: 68 trips to the hub while others build, with an earlier build of this version and without the wait before leaving; undo of objects, groups and 20 of 25 kinds of fence as host.
  Everything else is only simulated so far: 58 sets of tests, among them 2400 random games of three and 400 with hub trips, undo and loads.
- New tests: `simulated/hub_going_test.py`, `simulated/colour_test.py`, `simulated/nolake_test.py`, `simulated/globals_test.py`.

## 0.5.9-gm43 - undo and water of buildings (fork)

- **A ready-made building the host's game refuses no longer holds up everything after it.** Moves and deletions of that player waited for the numbers of a building that never came.
  It is over at once now, and the building is taken away at its player, with a message. A late or missing answer never gives one building the numbers of another.
- **An undo sent just as somebody else built was done at the host only.** The third player kept the piece. It could also take a piece another player had placed at that spot.
- **Undo of a building, a water or a stamp names its place**: a game that had not been able to build it took back the one built before it.
- **An aquarium can be undone.** The game fills it a few frames later, as a step of its own with nothing in it, and the player read that somebody else had built since.
- **Something put right in the background no longer blocks undo.** It goes back together with the player's own change and is put right again afterwards.
- **Lakes are compared all the time.** The water of a tank has no message of its own, so nobody noticed when one game lacked it, and the repair ended in a whole load.
  A missing lake is now made from what the host's game keeps about it, with its colours, in about 15 seconds.
- A tool that was emptying a lake while another player's action went in no longer meets an error.
- Tried in the real game with one real host and scripted guests, and with a real guest and a scripted host for the undo after a repair.
- Known: redo is empty once anybody has built, or something was put right, after the undo. The game clears it. Apart from pieces placed, a change can only be undone until somebody else builds.

## 0.5.9-gm42 - barriers joined to others (fork)

- **Editing a barrier joined to another one stopped the session or the whole game.** Two panels had been saved without the post at one end: one player had taken the post
  away while another was building from it. The game's own function for "everything joined to this fence" does not survive such a panel. It is not used for one any more.
- **Panels without a post are repaired by themselves**, also in zoos saved earlier, once a minute and with their gate, and the repair is saved with the zoo.
- **A post somebody has built on is never taken away** by an older change of another player, and a panel never comes without its posts.
- **Two players on the same piece at once end up with the same fence.** The host tells everybody how the place looks when two changes met, or when one could not be made as asked.
  No doubled posts or panels, and no stray halves when one player splits a panel another one is moving.
- A piece that somebody else removed is let go by the fence tool of the player who had it selected.
- **The comparison in the background knows every fence**: free ones that close no habitat, their height, gates, and posts alone. It knew those of finished habitats only.
- If the game leaves the session's task in the middle, another one goes on at once. It took ten seconds and a whole zoo for everybody.
- A gate put back in a fence that is gone by now is answered properly instead of ending in an error.
- Tried in the real game with one real host and scripted guests: every way of editing, undo and redo, 84 cases of two at once, 400 random changes, saving and loading, joining.
- New tests: `simulated/fence_three_test.py` (three players, random changes), `simulated/lost_test.py`; `simulated/fencefix_test.py` rewritten.

## 0.5.9-gm41 - ready-made buildings the right way round (fork)

- **A blueprint could stand a quarter or half a turn off in the other games.** The game chooses the frame of a blueprint among several directions, and not the same one each time.
  "Its frame points this way" meant another building direction there. How the whole was moved from where the file has it is sent now, which is the same in every game.
- **Each game looks at some of the parts once it is placed.** If the building stands another way round, it is taken back and turned, in the same action.
- A blueprint is told once it is made, a few frames after the click. An undo pressed in between waits for it.
- The log says how many parts of a blueprint are more than half a metre apart in the two games.
- New test: `simulated/blueprint_test.py`.

## 0.5.9-gm40 - water placed by two players at once (fork)

- **The water tool stayed on "place" for ever when two players placed water at the same time**, and no window opened any more, not even Multiplayer. The other player's water
  used the game's only lake preview; this player's was dropped, though the others already had it, and the tool waited for it. It is now worked out again and placed after it.
- If its place is taken by then, the chat says so and the lakes are compared.
- **No tool waits for ever any more**: 20 seconds at most for something placed, 45 for a preview. The game can then close the tool and open its windows.
- **The water repair went round in circles** (61 tries in a few minutes, 48 refusals), and each round put the tools of both players aside. Three tries for a difference now.
- Water the host's game refuses is taken away at its player, who is told. It isn't told again and again.
- Two players who empty the same lake: the second preview is dropped instead of given back for a lake that is gone.
- New test: `simulated/water_test.py`.

## 0.5.9-gm39 - copying several objects at once (fork)

- **The host's game crashed right after a change of four objects at once.** Most likely they were copies: the mod asked the game about the colours, texts and lights of the
  copies before they were in the zoo. It now reads all of that on the originals. The crash itself was not reproduced, so this is the likely cause and not a proven one.
- The game is never asked about a building group with number -1 any more.
- The log says how many parts are described, and whether they are copies, before the game is asked about them.
- New test: `simulated/copies_test.py`.

## 0.5.9-gm38 - paths the host's game refuses (fork)

- **Paths jumped about for the guests.** The host's game refused 22 of 55 glass tunnels a guest laid. They stayed in that guest's zoo only; the next ones were joined to them,
  50 deletions found nothing at the host, and the next load changed it all. A refused path is now taken back at its player at once, and the chat says so.
- **A refusal held the host up for ten seconds**, 68 of 82 seconds at the worst. It is over after a few seconds at most.
- (gm37 had this too, with a second try at a refused path that can stop the game with tunnels. Not to be used.)
- Why the game refuses a path is in the log now ("the game does not allow it: ..."). It is still unknown for those tunnels.
- Deleting a path the host doesn't have is no error any more, and isn't told again and again.
- New test: `simulated/pathno_test.py`.

## 0.5.9-gm36 - undo takes back only your own changes (fork)

- **Ctrl+Z took back the last change whoever had made it.** A guest kept it pressed for seven seconds: 31 steps, among them six walls of the host and six rocks of the
  third player. Each step now has its owner. Undo and redo only touch the player's own steps.
- With others' changes on top of it: something placed is taken away again by itself (redo doesn't bring that back). A move, a deletion, a path, a fence or a stroke of the
  brush stays, and the chat says why nothing happened.
- The others take a step back only for the player who made it. "UNDO|?" fitted any step before, so that a stroke undone in one game took a wall away in another.
- A stroke of the brush is one step however many pieces it came in, and is never in one step with somebody else's change.
- New test: `simulated/undo_test.py`.

## 0.5.9-gm35 - differences are put right in the background (fork)

- **The message about Resynchronise is the last resort.** It came as soon as one action was refused, before the zoos had been compared. Now the difference is looked for
  and put right first, without a load, and a player is only told when that has failed.
- **Paths and ground** (`heal.lua`): where they differ, the host gives that guest the path as it was built, takes away pieces that should not be there and levels the ground
  to its own height, looks again, and follows a path beyond the place it looked at. Ten looks at most, then the message. `MPZ.bNoHeal = true` switches it off.
- **Lakes**: a missing one is filled, one too many is emptied. **Fences**: missing panels come with their posts and gate, extra ones go (`FENCEFIX`).
- **A refused ride, pipe, fence, path or lake is told again** after 4, 12 and 40 seconds: what it needed is often there by then.
- **Undo by place.** An undo no longer fails because somebody else built in between: what was placed is found by its place and taken away, and what a player's undo brought
  back is given to the others.
- **New animals are sent one by one**, as soon as each is in its habitat. Two tortoises waited twelve minutes for others that were still on their way.
- Two repairs asked for in a row: when the host was busy, only one of them was counted as not done, and the other was given up too early.
- More than 40 different things are put right 40 at a time instead of not at all.

## 0.5.9-gm34 - the piece in hand stays while others paint the ground (fork)

- **The piece in hand no longer flashes while somebody paints or shapes the ground.** A brush sends ten changes a second. Each took the piece away, and once a second it
  came back for a single frame (a log of 26/12/2026: 55 times in a minute, out of sight for 42 of its 60 seconds). What the others do now waits up to 20 seconds and up
  to 600 messages while a piece is in hand (6 seconds and 40 messages before, which a brush fills in four seconds).
- What waited is done in one go: up to 32 brush edits in one change, and the piece does not come back in between. When that takes over 5 to 10 seconds, the piece is shown for
  five seconds at least before the rest is done.
- Looking for differences (paths, ground, lakes) waits for the piece in hand as well.
- The price: while you hold a piece, you see what the others build up to 20 seconds later.

## 0.5.9-gm33 - everybody sends animals at once, credits, less flashing (fork)

- **No more turns for animals.** Any number of players can buy in the hub and send animals to the zoo at the same moment. The turn existed because a guest's whole zoo used
  to become everybody's; since the host's game makes each new animal itself, nothing is lost by sending together. Each purchase is paid once.
- **An animal the host's game can't make yet is kept and tried again** every half minute, also after a load. Before, the guest's whole zoo was offered instead, and that was
  refused as soon as somebody else had brought an animal, so the new one was lost.
- What still sends a whole zoo (a change no message describes) waits by itself until nobody is in the hub or bringing animals.
- **Credits.** Animals bought by a guest and left in storage are now paid for by the zoo as well. The host's "unlimited credits" setting reaches the guests. The balance
  before and after a purchase is written in the log. Credits never go below zero when two players spend them at once.
- **The piece in hand flashes far less while others build.** The game shows one preview at a time, so each action of another player took the piece away for a tenth of a
  second. What the others build now waits until the piece is put down or let go, six seconds at most, and is then done in one go. The order of the changes, and so of undo,
  stays the same in every game. `MPZ.bNoHandWait = true` switches it off.

## 0.5.9-gm32 - the original's 0.5.9 and the fork's fixes together (fork)

- **Everything of the original's 0.5.9 is in** (its own section is below): the visitors' window and the finances for everybody, the water network, the roofs of
  habitats, rounded and painted paths, the track of a ride piece by piece, buildings that no longer vanish after a save, and its crash fixes.
- **Where both had mended the same thing, one version was kept:**
  - Changes to a fence, gates, pillars and nets: the original's. It also covers posts that move, colours and a whole habitat that is moved. Kept from the
    fork: every post and panel is looked for before anything is changed, so a fence that differs is refused instead of half changed.
  - Rides: the original's. It also shares the building of the track. The fork had only shared opening, tests, prices, names, trains and colours.
  - A player cut off behind a long queue of actions: the two were combined.
  - The preview of an action left open when a session ends: the original's.
  - Exhibit animals from storage: the fork's names for them first, then the original's look into storage.
- **Undo with rides, gates and pipes.** Each game names its steps so that an undo never takes back another one; the steps of the original's new messages are counted too.
- A station that was moved is found again by its place with the fork's names for objects as well.
- A guest's questions to the host no longer count as building, for all of the fork's questions too: they kept the check for a quiet moment from ever ending.
- To install by hand, copy the whole MPZoo folder: there are new files (`trackmsg.lua`, `plumbsync.lua`, `guestsync.lua`).

## 0.5.8-gm31 - exhibit animals without a load (fork)

- **An animal added to an exhibit, by anybody, appears in every game without a load.** A birth, a death, a sale or a purchase in an exhibit used to leave the zoos different
  until everybody loaded, and a guest's new exhibit animal sent its whole zoo to the others. Each game now makes or removes the one animal
  (`EXQ`, `EXA`, exhibit.lua). Its species, sex, name and contraceptive setting are those of the original; its age, colours and genes come right with the next load.
- **Naming, selling, storing and placing such an animal reaches the others.** Each game gives the animal its own id, so they now go by the host's.
- **An exhibit animal put in storage can be placed again by any player.** The other games refused it because it was in no exhibit at that moment.
- An animal the host does not know yet is told to the host, never taken away.
- To install by hand, copy the whole MPZoo folder: it has one new file, `exhibit.lua`.

## 0.5.8-gm30 - burrow entrances placed by a guest (fork)

- **The host's game accepts a burrow entrance another player places or moves.** It refused every one as "obstructed". The entrance digs a hole in the previewed ground
  and was judged by the ground as it was before; the game's own tool sets it down again in every frame. What is refused is now set down again too, up to 20
  frames; one or two are enough (12 of 12 in the real game). Two entrances within a few metres of each other can still be refused.
- The log names only the true reasons when the game refuses something; the list used to be cut off before the one that mattered.

## 0.5.8-gm29 - one object put right instead of a whole zoo (fork)

- **The crash to desktop a second after a load.** The mod kept the last thing a player had in hand (its list of changes, `HD.clLast`) when a zoo was left. Lua destroyed
  it in the next zoo, where it no longer belonged, and the game stopped. It depended on when Lua cleaned up, so it seemed random: 2 of 15 loads. With the clean-up
  forced right after the load it came in 4 of 6 loads with an object in hand and in none without; with the fix in none of 12.
- **An object that is missing, stands elsewhere or is too many in a guest's zoo is put right by itself**, usually within a minute or two, without a load and without
  a word. The guest names the ones that differ (`WHEREF`), the host sends what it would have sent when they were built. `MPZ.bNoPartFix = true` switches it off.
- **The comparison of places had never worked in play.** While a message is answered the mod counts as busy, and the check for a quiet moment took that for somebody
  building, so every difference was dropped unseen. It also waited for 8 seconds in which nobody builds: 11 comparisons in an hour and a half (guest's log).
  Now only the player's own hands have to be empty.
- At most 40 objects at once, and a kind of object at most twice in ten minutes: a ball that the animals push is left alone. Fences, paths and ground are still told, not
  put right.

## 0.5.8-gm28 - copied animals keep their genes and their age (fork)

- **An animal that arrives without a load has the genes, the grades and the age of the original**, whoever brought it. The game has no function for it, so a small
  library of ours, `mpzgene.dll`, writes the 72 genes and the age into the animal the game has just made (`GENEQ`, `GENEA`, gene.lua). It finds the animal by its
  own genes, checks its number and age again just before it writes, and writes all or nothing. `mpzoo.dll` is unchanged. `MPZ.bNoGenes = true` switches it off.
- Without the library, or when the animal is not found, everything goes as in gm27: species, sex, name and colours are right, the genes come with the next load.
- Colours and patterns of copied animals are sent in full, no longer rounded.
- **Escape closes the multiplayer panel inside a zoo too.** gm27 changed the game's general Escape script, but each zoo has its own copy of it.
- **A load never starts while something is still in a player's hand.** After 60 seconds it used to start anyway; that load never ended, and the game closed itself
  two minutes later (reproduced in the real game). What is in the way is cancelled now, or the player is asked to put it down.
- To install by hand, copy the whole MPZoo folder: it has two new files, `gene.lua` and `mpzgene.dll`.

## 0.5.8-gm27 - Escape, the Multiplayer card, and who was disconnected and why (fork)

- **Escape closes the multiplayer window**, in the main menu and in a zoo, also while something is being typed. The same press does nothing else in the game.
- **The Multiplayer card comes with the others.** The mod waited 180 turns of the game after the main menu was there, about four seconds (guest's log: 3.3 to
  4.5 s). It waits 10 now, and the script waits by itself for a page that is still being read.
- **The chat says who was disconnected and why**: left, took too long to load, no answer for 45 seconds, or the connection broke off, with what that player was
  doing (loading the zoo, in the hub). It says when they are back, and when somebody could not join (another version, wrong password, game full). A guest
  reads why the host is gone, and when it is connected again. Before, all of these read "left the game" or nothing.
- Making an animal costs nothing in the game (checked in the real game): the host's cash is left alone.

## 0.5.8-gm26 - a guest's new animals appear without a load (fork)

- **When a guest brings animals from the hub, nobody loads the zoo any more.** The guest used to hand its whole zoo over, and the host and the third player
  loaded it. It now tells the host about each animal (`NEWA`), and the host's game makes one of the same species, sex, place, name and colours and pays what was
  spent in the hub. The guest keeps its own animal; the third player gets one like the host's. The price: the host's zoo is the one that is kept, so that
  animal has other genes and another age in it. `MPZ.bNoGuestLook = true` hands the whole zoo over as before.
- An answer that is lost makes no second animal and no second bill. What was not told yet outlives a load.
- A guest whose zoo lacks some of the host's animals no longer has to load before it may send any.
- The whole zoo is still handed over for exhibit animals, and when the host's game can't make an animal.
- The first employee hired could be told at 0,0,0 (real game, 26/12/2026). An employee without a place yet is told once it has one.

## 0.5.8-gm25 - the host's new animals appear without a load (fork)

- **An animal the host buys, brings from the hub or sees born is made in the other games too, within half a minute, and nobody loads the zoo.** Same species, sex,
  place, name and colours. The game offers no way to give it the same GUID, genes or age (tried in the real game): `MPZ.tTwin` keeps under which GUID the host
  knows it, and every message uses that one. Genes and age are the host's again after the next load.
- One still in its crate at the host is made once it is out. One the game can't make is told, as before.
- A guest's own new animals still go by the zoo: the host's game has to load them, or their genes would be lost.

## 0.5.8-gm24 - a difference that is none (fork)

- **A guest loaded the zoo about half a minute after each time building stopped**, and again after that load (host's log of 26/12/2026, six times). The
  comparison counted every part the game has a name for: one in a player's hand, and the groups of buildings, which have no place. The host's game held 20 to 27
  such parts more than the zoo it sent. Only what stands in the zoo counts now. The guest's log confirms it: seven of eight such loads were one or two
  `PartDataBuildingGroup` too many at the host.
- A real difference of the parts is named, part by part, in the logs of both. The same one after a load is not asked for again.
- The tests added by the fork are sorted: `mod_test/simulated`, `mod_test/real_game`, `mod_test/probes`.

## 0.5.8-gm23 - the staff is put right without a load (fork)

- **A difference between two lists of employees no longer loads the zoo.** After somebody was hired, a guest's game asked for the whole zoo about 30 s after each
  load (host's log of 26/12/2026: twice, with a hired employee in the zoo; the guest's log showed later that the cause was another one, see gm24). The guest now asks for the
  host's list of employees: names are given again, who is missing is hired, who is one too many leaves, a salary is corrected. Also once after each load.
- Employees who were dismissed no longer count in the comparison: they walk out of each zoo in their own time.

## 0.5.8-gm22 - no load during play that the player did not ask for (fork)

- **A difference between two zoos no longer loads the zoo of a guest by itself.** The guest is told, and clicks Resynchronise when it suits them. Such a
  load could end on the desktop (six times in an evening for one guest, 26/12/2026). The price: until then that small difference stays. The zoo still
  comes by itself when a player joins or comes back, when a guest brings animals, and when a guest wants to send animals but lacks some of the host's.
- The host's log says why a guest asks for the zoo.
- An employee hired by another player is put down as the game's own tool does it, not made, moved and set to work in one frame.

## 0.5.8-gm21 - a new animal no longer makes anybody load the zoo (fork)

- **When the host gets animals, the other players are told instead of loading the zoo.** They see the animals once they click Resynchronise, when it
  suits them; everything else goes on being shared. The same for births, and for the animals of the exhibits. A guest who brings animals still
  hands its zoo over, and one that lacks some of the host's still loads once before it can send any.
- **A guest's game stopped a split second after a load, five times in an evening** (26/12/2026), never when it joined with a game just started. The
  modules of the session and the screen of the zoo that was left were kept until just after the load, and destroyed then: they are let go of
  while that zoo is still there. A likely cause, not proven: no log or dump of that guest was read yet.
- The log names the first frames after a load.

## 0.5.8-gm20 - changing the fence of an aviary no longer reloads the zoo (fork)

- **A net that follows its fence** was taken for a change no message describes, and every guest loaded the zoo. The game makes the net follow by
  itself, in each game: the fence is told, as before, and nothing more is needed.
- When a zoo does have to be shared, a guest that has just loaded is left alone for a minute (two loads three seconds apart, 26/12/2026).

## 0.5.8-gm19 - one load for a delivery, not two (fork)

- **A player who joined while animals were being delivered loaded the zoo twice** (26/12/2026, 22 s apart): the animal that was in its crate was missing
  there, and the zoo was asked for while the next one was still in its own. It is now asked for once the host's deliveries are over (five minutes at most).

## 0.5.8-gm18 - what stands in one player's game stands in the others' (fork)

- **The host's game refused every burrow entrance a guest placed** as "obstructed" (12 out of 12, 26/12/2026). An action the game refuses is tried once
  more with its collision checks off (the options of the game's own settings), and the player's own options come back right after. The log tells
  what they were. The exact reason the host found it obstructed is not known; this does not depend on it.
- A part placed by another player waits, as the game's own tools do, until the game has built it before asking whether it fits.

## 0.5.8-gm17 - what a guest builds up to a load is kept (fork)

- **A guest's last actions before it loads a zoo were lost**: they reached the host once its zoo was saved, were refused, and the load took them away
  from the guest's own game (six brush strokes, 26/12/2026). The guests that are about to load stop first and say so, then the zoo is saved.

## 0.5.8-gm16 - less work for the host while a guest shapes the ground (fork)

- **Another player's brush strokes are made in fewer changes**: the first edit at once, the next ones gathered for eight frames. A host's graphics
  driver failed at the end of half a minute of a guest's painting, 450 changes of the ground one by one (26/12/2026; the driver may be the whole cause).
- **A guest whose animals were lost to a zoo that arrived first** made the host load a zoo without any new animal, and pay the difference between the
  money of the two zoos. That share is dropped, and the player is told to look in Animal Storage.

## 0.5.8-gm15 - the game no longer stops while somebody loads (fork)

- **No pause for the others while a player loads the zoo**, also when the only guest or every guest loads. It was already so for one guest out of two;
  with two players every load stopped the game for both. What is done meanwhile reaches the player who loads afterwards. Still paused: the start of
  a game, and while the host takes over the zoo of a guest who brought animals.

## 0.5.8-gm14 - a tool that can place nothing any more gets out of it (fork)

- **A guest could place nothing after a load that took more than a minute** (26/12/2026; the piece could not be seen, the game said "blocked"). The
  cause is not known yet. Three ways into it are closed: the emergency that lets a hanging load go ends as soon as the new zoo is there, a preview left
  open by nobody is taken away after five seconds, a preview the mod had set aside and forgotten is made again. If nothing helps, the player is told.
- The log says why the game refuses what a player places, and what the mod holds at that moment.
- The log names each animal that is listed in, or stands in, another habitat than its own.

## 0.5.8-gm13 - guests can send animals again, the version is shown (fork)

From the first minutes of gm12 in the real game. Replaces gm12.

- **A guest could not send animals from the hub** once the host had any (gm9 to gm12). The guest's list of animals was read on its way into the hub, where the
  game shows no animal at all: it was told that its zoo lacked all of them, its send was held and it loaded the zoo again, at each visit. The list is
  now read while the player is still in the zoo.
- The log says which animals the game holds for each habitat.
- The Multiplayer window and the session panel show the installed version of the mod.
- A join refused over versions names both of them, at the host and at the guest.

## 0.5.8-gm12 - a player who joins no longer waits for the animals (fork)

From the first minutes of gm10 in the real game. Replaces gm11. Simulated tests only so far.

- **A player who joins gets the zoo at once**, even while somebody's new animals are on their way; the zoo with the animals follows. It waited with an empty
  screen, up to ten minutes, and leaving began the wait again. While the host is in the hub, the player who joins is told so.
- **The zoo waits for every animal that was sent to a habitat**, also for those the game has not made yet: it makes them one after another, and none of its lists
  holds them before. An animal sold or sent away on the way is not waited for.

## 0.5.8-gm11 - coming back from the hub no longer stops the game (fork)

From a guest's own log of the same evening. Replaces gm10. Simulated tests only so far.

- **A session no longer starts on a zoo in the background.** A guest went back to the hub right after sharing animals. The host's answer started the mod's
  session again there, on an empty world (0 parts, 0 animals); back in the zoo, the first path of the host was built with it and the game stopped. The session
  now waits for the way back.
- **What the others built meanwhile waits until the player has settled**: three seconds after a load or the hub, and while the game asks where new animals go.
  Then it is done one action at a time. The chat goes on.
- **No zoo is sent to a guest in the hub.** It answers nothing there, and after 30 s without an answer the host sent it the whole zoo, behind the hub.
- The log names every message of a session's first seconds before it is done, to find two other crashes seen about two seconds after a load.

## 0.5.8-gm10 - the new zoo is loaded at once, habitats have one name (fork)

From the same evening. Replaces gm9. Simulated tests only so far.

- **A guest who is sent a new zoo loads it straight away.** The changes that still waited in its game were tried one by one first, each up to 17 s behind a
  preview that never ended: the zoo was looked at three and a half minutes later, and the guest went on playing in a zoo nobody shared any more. They are in
  the new zoo already, so they are dropped.
- **A habitat has the same name for everybody.** Each game counted "Habitat 1", "Habitat 2"... for itself, and only names typed by a player were shared.
  The host's names are now everybody's. The log says to which habitat, by name and by place, an animal is sent.
- After a zoo is taken from a guest, an animal that woke up in another habitat than its own is sent to the right one.
- A guest whose animals did not reach the host shares its zoo again, less and less often, and is told how many are missing after a load.
- An animal whose body is not made yet is not steered by the mod (one possible cause of a crash seen just after a load).

## 0.5.8-gm9 - animals from the hub no longer lost (fork)

From the same evening. Replaces gm8. Simulated tests only so far.

- **No zoo is shared while an animal is still in its crate.** Five animals were sent off to a habitat and one was left once everybody had that zoo. The zoo is
  now shared once every animal is out of its crate, those of an earlier trip to the hub too, and the host's own as well.
- **One player's zoo never takes the place of the host's if it lacks one of its animals.** The lists are compared first. The host's zoo is copied to the disk
  before it is replaced (`before_1` to `before_3.bin` in the MPZoo folder), compared again after the load, and put back if an animal is missing.
- **One player at a time sends animals from the hub**, the first one there. The others are told when they come in, before they buy. A send that is held says
  that the animals were NOT sent and where they are, and a message comes when it is their turn.
- Animals a player brought are no longer removed from that player's game because the host never received them: the zoo is shared again.

## 0.5.8-gm8 - a load that hangs lets go by itself (fork)

Replaces gm7. Simulated tests only so far.

- **A load that never ends, whatever tool or preview is behind it.** The game leaves the old zoo only once its open tool is closed, and a tool that waits for
  a preview nobody answers for is never closed. After 40 s of loading, the mod tells such a tool that its wait is over, and the load goes on.
- A player who has not come back from a load after 100 s is named to everybody. The log says where a long load is.

## 0.5.8-gm7 - the entrance of a burrow (fork)

From the same evening. Replaces gm6. Simulated tests only so far.

- **The entrance of a burrow was refused by the host's game**, four times out of four, and the guest who had placed it loaded the zoo again. The game has a
  tool of its own for the parts that only go on the ground. A part that is refused is tried once more the way that tool sets it down, and the log now
  says why the game refuses.
- **An object the host's game does not take** is taken away from the game of the guest who placed it, with a word in the chat, instead of the whole zoo loaded again.

## 0.5.8-gm6 - loads that never end, pins that vanish (fork)

From the same evening, still on gm4. Replaces gm5. Simulated tests only so far.

- **A load that never ends.** The open tool was put down when a load began, but the zoo takes a while to arrive: an object picked up in between was still
  in hand when the load was asked, and such a load never ends. Tools stay closed until the zoo is loaded.
- **A zoo loaded while nobody built anything.** When everybody rests, the paths and the ground are compared. The ground was a little higher or lower at
  17 points of 392, most likely after a blueprint that levels it, and that player loaded the whole zoo. Only a missing path or more than 1.5 m of ground counts now;
  the rest is written in the log.
- **Species pinned to a habitat vanish, or do not show.** A pin was sent once and never looked at again. The host's pins are now compared with every
  player's every few seconds and put right, and those a load loses come back.

## 0.5.8-gm5 - fewer loads while everybody builds (fork)

From the host's log of the first evening with three real players on gm4 (six rounds of loading in 26 minutes). Simulated tests only so far.

- **A guest that received nothing any more behind its own open tool.** After a long brush stroke of another player, a preview stayed open that no tool
  answered for. Each action waited 17 s for it and failed, the zoo was sent again, and it came back. The mod now knows every preview the game makes: one
  that nobody holds is taken away after half a second, one cancelled before it is made is cancelled once it is, and an action that fails takes its own away.
- **An open tool gets its preview back once a second at most** during a series of actions of another player, not between each of them.
- **Paths and ground compared while a tool was open**: what a player holds in hand was read as if it were laid, the likely cause of two loads for both
  guests. Nothing is compared while a tool shows something, and a player loads the zoo for such a difference once in ten minutes at most.
- **A blueprint placed just before the ground around it was changed** no longer makes a late guest load the zoo: the ground is looked at right away, and
  again when nobody builds.
- The log says which points differ, and which tool is in the way.

## 0.5.8-gm4 - 0.5.8 and the fork's fixes together (fork)

Everything of 0.5.7 and 0.5.8 below, with everything of gm1 to gm3. Where both had changed the same thing:

- **An open tool while another player acts**: the tool waits for its preview (0.5.8), and is put down when what it holds was taken away (gm2).
- **Ctrl+Z** waits its turn and is not sent when there is nothing to undo (0.5.8), and says which step it takes back (gm2).
- **The host loading a guest's zoo** waits for its tool to be closed (both), and asks again when the game refuses (gm2).
- **Fixed: a tool closed in the very moment the session stopped, its preview still being made**, left that preview open for ever; a zoo loaded
  behind it never ended to load. It is closed as soon as it is made.
- **Changes to a fence** let some frames pass between the preview and the commit, as the game's own tool does (rare crash, see gm3).

## 0.5.7-gm3 - who is in, the third player, and zoos that stay the same (fork)

Tried in the real game with one real host and two scripted guests: `realgame_test.py` (joining, list, leaving), `roundtrip_test.py` (each kind of
build done by the host, taken back, done again by a guest: the same zoo) and `challenge_test.py` (money of a 50k zoo). Two real copies of the
game were not compared. What is not tried in the real game yet is marked (*).

- **The list of players** says who is loading, who is in the zoo and who is gone, for every player.
- **A player who comes back while still loading** is recognised: no second zoo in the middle of the first.
- **Exit to desktop** no longer stays on a black screen: the mod says goodbye, closes its connection and ends its own task.
- **Changes to a fence that stands** (height, material, curve, a post moved, colours (*)) are shared. The game keeps them in lists the mod never read,
  and everybody loaded the whole zoo again for each of them; also for the first post of a new fence, which turned unseen.
- **Undo**: nothing is taken back during the second when a zoo is saved for a joining player (*); after two players moved or deleted the same
  object, a zoo is sent only when undo reaches that very step; an undo no longer makes the mod forget the fences.
- **Numbers used again** (*): the answer about a deleted object was taken for the one of the new object with its number, and a delete then took
  away something else in that player's game. **Moves that cross** (*) several times in a row end in the same place.
- **A zoo is no longer kept back** (*) up to five minutes after a guest that wanted to share its own and got the host's.
- **Gates, windows, pillars and nets of the fences** are shared. **Rides** (*): open, close, test, price, name, trains, speed and colours.
  **Names** (*) of buildings and objects.
- **Paths taken away** are found from a point inside them, and a refused path change is no longer ignored.
- **Blueprints**: the parts are paired by place. **Little money**: what another player built is built here too.
- **The zoos compare where things stand** (*), not only how many there are; paths and ground are looked at where somebody just built.
- **Paths made by another player** follow the steps of the game's own tool: no edit is opened while a preview is on screen. Fences are not read
  while something is being edited.
- **Known problem**: a rare crash while an existing fence is changed (5 in about 2,200 scripted changes), cause not known yet.
- The test console answers this PC only (needs a new `mpzoo.dll`) (*).

## 0.5.7-gm2 - build tools, undo, and the same object in two hands (fork)

Found by reading the whole mod and by `random_test.py`: a host and two guests who place, move, delete, undo and crash at random against a
mocked game that counts what is known to crash the real one. 250 sessions out of 250 end with the same parts at the same places and no
such crash; with 0.5.7 and 0.5.7-gm1, about 30 out of 125 do. **Not tried in the real game yet.** The mock has no paths, fences, terrain or animals.

- **An open build tool and another player's action.** A part in hand that another player deleted or undid, an object placed at the very
  moment its preview was being taken away, a session that restarted with a tool open: each gave the game a part or a preview that was gone.
- **The host puts its tool down before it loads a guest's zoo**, as guests did: a load asked with a tool open never ends.
- **Undo** says which step it takes back. When another player's action came in between, it took away something else in the other games.
- **Two players moving the same object** left it in two places for ever. The host's order rules.
- **A failed move** is noticed. **A multiple deletion** no longer fails as a whole because one of the objects is gone.
- **The zoo is not saved in the middle of an action**, and late answers no longer mix up the part numbers of a player who just loaded it.
- **Fences**: every post is looked for before anything is begun (a missing one left the change open in the game). The posts of a fence that
  closes no habitat are looked for by their place after a load, if the game allows it (to be checked in the real game).
- A setting can no longer reach the wrong kind of object at the same place; an animal is never sent to a habitat that is not there.
- The same difference sends the zoo to a player at most 5 times in half an hour; births make guests load it less and less often.

## 0.5.7-gm1 - three players and more (fork)

Written from the log of a host with two guests (0.5.5: 24 full reloads in an hour and a half). Tested against a mocked game with three
players (`sync_test.py`); **not tried in the real game yet**.

- **Only the player who needs the zoo loads it.** Joining, coming back after a crash, asking for a synchronisation, refusing an undo, a
  fence, a path or a lake: that player alone gets the zoo, the others wait paused and keep theirs. What they do during the save is done after it.
- **A synchronisation asked for while the zoo is on its way** no longer makes everybody load a second time.
- **What a guest did and the host could not do** makes that guest take the host's zoo (that action is lost) instead of everybody loading.
- **A load the game refuses because another is pending** is asked again; one that failed is sent again twice, then the players are told.
  That player used to go on alone in a zoo nobody updated.
- **An action the game never finishes** is given up after 40 s, and that player gets the zoo again. It used to block everything after it, then
  close the connection after 45 s as if the other player had crashed.
- **A session that stopped working** (what the others did was read and thrown away in silence) starts again and synchronises.
- **An open tool that blocks the others' actions** is put down after 300 frames.
- **Staff hired by two guests** no longer get the same name in the messages (the second one was refused everywhere).
- "Stop waiting" asks for a second click: it disconnects the players still loading.

## 0.5.9 - the window of the visitors for everybody; leaving a co-op game with an object in hand

- **New: the window of the visitors shows the same thing to everybody**: how many, their satisfaction, energy, hunger, thirst,
  toilets and education, what they spend, their thoughts and how many share them, the favourite species and the graphs, as
  well as the thoughts shown for the entrance, a shop, an exhibit or a habitat. They are those of the host's game. The people seen
  walking in the zoo are still each game's own.
- **New: the finances and the sales of the shops are those of the host for everybody**: this season, the seasons before, the whole
  history with its graph, and what each shop sold, earned and cost, in its window and in the list of the facilities; the donation
  boxes, and the seasons an objective about the profit counts, as well.
- **New: the track of a transport ride is built together without the zoo being sent again**: a station placed, pieces added,
  changed and removed, the station made longer, the whole ride moved, turned or demolished, its ways in and out, the colours of
  the track and of the trains, with undo and redo. A track another player is editing closes the track editor of this one first.
- **New: the water network** (the pipes between the lakes and the water filters, and their junctions) is built together. It was
  sent in no version before: only the player who made it had it.
- **New: the roofs of the habitats and their pillars** are sent: laid, changed, moved, removed. A roof was in one game only.
- **New: the gate of a habitat and the way in of an aquarium** are sent as they are, placed, removed or moved; the whole zoo was sent
  again each time one was placed or removed by hand, and one that was moved stood where it was in the other games.
- **Fixed: a fence changed where it stands** (made higher, of another kind, painted, a post pulled up or moved, a whole habitat pulled to another place) was changed for the player
  who did it only. And a fence that closes no habitat is now found in the other games.
- **Fixed: a piece of path demolished together with pieces another game did not have** stayed there, and every path laid in its place
  was refused afterwards.
- **Fixed: an animal that died in the zoo of the host could be made to die again every twenty seconds in the game of a guest.**
- The emergency capture of an animal that got out, asked by one player, is asked for everybody.
- **New: the corners of a path rounded, the path paint brush, and holes cut in a path**, are sent as they are; the zoo was sent
  again each time.
- **New: a transport ride moved in the same selection as plants, scenery or pieces of path** is moved with them in the other
  games, in one step for undo; the zoo was sent again.
- With three players or more, a selection of paths and scenery moved by a guest could move other parts in the game of another
  guest.
- **Transport rides**: the tests of a ride started by one player start for everybody, and its name is shared (neither was sent). Its
  number of trains and their speed no longer send the whole zoo again. Its opening, its ticket price and the loading rules and names
  of its stations now find the ride by its first station.
- **Fixed: a building or a wall placed by another player was lost when the zoo was saved and loaded again.** The game keeps what
  stands on a grid in groups and does not save it otherwise; the group was not sent. It was there on the screen of everybody
  until the zoo was loaded, by a player who joined for example. Present in all the versions until 0.5.8. What was already lost does not come back.
- **Fixed: the game could stop while drawing, now and then, when another player changed a path or a station.** The game
  redraws its paths in the background, and the changes of the others were made at a moment of the frame when it may be reading them.
  They are now made at the same moment as the changes of the game's own tools. Found and compared on two PCs: the same series of changes
  stopped the game within a minute before.
- **Fixed: the game could stop when another player placed a building while the list of the facilities was open.** The game reads that
  list again and again, and stops on a building that is only a preview yet. The list now shows what it had just before
  until the building is there (found and compared on two PCs).
- **Fixed: leaving a co-op game at the very moment an action of another player was being applied** left the preview of that action
  open for ever: no building tool worked any more, and the game stopped when a blueprint was taken in hand (found with two PCs).
  With a plant or another object in hand, the game could even stop at once.
- **Fixed: a player cut off for nothing, and the zoo sent again, after more than 45 seconds of actions waiting.** While a long row
  of actions was applied (what the others did during a load, or during a visit to the hub, on a slow PC), nothing was read
  from the others: they were taken for silent, and the connection was closed. Found with two PCs.
  An action that would never end still closes the connection, after two minutes.
- **Fixed: the zoo was sent again for an animal that died in the zoo of the host, when a guest had many actions waiting.** The list
  of the animals of the host puts that right by itself, but it waited behind these actions, and the whole zoo was asked for
  meanwhile (found and tried again on two PCs).
- Fixed: an exhibit animal taken from storage and put in an exhibit was refused in the other games. A species that lives both in
  exhibits and in habitats can go from one to the other. Found by reading the code; tried without the game only.
- Fixed: an action of another player on a lake, or a terrain stamp, refused by this game could have its preview cancelled twice when the
  session ended just after, which stops the game. Found by reading the code; tried with a pretend undo system only.

## 0.5.8 - crashes when building while another player acts; hour, season and weather for everybody

- **New: the hour, the season and the weather chosen in the panel of the clock are the same for everybody.** The clock of the
  zoo was already shared, but the sun, the light and the look of the season follow what each player chooses in that panel,
  and each game kept its own (seen by hand). Any player can change them, and the panel of the others shows the choice.
- **Fixed: the game stopped when a player took a blueprint or a building in hand while a long series of actions of another
  player was being applied** (seen by hand: the guest, during fifty undos of the host). Every action of another player takes
  the undo system of the game for a moment, up to a second on a slow PC. A tool that asked for its preview then was told
  "nothing yet", and some tools of the game do not expect that answer. The tool now waits and gets its preview once the
  actions leave it room; during a long series that can take a few seconds.
- **Fixed: the same tool could also stop the game when its preview was taken away just after it was made.** Found while
  testing the first fix, with the game's own blueprint tool on one PC: it stopped at the first blueprint before, and 38
  blueprints in a row held after.
- **Fixed: a third stop of the game, when a tool was changed or closed while a series of actions was being applied**: the
  preview of that tool was cancelled twice, by the tool and by the mod. Found with two PCs, replayed on one: it stopped at the second
  tool opened during a series of undos, and 23 in a row held after, with the 4,600 undos and redos all applied.
- **Fixed: nothing more was received after a tool was closed at the very moment its preview was being made again** (found with
  two PCs, the game itself went on). The preview is now closed once it is made.
- Fixed: a tool left while it waited for its preview (deleting a selection, for example) could leave that preview open with
  nobody to close it, and the next tool then got none. Tried with a pretend undo system only.
- **Fixed: Ctrl+Z with nothing left to undo was still sent to the others**, whose game could then go one step further back.
  Ctrl+Z pressed in the middle of an action of another player is now done once everything received is applied, or
  given up after 5 seconds when too much is still waiting.
- Fixed: leaving a co-op game with a building in hand, then closing the tool, could leave its preview open and block the
  building tools until the zoo was loaded again.

## 0.5.7 - lakes cut or joined without a reload

- **New: joining two lakes, or cutting a lake in two, no longer reloads the zoo of the others.** These are the two marks the
  terrain tool shows: between two lakes whose banks are within 4 m, and where a lake was narrowed with the brush that shrinks
  it. The other games find the lakes by where they are filled, make the same change, then compare their list of lakes with
  the sender's: any difference, or a refusal, sends the whole zoo as before. Tried on two PCs with a scripted player, from
  the host and from the guest: the same lakes and the same ground after the join, after the brush that narrows the lake and
  after the cut, each with undo and redo, and the zoo never sent again. Not tried: the mark clicked by hand in the game's own
  tool; three players; a player who has the terrain tool open on that very lake when another cuts or joins it.
- A cut or a join asked while a brush stroke is not finished yet still sends the whole zoo (the steps for undo would not be
  the same in every game).
- **Faster: the brush strokes of another player on a slow PC.** A PC that needs 90 ms to make one edit of the ground finished
  a long stroke seconds after the player who made it. The edits of one stroke that already wait are now made in one change,
  eight at most. Tried in the game on one PC, with messages like those of the tool (a shape and its automatic paint): 40
  edits made in 0.45 s instead of 3.4 s, the same ground at 615 points, one undo for the whole stroke.
  On two PCs, the slower one finished 1.5 s after the player who made a stroke of 80 edits. Edits tied to a lake
  are made one by one as before.
- **Fixed: the guest's game stopped just after the zoo was sent again, with an object in hand** (tried on two PCs). About seven
  loads out of ten did it in our tests. The mod kept objects of the old zoo until its next session started, just after the
  load; they were then destroyed in a zoo that was gone. They are now given back before the zoo is left, by the host too when
  it takes the zoo of a guest back from the hub. Ten loads in a row with a plant in hand: no stop.
- **Fixed: an open tool forgotten when the session starts again.** If another player had just built something, the game kept
  showing the object in hand under a name nobody knew any more, and could receive nothing after that.

## 0.5.6 - paths edited or moved without a reload

- **New: editing a path that exists no longer reloads the zoo of the others**, for four gestures of the path tools: an edge
  moved, an edge cut and pulled out, the end of a path extended, a stretch erased with the brush. The handles of a path do
  not have the same numbers in every game: each game finds its own under the same ray or brush, and does the same. Tried on
  two PCs, from the host and from the guest: the same paths after each gesture, with undo and redo. Still sent as a whole
  zoo: the rounding of corners (no test could make one), the paint brush, the pool tools.
- **New: path chunks moved, turned or copied with a selection no longer reload the zoo of the others**, alone or together
  with scenery. The chunks and the objects of one selection travel in one message and the other games make one change of
  both: it is made whole or refused whole, and one undo takes back both in every game. Tried on two PCs from the host and
  from the guest: moved, turned a quarter, copied, dropped where it stood, moved with three plants; undo and redo.
- **A ride moved with a selection now sends the whole zoo.** Before, the rest of the selection was sent and the ride stayed
  where it was in the other games. (A ride placed or moved alone, and a colour given to a selection, are left as they were.)
- **A safety net for both**: a few frames after such a change, the game that made it sends what its paths and the ground
  under them look like around the place; a game where they came out otherwise says so, and the zoo is shared as before
  (tried on two PCs: two games made different on purpose, the next change is noticed and the zoo is sent).
- **Fixed: while another player held the terrain brush, the simulation of a guest slowed down, then ran faster to catch
  up** (seen by hand). The host's clock was compared with the guest's when it was read, sometimes seconds after it arrived
  behind the edits still to apply. A clock that waited now sets no speed (it still brings the money and the weather); the
  simulation keeps its ordinary speed until a clock read in time says more. In our test (a stroke of 80 edits) the guest's
  speed stayed between 0.96 and 1.01 and its clock within 0.2 s of the host's; before, 0.60 to 1.22 and up to 1.9 s.
  The edits themselves are still applied later than they were made (4.6 s after the last one in that test).

## 0.5.5 - the ground under what the others build

- **Fixed: a path laid over ground that is not flat left the ground as it was in the other games** (tried on two PCs: a
  tunnel through a hill differed at 111 of 123 points, by up to 1.9 m; none now, for a flattened path, a tunnel and a filled
  pit, with undo and redo). What the path tool asks the ground to do (flatten, fill, tunnel) now goes with the path, and the
  other games set their edit up as the path tool does. The same is sent with paths drawn as shapes (not tried).
- **Fixed: a white grid left over the ground of a blueprint placed by another player** (seen by hand). The preview grid of a
  terrain edit is turned off for everything the mod builds, as the game's tools do.
- **New: the water tool no longer reloads the zoo of the others.** Filling a hollow with water, emptying a lake and changing
  the colours of a lake from its panel are now sent to the other games, which do the same. Tried on two PCs, from the host
  and from the guest: the same lakes after each; the colours undone; the emptying undone and redone. Not tried: the undo of
  a filling, two players using the water tool at the same moment.
- **New: terrain stamps no longer reload the zoo of the others** (shapes and reliefs; tried on two PCs both ways, the ground
  the same at every point measured, with undo and redo).
- **Fixed: a building placed on a slope with the "flatten terrain" option off left the ground slightly different in the other
  games**, which flattened as if the option were on (tried on two PCs with a keeper hut: 3 of 123 points differed, by up to
  0.54 m; none now, option on or off, from the host and from the guest, with undo and redo). What the scenery tool asks the
  ground to do now goes with every part placed or moved. Not tried: several buildings placed at once (blueprints already said it).
- **Fixed: painting the ground was not sent**, alone or with a brush that shapes and paints at once. The paint itself cannot
  be read back by a script: what was checked is that the other game makes the same edits, not the colours. A terrain tool
  opened before the mod started has loaded its paint where the mod could not see it: the zoo is sent again for its strokes
  until the tool is opened again (read in the code, not tried).
- **Fixed: one undo took more of a brush stroke away for its author than for the others.** The game marks a step for undo
  now and then along a stroke and when the button is released; the others marked one after every small edit. They now mark
  theirs when the author's game marks its own (tried: 8 edits and one step, one undo, one redo).
- **Fixed: a brush used in or next to water** named the lake by a number that is not the same in every game; the lake is now
  found by its place (tried with one of these brushes, in a lake, from each PC).
- With three players, a brush stroke, a filling and a stamp of a guest are passed on by the host to the other guest (tried
  with a scripted third player: the messages reach it; its ground cannot be looked at).
- Read in the code, not tried: a lake cut in two or joined to another by a brush still goes by the whole zoo; the ground or
  the water another game could not change is no longer kept silent, the zoo is sent again.
- What the entries above say about before (water and stamps by the whole zoo, paint not sent, steps for undo) is read in
  the mod's code, not measured; what is measured is the result now.
- Fences built by another player are set up as the fence tool sets them up (preview mode, water kept aside while a fence
  cuts it): read in the game's scripts, no difference seen before.

## 0.5.4 - a game that received nothing any more

- **Fixed: a game that stopped receiving what the others did, then lost the link every 45 s** (issue 4; replayed on two PCs,
  1 of 2 before, 6 of 6 after). The player had an object in hand and another player placed one object then a group in the same
  moment: the preview of the tool in hand, just given back, was taken away again before it was made, and that never ended.
  The mod now waits for the preview to be made, and no longer waits for ever.

## 0.5.3 (2026-12-23) - an object in hand when the zoo is loaded again

- **Fixed: a guest's game stuck in loading, then stopped** (tried on two PCs). When the zoo was sent again while the guest had an
  object in hand (an open tool of the game), the load never ended in the guest's game, which stopped at the next thing it did. The
  tool is now put down before the load, which waits for it to be closed. Not over: in the same test, a second reload with an
  object in hand still stopped the guest's game after the load (three times out of three). The host's crash of issue 1 is still
  not reproduced.
- **Fixed: a guest loading the zoo again for nothing** (written without the game, to be tried). The watch that compares the two
  zoos took an object placed, undone, placed again every few seconds for a lasting difference: it now counts a difference only
  when nobody did anything in between.
- **Fixed: every habitat blueprint placed made the other players load the zoo again.** The game adds changes of its own after
  such a placement; each game now makes them itself, and they are no longer taken for a change that cannot be described.
- **Fixed: a blueprint placed by another player came without its ground, its paint and its water** (tried on two PCs, both
  ways, with four habitat blueprints and with the game's own tool). The terrain edit of a blueprint is now made as the game's
  tool makes it. After a blueprint the two games compare the ground and the water it left: the zoo is sent again only when
  they differ, or when the other game could not place it.
- **Fixed: a habitat blueprint facing another way in the other game** (seen by hand, then confirmed by hand).
- An undo the other game cannot do (it loaded the zoo again since) now ends with the zoo being shared, instead of leaving the
  two zoos different (confirmed by hand).
- The name of the zoo, typed in the zoo overview, is everybody's.
- Settings of a habitat tried on two PCs, both ways: food grade, contraceptives of a species, thermostat, pinned species.

## 0.5.2 (2026-12-23) - career in co-op

- **Career in co-op** (tried on two PCs: twenty stages of the first level in a row; the medal at the end of a level not tried yet): a career save can be hosted as it is, with its story. The host's
  chapter, stage and objectives are everybody's; an objective that a player finishes on its own screen (look at something, open a
  panel, take a photo) counts for all. Medals, rewards and saves stay the host's: a guest's own career is never touched. In a
  career, only the host brings animals from the hub.
- The difficulty changed in the game's options is everybody's. A conservation project ended or given up from the hub shares that
  player's zoo.
- Animals of the exhibits: a birth or a death is the host's game's alone, and the other zoos catch up (at most every ten minutes).
  Fixed: the name given to an exhibit animal and its sale by one player were refused by the other games (no exhibit animal was
  ever recognised there). A memorial is placed for the same dead animal in every game.
- Fixed: a habitat animal that died in the host's zoo was only taken away in the guests' games, so it was missing from their
  list of dead animals and a memorial for it was refused there. It now dies there too.
- Nothing is sent to the others for an action on no animal at all (an empty selection).
- **Fixed: a freeze after a player joined** (issue 1). When the zoo was sent again while the host had an object in hand, the
  host's game no longer knew its open tool: what the other players did waited for as long as the host's tool stayed still
  (a placement left 38 s without an answer in the report). The crash reported with it could not be reproduced; the log now
  says when the preview of an open tool is taken away for another player's action and when it is given back.
- More careful around loading: the mod's window is no longer handed to the game's interface while a zoo is being loaded or
  left, and after a load the mod waits for the game to be really ready before it touches the animals.

## 0.5.1 (2026-12-22) - escapes and barriers

- **An animal that escapes in the host's zoo escapes in every zoo**, runs where the host's runs, is caught when the host's is caught
  and goes home when the host's does. It stayed in its habitat in the other games. When a game cannot follow (its own keepers hold
  the box, the animal finds no way out), it loads the host's zoo again after a minute.
- **The wear of the barriers is the host's everywhere**, repairs included: each game wore its own.
- Exhibits: opening, species and the temperature linked to the air are shared. Names of the park's zones too.
- Rides: names of the stations and loading rules. Exhibit animals that are sold. (Written, not tried in the game yet.)

## 0.5.0 (2026-12-22) - the same object in every game

- **Moving or changing an object could act on another one in the other games.** The game numbers the parts of a zoo again when it
  loads one that was changed: in our test zoo 3081 of 3154 parts had another number in the guest's game. Both games now pair
  their parts by name and place each time a zoo is sent, and fences are named by where they stand.
- **Several objects at once** (a selection moved or copied, the brush) reach the other players, as one change that one undo takes back.
  They were not sent before.
- A refused player (wrong password, other version, game full) is left 2 seconds to read why before its connection is closed.
- **The clock of a slow PC** (under 15 frames a second) no longer stays 2 seconds behind the host's.
- An action on an object that was just placed waits for the other game to have it, instead of being lost.
- **New: settings of objects** reach the other players, with one undo for the lot: colours (one object, several, a copy), text and
  font of signs, lights, shop fronts, seats, advert targets, animal memorials.
- **New: guided tours, loans, calls to the staff** (vet, mechanic, and calling them off), **marketing campaigns, sandbox options,
  opening hours, uniforms, names** given to habitats and buildings, souvenir displays, exhibit animals (name, contraception,
  moving), boxing and unboxing an animal, removing a carcass.
- **New: diseases follow the host's zoo**, like births and deaths.
- **New: a safety net.** What the mod cannot describe to the others (rails, habitat gates, roof pillars, park zones, wild
  territories) is shared by sending the builder's zoo to everybody once they are done.
- **Two players at the animal market**: while one is bringing animals to the zoo, the others' stay in the hub and they are told so.
  Before, the second player's animals could be lost.
- **Nine players** tested (one real guest and seven scripted ones): the host answers in 0.2 s and keeps its frame rate.
- The conservation rating is the host's. A slider sends about ten values, not hundreds, and is never switched off any more.
- The players are told when Planet Zoo 2 was updated since MPZoo was tested, or when one of them has another version of the game.
- **Report a problem**, in the session panel of the game and in the launcher: the mod's log of every player of the session
  is gathered in a few seconds, the launcher asks what happened, makes one zip and opens a GitHub issue already written.
  Nothing leaves the reporting PC for GitHub before its player clicks.
- Every game cleans its own log before sending it to the player who reports: IP addresses, Steam IDs, the Windows account
  name in paths, the password and the chat are taken out; the launcher cleans everything a second time. The other players
  are told in the chat. `reportshare = false` in `MPZoo\config.lua` keeps a player's log out of the others' reports.
- The logs are sent a part at a time, so the game and the players' actions go on. A player who does not answer, or who
  leaves, is named in the report and does not hold it.
- What the players write in the chat is no longer written in the mod's log.
- **Crash fixed** when a zoo was replaced (a player joining, a synchronisation, animals brought from the hub) while the mod
  was comparing the two zoos: the comparison went on reading a zoo that was being unloaded. It now stops with the session,
  as does every task of the mod.
- **Animals brought from the hub by a guest are no longer lost** when the host's zoo is sent while the guest is still
  placing them: the host waits, tells everybody, and the guest's zoo then becomes the shared one. Animals already placed
  are no longer removed by the comparison meanwhile.
- An animal in a transport box is no longer steered in the other games.
- **Slow PCs keep up**: every message that arrived is now applied in each frame, instead of one. A game running at about 15
  frames a second fell several seconds behind the other players.

## 0.4.1 (2026-12-21)

- Staff work zones: a part built during the game and added to a zone now reaches every game with that game's own id for
  it (it could point at another part, even with two players), the host passes it on to each guest with its ids, and two
  guests can no longer create zones with the same internal name.

## 0.4.0 (2026-12-21) - multiplayer menu in the game

- Main menu: a new **Multiplayer** card opens the multiplayer window, with a player name (the Steam name by default)
  and two tabs. **Host a game**: choose one of your sandbox saves. **Join a game**: type the host's address (the one in
  the clipboard or the last one used is filled in) and an optional password.
- **Lobby**: the host waits there for the guest, sees the address to give, the players and their **ready** state, and
  clicks **Start the game** when everybody is ready; the save is then loaded and sent to the guest. A guest can also join
  a game that is already running.
- **Chat**, in the lobby and in the zoo. In the zoo, the **MPZoo** button opens the session panel (players, connection
  state, chat, resynchronise, invite, leave); new messages show for a few seconds when the panel is closed.
- **Steam invitations**: "Invite Steam friends" opens Steam's invitation window, and friends see "Join Game". The
  invitation carries the host's addresses; the guest's game joins the lobby by itself, also when Steam had to start it.
- The host chooses an optional password in **Host a game** (kept for the next time); a refused guest is told to type
  it in **Join a game**.
- A guest who leaves, or whose host closes the game, goes back to the main menu by itself; the window says why.
- The game's own return to the main menu stops the session first (it could crash the game).
- **Through Steam's network**, as in MPFever: a guest joins with an invitation or the host's `steam:` code, with no address
  and no port to open; the link is carried by Steam (direct when possible, else Valve's relays). The whole game goes
  through it, the zoo included (2.2 MB in about 35 s in our tests).
- **Other game modes**: challenge zoos are hosted as they are, franchise and career zoos as a challenge or a sandbox, as
  the game's own menu offers; the guest's game loads the zoo in the same mode.
- **Up to 9 players** (a host and 8 guests): every guest talks to the host, which answers it and passes each action on to
  the other guests with their own part ids; the chat and the players' list go to everyone, each guest's "ready" counts.
  A full synchronisation (start, a late arrival, a repair) goes to every guest at once. Several guests can come through
  Steam's network at the same time.
- **The game waits for the players who load the zoo**: paused for everyone during a synchronisation, it goes on at the
  same speed once the last guest is ready. A guest whose game crashes or disconnects is no longer waited for, one that
  takes more than 3 minutes is let go (it comes back by itself), and the host can stop waiting; a guest already ready can
  build meanwhile.
- **The hub is open to every player**: a visit no longer reloads anybody (the session waits meanwhile and catches up
  afterwards). Animals brought from the market or the storage are shared: once the buyer has placed them, the host's zoo
  (the host bought them) or the buyer's zoo (a guest did) is loaded by the others once. Moving an animal to a habitat is
  now replicated. The pause menu's "return to the main menu" is told apart from the hub.
- A game started by an accepted Steam invitation joins the host by itself.
- The link ends gracefully: its last frames (end of the game, leaving) always arrive.
- Launcher: a thank-you window with the ways to support the mod (Ko-fi, Discord, GitHub) opens each time the game
  closes; the same links stay at the bottom of the main window.
- Launcher, as in MPFever: it updates itself from the GitHub releases (checked at each start, size and SHA-256 of the
  download verified, `autoupdate=0` or `ask` in `%APPDATA%\MPZoo\launcher.ini`), installs and updates the mod in the
  game by itself, and has one button, **Play Planet Zoo 2**. Hosting and joining are now chosen in the game only.
- The card is added to the menu's interface page by a short script, run through the public API of the JavaScript engine
  shipped with the game (`v8.dll`). No file of the game is modified, and its executable is not touched.
- If the window cannot be added (after a game update, for instance), a simple dialog opens from the **Sandbox** card.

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
