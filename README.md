<p align="center">
  <img src="assets/AppIcon-1024.png" width="128" alt="Multiverse icon">
</p>

<h1 align="center">Multiverse</h1>

<p align="center">
  <b>Jump across many macOS Spaces in one swipe.</b><br>
  Hold three fingers on the trackpad, and all your desktops line up in a row.
  Slide to the one you want, lift, and you are there.
</p>

<p align="center">
  <a href="../../releases/latest"><img src="https://img.shields.io/github/v/release/WicioW/multiverse" alt="Latest release"></a>
  <a href="../../releases"><img src="https://img.shields.io/github/downloads/WicioW/multiverse/total" alt="Downloads"></a>
  <a href="https://wiciow.github.io/multiverse/"><img src="https://img.shields.io/badge/website-try%20it%20in%20your%20browser-black" alt="Website: try it in your browser"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-blue" alt="macOS 14 or later">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-PolyForm%20Noncommercial-lightgrey" alt="License: PolyForm Noncommercial"></a>
</p>

<p align="center">
  <a href="https://wiciow.github.io/multiverse/">
    <img src="docs/readme/demo.gif" width="800" alt="Three fingers rest on the trackpad while a ring fills, the desktop fans out into a row, the fingers slide from desktop 2 to desktop 7, and after the lift desktop 7 grows to full screen"></a>
</p>

macOS moves one Space per three-finger swipe. With eight desktops, getting from the first to the
last is seven swipes and seven animations. Multiverse adds a second gesture for the long trips:

1. **Hold** three fingers still on the trackpad for 0.3 s (you can change it, or start it another
   way: see Settings below).
2. Your Spaces fan out into a **row of live-looking thumbnails**, over a blurred, dimmed copy of the
   desktop you are on.
3. **Slide** your fingers sideways. The thumbnail under your fingers grows and comes forward, like
   an icon in the Dock with magnification; the ones around it shrink and dim.
4. **Lift** your fingers. The chosen Space grows to full screen and macOS switches to it.

- **Names under each thumbnail**: the apps with a big window on that Space ("Safari · Notes")
- **A normal swipe stays normal**: a swipe without the hold is left to macOS (or to
  [Interspace](#with-interspace)), so nothing changes in the gesture you already use
- **Pictures stay on your Mac**: the thumbnails are kept in memory, never saved or sent
- Lives in the menu bar, no Dock icon

> The pictures here are rendered with the app's own layout code (`scripts/readme/shots.swift`),
> with made-up desktops, not captured from a real screen.

## Install

Requires macOS 14 or later. It should work on all of them, but so far it has been tested only on
macOS 27 with Apple Silicon and a built-in trackpad; the Intel build is untested.

1. Download [Multiverse-Installer.dmg](https://github.com/WicioW/multiverse/releases/latest/download/Multiverse-Installer.dmg)
   (always the latest [release](../../releases/latest)), open it and drag `Multiverse.app` to
   `Applications`.
2. Open it. macOS asks once whether to open an app downloaded from the internet. Click **Open**.
3. Allow **Screen & System Audio Recording** when Multiverse asks for it. Before macOS 27.3 it needs one
   more permission: **Device Control and Data Access** on macOS 27.0–27.2, called **Accessibility**
   before (see [Permissions](#permissions)). Multiverse restarts by itself when it has what it needs.

Or with [Homebrew](https://brew.sh) (step 3 still applies):
```bash
brew tap wiciow/multiverse
brew trust wiciow/multiverse
brew install --cask multiverse
```

**Settings…** in the menu (⌘,) opens the settings window, with a page for each part in the sidebar:

- **Trackpad**: how three fingers start the row. **Hold still** (the default; hold for 0.15–1 s, 0.3 s by
  default), **Tap, then hold** (a quick three-finger tap, then put the fingers back and keep them there),
  **Hold a key** (⌘, ⌥, ⌃ or ⇧, then touch with three fingers) or **Press** (press the trackpad with three
  fingers until it clicks; the click goes nowhere else). Only the chosen one starts the row, and a short
  animation shows how it goes.
  Below it, the movement: **Drag** (the row follows your fingers; moving them back moves the row back) or
  **Joystick** (hold your fingers to one side and the row keeps moving that way, faster the further out;
  back in the middle it stops). The joystick is for many Spaces, where the trackpad runs out before the
  last one. **Row speed**: with Drag, how many Spaces one swipe across the trackpad passes, about 1 to 12;
  with Joystick, up to about 2 to 12 Spaces per second. **Dead zone** (Joystick only): how far your
  fingers can move from the middle before the row starts to move, 1–15% of the trackpad width (3% by
  default, about 4–5 mm).
- **Mouse**: hold a mouse button and move the mouse sideways to start the row; release to switch. A click
  without movement stays a normal click. Off by default. The middle button (the wheel) unless you choose
  another with **Change…**; the left and right buttons cannot be used. It has its own **Drag** or
  **Joystick**, **Row speed** and **Dead zone**, apart from the trackpad's.
- **Look**: the indicator under the row (on by default, in both modes), which Space you are on and, in
  joystick mode, where your fingers are against the middle: **Track** (dots), **Black hole** (planets on
  an orbit), **Map of Spaces** (small screens) or **Warp** (planets passing through a ring).
- **Help**: the guide, the log, and a link to report a problem.
- **Permissions**: shown only while one is missing, with a button to turn each one on.

On the first launch that works, a short guide walks through the menu bar icon and the settings step by
step, or can be skipped; **How to Use Multiverse…** in the menu or **Show the Guide** in Settings → Help opens it
again.

After an update with something new, a bubble at the menu bar icon says what is new, once. **Show Me**
points at each new part in Settings. **What's New in …** in the menu, or **Show What's New** in
Settings → Help, opens it again. After each update, a small window also asks once for support on Ko-fi.

The menu also has **Open at Login** (on by default). Once a day (each hour in the week after
a macOS update) the app asks GitHub whether a newer release exists and, if so, shows a blue
**Update available** banner at the top of the menu. One click downloads it, checks that it is a signed
release of Multiverse, replaces the app and restarts it. Nothing installs without that click, and an update keeps your permissions. When macOS was updated and a newer
Multiverse waits, a small window offers it too, once.

## Permissions

| Permission | Why |
|---|---|
| **Screen & System Audio Recording** | To take the pictures of your Spaces that the row shows. Only the screen is captured, never audio |
| **Device Control and Data Access** (macOS 27.0–27.2) or **Accessibility** (before): not needed from macOS 27.3 | To take the swipe that follows a hold away from macOS, so it does not switch Spaces by itself, and to switch to the Space you picked |

Without them, Multiverse does nothing and the normal swipe works as before.

On macOS 27.3 and later Multiverse does not need **System & App Protection Override**: while you hold the
row, it turns the macOS swipe between full-screen apps off, and back on when you let go. If you allowed it
for an earlier version, you can remove it.

## Compared with other ways to switch Spaces

| | How you get to a Space five steps away | What you see on the way |
|---|---|---|
| Three-finger swipe (macOS) | Five swipes | Each Space slides past |
| Mission Control | Swipe up, find the Space at the top, click it | Small thumbnails of all Spaces |
| Control-number shortcuts (macOS) | One key, once turned on in Keyboard Shortcuts | Nothing; you need to know the number |
| [InstantSpaceSwitcher](https://github.com/jurplel/InstantSpaceSwitcher) | The same switches, instant | No animation |
| [Interspace](https://github.com/cnrad/interspace) | Five swipes, with its own animation | Each Space, one at a time |
| Multiverse | One hold, one slide | A row of all Spaces, the chosen one large |

They work side by side: Multiverse adds a gesture and leaves the normal swipe alone.

## With Interspace

[Interspace](https://github.com/cnrad/interspace) replaces the animation of the normal Space swipe.
The two apps fit together: Interspace for one Space at a time, Multiverse for the long jumps.

Both listen to three-finger swipes, so they must agree who takes which one. While Multiverse runs
its gesture it posts the distributed notification `com.cnrad.interspace.standAside` with
`["active": true]`, and `false` when it is done. An Interspace build that listens for it stands
aside for that time. A stock Interspace does not listen yet, so with both running, a held swipe
moves both apps at once: quit Interspace, or set its transition to **macOS Default**, until it does.

## How it works

Multiverse is built from the code of Interspace and keeps its parts:

1. **Fingers**: the private `MultitouchSupport` framework reports raw finger positions. A drag
   counts only when it started the chosen way (by default three fingers that rested 0.3 s); any other
   drag is ignored until the fingers lift. For **Press**, a second event tap exists only while three
   fingers touch, to take the click.
2. **The system swipe**: an event tap takes the Dock's own swipe events during a Multiverse gesture,
   and only then.
3. **Pictures**: macOS composes only the Space you are on, but apps keep drawing their windows on
   the others. When three fingers touch, Multiverse captures the Space you are on, and builds each
   other Space from its wallpaper and a fresh capture of every window on it, back to front. So the
   row shows the desktops as they are now, without visiting them.
4. **The row**: a borderless window above everything draws the pictures with Core Animation.
   The size of each thumbnail follows its distance from your fingers, the way the Dock magnifies
   its icons.
5. **The switch**: after you lift your fingers, Multiverse posts synthetic Dock swipes, one Space
   at a time, below the row, then fades the row away when the real desktop is ready.

## FAQ

### Does it record my screen?
It takes still pictures of your Spaces, which is why it needs the Screen Recording permission. They
stay in the app's memory to draw the row; nothing is written to disk or sent anywhere. The only
network request is the update check to `api.github.com`.

### Does it use private APIs?
Yes: `MultitouchSupport` for the fingers, CoreGraphics services for the list of Spaces and the
windows on each, a synthetic Dock swipe event whose format comes from macOS 27, and from macOS 27.3 its own invisible
window on the Space you pick, which the Dock follows. It needs no
changes to System Integrity Protection, but a macOS update can break it, and it cannot go to the
App Store.

### After an update, Multiverse asks for its permissions again
From 0.1.16 Multiverse is signed and notarized by Apple. macOS treats that copy as a new app, so after
the update from an earlier version it asks once more for its permissions: allow Multiverse in the
windows that open. Multiverse clears its old entries in the list itself, so there is only one to allow.

### A window is missing from a thumbnail
Some windows cannot be captured while their Space is not on screen, and an app can ask not to be
captured at all. Multiverse leaves those out, so the thumbnail shows the wallpaper in their place.

### The gesture stopped working
Choose **Quit** from the menu and open Multiverse again. If it still does not work, open
**Settings → Help**, click **Show in Finder** next to the log, and attach `Multiverse.log`
to an [issue](../../issues). The log holds what Multiverse did in the last 3 days, with app names but
no pictures and no window titles.

### How do I uninstall Multiverse?
Choose **Quit** from the menu, move Multiverse from Applications to the Trash, then remove its
settings and its entries in the privacy list:
```bash
defaults delete io.github.wiciow.multiverse
tccutil reset Accessibility io.github.wiciow.multiverse
tccutil reset ScreenCapture io.github.wiciow.multiverse
```
With Homebrew, `brew uninstall --zap --cask multiverse` removes the app and its settings; the two
`tccutil` lines are still needed for the privacy list.

### Can I use it at work?
Yes. You may use Multiverse for yourself, at home or on your work Mac. Selling it, or shipping it
with a product or to your company's Macs, needs my permission first: open an issue and ask.

### Known limits
- One display at a time: the row shows the Spaces of the display under the pointer.
- A hold while Mission Control is open is not handled.
- The thumbnails are taken when your fingers touch, not live video. Each Space shows the wallpaper
  of the Space you are on, and the menu bar and Dock of that Space.
- Long jumps finish one Space at a time below the row, so a jump of five Spaces can take a moment
  longer to land.

## Build from source

Needs the Xcode Command Line Tools (`xcode-select --install`); no Xcode project.

```bash
scripts/setup-signing.sh   # one time: a local signing identity, so the permissions survive rebuilds
scripts/bundle.sh          # builds build/Multiverse.app
```

A copy built from source has your Mac's signature, so it does not install releases; build again to
update. A release builds two disk images of the same app: `Multiverse-Installer.dmg`, signed with Developer ID
and notarized (the download, Homebrew and the updater), and `Multiverse.dmg`, signed with the older
release key for copies before 0.1.16. It needs both identities on the Mac; `--publish` also creates the
GitHub release and points the Homebrew cask at it with `scripts/update-cask.sh`:

```bash
scripts/release.sh 0.1.0 --publish
```

README pictures (`docs/readme/`):
```bash
swiftc -O -parse-as-library Sources/Multiverse/Config.swift Sources/Multiverse/TransitionMath.swift \
    scripts/readme/shots.swift -o .build/shots && .build/shots docs/readme
```

## Credits

Multiverse is built on [Interspace](https://github.com/cnrad/interspace) by cnrad (MIT): the finger
tracking, the Space pictures and the overlay come from it. The synthetic Dock swipe comes from
[InstantSpaceSwitcher](https://github.com/jurplel/InstantSpaceSwitcher) by jurplel (MIT). See
[LICENSE-interspace](LICENSE-interspace).

## Support

Multiverse is free and stays free. If it helps you, you can buy me a coffee. It's a tip: it doesn't
unlock features or buy priority for issues.

<a href="https://ko-fi.com/wiciow"><img src="https://img.shields.io/badge/Ko--fi-Support%20Multiverse-FF5E5B?logo=kofi&logoColor=white" alt="Support Multiverse on Ko-fi"></a>

## License

[PolyForm Noncommercial 1.0.0](LICENSE): Multiverse is source-available, not open source in the OSI
sense. You may read, change and use it for any noncommercial purpose (personal use, study, hobby
projects, charities, schools). On top of that license, I allow anyone to use it for themselves on a
work Mac. Selling it, or shipping it with a product or to a company's Macs, needs my permission:
open an issue. The parts that come from Interspace stay under the MIT License in
[LICENSE-interspace](LICENSE-interspace).
