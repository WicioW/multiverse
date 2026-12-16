# Multiverse

## Debug log

A hidden switch adds a `debug:` line after each `composed` line in the log: the windows drawn on each Space, and
every window left out because it lies off the screen (app, position, size, Spaces). Use it to chase empty
pictures in the row. It takes effect at the next gesture, no restart.

Turn on:

```bash
defaults write io.github.wiciow.multiverse debugLog -bool true
```

Turn off:

```bash
defaults delete io.github.wiciow.multiverse debugLog
```

Read it: Settings → Help → Copy (the last 3 days), or

```bash
/usr/bin/log show --last 1h --style compact --predicate 'subsystem == "io.github.wiciow.multiverse" AND category == "compose"'
```

The lines go to the macOS system log, which drops old entries by itself; Multiverse writes no file of its own.
