#ifndef DOCKSWIPE_H
#define DOCKSWIPE_H

#include <stdbool.h>

typedef enum {
    DSDirectionLeft = 0,  /* towards the space with the lower index */
    DSDirectionRight = 1, /* towards the space with the higher index */
} DSDirection;

/** Installs the session event tap. Needs Accessibility permission. Safe to call again. */
bool ds_tap_install(void);

/** Takes the tap away, for example when Accessibility permission is gone. ds_tap_install puts it back. */
void ds_tap_remove(void);

/** True when macOS turned the tap off for being too slow twice within 5 s: it stays off, take it away. */
bool ds_tap_gave_up(void);

/** When true, real trackpad horizontal Dock swipes are swallowed so the system animation never starts. */
void ds_tap_set_suppress(bool suppress);

/** Posts a synthetic Dock swipe that makes the Dock switch one space with no visible animation. */
bool ds_post_switch(DSDirection direction);

/** True on macOS 27+, where synthetic swipes must carry the raw IOHID payload. */
bool ds_requires_event_augmentation(void);

#endif
