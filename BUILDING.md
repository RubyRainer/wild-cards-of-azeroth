# Building and working on Wild Cards of Azeroth

This file is for people who want to build Wild Cards of Azeroth from source or work on it. To play, see the [README](README.md).

## What you need

- Windows 10 or 11 (64-bit) and your own World of Warcraft 1.12.1 (build 5875, enUS) game files.
- Visual Studio 2022 Build Tools with the C++ workload and CMake, for the server.
- Rust with the MSVC toolchain, for the client.
- The .NET 10 SDK, for the launcher and the lobby agent.
- Python 3 with Pillow and NumPy, for the content generators.

```powershell
git clone --recurse-submodules https://github.com/RubyRainer/wild-cards-of-azeroth.git
```

The checkout is also a game folder: copy your 1.12.1 game files (`Data` and `WoW.exe`) into it.

## The tree

| Folder | What it is |
|---|---|
| `tools/launcher` | The launcher (C#, Avalonia): installs, updates, plays, hosts and joins |
| `tools/agent` | The lobby agent: hosting, the gate friends connect through, guest accounts |
| `Interface/AddOns/WildCards` | The addon: card offers, deck and book, resource bars, lobby and GM Menu |
| `server/core` | Submodule: the server, [wildcards-server](https://github.com/RubyRainer/wildcards-server) (a VMaNGOS fork), branch `wildcards`. Card code is in `src/game/WildCards` |
| `client` | Submodule: the game client, [wildcards-client](https://github.com/RubyRainer/wildcards-client) (a benilla fork), branch `wildcards` |
| `server/run` | The built server, its config and the extracted map data |
| `release` | Packages built by `tools\make-friend-package.ps1` |

## Server

```powershell
cmake -S server\core -B server\build -G "Visual Studio 17 2022" -DCMAKE_INSTALL_PREFIX=server\run -DBUILD_EXTRACTORS=1 -DUSE_SCRIPTS=1
cmake --build server\build --config Release --target mangosd realmd
```

Copy `server\core\bin\Release\mangosd.exe` (and `realmd.exe`) into `server\run`. Run the configure step again after adding a SQL migration: the server's list of migrations is generated then.

- `tools\extract-client-data.ps1` builds the server's map data from your game files.
- `tools\start-server.ps1` starts the database (port 3307; `WC_DB_PORT` moves it), the servers and the lobby agent. `tools\stop-server.ps1` stops them.
- `tools\apply-migrations.ps1` applies new migrations from `server\core\sql\migrations` to the database.

### The class realm

Wild Cards: Classes is a second `mangosd` on the same world database: `mangosd.exe -c mangosd-classes.conf`, which `tools\apply-config.ps1` (and the launcher) writes from `mangosd.conf.dist`, `config\mangosd.overrides.conf` and `config\mangosd-classes.overrides.conf` (RealmID 2, port 8086, the `characters2` database, logs in `server\logs\classes`, `WildCards.ClassRealm = 1`). Character migrations go to both `characters` and `characters2`. At start, the class realm puts back in memory what the Wild Cards realm took out of the world: class trainers' class spells, their trainer flags and warriors' starting spells (`WildCards::PrepareClassRealm`, from the tables migration `20261203100001_world.sql` filled from the original world). A friend's game reaches it through the gate's `WORLD2` leg.

## Client

`tools\build-client.ps1` builds `client\target\release\WildCardsOfAzeroth.exe`. Always build through this script: it keeps your Windows user name out of the exe. `tools\launch-client.ps1` starts it against the local server.

## Running a server at a web address

`tools\setup-server.ps1 -Address play.example.com` makes a Cloudflare Tunnel called `wild-cards`, points the address at it and writes `server\run\cloudflared\config.yml`: `https://<address>/game-link` goes to the gate (127.0.0.1:3725) as a websocket, everything else to the server's website (127.0.0.1:8725). The launcher's server mode (`tools\launcher\ServerMode.cs`) runs the world, the website (`tools\agent\LobbyServer.cs`) and `cloudflared`; for development, `WildCardsAgent --root . --server play.example.com` does the same without the launcher (start the world with `tools\start-server.ps1` first). Sign-ups and the admin login are kept in `server\run\lobby\server.json`. A friend's agent joins with `tools\agent\LobbyTunnel.cs`, which carries the game's connections over the websocket, so friends need nothing from Cloudflare.

## Launcher and lobby agent

```powershell
dotnet build tools\launcher\WildCardsLauncher.csproj -c Release
dotnet build tools\agent\WildCardsAgent.csproj -c Release
```

## Content generators

- `tools\build-custom-spells.py`: the Wild Card abilities, evolutions, monster affixes and summons, from `tools\custom-spells.tsv` and `tools\custom-creatures.tsv`. It writes the server migration and the client's spell list (rebuild the client afterwards).
- `tools\build-class-spells.py`: the class realm's 72 class spells (eight per class, two of them ultimates), every rank its own spell, with what each does and its look. It writes the server migration (`20261203100000_world.sql`: spells, rank chains, cards, the creatures and traps some spells place), the client's spell list (`wildcards_class_spells.tsv`) and the client's effect table (`crates/benilla-app/src/wildcards_fx/class_fx.tsv`), which `wildcards_fx` draws from procedural shapes and particles.
- `tools\build-card-quests.py`: the Card Courier chains, bounty boards and zone finales, picked from the world database.
- `tools\build-wildcards-textures.py` and `tools\build-launcher-art.py`: the addon's and the launcher's art, drawn from shapes (no game files).

## Releases

`tools\make-friend-package.ps1 -Repository owner/repo` builds `release\<version>`: `WildCards-<version>.zip` for new players and the `WildCards-files` folder the launcher installs and updates from. Publish them as a GitHub release tagged `v<version>`, with the zip and every file in `WildCards-files` attached. The launcher looks for updates at `releases/latest/download/manifest.json` of that repository.
