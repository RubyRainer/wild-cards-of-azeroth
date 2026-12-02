<h1 align="center">Wild Cards of Azeroth</h1>

<p align="center">
  <b>Classic World of Warcraft 1.12.1 where every level up deals you cards.</b><br>
  Pick your abilities from any class, build your character one card at a time,<br>
  and play it with your friends on the Wild Cards server.
</p>

<p align="center">
  <a href="https://github.com/RubyRainer/wild-cards-of-azeroth/releases/latest"><img src="https://img.shields.io/github/v/release/RubyRainer/wild-cards-of-azeroth?label=download&color=3a8a4a&style=for-the-badge" alt="Download the latest release"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/licence-GPL--3.0-4a3a36?style=for-the-badge" alt="Licence: GPL-3.0"></a>
</p>

> [!WARNING]
> Wild Cards of Azeroth is an early version, made to play with friends. Expect rough edges.
> It does not include or link the World of Warcraft client: you need your own copy of 1.12.1.

<p align="center">
  <img src="tools/launcher/art/background.jpg" width="720" alt="A fan of Wild Cards">
</p>

## How it plays

- **The classic world**, quests, dungeons and all, on one server everyone plays on.
- **No classes: everyone is a Hero.** Pick your race and looks, start with two random abilities, and wear any armor and use any weapon from level 1.
- **4 ability cards every level.** Pick one. The pool holds every class's spells, the other races' racials and Wild Card abilities you won't find anywhere else. Picking a card you already have ranks it up, as far as your level allows.
- **Talent cards from level 10** and **ultimates at levels 20, 40 and 60**, drawn from every class's talent trees and the rarest spells.
- **Sets and evolutions.** Three or more cards of one school raise its damage. Hold both halves of a pair, such as Fireball and Frostbolt, and they can fuse into something new.
- **4 stat cards every 5 levels**, as an extra pick: Common, Rare, Epic or Legendary, and their value grows with your level. About 1 in 10 is cursed, a bigger upside with a downside.
- **Reroll, banish, skip or save** a pick for later, or pay a Card Reader in any capital to unlearn a card and get the pick back.
- **Rage, mana and energy for everyone**, as three bars under your player frame that you can drag anywhere.
- **Cards out in the world**: glowing Card Guardians, a Card Shrine by every flight master, Wild Card Champions that turn up as world bosses, and Wild Card Packs full of gear for your level.
- **Monster affixes**: about 1 in 8 monsters is Molten, Vampiric, Swift, Shielded, Frenzied or Armored, tougher and worth more.
- **Card quests**: Card Couriers with quest chains, bounty boards, and a card for finishing each zone's big story.
- **Sealed Card Packs** from the Card Vendor in every capital: Common, Rare and Epic, and you can trade them.
- **Both factions' cities are friendly to everyone**: Horde and Alliance players can quest, group and shop together.

## Two realms

Every world has two realms, and you pick one at the realm list (**Change Realm** on the character screen):

- **Wild Cards**: everything above. No classes, every character is a Hero.
- **Wild Cards: Classes**: pick a class and play it as in the original game, with trainers, your class's spells and its own resource bar. Every level up deals your class's **brand-new spells**: eight per class, made only for it, with ranks to level 60, and two of them **ultimates**, offered at levels 20 and 40. You also get talent cards from your own class's trees and stat cards every 5 levels. Each class's new spells have their **own effects in the class's own colours**, drawn by the game itself.

Each realm has its own characters; your account works for both.

## Playing together

Everyone plays on the Wild Cards server, **play.cutieruby.xyz**:

1. **Sign up** on its website, [play.cutieruby.xyz/signup](https://play.cutieruby.xyz/signup) (or the launcher's **Sign up** link): an account name, a password, and your Discord name so the host knows who you are.
2. Wait to be let in. Your [account page](https://play.cutieruby.xyz/account) shows whether you're in, and lets you change your password.
3. In the launcher, press **Play** and log in on the game's login screen with that account name and password. If it doesn't work, the game says why: a wrong password, not let in yet, or the server isn't running.

The launcher shows whether the server is online and how many are playing. In a group, everyone gets a team card when someone levels up, and kills give more experience. GMs get a **GM Menu** of buttons (teleport anyone anywhere, give gear, gold, mounts and cards, change the weather, spawn monsters, and more, with no typing).

## Install

You need:

- your own **World of Warcraft 1.12.1, build 5875, English (enUS)**;
- Windows 10 or 11 (64-bit) and a few GB of free space.

1. Download `WildCards-<version>.zip` from the [latest release](https://github.com/RubyRainer/wild-cards-of-azeroth/releases/latest) and unzip it anywhere you like, for example `D:\Games\Wild Cards`. The game installs into that folder.
2. Start `WildCardsLauncher.exe`. It finds your 1.12.1 game folder by itself; if it can't, press **Choose folder** and pick the folder with `WoW.exe`. Wild Cards only reads your game folder and never changes it, so you don't need a copy of it.
3. Press **Install**, then **Play**, and log in with the account you signed up for.

From then on, start the game with the launcher. It looks for updates on this repository's releases. Updating from 0.5 removes the world that ran on your own PC; its characters and accounts are backed up first, to `WildCards\backups`.

> [!NOTE]
> Windows may say "Windows protected your PC", because the launcher isn't signed. Click **More info**, then **Run anyway**. All the source is here and in the two repositories below if you'd rather check it or build it yourself.

## What's in this version, and what's next

Version 0.7.0 builds in a quest helper (your quests listed beside the minimap, the world map as a window with your quests on it, and a gold diamond pointing the way), puts a card's new rank where the old rank was on your action bars, and gives every card spell brand-new effects of its own. Version 0.6.0 makes Wild Cards one server everyone plays on: sign up on the website, log in on the game's login screen, and nothing runs on your PC but the game. The launcher has a new look. Version 0.5.1 lets the game live in a folder of its own, beside your World of Warcraft 1.12.1 folder instead of inside it. Version 0.5.0 adds a second realm, Wild Cards: Classes, where you play a class as in the original game and every level up deals your class's brand-new spells, with ultimates and effects of their own. Version 0.4.0 lets the host run their world as a server at their own web address, with a sign-up website, an admin page and joining by address, and turns the GM Menu into buttons, with co-hosts limited to the tabs you choose. Version 0.3.0 added monster affixes, card quests (Card Couriers, bounty boards and zone finales), Card Vendors with Sealed Card Packs, team cards and a party experience bonus, twenty more Wild Card abilities (summons, team auras, movement tricks and elemental combos), five more evolutions and a bonus pick bar at the level cap. Version 0.2.0 brought Heroes, talent cards, ultimates, sets and evolutions, Card Guardians, Shrines and Champions. The [changelog](CHANGELOG.md) has the details.

Planned, from the design: a Gurubashi wave arena, a stats board, and more Wild Card abilities and evolutions.

## For developers

Wild Cards of Azeroth is built on the launcher and tools of [Hordes of Azeroth](https://github.com/jonhaldors/hordes-of-azeroth), and the tree is laid out the same way. It is also a game folder: put your own 1.12.1 game files in the checkout to run it.

| Part | Where | Repository |
|---|---|---|
| Launcher | `tools/launcher` (C#, Avalonia, .NET 10) | this one |
| Join agent (logs the game in to the server) | `tools/agent` | this one |
| Addon (cards, resource bars, GM Menu) | `Interface/AddOns/WildCards` | this one |
| Server | `server/core`, card code in `src/game/WildCards` | [wildcards-server](https://github.com/RubyRainer/wildcards-server), a fork of VMaNGOS |
| Client | `client`, Wild Cards parts in `crates/wildcards` | [wildcards-client](https://github.com/RubyRainer/wildcards-client), a fork of benilla |

```powershell
git clone --recurse-submodules https://github.com/RubyRainer/wild-cards-of-azeroth.git
```

- `tools\build-client.ps1` builds the client. Build the server with CMake as in [BUILDING.md](BUILDING.md).
- `tools\start-server.ps1` starts a local test world (the database and the servers); `tools\launch-client.ps1` starts the game on it, or with `-Server play.example.com` on a server; `tools\stop-server.ps1` stops it all.
- `tools\apply-migrations.ps1` applies the server's SQL migrations, including the card pool.
- `tools\build-custom-spells.py` turns `tools\custom-spells.tsv` and `custom-creatures.tsv` into the Wild Card abilities, affixes and summons (server migration and the client's spell list); `tools\build-class-spells.py` holds the class realm's spells (what each does, its ranks and its look) and writes their migration, the client's spell list and the client's effect table; `tools\build-card-quests.py` writes the card quests from the world database; `tools\build-launcher-art.py` and `tools\build-wildcards-textures.py` draw the art.
- `tools\make-friend-package.ps1 -Repository owner/repo` builds a release: the friend download and the files the launcher updates from. It holds the launcher, the client and the addon; the server isn't in it.

The local database runs on port 3307 (`WC_DB_PORT` moves it).

## About

Wild Cards of Azeroth is an unofficial fan project. Blizzard Entertainment didn't make it, doesn't endorse it, and has no part in it. Nothing in this repository or the releases comes from the game: no models, textures, sounds, maps or game data. The game reads the 1.12.1 client you own, on your PC.

World of Warcraft and Blizzard Entertainment are trademarks or registered trademarks of Blizzard Entertainment, Inc.

Built on:

- [Hordes of Azeroth](https://github.com/jonhaldors/hordes-of-azeroth) by jonhaldors: the launcher, installer and the joining groundwork (GPL-3.0);
- [VMaNGOS](https://github.com/vmangos/core): the server (GPL-2.0);
- [benilla](https://github.com/samwhosung/benilla): the game client (MIT or Apache-2.0).

This repository is licensed under the [GNU General Public License v3.0](LICENSE). The other projects it builds on, and their licences, are listed in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
