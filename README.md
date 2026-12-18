# Ripe for macOS 🍅

[![macOS build and tests](https://github.com/menelaostX99/ripe-macos/actions/workflows/build.yml/badge.svg?branch=main)](https://github.com/menelaostX99/ripe-macos/actions/workflows/build.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

**A tomato in your menu bar that ripens while you focus.**

Set a focus timer, mix rain with a crackling fire, and get back to work.
When time is up, Ripe dims the screen and invites you to take a break.
You can also play the 14 ambient sounds without starting a timer.

[Install](#install) · [Controls](#use) · [Focus setup](#silence-notifications-while-focusing) · [Automation](#automation) · [Contributors](#contributors)

![Ripe on macOS showing the focus timer and sound mixer](preview.gif)

Ripe is a native Swift app for **macOS 13 Ventura or later**. It keeps your
preferences, saved mixes and current timer on your Mac. It has no account
system, analytics or session history. This is the Mac edition of the
[Ripe plugin for Omarchy](https://github.com/menelaostX99/ripe).

## Install

You need a Swift 5.9 or newer toolchain. If you don’t have Apple’s Command
Line Tools, run `xcode-select --install` and finish the installation first.
The first build downloads the sound files, so you’ll need an internet connection.

### First install

Run these commands in Terminal from a folder where you want to keep the source.

```bash
git clone https://github.com/menelaostX99/ripe-macos.git &&
cd ripe-macos &&
make install
```

### Already downloaded Ripe?

From inside the `ripe-macos` folder, run **`make install`**. To try the app
without replacing the copy in Applications, quit Ripe and use `make run`.
If you saw **`unable to resolve module dependency: 'XCTest'`** during
`swift test`, you can skip the developer tests and run `make install`
from that same folder. You don’t need to clone the project again.

### Update an existing installation

From your original clone on the `main` branch, quit Ripe and run the following.

```bash
git pull --ff-only && make install
```

The installer verifies the staged copy before replacing `/Applications/Ripe.app`.
It opens Ripe when finished. Look for the tomato in the menu bar. Turn on
**Open Ripe at login** in Settings to start it automatically. Updating keeps
your settings, mixes and timer.

### What the build downloads

The build fetches 14 recordings and their licence list from a fixed
[Blanket commit](https://github.com/rafaelmardojai/blanket/tree/a961c1faeab69a61605b8733692b709ab5d2f09f)
and verifies them against [the checksums](Support/sounds.sha256).
Playback works offline.

GitHub Actions produces Apple silicon test builds. They are ad hoc signed
and have no Apple notarisation. For now, build Ripe from source.

## Use

| On the menu bar icon | Does |
| --- | --- |
| Click | Open or close the panel |
| Right-click or Control-click | A menu: start or pause, skip, start over, sounds, Settings, About |
| Middle-click or Option-click | Skip to the other phase |

**From anywhere**, Control-Option-P (⌃⌥P) starts or pauses the timer. To
change it, open Settings (⌘, or the panel's ⋯ menu), click the shortcut, and type a new one (it needs
⌘, ⌥ or ⌃); Esc cancels and Delete removes it.

The panel keeps to a few keys; everything else is a click away:

| Key | Action |
| --- | --- |
| Space / Return | Start or pause |
| ← → | One minute less or more |
| ↑ ↓ | Five minutes more or less |
| R | Start over |
| E | Type a length in minutes, then Return |
| Esc or ⌘W | Close |
| ⌘, | Settings |
| ⌘Q | Quit Ripe |

Click a sound to mix it in and drag across it to set its level.
Scroll over the minutes, the volume, or a sound's tile to turn it up or
down. Right-click a saved mix to remove it.

On the time's-up screen: Return continues, 5 adds five minutes, S skips the
break, and Esc closes. It covers every display, waits out the keys you were
already typing, and waits for the lock screen to clear.

## Silence notifications while focusing

This option is off by default. For the safest setup, create a dedicated
**Ripe** Focus in System Settings → Focus. In Shortcuts, use **Set Focus**
to make two shortcuts with these exact names.

1. **Ripe Focus On** turns your Ripe Focus on. Choose a time limit as a
   backstop if possible. Ripe cannot update that limit when you extend a timer.
2. **Ripe Focus Off** turns that same Focus off.
3. In Ripe’s Settings, enable **Silence notifications while focusing**.

Existing shortcuts that target Do Not Disturb still work. Ripe cannot see
which Focus a shortcut targets, whether it was on beforehand, or any manual
changes you made. Use a dedicated Focus to avoid clearing your own Do Not
Disturb. Ripe cannot restore the previously active Focus.

Ripe runs On when focus starts or resumes. After a successful On, it runs
Off when you pause, finish, or quit. A normal quit allows up to five seconds
for cleanup. A crash or force-quit can leave Focus on until its time limit
or until you switch it off yourself.

**If you see ⚠︎ beside the tomato**, check Focus in Control Centre. Right-click
the tomato and choose **Check Focus** to open Settings. **Leave as is** does
nothing to your Focus. **Turn Focus off** requests Off once. Both choices
pause automatic switching for the rest of this focus session, including
pause, resume and relaunch. Start a fresh session or explicitly turn the
setting off and back on to resume automation. If Off fails, you can try again.

Ripe saves a recovery marker before running either shortcut. If it cannot
save the marker, it skips the shortcut and warns you. On relaunch a running
timer resumes if time remains. An expired timer is reported. In both cases,
an interrupted switch or an old record of On prompts a check before Ripe
changes Focus. Closing Ripe normally after a successful Off clears the claim.

In `ripe status`, `quiet` records an outstanding confirmed On, `quietUnknown`
means a switch is pending or needs checking, and `quietSuppressed` records
your decision to pause automation. None of these reads macOS’s live Focus.

**Keep the screen awake while focusing** needs nothing: Ripe holds a power
assertion while you focus and lets it go when focus ends.

## Automation

### Command line

`make cli` links a `ripe` command into `/usr/local/bin`, or wherever you
say: `make cli BINDIR="$HOME/bin"` (an absolute path; spaces are fine). It
never replaces a file that is not its own link. Then turn on **Allow the
ripe command and other apps to control Ripe** in Ripe's Settings: it is off
until you do, and with it off every command but bringing Ripe forward is
refused. The command talks to the running app:

```bash
ripe panel                  # open or close the panel
ripe toggle                 # start or pause
ripe skip
ripe reset
ripe phase break            # focus | break
ripe minutes focus 50       # the saved length: whole minutes, 1-180 focus, 1-60 break
ripe extend 5               # this session only; -5 shortens
ripe mix "Rainy café"       # load a saved mix
ripe option keepAwake on    # any option, on or off
ripe sounds                 # play or stop the mix
ripe sound rain             # add or remove a sound
ripe volume 40              # 0 to 100
ripe timesup focus          # show the time's-up screen
ripe dismiss
ripe status                 # JSON
ripe quit
```

Commands that are not understood change nothing and exit with an error.

### Links

`ripe://panel` opens the panel. Turn on **Let ripe:// links control the
timer** in Settings to also allow `toggle`, `start`, `pause`, `skip`,
`reset`, `phase/<focus|break>` and `extend/<minutes>` as links, for
Shortcuts, Raycast, Alfred, or a hotkey app: `open -g "ripe://toggle"`.

Any app or web page can open a link. Links can never change settings or
sounds, show the time's-up screen, or quit Ripe, but starting or stopping
the timer does what your settings say a session does: it can start or stop
the sounds, switch Do Not Disturb, keep the display awake, and bring up the
time's-up screen when the time runs out. The `ripe` command has its own,
separate switch.

### Who can control Ripe

The `ripe` command reaches the app through macOS's distributed
notifications, which any program running in your login session can also
send and observe. That is why it is off until you turn it on: with it on,
software already running as you can use the commands above and read
Ripe's status. Ripe opens no network port. Leave local automation and
timer links off unless you need them. Both are off by default.

## Files

| Path | Holds |
| --- | --- |
| `~/Library/Application Support/Ripe/settings.json` | Lengths, options, your mix, and saved mixes (the plugin's format) |
| `~/Library/Application Support/Ripe/state.json` | The running timer, so it survives a restart |
| Preferences (`defaults read com.menelaostx99.ripe`) | The global shortcut, and whether links and the `ripe` command may control Ripe |

## Remove

Turn off **Open Ripe at login** if enabled. Quit Ripe with ⌘Q in the panel
or **Quit Ripe** in the menu. In Finder, move Ripe from Applications to the Trash.

If you installed the `ripe` command, remove it from the project folder,
with the same `BINDIR` you installed it with, if you gave one:

```bash
make uninstall-cli                          # or: make uninstall-cli BINDIR="$HOME/My Tools"
```

It removes only a link that points at Ripe. Without the project folder,
check the link in Finder and delete it only if it points to
`/Applications/Ripe.app/Contents/MacOS/Ripe`.

To remove your settings, saved mixes and timer too, use Finder’s **Go to Folder**
to open `~/Library/Application Support/` and move the `Ripe` folder to the Trash.
You can also clear shortcut and automation preferences with
`defaults delete com.menelaostx99.ripe`.

## How it differs from the Omarchy plugin

- **Theme.** Follows the system's light or dark appearance, with Ripe's own
  tomato red as the accent, instead of an Omarchy theme.
- **Language.** Follows the order of languages in System Settings.
- **Sound icons.** SF Symbols stand in for Blanket's icons.
- **Sounds.** Bundled at build time, since Blanket does not run on macOS.
  They are decoded with [stb_vorbis](https://github.com/nothings/stb)
  (public domain), because macOS cannot play Ogg Vorbis itself.
- **Do Not Disturb.** Goes through the two shortcuts above.

## Developing

Installing and running Ripe does not require the test suite. To run the
Swift tests on macOS, use an Xcode toolchain with XCTest. If full Xcode
is installed in Applications but your shell uses the standalone Command
Line Tools, you can select Xcode for one command.

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
```

| Command | What it checks |
| --- | --- |
| `swift test` | Timer, Focus recovery, shortcut processes, translations and installer checks on macOS or Linux |
| `node tests/strings.test.js` | Translation keys and placeholders across all catalogues |
| `sh tests/install.test.sh` | Installer safeguards and rollback in a temporary directory |
| `make test` | All of the above, with Node.js and Swift installed |

### Manual checks on a Mac

Use a temporary dedicated Focus. Try quitting during a session, removing
the Off shortcut and reopening Ripe after a force-quit.
Check both recovery choices while the timer is still running. Confirm that
pause and resume leave your choice intact and a fresh session restores
automation.

`Sources/Ripe` is the app: `RipeStore`
(the timer, sounds, and session), `SoundEngine`, `AppController` (menu bar,
panel, keys, commands), `PanelView`, `SettingsView`, and `TimesUp`. The
translations are in `i18n/`; to add a language, copy `en.json` to
`<code>.json` and translate the values. `tests/strings.test.js` checks every
catalog and that every text the app shows exists.

## Contributors

- **[menelaostX99](https://github.com/menelaostX99)** created and maintains Ripe.
- **Claude** (Anthropic) assisted with the [macOS implementation and the 1.0.1 changes](https://github.com/menelaostX99/ripe-macos/commit/ef4423740237203b84a66c177b76a0613f29e792).
- **OpenAI Codex (ChatGPT)** contributed code review, [Focus recovery and shortcut fixes](https://github.com/menelaostX99/ripe-macos/commit/916c54f387137d8b59152c43b4356e0429a19581), regression tests and documentation.

Claude and Codex were used during development. Ripe runs locally without an AI service.

## Credits

### Sounds

Every sound in Ripe's soundscape comes from
**[Blanket](https://github.com/rafaelmardojai/blanket)** by
[Rafael Mardojai CM](https://rafaelmardojai.com) and its contributors. If you
enjoy the soundscape, the credit is theirs: go give Blanket a star, and
consider [supporting its author](https://rafaelmardojai.com/donate/).

The recordings are the work of the people below, as listed in Blanket's
[sound licensing](https://github.com/rafaelmardojai/blanket/blob/master/SOUNDS_LICENSING.md).
Ripe bundles them unchanged from Blanket 0.8.0; "Editor" is who prepared a
recording for Blanket. The same credits are in the app, under **About Ripe**.

| Sound | Author | Editor | License |
| :-- | :-- | :-- | :-- |
| [Birds](https://freesound.org/people/kvgarlic/sounds/156826/) | kvgarlic | Porrumentzio | CC0 |
| [Boat](https://freesound.org/people/Falcet/sounds/439365/) | Falcet | Porrumentzio | CC0 |
| [City](https://freesound.org/people/gezortenplotz/sounds/44796/) | gezortenplotz | Porrumentzio | CC BY |
| [Coffee shop](https://soundbible.com/1664-Restaurant-Ambiance.html) | stephan | | Public Domain |
| [Fireplace](https://soundbible.com/1543-Fireplace.html) | ezwa | | Public Domain |
| [Pink noise](https://es.wikipedia.org/wiki/Archivo:Pink_noise.ogg) | Omegatron | | CC BY-SA |
| [Rain](https://freesound.org/people/alex36917/sounds/524605/) | alex36917 | Porrumentzio | CC BY |
| [Summer night](https://soundbible.com/2083-Crickets-Chirping-At-Night.html) | Lisa Redfern | | Public Domain |
| [Storm](https://freesound.org/people/digifishmusic/sounds/41739/) | Digifish music | Porrumentzio | CC BY |
| [Stream](https://freesound.org/people/gluckose/sounds/333987/) | gluckose | | CC0 |
| [Train](https://freesound.org/people/SDLx/sounds/259988/) | SDLx | | CC BY 3.0 |
| [Waves](https://freesound.org/people/Luftrum/sounds/48412/) | Luftrum | Porrumentzio | CC BY |
| [White noise](https://commons.wikimedia.org/w/index.php?title=File%3AWhite-noise-sound-20sec-mono-44100Hz.ogg) | Jorge Stolfi | | CC BY-SA |
| [Wind](https://freesound.org/people/felix.blume/sounds/217506/) | felix.blume | Porrumentzio | CC0 |

Licences: [CC0](https://creativecommons.org/publicdomain/zero/1.0/),
[CC BY 3.0](https://creativecommons.org/licenses/by/3.0/), and the other
[Creative Commons licences](https://creativecommons.org/licenses/).

### Code

[stb_vorbis](https://github.com/nothings/stb) by Sean Barrett (public domain
/ MIT) decodes the sounds. Ripe's own code is MIT licensed; see
[LICENSE](LICENSE).
