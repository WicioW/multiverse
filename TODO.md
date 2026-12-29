# To do

## Next version (0.1.22)

- The first release where people see the blue update banner (0.1.21 draws it, 0.1.20 did not): check it on the
  way from 0.1.21, with a click that installs.

## After 0.1.22

- 0.1.23: when macOS was updated and a newer Multiverse waits, open a window by itself with an Install button
  (the banner needs the menu open); with no newer version yet, check more often than every 24 h. Never install
  without a click: the site promises that. Mockup first.
- The flash on macOS 27.3: WindowManager rejects the direct switch (SLSBridged…, "Rejecting bridged window
  management operation"), so each Space on the way is one Dock swipe, and each shows the live screen for one
  frame. Look for one swipe that passes several Spaces, or a way to keep the overlay in that frame.

## Each release

- Add its What's New entry in Sources/Multiverse/WhatsNew.swift (the version as the key). release.sh stops
  without one; NO_NEWS=1 for a release with nothing to show.
