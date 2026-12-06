# To do

## Website: light gray background in Firefox and Zen

Reported by email on 5 December 2026. In Zen (based on Firefox) the site (`docs/index.html`,
https://wiciow.github.io/multiverse/) shows the browser's light gray window background instead of
the dark background of the design. Chrome paints over it, so the bug does not show in Chromium.

1. **First, reproduce the bug.** Open the site in Firefox or Zen and confirm the light gray background.
   Note where it shows (the whole page, the edges, while scrolling past the end) and in which color
   scheme of macOS.
   Tried on 6 December 2026 and could not reproduce it: Zen 1.25.1b on macOS 27 (light and dark),
   and Firefox through Playwright (light and dark color scheme). The page stays black at the top, on
   reload and when scrolling past both ends. Also black in headless Zen, and in Firefox with slow
   web fonts, no JavaScript and `browser.tabs.allow_transparent_browser`. Only color overrides change
   it (white with "override colors: always", dark gray with forced colors), the same before and after
   the fix below. The gray around the page in Zen's light theme is Zen's own frame and sidebar, which
   `theme-color` does not change. Next: ask the reporter for a screenshot and the Zen version.
   His screenshots (Zen 1.25b, Firefox 161, transparent window): the page paints no background at all,
   light gray in light mode, dark gray in dark mode, and the white-to-gray heading is hard to read on
   the light gray. Everything else is styled. The extension Transparent Zen does not match github.io by
   default, so the cause is still unknown.
2. Then fix it. The suggested fix is to set the color scheme and an opaque background on the root
   element, not only on `body` and not only in a `<meta>` tag:
   ```css
   html {
     color-scheme: dark;
     background: #000;
   }
   ```
3. Check the fix in Firefox or Zen, and in Chrome and Safari.
4. Thank the reporter, Brett Terpstra, in the commit or the release notes ("Thanks to Brett Terpstra").
