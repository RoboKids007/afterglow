# Afterglow

Made by [RoboKids007](https://github.com/RoboKids007)

A lyrics scene for the Mac that follows Spotify, also on the lock screen while the lid is open. Skip a song and the lyrics skip with it.

- **Glowing lyrics**: the lines light up in time with the song.
- **Block world**: a walk through a Minecraft-style world where the lyrics stand in the path. He walks, runs, sails, meets other players and mobs, and on every second song goes down to the stronghold and rides the dragon. The scene follows the mood of the song.

## What you need

- A Mac with Apple silicon and macOS 15 or later (made and tested on macOS 26)
- The Spotify app
- Apple's Command Line Tools: `xcode-select --install`
- Optional: Minecraft Java Edition on the same Mac, for real textures and walks through your own world. Without it, Afterglow paints its own blocks.

No Spotify API key is needed. Afterglow asks the Spotify app on your Mac what is playing; macOS asks for your permission the first time.

## Install

- **New to Terminal?** Follow [INSTALL.md](INSTALL.md), step by step.
- **Using Claude Code?** Ask it to read [CLAUDE.md](CLAUDE.md) and set Afterglow up for you.

The short version:

```sh
git clone https://github.com/RoboKids007/afterglow.git
cd afterglow
./build.sh
open Afterglow.app
```

It then sits in the menu bar.

| Keys | What they do |
|---|---|
| ⌃⌥1 | Glowing lyrics |
| ⌃⌥2 | Block world |
| ⌃⌥0 | Open full screen (Esc closes it) |
| Pinch on the trackpad | First or third person |

## Good to know

- Minecraft's textures and worlds are **not** in this repository. If you have the game, they are read from your own copy when the app runs, and your saved worlds are never changed.
- Drawing over the lock screen and the trackpad pinch use private macOS features, so a macOS update may stop them working.
- Lyrics are looked up online by song: [AMLL TTML DB](https://github.com/amll-dev/amll-ttml-db), Better Lyrics and [LRCLIB](https://lrclib.net). The song's name is sent to them; no lyrics are stored in this repository.

## License and credits

Afterglow is free to use, change and share under the [MIT License](LICENSE). Copyright (c) 2026 RoboKids007. Please keep the name and the license with any copy.

The walking and running animations are by Malfu and McVader, under the MIT License. See [Animations/CREDITS.txt](Animations/CREDITS.txt).

Not an official Minecraft product. Not approved by or associated with Mojang, Microsoft or Spotify.
