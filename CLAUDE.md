# Afterglow: guide for Claude

A native macOS menu bar app (Swift, no packages, no Xcode project) that shows time-synced lyrics for the song playing in the Spotify app: on the lock screen, full screen, or as wallpaper. Mode 1 is glowing lyrics, mode 2 a SceneKit block world. People's instructions are in `INSTALL.md`.

## Set it up for someone

Do these in order. Stop and explain if a check fails.

1. **Check the Mac.** Needs `arm64` and macOS 15 or later. It cannot be built for Windows, Linux or Intel as it is.
   ```sh
   uname -m; sw_vers -productVersion; xcode-select -p; ls -d /Applications/Spotify.app
   ```
2. **Build tools missing?** Ask the user to run `xcode-select --install` and click through the window. Full Xcode is not needed.
3. **Spotify missing?** Ask the user to install the desktop app. The web player cannot be read.
4. **Build**, from the repository folder. Success ends with `Built .../Afterglow.app`; warnings are expected.
   ```sh
   ./build.sh
   ```
5. **Open it**, with Spotify already running:
   ```sh
   open Afterglow.app
   ```
6. **Permission.** Tell the user to click **Allow** when macOS asks about controlling Spotify. Never click it for them. If they refused earlier: `tccutil reset AppleEvents local.afterglow`, then reopen.
7. **Check it.** `pgrep -x Afterglow` prints a process id. Ask the user to play a song and press ⌃⌥0; Esc closes it. The menu bar icon is hidden while Spotify is closed, which is not a fault.
8. **Offer, do not assume:** starting at login (System Settings → General → Login Items), and block world as the default (`defaults write local.afterglow mode -int 2`).

There is no Spotify API key, account or secret. Do not ask for one or add one.

### Optional: Minecraft

Looked for at run time and never required; painted blocks are used without it.

- Textures: the newest `~/Library/Application Support/minecraft/versions/<v>/<v>.jar` that contains the standard textures.
- Real land: the most recently played world in `~/Library/Application Support/minecraft/saves`, read only. It needs at least 20 good walking stretches, or the built-in land is used.
- Extra generated places: `~/Library/Application Support/Afterglow/world/places.json`, a list of `[dimension, name, x, z, half]` with `half` from 128 to 1024, beside folders `overworld`, `the_nether` and `the_end` of region files. Not in this repository. Making them needs Mojang's server and its EULA, so ask the user first.

## Run parts of it

```sh
A=./Afterglow.app/Contents/MacOS/Afterglow
$A --demo -mode 2 --boat     # a short preview that closes by itself; no Spotify needed
```

Previews: `--boat --portal --sad --happy --angry --calm --world --sea --nether --end --below`. The real-world ones (`--world --sea --nether --end`) need Minecraft land.

Settings are in `defaults read local.afterglow`: `mode` (1 or 2), `style`, `glow`, `lock`, `desktop`, `listen`, `offset` (seconds), `mood`, `ownWorld`, `behind`. Do not change the user's settings without being asked.

## Check a change

```sh
./check.sh
```

Builds, runs all 12 groups of checks at the same time (about 1 to 2 minutes), prints each `FAIL`, and exits with an error if any group fails. Every run gets a new folder in `.checks/` with logs and pictures: **look at the pictures** after changing anything visible, since passing checks do not prove it looks right. Without Minecraft land, the real-world groups pass without testing much and say `no saved world with room to walk`.

## Where things are

| File in `Sources/` | What it holds |
|---|---|
| `main.swift` | App, menu, shortcuts, lock screen windows, previews |
| `Player.swift` | Talks to Spotify: AppleScript plus its `PlaybackStateChanged` notice |
| `Lyrics.swift` | Finds and reads timed lyrics (AMLL TTML DB, Better Lyrics, LRCLIB) |
| `Scene.swift`, `Audio.swift` | Mode 1 drawing; the beat from Mac audio |
| `Mood.swift`, `Weather.swift` | How a song feels, and what that changes |
| `BlockWorld.swift` | Mode 2: scene, character, camera, words |
| `Journey.swift` | The order of places in a song, and the built-in land |
| `Encounters.swift` | Mobs and other players |
| `RealWorld.swift`, `WorldFile.swift` | Real Minecraft land: reading, finding walks, drawing |
| `Pinch.swift` | Trackpad pinch |
| `Checks.swift` | All checks |

## Rules worth knowing

- **Everything in the block world is a function of song position and clock**, not of the previous frame. Pausing, seeking and skipping must land in the right place, so keep no hidden state.
- **Lyrics must be on time.** Do not add delays or easing to when a line starts.
- **Lyrics sites are free and shared.** Go slowly; they answer 429 when hurried.
- **Private macOS features** (SkyLight for the lock screen, MultitouchSupport for pinch) are looked up with `dlsym`. Keep every one optional, so that a macOS update hides a feature instead of crashing the app.
- **Never write to `~/Library/Application Support/minecraft`.**
- **Never commit** Minecraft textures, worlds or jars, lyrics, or keys.
- **Keep `LICENSE`** and the name RoboKids007 in it, in the README and in the menu.
- **Keep `Animations/CREDITS.txt`** and the credit shown in the scene. The MIT License asks for the notice.
- Every build is signed locally, so macOS may ask for permissions again afterwards.
