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
- `tools\build-card-quests.py`: the Card Courier chains, bounty boards and zone finales, picked from the world database.
- `tools\build-wildcards-textures.py` and `tools\build-launcher-art.py`: the addon's and the launcher's art, drawn from shapes (no game files).

## Releases

`tools\make-friend-package.ps1 -Repository owner/repo` builds `release\<version>`: `WildCards-<version>.zip` for new players and the `WildCards-files` folder the launcher installs and updates from. Publish them as a GitHub release tagged `v<version>`, with the zip and every file in `WildCards-files` attached. The launcher looks for updates at `releases/latest/download/manifest.json` of that repository.
