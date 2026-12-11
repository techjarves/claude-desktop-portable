#!/usr/bin/env bash
# Main program for mac.sh and linux.sh.  Usage: kit-unix.sh <mac|linux> <kit-root>
#
# Installs Claude Desktop if missing. Existing Claude apps, settings and policies are left alone.
# Claude Desktop is started without gateway environment variables.

set -u
LIB="$(cd "$(dirname "$0")" && pwd -P)"
# shellcheck source=common.sh
. "$LIB/common.sh"
# shellcheck source=setup-unix.sh
. "$LIB/setup-unix.sh"

WANT_OS="${1:-}"
kit_init "${2:-$LIB/../..}"
if [ -n "$WANT_OS" ] && [ "$WANT_OS" != "$OS" ]; then
  case "$OS" in
    mac)   die "this is macOS: run mac.sh instead" ;;
    linux) die "this is Linux: run linux.sh instead" ;;
  esac
fi

check_folder
mkdir -p "$MODELS/freellmapi" "$DATA/logs" "$DATA/run" "$DATA/claude-config" "$DATA/claude-desktop" "$WORK"
setup_runtime

KIT_ENV="$MODELS/freellmapi/kit.env"
DB="$MODELS/freellmapi/freeapi.db"
PIDFILE="$DATA/run/gateway.pid"
LOG="$DATA/logs/freellmapi.log"

# ---------- secrets and settings (shared by every OS, kept by reset) ----------
init_settings() {
  if [ -z "$(read_kv "$KIT_ENV" ENCRYPTION_KEY)" ]; then
    step "Creating the encryption key for your provider keys (models/freellmapi/kit.env)"
    write_kv "$KIT_ENV" ENCRYPTION_KEY "$("$RT/node/bin/node" -e 'console.log(require("crypto").randomBytes(32).toString("hex"))')"
    chmod 600 "$KIT_ENV" 2>/dev/null || true
  fi
  [ -n "$(read_kv "$KIT_ENV" KIT_PORT)" ] || write_kv "$KIT_ENV" KIT_PORT "$KIT_DEFAULT_PORT"
  PORT="$(read_kv "$KIT_ENV" KIT_PORT)"
  BASE="http://127.0.0.1:$PORT"
}

port_open() { (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null; }
gateway_up() { curl -fsS -o /dev/null --max-time 3 "$BASE/api/ping" 2>/dev/null; }

# ---------- FreeLLMAPI gateway ----------
start_gateway() {
  STARTED_HERE=0
  if [ -f "$PIDFILE" ]; then
    local host pid
    host="$(awk '{print $1}' "$PIDFILE")"; pid="$(awk '{print $2}' "$PIDFILE")"
    if [ "$host" = "$HOSTNAME_SHORT" ] && kill -0 "$pid" 2>/dev/null && gateway_up; then
      step "Gateway already running ($BASE), reusing it"
      return 0
    fi
    if [ "$host" != "$HOSTNAME_SHORT" ]; then
      warn "The kit was last running on '$host' and was not shut down cleanly there."
      warn "If that computer still has it open, quit it there first: two computers must not use the same database at once."
      printf 'Continue on this computer? [y/N] '; read -r a
      case "$a" in y|Y|yes) ;; *) exit 1 ;; esac
    fi
    rm -f "$PIDFILE"
  fi
  if port_open "$PORT"; then
    die "port $PORT is already used by another program. Change KIT_PORT in models/freellmapi/kit.env (then re-import the Claude Desktop config) or close that program."
  fi

  step "Starting FreeLLMAPI gateway on $BASE"
  (
    cd "$RT/freellmapi/server" || exit 1
    export NODE_ENV=production HOST=127.0.0.1 PORT="$PORT" \
      ENCRYPTION_KEY="$(read_kv "$KIT_ENV" ENCRYPTION_KEY)" \
      FREEAPI_DB_PATH="$DB" CLIENT_DIST="$RT/freellmapi/client/dist" \
      FREEAPI_ENV_PATH="$DATA/run/no-dotenv" FREELLMAPI_INSTALL_METHOD=portable-kit
    exec "$RT/node/bin/node" dist/index.js
  ) >>"$LOG" 2>&1 &
  local pid=$!
  printf '%s %s %s\n' "$HOSTNAME_SHORT" "$pid" "$PORT" > "$PIDFILE"
  STARTED_HERE=1
  local i=0
  until gateway_up; do
    i=$((i+1))
    if ! kill -0 "$pid" 2>/dev/null || [ $i -gt 90 ]; then
      tail -25 "$LOG" >&2
      rm -f "$PIDFILE"
      die "the gateway did not start (full log: data/logs/freellmapi.log)"
    fi
    sleep 1
  done
  say "    gateway is up"
}

stop_gateway() {
  [ "${STARTED_HERE:-0}" = 1 ] || return 0
  if [ -f "$PIDFILE" ]; then
    local pid; pid="$(awk '{print $2}' "$PIDFILE")"
    kill "$pid" 2>/dev/null
    local i=0; while kill -0 "$pid" 2>/dev/null && [ $i -lt 15 ]; do sleep 1; i=$((i+1)); done
    kill -9 "$pid" 2>/dev/null
    rm -f "$PIDFILE"
  fi
  STARTED_HERE=0
  say "Gateway stopped."
}

# ---------- unified key ----------
key_works() {
  [ "$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 -H "Authorization: Bearer $1" "$BASE/v1/models")" = 200 ]
}

ensure_key() {
  KEY="$(read_kv "$KIT_ENV" UNIFIED_KEY)"
  if [ -n "$KEY" ] && key_works "$KEY"; then return 0; fi
  [ -n "$KEY" ] && warn "The saved FreeLLMAPI key is no longer accepted."
  step "One-time FreeLLMAPI setup in your browser"
  say "    1. Create the dashboard account (first visit only)."
  say "    2. Keys page: add API keys for the free providers you want (Groq, Gemini, ...)."
  say "    3. Copy your unified key (starts with 'freellmapi-') and paste it here."
  open_url "$BASE/"
  say "    Dashboard: $BASE/"
  while :; do
    printf 'Paste the FreeLLMAPI key (or press Enter to skip for now): '
    read -r KEY
    KEY="$(printf '%s' "$KEY" | tr -d '[:space:]')"
    [ -z "$KEY" ] && { warn "Skipped: Claude Code cannot use the gateway until you add the key (menu option 4)."; return 0; }
    if key_works "$KEY"; then
      write_kv "$KIT_ENV" UNIFIED_KEY "$KEY"; say "    key saved in models/freellmapi/kit.env"; return 0
    fi
    warn "That key was not accepted by the gateway. Try again."
  done
}

# ---------- Claude Desktop (your own app is never configured by the kit) ----------
write_desktop_config() {
  local f="$DATA/claude-desktop/freellmapi-gateway.json"
  [ -n "${KEY:-}" ] || { rm -f "$f"; return 0; }
  cat > "$f" <<EOF
{
  "inferenceProvider": "gateway",
  "inferenceGatewayBaseUrl": "$BASE",
  "inferenceGatewayApiKey": "$KEY",
  "inferenceGatewayAuthScheme": "bearer"
}
EOF
  chmod 600 "$f" 2>/dev/null || true
}

desktop_app() {  # prints how to start Claude Desktop on this machine, empty if none
  if [ "$OS" = mac ]; then
    for p in "/Applications/Claude.app" "$HOME/Applications/Claude.app" "$RT/Claude.app"; do
      [ -d "$p" ] && { printf '%s\n' "$p"; return; }
    done
  else
    command -v claude-desktop >/dev/null 2>&1 && { command -v claude-desktop; return; }
    [ -x "$RT/claude-desktop/claude-desktop" ] && printf '%s\n' "$RT/claude-desktop/claude-desktop"
  fi
}

show_desktop_help() {
  say ""
  say "${C_B}Use the gateway in your own Claude Desktop (optional, your choice)${C_0}"
  say "  Option 2 already opens a separate kit window that uses the gateway. Only do this if you"
  say "  want the gateway inside your normal Claude app. Claude Desktop has two modes: your normal"
  say "  Claude.ai sign-in, or a third-party gateway. Each mode keeps its own chat list; switching"
  say "  hides the other mode's chats but does not delete them, and you can switch back."
  say "  To add the gateway: Claude Desktop > Developer > Configure Third-Party Inference >"
  say "  Import configuration, and pick:"
  say "     $DATA/claude-desktop/freellmapi-gateway.json"
  say "  Or type the values in by hand:"
  say "     Inference provider: Gateway"
  say "     Gateway base URL:   $BASE        (no /v1 at the end)"
  say "     API key:            ${KEY:-<add your FreeLLMAPI key first: option 4>}"
  say "  Keep this kit window open while you use it: the gateway runs here."
  say ""
}

ensure_desktop() (
  [ -z "$(desktop_app)" ] || return 0
  step "Claude Desktop is missing. Installing it now."
  make_tmp
  trap 'clean_tmp' EXIT
  if [ "$OS" = mac ]; then
    install_desktop_mac "$HOME/Applications"
  else
    install_desktop_linux
  fi
)

install_desktop_mac() (
  local mount="$KIT_TMP/mount" apps="$1" stage="" dmg_arch=universal
  [ "$ARCH" != arm64 ] || dmg_arch=arm64
  # Stage on the Mac's filesystem so the bundle keeps its framework symlinks.
  trap '[ -z "$stage" ] || rm -rf "$stage"; hdiutil detach "$mount" -quiet 2>/dev/null || true' EXIT
  download "$CLAUDE_DESKTOP_DOWNLOAD/darwin/$dmg_arch/dmg/latest/redirect" "$KIT_TMP/Claude.dmg" ""
  mkdir "$mount" || return 1
  hdiutil attach "$KIT_TMP/Claude.dmg" -mountpoint "$mount" -readonly -nobrowse -quiet </dev/null || return 1
  mkdir -p "$apps" || return 1
  stage="$(mktemp -d "$apps/.claude-kit.XXXXXX")" || return 1
  ditto "$mount/Claude.app" "$stage/Claude.app" || return 1
  codesign --verify --deep --strict -R='anchor apple generic and certificate leaf[subject.OU] = "Q6L2SF6YDW" and identifier "com.anthropic.claudefordesktop"' \
    "$stage/Claude.app" || return 1
  [ -z "$(desktop_app)" ] || return 0
  mv -n "$stage/Claude.app" "$apps/" || return 1
  [ -x "$apps/Claude.app/Contents/MacOS/Claude" ] || return 1
  step "Claude Desktop is ready in $apps"
)

install_desktop_linux() {
  local darch=amd64
  [ "$ARCH" != arm64 ] || darch=arm64
  command -v apt-get >/dev/null || {
    warn "Claude Desktop setup requires Ubuntu or Debian with apt-get."
    return 1
  }
  local elevate=()
  if [ "$(id -u)" -ne 0 ]; then
    command -v sudo >/dev/null || { warn "sudo is required to install Claude Desktop."; return 1; }
    elevate=(sudo)
  fi

  download "$CLAUDE_DESKTOP_APT/dists/stable/main/binary-$darch/Packages" "$KIT_TMP/Packages" ""
  local info file sha
  info="$("$RT/python/bin/python3" - "$KIT_TMP/Packages" <<'PYCODE'
from pathlib import Path
import re
import sys

packages = []
for paragraph in Path(sys.argv[1]).read_text(encoding="utf-8").split("\n\n"):
    fields = dict(re.findall(r"^(\w[\w-]*): (.*)$", paragraph, re.M))
    filename, checksum = fields.get("Filename", ""), fields.get("SHA256", "")
    if fields.get("Package") == "claude-desktop" and filename.startswith("pool/"):
        if re.fullmatch(r"[0-9a-f]{64}", checksum):
            version = tuple(map(int, re.findall(r"\d+", fields["Version"])))
            packages.append((version, filename, checksum))
if packages:
    _, filename, checksum = max(packages)
    print(filename, checksum)
PYCODE
)" || return 1
  [ -n "$info" ] || { warn "Could not read the Claude Desktop package list."; return 1; }
  file="${info% *}"; sha="${info#* }"
  download "$CLAUDE_DESKTOP_APT/$file" "$KIT_TMP/claude-desktop.deb" "$sha"
  [ -z "$(desktop_app)" ] || return 0
  "${elevate[@]}" apt-get install -y --no-remove "$KIT_TMP/claude-desktop.deb" || return 1
  step "Claude Desktop is installed."
}

# The kit window: a second Claude Desktop instance with its own data folder on the drive
# (--user-data-dir). Its chats, projects and settings live in data/claude-desktop/<os>/,
# so they travel with the folder. Your own Claude app, its sign-in and its chats are separate.
KIT_PROFILE="$DATA/claude-desktop/$OS/Claude"

kit_window_running() {
  ps -axo command= 2>/dev/null | grep -F -- "--user-data-dir=$KIT_PROFILE" | grep -vqF grep
}

# Point the kit window at the gateway. Written before every start because the app re-seals
# the key with this computer's keychain, which another computer cannot read.
# The kit window runs your installed Claude app, so three settings keep it off shared state
# (same as on Windows):
#   isLocalDevMcpEnabled=false  do not register its browser-extension helper with your browsers
#   disableAutoUpdates=true     do not update your installed Claude app
#   desktopHome=no-vm           chat and Code only: no Cowork VM, so no ~7 GB download to the drive
write_kit_window_config() {
  local lib="$KIT_PROFILE-3p/configLibrary" idf="$DATA/claude-desktop/kit-window-id" id
  id="$(cat "$idf" 2>/dev/null)"
  if ! printf '%s' "$id" | grep -Eq '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'; then
    id="$("$RT/node/bin/node" -e 'console.log(require("crypto").randomUUID())')" || return 1
    printf '%s\n' "$id" > "$idf"
  fi
  mkdir -p "$KIT_PROFILE" "$lib" || return 1
  printf '{"appliedId":"%s","entries":[{"id":"%s","name":"FreeLLMAPI (portable kit)","provider":"gateway"}]}\n' \
    "$id" "$id" > "$lib/_meta.json" || return 1
  cat > "$lib/$id.json" <<EOF
{
  "inferenceProvider": "gateway",
  "inferenceGatewayBaseUrl": "$BASE",
  "inferenceGatewayApiKey": "$KEY",
  "inferenceGatewayAuthScheme": "bearer",
  "isLocalDevMcpEnabled": false,
  "disableAutoUpdates": true,
  "desktopHome": "no-vm"
}
EOF
  chmod 600 "$lib/$id.json" "$lib/_meta.json" 2>/dev/null || true
}

open_desktop() {
  local app
  [ -n "${KEY:-}" ] || { warn "Add your FreeLLMAPI key first (option 4)."; return 1; }
  ensure_desktop || { warn "Claude Desktop setup failed. See https://claude.com/download for manual installation."; return 1; }
  app="$(desktop_app)"
  [ -n "$app" ] || { warn "Claude Desktop could not be found after setup."; return 1; }
  # Never start a second copy on the same data folder: on macOS nothing stops it, and two
  # copies writing the same chats can damage them.
  if kit_window_running; then
    say "The kit's Claude window is already open. Switch to it (it uses the gateway models)."
    return 0
  fi
  write_kit_window_config || { warn "Could not write the kit window settings in $KIT_PROFILE-3p"; return 1; }
  step "Opening the kit's Claude window (gateway $BASE)"
  say "    Data folder: $KIT_PROFILE-3p"
  say "    Your own Claude app is not changed and keeps its own chats."
  if [ "$OS" = mac ]; then
    open -n -a "$app" --args --user-data-dir="$KIT_PROFILE"
  else
    case "$app" in
      "$RT"/*) (env -u ANTHROPIC_BASE_URL -u ANTHROPIC_AUTH_TOKEN "$app" --no-sandbox --user-data-dir="$KIT_PROFILE" >>"$DATA/logs/claude-desktop.log" 2>&1 &) ;;
      *)       (env -u ANTHROPIC_BASE_URL -u ANTHROPIC_AUTH_TOKEN "$app" --user-data-dir="$KIT_PROFILE" >>"$DATA/logs/claude-desktop.log" 2>&1 &) ;;
    esac
  fi
}

# ---------- Claude Code terminal (isolated from your own ~/.claude) ----------
kit_terminal() {
  [ -n "${KEY:-}" ] || { warn "Add your FreeLLMAPI key first (option 4)."; return; }
  local rc="$DATA/run/kit-shell.rc"
  cat > "$rc" <<EOF
[ -f /etc/bashrc ] && . /etc/bashrc
export PATH="$RT/bin:\$PATH"
export ANTHROPIC_BASE_URL="$BASE"
export ANTHROPIC_AUTH_TOKEN="$KEY"
export CLAUDE_CONFIG_DIR="$DATA/claude-config"
export CLAUDE_CODE_AUTO_MODE_SERVER=0
export DISABLE_AUTOUPDATER=1
export npm_config_cache="$DATA/npm-cache"
export PIP_CACHE_DIR="$DATA/pip-cache"
export PS1="(claude-kit) \\W \\$ "
cd "$WORK"
echo
echo "Claude Code terminal: type 'claude' to start. 'exit' returns to the kit menu."
echo "Uses the FreeLLMAPI gateway and the kit's own settings (data/claude-config), not ~/.claude."
EOF
  chmod 600 "$rc" 2>/dev/null || true
  BASH_SILENCE_DEPRECATION_WARNING=1 bash --rcfile "$rc" -i
  rm -f "$rc"
}

change_key() {
  write_kv "$KIT_ENV" UNIFIED_KEY ""
  ensure_key
  write_desktop_config
}

# ---------- main ----------
# macOS writes hidden "._name" metadata files on exFAT drives; they would show up as clutter
# on Windows and Linux. Remove them from the top levels on the way out.
tidy_mac_files() {
  [ "$OS" = mac ] && find "$KIT_ROOT" -maxdepth 3 -name '._*' -type f -delete 2>/dev/null
  return 0
}

init_settings
trap 'stop_gateway; tidy_mac_files; exit 130' INT TERM HUP
trap 'stop_gateway; tidy_mac_files' EXIT
ensure_desktop || warn "Claude Desktop setup failed. Use option 2 to retry."
start_gateway
ensure_key
write_desktop_config

while :; do
  say ""
  say "${C_B}Claude Code portable kit${C_0}  ($PLAT, gateway $BASE)"
  say "  [1] Open the FreeLLMAPI dashboard (providers, keys, models)"
  say "  [2] Open the kit's Claude Desktop window (uses the gateway; chats stay in the kit)"
  say "  [3] Claude Code terminal (uses the gateway)"
  say "  [4] Set or change the FreeLLMAPI key"
  say "  [5] How to use the gateway in your own Claude Desktop instead"
  say "  [q] Stop the gateway and quit"
  printf 'Choice: '
  read -r choice || break
  case "$choice" in
    1) open_url "$BASE/"; say "Dashboard: $BASE/" ;;
    2) open_desktop ;;
    3) kit_terminal ;;
    4) change_key ;;
    5) show_desktop_help ;;
    q|Q) break ;;
  esac
done
