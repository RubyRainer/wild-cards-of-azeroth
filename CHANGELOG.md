# Changelog

## Unreleased

### A quest helper, built in
- **Your quests on the right of the screen.** Under the minimap, every quest in your log with what's left to do, nearest first, each with a number. Click a quest to point the arrow at it, shift-click to hide it (shift-click it in the quest log to bring it back), right-click to open it in the quest log. It replaces the old quest watch; `/wc quests` hides or shows it.
- **The world map is a window now.** M opens it over the game, so you can keep walking and fighting. Drag it by its title to where you want it (it stays there), and use the mouse wheel over the title to make it bigger or smaller. Esc or M closes it.
- **Your quests on the map**: each quest's number where its objectives are, with those areas shaded blue, and a ? where a finished quest is handed in. Click one to point the arrow at it. "Show Quest Objectives" turns them off, "Track Quest" turns the arrow off.
- **A gold diamond points the way** to the quest you clicked, or the nearest one until you do, and to where it's handed in once it's done, with the quest's name and how many yards away. Drag it anywhere on the screen; right-click hides it (`/wc pointer` brings it back, `/wc pointer reset` puts it back at the top).
- **Quest badges on the minimap** for the quests around you.

### Card spells
- **A new rank takes the old one's place on your action bars.** When a card ranks up one of your abilities, the new rank goes everywhere the old rank was on your bars, so you don't have to drag it in from the spellbook.
- **Every card spell has its own look.** The Wild Cards realm's card spells no longer borrow the effects of the spells they were made from: each has brand-new effects in its own colours, like the Classes realm's spells. Evolutions are bigger and mix the colours of the two cards that fused into them, and the creatures cards summon glow in their card's colours.

## 0.6.0

### Everyone plays on the Wild Cards server
- **Wild Cards is now one server everyone plays on**, at play.cutieruby.xyz. The launcher only installs, updates and plays: no world, database or server runs on your PC any more, and the download is much smaller.
- **Sign up on the website, log in on the login screen.** Sign up at the server's website (the launcher's Sign up link) and wait to be let in. Then press Play and log in on the game's own login screen with that account name and password. If the login doesn't work, the game says why: a wrong password, not let in yet, or the server isn't running.
- The launcher shows whether the server is online and how many are playing, with links to sign up and to your account page (where you can check whether you're in and change your password).
- **Updating from 0.5 removes the world that ran on your PC.** Its characters and accounts are backed up first, to `WildCards\backups`, and the launcher tells you where.
- Hosting with a lobby code, joining a friend's code, and running your own server are gone from the game and the launcher. The GM Menu stays, for GM accounts (`/wc lobby`).

### A new look for the launcher
- Gold on midnight, with the art in the middle and a gold card-frame Play button.
- The patch notes slide out from the right (Patch notes, bottom right); a dot shows when there are new ones.
- The ⚙ menu holds the rest: the server's website, hiding the launcher while you play, your World of Warcraft folder, Repair the game, the game, AddOns and logs folders, and saving the logs for a bug report.

## 0.5.1

### Launcher
- **Wild Cards can live in a folder of its own.** Unzip it anywhere: the launcher finds your World of Warcraft 1.12.1 folder by itself, or you choose it (… menu > World of Warcraft folder). It only reads that folder and never changes it, so you no longer need a copy of your game folder. Games installed inside a WoW folder keep working as before.
- A server started with Windows opens the launcher window from its tray icon again (it used to hide again at once), and showing the launcher from the tray no longer adds another update check each time.
- A server run from a source checkout now has a launcher window, from its tray icon or by starting the launcher again. Its Play button plays on that server.
- Starting the launcher with `--server` (the server's desktop shortcut) while it's already running starts the server if it's stopped, or opens the launcher window. Quitting from the tray asks first while the server is running.

## 0.5.0

### Wild Cards: Classes, a second realm
- Every world now has two realms. **Wild Cards** is the one you know: Heroes, no classes. **Wild Cards: Classes** is new: you pick a class and play it as in the original game, with trainers, your class's own spells and its own resource bar.
- **Every level up deals your class's brand-new spells.** Each class has eight spells made only for it, from Shatterblade and Iron Leap for warriors to Moonbeam and Grove Guardian for druids, each with ranks up to level 60. A card is a new spell or a rank your level allows; when there's nothing new to learn, you get a stat card instead.
- **Two ultimates per class**, offered at levels 20 and 40 beside your class's top talents, and ranked up at 60: Titan's Wrath, Wings of Dawn, Stampede, Thousand Cuts, Sanctuary, Maelstrom, Starfall Cascade, Doom Crown, Tranquil Bloom and more.
- **Talent cards from your own class's trees**, and stat cards every 5 levels, as on Wild Cards (with only the resource pool your class uses).
- **Brand-new effects**: the class spells draw their own effects, in each class's own colours and look: steel shards and shockwaves for warriors, golden hammers, halos and bells for paladins, spirit beasts and arrows for hunters, violet smoke for rogues, light and shadow for priests, lightning and water for shamans, crystals, runes and comets for mages, fel chains and skulls for warlocks, and leaves, vines and moonlight for druids. None of it comes from the original game's spell effects.
- Your current world stays as the Wild Cards realm; Wild Cards: Classes starts empty, with its own characters. Accounts, the GM Menu, the lobby, the website and the server at your own address work for both, and friends joining through your server reach both.
- The first realm is now called **Wild Cards**. The launcher carries each character's layout, chat, key bindings and addon settings over to the new name.

## 0.4.0

### Servers at your own web address
- The host can run their world as a server at a web address they own on Cloudflare (for example `play.example.com`), through a Cloudflare Tunnel: no router port to open, and the host's home address stays hidden. `tools\setup-server.ps1` sets it up once.
- The server runs from the launcher's tray icon and keeps running when you close the game. The launcher can start it when you sign in to Windows, and starts the world again if it stops.
- **A sign-up website** at the server's address: players pick an account name and password, with their Discord name and a note to the host. They can check whether they're in and change their password there.
- **An admin page** for the host, from the tray icon or from any device with an admin login: let sign-ups in or turn them down, give a lobby-code friend's characters to their new account, kick, ban, make co-hosts, reset passwords, and set the world's name and player limit.
- **Joining by address**: in the Join tab, type the server's address, your account name and your password. A Sign up button opens the server's website. Nothing else to install: the game connects through Cloudflare by itself.

### A GM Menu with no typing
- The GM Menu is now tabs of buttons: Players, Teleport, Items, Cards and World. Pick an action, then who, where, what and how much, and click Do it. The panel shows the command it runs.
- **Players**: go to, bring here, revive, heal, repair, set level, run speed, flying, god mode, invisible, mute and kick.
- **Teleport**: send yourself or anyone to about 110 cities, towns, zones, dungeons and raids.
- **Items**: gold, gear by slot, level and rarity, a whole gear set for their level, a mount their race can ride (with riding), bags and card packs. What doesn't fit in their bags comes by mail.
- **Cards**: give or take any card by browsing class and kind, deal picks, add named stat cards, show or reset someone's cards.
- **World**: the world settings, weather, ready-made announcements, a world boss, affixes, spawning monsters by level and kind, and respawning.
- The old command list is still there, as Advanced, with a list of online players to add their names.
- **Co-hosts get the tabs you tick**, in the lobby's Host tab or on the admin page. The server checks every command a co-host runs against them.

## 0.3.0

### Monster affixes
- About 1 in 8 monsters out in the world has an affix, and from level 30 some have two: **Molten** (burns attackers), **Vampiric** (heals from its hits), **Swift** (faster runs and attacks), **Shielded** (a shield when the fight starts and again at half health), **Frenzied** (a frenzy below 30% health) and **Armored** (less damage, more armor).
- The affixes show in colour above the target's name, and as buffs with tooltips.
- Affixed monsters give 50% more experience (75% with two) and drop Wild Card Packs more often.
- The host sets how often in the GM menu's World tab, and can give a monster an affix with `.wc affix`.

### Card quests
- **Card Couriers** in every starting area and in ten zone hubs, from Sentinel Hill to Marshal's Refuge, each with a chain of three quests: hunt two kinds of monster, gather the Torn Wild Cards they drop, then take the mended deck to a **Card Master** in any capital for a card pick.
- **Bounty boards** beside the hub couriers hold repeatable bounties. Every third bounty you turn in gives a card pick.
- **Zone finales**: finishing a zone's big story (The Defias Brotherhood, Arugal Must Die, In Dreams and about 30 more) also gives a card pick.

### Sealed Card Packs
- A **Card Vendor** stands beside every Card Reader and sells Common, Rare and Epic Sealed Card Packs, priced for your level.
- Opening a pack deals four ability cards, at least one of the pack's rarity.
- Packs can be traded and mailed to friends.

### Playing together
- **Team cards**: when someone in your group levels up, everyone else gets a team card, a pick of three Common or Rare cards.
- Groups get 10% more kill experience for each extra member.
- Both are host options in the World tab.
- Hosting without UPnP: when your router won't open the port by itself, the lobby still gives you an Internet code. Forward TCP port 3725 to your PC in your router's settings and friends can join with it.

### More Wild Card abilities
- Twenty new spells that only come from cards:
  - **Summons**: Spirit Wolves, Stone Guardian, Bat Swarm, Fire Elemental and Bone Guards. They fight at your level.
  - **Team auras and buffs**: War Banner, Rallying Cry, Healing Circle, Shared Ward and Font of Insight.
  - **Movement and tricks**: Shadow Step, Burst of Speed, Wild Decoy, Smoke and Mirrors and Tangling Vines.
  - **Elemental combos**: Shatter Lance (double damage to frozen or rooted targets), Ignite Burst, Overload, Shadow Rend and Arcane Rupture (75% more against a target already burning, poisoned, or taking shadow or arcane damage over time).
- Five more evolutions: Twin Fangs, Void Bolt, Arcane Barrage, Radiant Light and Tidal Surge.

### At the level cap
- The experience bar becomes a gold **bonus pick** bar: every full bar deals a bonus card, abilities and stats in turn.

### Smaller changes
- Quest text appears at once: no more waiting for it to write itself out before you can accept or complete a quest.
- Wild Cards of Azeroth is now its own repository on GitHub, no longer listed as a fork.

## 0.2.0

### Heroes: no more classes
- Every character is a Hero. Pick your race, gender and looks; there is no class to choose.
- A new Hero starts with two random abilities and can wear any armor and use any weapon from level 1.
- Characters you already have become Heroes at their next login: the class spells they didn't get from cards turn into ability picks. Their level, gear and cards stay.
- No class is favoured when cards are dealt. Your spellbook has a tab for each class whose spells you hold.

### More cards
- Talent cards: from level 10, every level up also deals a talent from any class's trees. Talents rank up like abilities.
- Ultimates: levels 20, 40 and 60 deal an offer of the most powerful cards.
- Racial cards: the other races' racials show up as rare cards.
- Card rarities: higher-level spells are rarer, a few signature spells are legendary.
- New stat cards: dodge, hit, spell critical, spell damage, healing, haste, movement speed and cooldown reduction.
- School sets: 3, 5, 7 and 10 ability cards of one school raise its damage by 3, 6, 10 and 15%.
- Wild Card abilities: ten new spells that only come from cards, like Rage Bolt (fire paid for with rage), Wild Leap and Thunder Spear. They get their own spellbook tab.
- Evolutions: hold both halves of a pair (Fireball and Frostbolt, say) and its evolution card turns up in your offers. Picking it fuses the two into a stronger spell, such as Frostfire Bolt, and gives you a pick back. Five pairs so far.
- Card Readers in every capital's inn unlearn a card for gold and give you the pick back.

### Out in the world
- Card Guardians: now and then a creature out in the world spawns bigger, tougher and glowing. Defeat it for a bonus card pick (and sometimes a Wild Card Pack).
- Card Shrines stand beside every flight master. Each one deals you one card, once per character.
- Wild Card Champions: every 90 minutes a world boss appears near someone out in the world and everyone is told where. Everyone who helps defeat it gets two card picks and a Wild Card Pack. The host can summon one any time from the GM menu.
- Wild Card Packs: creatures drop them now and then. Open one for two or three random pieces of gear for your level.

### A new look
- The card screen: cards land face down and flip over, glowing in their rarity's colour, with the spell's description, before/after numbers and a light sweep on rare cards.
- The Wild Cards window: your deck by class, with talents and sets; the card book with every card in the game (the ones you haven't found are hidden); your stat totals.
- One lobby window with Host, Join and the host's GM tabs, in dark stone and gold.
- New abilities go straight onto your action bar.
- A minimap button, a picks button with a glow, and restyled resource bars.
- The launcher has its own art and icon.

### Playing with friends
- Friend revive: stand at a dead friend's body for 5 seconds to bring them back (a host option).
- Dungeons scale to your group's size, with a difficulty setting for the host.
- New host options in the GM menu's World tab: Heroes, talent cards, friend revive, dungeon scaling and difficulty.

## 0.1.0

The first Wild Cards of Azeroth release.

### Cards
- Every level up deals 4 ability cards from every class's spells, weighted towards your own class. Pick one to learn it, or rank up a spell you already have.
- Every 5 levels, an extra pick of 4 stat cards: Common, Rare, Epic or Legendary, growing with your level. About 1 in 10 is cursed.
- Reroll, banish, skip or save a pick for later. The card button above your player frame shows waiting picks; right-click it for your deck.
- Trainers teach no class spells: you start with your class's first spells.

### Classes
- Every class has rage, mana and energy, as three bars under the player frame that you can drag.

### World
- Both factions' cities, guards and flight masters are friendly to everyone.

### Playing with friends
- Esc → Wild Cards Lobby: host your world and send friends a lobby code, or join a friend's world with theirs. Up to 10 players.
- The host has full GM powers and a GM Menu, can make friends co-hosts, and sees every GM action in the lobby log.
- Host options, including the XP rate (3x by default).
