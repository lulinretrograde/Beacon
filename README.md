# Beacon

A fast, native app launcher for macOS, written in Swift and AppKit. No Electron, no account.
It replaces Spotlight for opening apps, and turns speech into text on your Mac.

## Use

```sh
make run       # start it from the build folder
make install   # build Beacon.app, put it in ~/Applications and (re)start it
make test      # unit tests
make check     # validate the config and count the apps found
```

Press **⌘Space**, type, press **↩**. To give Beacon ⌘Space, turn off "Show Spotlight search" in
System Settings › Keyboard › Keyboard Shortcuts… › Spotlight (Beacon offers to open it on first launch).

| Key | Does |
| --- | --- |
| ↑ ↓, ⌃P ⌃N, ⇧⇥ ⇥ | move the selection |
| ↩ | open the app |
| ⌘↩ | show it in Finder |
| ⌘Q | quit the selected app |
| ⌘R | quit it and open it again |
| PgUp / PgDn | page through the list |
| ⌘, | edit the config |
| ⎋ | close, or go back from a list inside Beacon |

With nothing typed, every app is listed, the ones you open most and most recently first. Typing matches
prefixes, word beginnings (`sys set`, `vsc`), substrings, loose spellings and words in another order
(`code visual`). Running apps show their "Application" label in the accent color.

⌘Q and ⌘R ask the app to quit, so it can still ask about unsaved changes. Finder can only be restarted.

Type a calculation, such as `12*3.5`, `(2+3)^2` or `200*15%`, and ↩ copies the result. Both `3,5` and `3.5` work.
`calculator = false` under `[search]` turns it off.

## Hotkeys for apps

```toml
[hotkeys]
"Safari" = "alt+s"
```

The shortcut opens the app from anywhere, or brings it to the front. The name is the one Beacon lists; a full path
works too.

## Your own commands

```toml
[scripts.say]
name = "Speak text"
run = 'say -- "$1"'
argument = "text to speak"
```

Type "speak" in Beacon, press ↩, type the text, press ↩. The id after `scripts.` is yours to choose.

| Key | Meaning | Default |
| --- | --- | --- |
| `run` | the shell command (zsh, in your home folder); the typed text is `"$1"` | required |
| `name` | what Beacon lists | the id |
| `symbol` | an SF Symbol | `"terminal"` |
| `argument` | asks for text first, with this placeholder | none |
| `output` | `"none"`, `"copy"`, `"insert"` (into the app in front) or `"show"` (a list; ↩ copies a line) | `"none"` |
| `confirm` | asks before running | `false` |
| `timeout` | seconds until it is stopped | 30 |

Commands run with your rights, so only add ones you understand. They find the same programs as your login shell;
after changing your PATH, run "Reload Beacon". Send the output of anything a command leaves running in the background
to a file or `/dev/null`: Beacon stops reading it when the command ends.

## Dictation

Press **⌥⌘Space**, talk, press it again. Or hold it while you talk and let go (`hold = false` turns that off). The words are typed as you speak, about half a second behind: into Beacon's
search field when Beacon is open, otherwise into the app you are in. ⎋ stops without the rest, though not while you hold ⌥⌘: macOS keeps ⌥⌘⎋ for itself. If you switch to
another app, typing waits until you are back. `live = false` inserts everything at once at the end instead.

While it listens, a time spell turns around the mouse pointer and moves with your voice; it runs backwards while the
last words are worked out. Its colors show the stage: orange while the microphone starts, green while it listens, violet
while it works out the last words, then blue when they are in, or red when that failed or nothing was heard. Colors, size,
speed and sparks are under `[effect]`.

Beacon listens to the Mac's own microphone, because opening the one in AirPods would drop their sound to call quality.
If you use a better one, set `microphone` under `[dictation]` to part of its name, like `"Yeti"`, or to `"default"` for
the one chosen in System Settings.

macOS uses ⌥⌘Space for "Show Finder search window"; turn that off next to the Spotlight shortcut. Or set `hotkey`
under `[dictation]` to another shortcut, or to `""` to turn dictation off.

Fillers like "um" are left out. Type "filler" in Beacon, or choose menu bar icon › Filler Words…, to change the list,
which is saved in `~/.config/beacon/filler-words.txt`.

Names and terms come out the way you write them when you list them under `[dictation]`: with
`vocabulary = ["SwiftUI", "Raymarch"]`, "swift ui" becomes SwiftUI and "ray march" Raymarch.
Misheard names are corrected as well: with "Torvanix" in the list, "Torvenik" becomes Torvanix. Real words stay, so a name
that is heard as one, like "Tavern" for "Tavren", does too. This needs a second model (about 100 MB, NVIDIA's Parakeet CTC
110M), which is downloaded when you add the first word.

Numbers are written as digits, in English and German: "two hundred and fifty" is 250, "dreiundzwanzigster Dezember" is
23. Dezember. They stay words where digits would look odd, as in "no one", "two thirds" or "ein bis zwei Tage".
`digits = false` leaves them as the model hears them.

"Paste Last Dictation" inserts what you dictated last once more, if it went to the wrong place; `paste_last` under
`[dictation]` gives it a shortcut. Beacon keeps the last 100 dictations, apart from searches and password fields, in
`~/Library/Application Support/Beacon/dictations.jsonl`, encrypted with a password you set on the first start or with
"Set History Password". Dictating and pasting the last one never ask for it. After a restart, "Unlock Dictation History" asks once and brings the
last one from before back. The password can't be recovered;
"Clear Dictation History" starts again. Without a password nothing is written, and dictations are forgotten when Beacon
quits. `history = 0` keeps none and deletes those that were kept.

Speech is recognized on your Mac by [Parakeet Ultra](https://huggingface.co/moondream/parakeet-ultra), Moondream's
further training of NVIDIA's [Parakeet TDT 0.6B v3](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3) (CC BY 4.0),
through [FluidAudio](https://github.com/FluidInference/FluidAudio). It detects the language among 25 European ones.
The first use downloads the model (about 630 MB) from Hugging Face; after that nothing needs the network.

macOS asks for the microphone. Typing into other apps needs a second permission: type "allow pasting" in Beacon, and
turn on Beacon in the list that opens. Since macOS 27.3 that list is called System & App Protection Override, before
that Accessibility. Without it the text is left on the clipboard. Beacon.app is signed ad hoc, so macOS may ask again
after each `make install`.

`beacon --transcribe FILE` prints the speech in an audio file as text.

Needs macOS 14 and Apple silicon.

## Config

`~/.config/beacon/config.toml` (or `$XDG_CONFIG_HOME/beacon/config.toml`) is written with every default and
its comments on first start. Changes apply as soon as you save. Errors show in the footer, and the last
good config stays in use.

Settings that are new in a version are added to your file once, with their comments; nothing in it is changed, and the
file as it was stays next to it as `config.toml.bak`.

`show_menu_bar_icon = false` hides the menu bar icon. Beacon's commands are then still there: type "beacon" to find
its config, filler words, reload and quit.

## Layout

- `Sources/BeaconCore`: logic with no UI (scanner, fuzzy matcher, usage ranking, TOML, config), unit-tested
- `Sources/Beacon`: the AppKit app (panel, rows, hotkey, menu bar item, watchers, dictation)
- `scripts/`: bundling and installing

Design inspired by [Raymarch](https://github.com/SylvanFranklin/raymarch) and Raycast; the code is Beacon's own.
