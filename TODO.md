# To do

## After 0.1.23

- When macOS was updated and a newer Multiverse waits, open a window by itself with an Install button
  (the banner needs the menu open); with no newer version yet, check more often than every 24 h. Never install
  without a click: the site promises that. Mockup first.

- A mode without System & App Protection Override: Multiverse shows its own window on the chosen Space, and the
  Dock goes there in one jump (tested on 27.3 from an app with no permissions, about 0.4 s for any distance). The
  user moves the macOS three-finger swipe to four fingers. Check empty desktops, two displays and the mouse start.

## Each release

- Add its What's New entry in Sources/Multiverse/WhatsNew.swift (the version as the key). release.sh stops
  without one; NO_NEWS=1 for a release with nothing to show.
