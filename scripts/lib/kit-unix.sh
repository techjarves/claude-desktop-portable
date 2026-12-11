#!/usr/bin/env bash
# Main program for mac.sh and linux.sh.  Usage: kit-unix.sh <mac|linux> <kit-root>
#
# Never touches your installed Claude app: it writes nothing into Claude Desktop's folders,
# settings or policies, and never starts it with gateway environment variables. Everything
# the kit creates stays inside the kit folder, except temporary build files in the system temp folder.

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

# ---------- Claude Desktop (optional; the kit never configures it for you) ----------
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
  say "${C_B}Use the gateway in Claude Desktop (optional, your choice)${C_0}"
  say "  The kit does not change your Claude app. Claude Desktop has two modes: your normal"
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

open_desktop() {
  local app; app="$(desktop_app)"
  if [ -n "$app" ]; then
    step "Opening Claude Desktop ($app)"
    # Started without any gateway variables, exactly as if you had clicked its icon.
    if [ "$OS" = mac ]; then open "$app"
    else
      case "$app" in
        "$RT"/*) (env -u ANTHROPIC_BASE_URL -u ANTHROPIC_AUTH_TOKEN "$app" --no-sandbox >>"$DATA/logs/claude-desktop.log" 2>&1 &) ;;
        *)       (env -u ANTHROPIC_BASE_URL -u ANTHROPIC_AUTH_TOKEN "$app" >/dev/null 2>&1 &) ;;
      esac
    fi
    return
  fi
  say "Claude Desktop is not installed on this computer."
  if [ "$OS" = mac ]; then
    say "  Install it from https://claude.com/download (one time per Mac), or put Claude.app in"
    say "  runtime/$PLAT/ to run it straight from the drive."
    open_url "https://claude.com/download"
  else
    say "  [1] Show the official install commands (needs sudo, Ubuntu 22.04+ / Debian 12+)"
    say "  [2] Unpack it into the kit, no install (runtime/$PLAT/claude-desktop, about 600 MB)"
    printf 'Choice [1/2, Enter = cancel]: '; read -r c
    case "$c" in
      1) say "  sudo curl -fsSLo /usr/share/keyrings/claude-desktop-archive-keyring.asc https://downloads.claude.ai/claude-desktop/key.asc"
         say "  echo \"deb [arch=amd64,arm64 signed-by=/usr/share/keyrings/claude-desktop-archive-keyring.asc] $CLAUDE_DESKTOP_APT stable main\" | sudo tee /etc/apt/sources.list.d/claude-desktop.list"
         say "  sudo apt update && sudo apt install claude-desktop" ;;
      2) unpack_desktop_linux && open_desktop ;;
    esac
  fi
}

unpack_desktop_linux() {
  local darch; [ "$ARCH" = x64 ] && darch=amd64 || darch=arm64
  make_tmp
  step "Fetching Claude Desktop for Linux ($darch) from Anthropic's apt repository"
  download "$CLAUDE_DESKTOP_APT/dists/stable/main/binary-$darch/Packages" "$KIT_TMP/Packages" ""
  # Newest version listed: its file name and SHA-256 (checked below).
  local info; info="$("$RT/python/bin/python3" - "$KIT_TMP/Packages" <<'PY'
import sys, re
blocks = open(sys.argv[1], encoding="utf-8").read().split("\n\n")
best = None
for b in blocks:
    f = dict(re.findall(r"^(\w[\w-]*): (.*)$", b, re.M))
    if f.get("Package") != "claude-desktop": continue
    v = tuple(int(x) for x in re.findall(r"\d+", f.get("Version", "0")))
    if best is None or v > best[0]: best = (v, f["Filename"], f["SHA256"])
if best: print(best[1], best[2])
PY
)"
  [ -n "$info" ] || { clean_tmp; warn "could not read the Claude Desktop package list"; return 1; }
  local file sha; file="${info% *}"; sha="${info#* }"
  download "$CLAUDE_DESKTOP_APT/$file" "$KIT_TMP/claude-desktop.deb" "$sha"
  say "    unpacking ..."
  "$RT/python/bin/python3" - "$KIT_TMP/claude-desktop.deb" "$KIT_TMP/cd" <<'PY' || { clean_tmp; warn "unpacking failed"; return 1; }
import sys, io, tarfile
deb, out = sys.argv[1], sys.argv[2]
data = open(deb, "rb").read()
assert data[:8] == b"!<arch>\n"
pos = 8
while pos < len(data):
    name = data[pos:pos+16].decode().strip().rstrip("/")
    size = int(data[pos+48:pos+58].decode().strip())
    body = data[pos+60:pos+60+size]
    pos += 60 + size + (size % 2)
    if name.startswith("data.tar"):
        with tarfile.open(fileobj=io.BytesIO(body)) as t:
            members = [m for m in t.getmembers() if m.name.lstrip("./").startswith("usr/lib/claude-desktop/")]
            t.extractall(out, members=members, filter="tar")
        break
PY
  copy_tree "$KIT_TMP/cd/usr/lib/claude-desktop" "$RT/claude-desktop"
  chmod +x "$RT/claude-desktop/claude-desktop" 2>/dev/null || true
  clean_tmp
  say "    Claude Desktop unpacked into runtime/$PLAT/claude-desktop"
  say "    (runs with --no-sandbox, because a USB drive cannot hold the setuid sandbox helper)"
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
start_gateway
ensure_key
write_desktop_config

while :; do
  say ""
  say "${C_B}Claude Code portable kit${C_0}  ($PLAT, gateway $BASE)"
  say "  [1] Open the FreeLLMAPI dashboard (providers, keys, models)"
  say "  [2] Open Claude Desktop"
  say "  [3] Claude Code terminal (uses the gateway)"
  say "  [4] Set or change the FreeLLMAPI key"
  say "  [5] How to use the gateway in Claude Desktop"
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
