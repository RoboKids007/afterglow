# Afterglow

A lyrics scene for the Mac that follows Spotify, also on the lock screen while the lid is open. Skip a song and the lyrics skip with it.

- **Glowing lyrics**: the lines light up in time with the song.
- **Block world**: a walk through a Minecraft-style world where the lyrics stand in the path. He walks, runs, sails, meets other players and mobs, and on every second song goes down to the stronghold and rides the dragon. The scene follows the mood of the song.

## What you need

- A Mac with Apple silicon and macOS 15 or later (made and tested on macOS 26)
- The Spotify app
- Apple's Command Line Tools: `xcode-select --install`
- For the block world's textures: Minecraft Java Edition, installed on the same Mac

No Spotify API key is needed. Afterglow asks the Spotify app on your Mac what is playing; macOS asks for your permission the first time.

## Build and open

```sh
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

- Minecraft's textures and worlds are **not** in this repository. They are read from your own copy when the app runs, and your saved worlds are never changed.
- Drawing over the lock screen and the trackpad pinch use private macOS features, so a macOS update may stop them working.
- Lyrics are looked up online by song: [AMLL TTML DB](https://github.com/amll-dev/amll-ttml-db), Better Lyrics and [LRCLIB](https://lrclib.net). The song's name is sent to them; no lyrics are stored in this repository.

## Credits

The walking and running animations are by Malfu and McVader, under the MIT License. See [Animations/CREDITS.txt](Animations/CREDITS.txt).

Not an official Minecraft product. Not approved by or associated with Mojang, Microsoft or Spotify.
