<h1 align="center">Wild Cards of Azeroth</h1>

<p align="center">
  <b>Classic World of Warcraft 1.12.1 where every level up deals you cards.</b><br>
  Pick your abilities from any class, build your character one card at a time,<br>
  and host your world for up to 10 friends from inside the game.
</p>

<p align="center">
  <a href="https://github.com/RubyRainer/wild-cards-of-azeroth/releases/latest"><img src="https://img.shields.io/github/v/release/RubyRainer/wild-cards-of-azeroth?label=download&color=3a8a4a&style=for-the-badge" alt="Download the latest release"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/licence-GPL--3.0-4a3a36?style=for-the-badge" alt="Licence: GPL-3.0"></a>
</p>

> [!WARNING]
> Wild Cards of Azeroth is an early version, made to play with friends. Expect rough edges.
> It does not include or link the World of Warcraft client: you need your own copy of 1.12.1.

## How it plays

- **The classic world**, quests, dungeons and all, on a server that runs on your own PC.
- **4 ability cards every level.** Pick one. The pool holds spells from every class, weighted towards your own. Picking a card you already have ranks it up, as far as your level allows.
- **4 stat cards every 5 levels**, as an extra pick: Common, Rare, Epic or Legendary, and their value grows with your level. About 1 in 10 is cursed, a bigger upside with a downside.
- **Reroll, banish, skip or save** a pick for later.
- **Rage, mana and energy for every class**, as three bars under your player frame that you can drag anywhere.
- **Trainers teach no class spells.** You start with your class's first spells, and the rest comes from cards.
- **Both factions' cities are friendly to everyone**: Horde and Alliance players can quest, group and shop together.

## Playing with friends

Everyone installs the game on their own PC. To play together, one of you hosts:

1. In game, press **Esc → Wild Cards Lobby → Host my world**. You get a lobby code such as `WC1-…` to send your friends.
2. Your friends press **Esc → Wild Cards Lobby → Join a friend** and type the code. Their characters live in your world and are still there the next time you host.

The host gets **full GM powers** in their world, with a **GM Menu** to find and run any server command, and can make friends co-hosts. Every GM action is shown in the lobby log, and hosts and co-hosts carry a `[Host]` / `[Co-host]` tag. The host also sets the world's options, such as the XP rate.

Up to 10 players. The world runs while the host plays.

If your friends can't reach you over the internet, forward **TCP port 3725** on your router to your PC, or all join the same VPN (Tailscale, ZeroTier) and host with the VPN address.

## Install

You need:

- your own **World of Warcraft 1.12.1, build 5875, English (enUS)**;
- Windows 10 or 11 (64-bit) and a few GB of free space.

1. Make a **copy** of your 1.12.1 game folder just for Wild Cards. Don't use one that has another mod or private server set up in it.
2. Download `WildCards-<version>.zip` from the [latest release](https://github.com/RubyRainer/wild-cards-of-azeroth/releases/latest) and unzip it **into** that copy, so `WildCardsLauncher.exe` sits next to `WoW.exe`.
3. Start `WildCardsLauncher.exe` and press **Install**. It builds the server's map data from your own game files, so the first install takes a while.
4. Press **Play**.

From then on, start the game with the launcher. It starts your server, then the game, and looks for updates on this repository's releases.

> [!NOTE]
> Windows may say "Windows protected your PC", because the launcher isn't signed. Click **More info**, then **Run anyway**. All the source is here and in the two repositories below if you'd rather check it or build it yourself.

## What's in this version, and what's next

Version 0.1.0 has ability and stat cards, reroll/banish/skip/save, the three resource bars, friendly factions, hosting with lobby codes, guest accounts, the host's GM Menu, co-hosts and the action log.

Planned, from the design: talent cards, about 30 custom abilities, ultimates at levels 20, 40 and 60, card sets and evolutions, more stats (hit, dodge, spell power, haste, move speed, cooldowns), a friend-revive death mode, instance scaling, card shrines, guardians and world bosses, item bags with gear that levels with you, team card picks and a stats board.

## For developers

Wild Cards of Azeroth is a fork of [Hordes of Azeroth](https://github.com/jonhaldors/hordes-of-azeroth), and the tree is laid out the same way. It is also a game folder: put your own 1.12.1 game files in the checkout to run it.

| Part | Where | Repository |
|---|---|---|
| Launcher | `tools/launcher` (C#, Avalonia, .NET 10) | this one |
| Lobby agent (host/join, gate, guest accounts) | `tools/agent` | this one |
| Addon (cards, resource bars, lobby, GM Menu) | `Interface/AddOns/WildCards` | this one |
| Server | `server/core`, card code in `src/game/WildCards` | [wildcards-server](https://github.com/RubyRainer/wildcards-server), a fork of VMaNGOS |
| Client | `client`, Wild Cards parts in `crates/wildcards` | [wildcards-client](https://github.com/RubyRainer/wildcards-client), a fork of benilla |

```powershell
git clone --recurse-submodules https://github.com/RubyRainer/wild-cards-of-azeroth.git
```

- `tools\build-client.ps1` builds the client. Build the server with CMake as in [BUILDING.md](BUILDING.md), the Hordes of Azeroth guide this fork started from.
- `tools\start-server.ps1` starts the database, the servers and the lobby agent; `tools\launch-client.ps1` starts the game; `tools\stop-server.ps1` stops it all.
- `tools\apply-migrations.ps1` applies the server's SQL migrations, including the card pool.
- `tools\make-friend-package.ps1 -Repository owner/repo` builds a release: the friend download and the files the launcher updates from.

The local database runs on port 3307 (`WC_DB_PORT` moves it).

## About

Wild Cards of Azeroth is an unofficial fan project. Blizzard Entertainment didn't make it, doesn't endorse it, and has no part in it. Nothing in this repository or the releases comes from the game: no models, textures, sounds, maps or game data. The launcher builds what the server needs from the 1.12.1 client you own, on your PC.

World of Warcraft and Blizzard Entertainment are trademarks or registered trademarks of Blizzard Entertainment, Inc.

Built on:

- [Hordes of Azeroth](https://github.com/jonhaldors/hordes-of-azeroth) by jonhaldors: the launcher, installer and the hosting groundwork (GPL-3.0);
- [VMaNGOS](https://github.com/vmangos/core): the server (GPL-2.0);
- [benilla](https://github.com/samwhosung/benilla): the game client (MIT or Apache-2.0).

This repository is licensed under the [GNU General Public License v3.0](LICENSE). The other projects it builds on or downloads, and their licences, are listed in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
