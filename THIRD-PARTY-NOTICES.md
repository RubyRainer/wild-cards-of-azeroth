# Third-party notices

Wild Cards of Azeroth is licensed under the GNU General Public License v3.0 (see `LICENSE`). It is built on
[Hordes of Azeroth](https://github.com/jonhaldors/hordes-of-azeroth) by jonhaldors (GPL-3.0), whose launcher,
tools and parts of whose addon and client code it builds on, and it builds on or ships with the
following projects, each under its own licence.

Wild Cards of Azeroth is not affiliated with or endorsed by Blizzard Entertainment, or by the Hordes of Azeroth,
VMaNGOS or benilla projects. It contains no Blizzard files: the game client is a build of benilla, which reads
the player's own World of Warcraft 1.12.1 data, and the launcher builds the card icons from that data on the
player's PC.

| Project | Used for | Licence | Source |
| --- | --- | --- | --- |
| benilla | The game client (our fork: `client`, built as `WildCardsOfAzeroth.exe`) | MIT OR Apache-2.0 | https://github.com/samwhosung/benilla |
| Rust crates in the client | Bevy, wgpu, mlua's Lua and the other libraries benilla builds on, compiled into `WildCardsOfAzeroth.exe`; every crate with its full licence text is listed in `CLIENT-LICENSES.md` next to the game | Each crate's own licence (MIT, Apache-2.0, MPL-2.0, zlib, BSD and similar) | https://crates.io |
| VMaNGOS | The Wild Cards server the game plays on; it is not in the download (our fork: [wildcards-server](https://github.com/RubyRainer/wildcards-server)) | GPL-2.0 | https://github.com/vmangos/core |

The client is built from our fork's source: [wildcards-client](https://github.com/RubyRainer/wildcards-client).

## benilla

benilla is dual-licensed under the MIT licence and the Apache License 2.0; the full Apache text is `LICENSE-APACHE` in the client source.

```
MIT License

Copyright (c) 2026 Sam

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
