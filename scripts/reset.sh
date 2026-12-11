#!/usr/bin/env bash
# Reset the kit on macOS or Linux: deletes everything the kit made EXCEPT models/
# (your FreeLLMAPI database, provider keys and kit.env stay).
#   bash scripts/reset.sh          asks you to type RESET
#   bash scripts/reset.sh --yes    no question (for scripts)
# Nothing outside the kit folder is touched; your installed Claude app is not affected.

set -u
KIT="$(cd "$(dirname "$0")/.." && pwd -P)"
[ -f "$KIT/scripts/versions.env" ] && [ -f "$KIT/mac.sh" ] || { echo "ERROR: run this from the kit's scripts folder." >&2; exit 1; }

TARGETS="runtime data workspace"
echo "Kit folder: $KIT"
echo
echo "This will permanently DELETE:"
for t in $TARGETS; do
  if [ -e "$KIT/$t" ]; then
    n="$(find "$KIT/$t" -type f 2>/dev/null | wc -l | tr -d ' ')"
    sz="$(du -sh "$KIT/$t" 2>/dev/null | awk '{print $1}')"
    echo "  $t/   ($n files, $sz)"
  fi
done
echo "    runtime/   = Node, Python, Git, FreeLLMAPI and Claude Code for EVERY system (re-downloaded on next run)"
echo "    data/      = Claude Code history and settings, logs, and the kit Claude window's chats and projects"
echo "    workspace/ = YOUR PROJECT FILES in the kit. Copy anything you want to keep first!"
echo
echo "KEPT: models/  (FreeLLMAPI database, provider keys, encryption key, unified key)"
echo

if [ "${1:-}" != "--yes" ]; then
  printf 'Type RESET to continue: '
  read -r answer
  [ "$answer" = "RESET" ] || { echo "Cancelled. Nothing was deleted."; exit 0; }
fi

# Stop a gateway this computer started from the kit.
pidfile="$KIT/data/run/gateway.pid"
if [ -f "$pidfile" ]; then
  host="$(awk '{print $1}' "$pidfile")"; pid="$(awk '{print $2}' "$pidfile")"
  if [ "$host" = "$(hostname 2>/dev/null | cut -d. -f1)" ] && kill -0 "$pid" 2>/dev/null; then
    echo "Stopping the running gateway (pid $pid) ..."
    kill "$pid" 2>/dev/null; sleep 2; kill -9 "$pid" 2>/dev/null
  fi
fi

for t in $TARGETS; do
  if [ -e "$KIT/$t" ]; then
    echo "Deleting $t/ ..."
    rm -rf "${KIT:?}/$t" || echo "  could not delete everything in $t/ (is a program still using it?)"
  fi
done
echo
echo "Reset done. models/ was kept. Run mac.sh or linux.sh to set up again."
