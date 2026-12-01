# To fix

## 0. A setting for how fast the row moves (done 2026-12-01: slider "Row speed" in the menu)

Requested 2026-12-01: the user wants to set how far the row moves for the same finger travel.
Today it is fixed: `Config.dockTravelPerTrackpadWidth` (3.5 Spaces per trackpad width) times
`AppSettings.sensitivity`, which has no control in Multiverse (there is no settings window).
Add a control, for example a few steps in the menu bar menu.

## 0b. A setting for how long to hold before the row appears (done 2026-12-01: slider in the menu)

Requested 2026-12-01: the user wants to choose how long three fingers must rest before the row
appears. Today it is fixed: `Config.holdDelay` (0.3 s), read in `TransitionController.handle` as
`recognizer.holdDelay`. Make it a stored setting next to the sensitivity, for example 0.2 / 0.3 /
0.5 s. Shorter makes the row easier to reach; longer makes it less likely to start by accident.
The README, the site (`docs/index.html`, the demo's `C.hold`) and the rendered GIF say 0.3 s.

## 0c. A second way to move the row: hold the fingers to the side, like a joystick

Requested 2026-12-01: with the current drag, the trackpad can run out before the last Space, even at
the highest "Row speed". Add a choice in the menu between two modes:

- **Drag** (today): the row follows the fingers; moving them back moves the row back.
- **Joystick** (new): the hold that brings up the row stays the same. After it, the distance of the
  fingers from a center point sets the speed and direction of the row, not its position. Fingers held
  to the right keep the row moving right, also when they stop moving; back at the center the row
  stops; past the center to the left it moves left.

To decide:
- The center: where the fingers were when the hold ended, or the middle of the trackpad. The first
  works wherever the fingers land; the second can leave little room on one side.
- A dead zone around the center (for example 3% of the trackpad width), so a resting hand does not
  drift the row.
- The speed curve: grows with the distance, up to a maximum (for example 8 Spaces per second), maybe
  slow near the center for precise stops. The "Row speed" slider could scale it.
- At the first and last Space the row stops (with the rubber band the drag already has).
- Lifting the fingers lands on the Space nearest the center of the row, as today.

Code: `TransitionController.change(_:)` sets `progress` from the finger travel. The joystick needs the
offset kept in `change` and the motion applied in `tick` (it runs every frame while dragging), with the
same crossing and `retarget` logic that moves `baseIndex`.

## 0d. Ko-fi in the install window

Requested 2026-12-01: show the Ko-fi support link (https://ko-fi.com/wiciow) in the DMG window.
The background (`scripts/dmg-background.swift`) is a picture, so text there cannot be clicked. Options:
- a short line in the footer, next to the GitHub address: "Support: ko-fi.com/wiciow";
- a clickable `Support on Ko-fi.webloc` file in the window (placed by `scripts/make-dmg.sh`, with an
  icon), so a double click opens the page. It must not draw the eye away from the drag to Applications.
Also add the link to the release notes in `scripts/release.sh`.

## 1. After a restart every thumbnail is only the wallpaper (fixed 2026-12-01: `WindowComposer`)

Reported 2026-11-30: after Multiverse starts again, a held three-finger swipe shows a row of empty
desktops (the wallpaper) instead of the open apps.

- Likely cause: Multiverse keeps the pictures of the Spaces only in memory and, unlike Interspace,
  does not visit all Spaces at launch (`AppDelegate`: removed so the two apps' launch visits do not
  fight). A Space gets a picture only when the user arrives on it (`TransitionController.captureCurrentSpace`),
  so right after a launch every other Space falls back to the wallpaper (`content(at:)`).
- Options: visit all Spaces at launch again, but only when Interspace is not doing its own visit;
  or keep the pictures on disk between launches. The README now promises "never saved", so that
  needs a README change and an encrypted or app-only location.

## 2. "Capture All Spaces" is slow, flickers, and ends on another Space (removed from the menu 2026-12-01)

Reported 2026-11-30: the screen flickers for several seconds and at the end macOS shows a
different Space than the one the user started on.

- Log of the visit at 23:02:08 (9 Spaces): the Dock reached each Space, but only 2 of 9 pictures
  were taken; `Snapshotter.captureBelow` returned nil for index 2–8 ("visit: index N captured false").
- The route goes to one end and back (`captureAllSpaces`), about 0.4 s per Space, so 9 Spaces take
  about 6 s behind the frozen cover.
- The visit ends with "visit end: on index 1", but the user saw another Space afterwards: check
  `finishTour` and whether the cover's sample check (`tourOriginSample`) gives up before the Dock is back.
- Check whether Interspace was running and reacted to the synthetic swipes during the visit
  (Multiverse posts `com.cnrad.interspace.standAside` while it visits).
