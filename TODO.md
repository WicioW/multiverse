# To do

## A second way to move the row: hold the fingers to the side, like a joystick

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
