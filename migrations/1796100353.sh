#!/usr/bin/env bash
# Give unedited copies of ~/.config/wezterm/wezterm.lua the new local.lua
# handling (#90). The old copy runs local.lua itself and hides its errors,
# and the layer cannot report them without running local.lua a second time.
# migration_refresh replaces a copy nobody edited and leaves an edited one
# alone; teeup doctor wezterm says what to change in an edited one.
#
# The cap_exists guard: several `teeup update` tests run this against a
# fixture capability tree with no wezterm.
if cap_exists wezterm; then
  migration_refresh wezterm
fi
