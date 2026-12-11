#!/usr/bin/env bash
# macOS launcher for the Claude Code portable kit.
# Run it from a terminal:  bash /path/to/kit/mac.sh
# First run on this computer's system type sets up runtime/ (one time); later runs start at once.
KIT="$(cd "$(dirname "$0")" && pwd -P)"
exec bash "$KIT/scripts/lib/kit-unix.sh" mac "$KIT"
