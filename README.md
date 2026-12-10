# Beacon

A fast, native app launcher for macOS, written in Swift and AppKit. No Electron, no account.
v1 does one thing: replace Spotlight for opening apps.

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
| PgUp / PgDn | page through the list |
| ⌘, | edit the config |
| ⎋ | close |

With nothing typed, every app is listed, the ones you open most and most recently first. Typing matches
prefixes, word beginnings (`sys set`, `vsc`), substrings and loose spellings. Running apps show their
"Application" label in the accent color.

## Config

`~/.config/beacon/config.toml` (or `$XDG_CONFIG_HOME/beacon/config.toml`) is written with every default and
its comments on first start. Changes apply as soon as you save. Errors show in the footer, and the last
good config stays in use.

## Layout

- `Sources/BeaconCore`: logic with no UI (scanner, fuzzy matcher, usage ranking, TOML, config), unit-tested
- `Sources/Beacon`: the AppKit app (panel, rows, hotkey, menu bar item, watchers)
- `scripts/`: bundling and installing

Design inspired by [Raymarch](https://github.com/SylvanFranklin/raymarch) and Raycast; the code is Beacon's own.
