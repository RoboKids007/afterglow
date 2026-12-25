# Install Afterglow, step by step

For anyone with a Mac. No coding needed: you copy a few lines into Terminal. Using Claude Code instead? See [the last section](#let-claude-do-it).

## 1. Check that your Mac fits

Apple menu → **About This Mac**. You need:

- **Chip**: Apple M1 or newer (Intel Macs will not work)
- **macOS**: 15 or newer
- The **Spotify app** from spotify.com/download. Spotify in a web browser does not work.

It does not run on Windows, Linux, iPhone or iPad.

*Optional:* Minecraft Java Edition. If it is installed and has been opened once, the block world uses its real textures and can walk through your own newest saved world. Without it, Afterglow paints its own blocks.

## 2. Open Terminal

Press **⌘ Space**, type `Terminal`, press **Return**. Paste each line below and press **Return** after it.

## 3. Install Apple's build tools

```sh
xcode-select --install
```

A window opens. Click **Install** and wait until it says it is finished. If Terminal says the tools are already installed, go on.

## 4. Download Afterglow

```sh
cd ~
git clone https://github.com/RoboKids007/afterglow.git
cd afterglow
```

## 5. Build it

```sh
./build.sh
```

It takes about a minute. Warnings are fine. It worked if the last line starts with **Built**.

## 6. Open it

Open **Spotify** first, then:

```sh
open Afterglow.app
```

macOS asks whether Afterglow may control Spotify. Click **Allow**: this is how it knows which song is playing. No password and no Spotify API key are needed.

Afterglow has no Dock icon. Look for its icon in the **menu bar** at the top of the screen. The icon is only there while Spotify is open.

## 7. Try it

1. Play a song in Spotify.
2. Press **⌃⌥0** (Control + Option + zero) to see it full screen. **Esc** closes it.
3. Lock the Mac with **⌃⌘Q** and leave the lid open. The scene shows on the lock screen.

| Keys | What they do |
|---|---|
| ⌃⌥1 | Glowing lyrics |
| ⌃⌥2 | Block world |
| ⌃⌥0 | Open full screen (Esc closes it) |
| Two fingers apart on the trackpad | Through his eyes |
| Two fingers together | See him from behind |

The menu bar icon has everything else: lyric styles, the glowing border, live wallpaper, and short previews such as the boat and the dragon ride.

## 8. Start it with your Mac (optional)

**System Settings → General → Login Items** → **+** → choose `Afterglow.app` in the `afterglow` folder in your home folder. It waits quietly and appears when you open Spotify.

## If something is wrong

| Problem | Fix |
|---|---|
| No icon in the menu bar | Open the Spotify app. The icon hides while Spotify is closed. On a Mac with a notch, a full menu bar can also hide it. |
| The song is not recognised | System Settings → Privacy & Security → **Automation** → Afterglow → turn on Spotify. |
| You clicked Don't Allow | Run `tccutil reset AppleEvents local.afterglow`, then quit and open Afterglow again. |
| No lyrics for a song | None of the free lyrics sites has it. Try a well-known song. |
| Lyrics early or late | Menu bar icon → **Lyrics earlier** or **Lyrics later**. |
| Nothing on the lock screen | Check that **Show on lock screen** is ticked in the menu. If the menu says lock screen drawing isn't available on this macOS, an update has removed what it needs. |
| "Border follows the beat" asks for permission | It listens to the Mac's sound to follow the beat. Nothing is recorded. You can say no and leave it off. |
| `swiftc` not found | Do step 3 again. |
| Build error after a macOS update | Update the Command Line Tools in System Settings → General → Software Update. |

## Update

Quit Afterglow from its menu, then:

```sh
cd ~/afterglow
git pull
./build.sh
open Afterglow.app
```

macOS may ask for the Spotify permission again after a new build.

## Remove it

Quit Afterglow from its menu, and take it out of Login Items if you added it. Then drag the `afterglow` folder from your home folder to the Trash. To forget its settings and permission too:

```sh
defaults delete local.afterglow
tccutil reset AppleEvents local.afterglow
```

## Let Claude do it

With [Claude Code](https://claude.com/claude-code) on your Mac, open it and paste:

> Clone https://github.com/RoboKids007/afterglow into my home folder, read its CLAUDE.md, and set it up for me step by step.

You still click the macOS permission windows yourself.
