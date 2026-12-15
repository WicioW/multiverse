# To do

## Ideas

- Start the row with a mouse: hold the middle button and move sideways; release switches. A press without
  movement stays a normal middle click. Multiverse sees only trackpad touches today, so it needs a small mouse
  source that turns the button and cursor movement into TouchFrames (listen only, swallow nothing), plus a
  switch in Settings → Start. Works with any mouse, no OpenLogi needed. Check: a middle drag over a link in a
  browser must not open it.
  Tried with OpenLogi on the MX Master 3S: with gesture directions bound, OpenLogi keeps the movement (the
  cursor stands); without them, `GestureButton = { TapKeyHoldingModifiers = "Cmd+Ctrl+Alt+F19" }` holds ⌃⌥⌘
  and the cursor moves (saved in ~/.config/openlogi/config.toml.multiverse-test).

## Each release

- Add its What's New entry in Sources/Multiverse/WhatsNew.swift (the version as the key). release.sh stops
  without one; NO_NEWS=1 for a release with nothing to show.
