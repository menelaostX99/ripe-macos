# Ripe for macOS 🍅

**A tomato in your menu bar that ripens while you focus.**

![Ripe on macOS: starting a focus session from the menu bar, with the countdown beside the tomato](preview.gif)

Click the tomato, set a session, mix yourself a soundscape of rain and
crackling fire, and press play. When the time is up, the screen dims and a
single quiet message tells you to step away. A native Swift app for macOS 13
Ventura and later: free, open source, and private, with no network requests,
no tracking and no history.

Ripe began as a [plugin for Omarchy](https://github.com/menelaostX99/ripe), the
Linux desktop; this is its Mac edition, with the same timer rules and the same
settings file format.

## Install

You need the Xcode Command Line Tools (`xcode-select --install`); the full
Xcode is not required.

**Already have the source folder?** Quit any running copy of Ripe. Open
Terminal in this folder and run `swift test && make run` to try this copy
without replacing the app in Applications. If you have Node.js installed,
`make test` also checks the translation files. The first build needs internet
access to download the sounds.

For a fresh install from GitHub, use the following commands.

```bash
git clone https://github.com/menelaostX99/ripe-macos.git
cd ripe-macos
make install
```

`make install` builds `Ripe.app`, copies it to `/Applications`, and opens it.
The tomato appears in the menu bar. To have it there after every restart,
turn on **Open Ripe at login** in Settings.

The build fetches Blanket's fourteen sounds from
[its repository](https://github.com/rafaelmardojai/blanket) (release 0.8.0, at one fixed commit), checks every file against the checksums
in `Support/sounds.sha256`, and bundles them into the app. Ripe itself never
goes online.

### Downloads

There is no packaged release yet: building from source, as above, is the way
to install Ripe. A signed and notarized download will be published under
**Releases** when there is one.

The **Build** workflow does upload an app for every commit, but those are
test builds for checking a change, named after the commit they were built
from. They are not reviewed releases; they are built for Apple silicon only,
and they are not notarized, so macOS will rightly refuse to open them.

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

## From the command line, a key binding, or Shortcuts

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
Ripe's status. Ripe opens no network port. A channel that only the `ripe`
command itself could use, checked by its code signature, needs a signed
release, and is planned for one.

## Files

| Path | Holds |
| --- | --- |
| `~/Library/Application Support/Ripe/settings.json` | Lengths, options, your mix, and saved mixes (the plugin's format) |
| `~/Library/Application Support/Ripe/state.json` | The running timer, so it survives a restart |
| Preferences (`defaults read com.menelaostx99.ripe`) | The global shortcut, and whether links and the `ripe` command may control Ripe |

## Remove

Quit Ripe (⌘Q in the panel, or **Quit Ripe** in its menu), turn off
**Open Ripe at login** first if you had it on, then remove the app:

```bash
rm -rf /Applications/Ripe.app
```

If you installed the `ripe` command, remove it from the project folder,
with the same `BINDIR` you installed it with, if you gave one:

```bash
make uninstall-cli                          # or: make uninstall-cli BINDIR="$HOME/My Tools"
```

It removes only a link that points at Ripe. Without the project folder,
check the link in Finder and delete it only if it points to
`/Applications/Ripe.app/Contents/MacOS/Ripe`.

To remove your settings, saved mixes and timer too (optional):

```bash
rm -rf ~/Library/Application\ Support/Ripe
defaults delete com.menelaostx99.ripe
```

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

```bash
make test     # the string tests, then the Swift tests
make run      # build and open
```

`swift test` runs the timer, Focus recovery, shortcut runner and translation
catalog tests on macOS or Linux. Building the app requires macOS. For a
manual test, use a temporary dedicated Focus, then try a normal quit during
a session, removing the Off shortcut, and a force-quit followed by relaunch.
Check both recovery choices while the timer is still running. Confirm that
pause and resume leave your choice intact and a fresh session restores
automation.

`Sources/Ripe` is the app: `RipeStore`
(the timer, sounds, and session), `SoundEngine`, `AppController` (menu bar,
panel, keys, commands), `PanelView`, `SettingsView`, and `TimesUp`. The
translations are in `i18n/`; to add a language, copy `en.json` to
`<code>.json` and translate the values. `tests/strings.test.js` checks every
catalog and that every text the app shows exists.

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
