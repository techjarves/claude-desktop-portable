# shellcheck shell=bash
# Shared helpers for the macOS and Linux launchers. Sourced, never run directly.
# Written for bash 3.2 (the bash that ships with macOS): no associative arrays, no ${x,,}.

set -u

# ---------- messages ----------
if [ -t 1 ]; then
  C_B=$'\033[1m'; C_G=$'\033[32m'; C_Y=$'\033[33m'; C_R=$'\033[31m'; C_0=$'\033[0m'
else
  C_B=""; C_G=""; C_Y=""; C_R=""; C_0=""
fi
say()  { printf '%s\n' "$*"; }
step() { printf '%s==>%s %s\n' "$C_B$C_G" "$C_0" "$*"; }
warn() { printf '%s!!%s  %s\n' "$C_B$C_Y" "$C_0" "$*" >&2; }
die()  { printf '%sERROR:%s %s\n' "$C_B$C_R" "$C_0" "$*" >&2; exit 1; }

# ---------- where am I, what am I running on ----------
kit_init() {
  # $1 = kit root (folder holding windows.bat / linux.sh / mac.sh)
  KIT_ROOT="$(cd "$1" && pwd -P)" || die "cannot open the kit folder"
  SCRIPTS="$KIT_ROOT/scripts"
  MODELS="$KIT_ROOT/models"
  DATA="$KIT_ROOT/data"
  WORK="$KIT_ROOT/workspace"

  case "$(uname -s)" in
    Darwin) OS=mac ;;
    Linux)  OS=linux ;;
    *) die "unsupported system: $(uname -s)" ;;
  esac

  local m; m="$(uname -m)"
  # An Apple Silicon Mac running this shell under Rosetta reports x86_64: use the native arm64 build.
  if [ "$OS" = mac ] && [ "$(sysctl -in sysctl.proc_translated 2>/dev/null)" = 1 ]; then m=arm64; fi
  case "$m" in
    x86_64|amd64)  ARCH=x64 ;;
    arm64|aarch64) ARCH=arm64 ;;
    *) die "unsupported CPU: $m" ;;
  esac
  if [ "$OS" = linux ] && ldd --version 2>&1 | grep -qi musl; then
    die "this Linux uses musl libc (e.g. Alpine). The kit supports glibc distributions (Ubuntu, Debian, Fedora, ...)."
  fi

  PLAT="$OS-$ARCH"
  RT="$KIT_ROOT/runtime/$PLAT"
  HOSTNAME_SHORT="$(hostname 2>/dev/null | cut -d. -f1)"
  load_versions
}

load_versions() {
  local k v
  while IFS='=' read -r k v || [ -n "$k" ]; do
    case "$k" in ''|\#*) continue ;; esac
    v="${v%$'\r'}"   # tolerate a CRLF file edited on Windows
    printf -v "$k" '%s' "$v"
  done < "$SCRIPTS/versions.env"
}

# Read KEY=VALUE files written by the kit (models/freellmapi/kit.env).
read_kv() {   # $1 file  $2 key  -> prints value
  [ -f "$1" ] || return 0
  sed -n "s/^$2=//p" "$1" | tr -d '\r' | tail -n 1
}
write_kv() {  # $1 file  $2 key  $3 value  (replaces or appends)
  local f="$1" k="$2" v="$3" tmp="$1.tmp.$$"
  touch "$f"
  { grep -v "^$k=" "$f" | tr -d '\r'; printf '%s=%s\n' "$k" "$v"; } > "$tmp" && mv -f "$tmp" "$f"
}

# ---------- checks ----------
check_folder() {
  local probe="$KIT_ROOT/.kit-write-test.$$"
  if ! ( : > "$probe" ) 2>/dev/null; then
    die "the kit folder is read-only here ($KIT_ROOT). On a Mac, NTFS drives are read-only: format the drive as exFAT."
  fi
  rm -f "$probe"
  local fs=""
  if [ "$OS" = mac ]; then
    fs="$(diskutil info "$KIT_ROOT" 2>/dev/null | sed -n 's/^ *Type (Bundle): *//p')"
  else
    fs="$(stat -f -c %T "$KIT_ROOT" 2>/dev/null)"
  fi
  case "$fs" in
    msdos|vfat|fat|fat32|msdosfs) warn "This drive is FAT32: files over 4 GB fail and it is slow. exFAT is recommended." ;;
  esac
  case "$KIT_ROOT" in
    *\ *) : ;;  # spaces are fine; every path below is quoted
  esac
}

need_tool() { command -v "$1" >/dev/null 2>&1 || die "'$1' is required but not installed on this computer. $2"; }

# ---------- downloads ----------
sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | awk '{print $1}'
  else shasum -a 256 "$1" | awk '{print $1}'; fi
}

download() {  # $1 url  $2 destination file  $3 expected sha256 (empty = skip check)
  local url="$1" out="$2" want="${3:-}"
  if [ -f "$out" ] && [ -n "$want" ] && [ "$(sha256_of "$out")" = "$want" ]; then return 0; fi
  say "    downloading $(basename "$out") ..."
  curl -fL --retry 3 --retry-delay 2 --connect-timeout 20 -sS -o "$out.part" "$url" \
    || die "download failed: $url (check the internet connection and run again)"
  if [ -n "$want" ]; then
    local got; got="$(sha256_of "$out.part")"
    if [ "$got" != "$want" ]; then
      rm -f "$out.part"
      die "checksum mismatch for $(basename "$out"): expected $want, got $got"
    fi
  fi
  mv -f "$out.part" "$out"
}

# ---------- copying onto the kit drive ----------
# exFAT (and FAT) cannot store symlinks, so every tree is assembled on the host disk first
# and then copied with links replaced by the files they point to.
copy_tree() {  # $1 source dir (host temp)  $2 destination dir (inside the kit)
  local src="$1" dst="$2"
  # Dangling links cannot be dereferenced; drop them first.
  find "$src" -type l ! -exec test -e {} \; -exec rm -f {} \; 2>/dev/null
  rm -rf "$dst.partial"
  mkdir -p "$(dirname "$dst")"
  if [ "$OS" = mac ]; then
    cp -RLX "$src" "$dst.partial" || die "copy to the kit failed (is the drive full?)"
    # Finder metadata files that exFAT creates are useless here.
    find "$dst.partial" -name '._*' -type f -delete 2>/dev/null
  else
    cp -RL "$src" "$dst.partial" || die "copy to the kit failed (is the drive full?)"
  fi
  rm -rf "$dst"
  mv "$dst.partial" "$dst"
}

make_tmp() {
  KIT_TMP="$(mktemp -d "${TMPDIR:-/tmp}/claude-kit.XXXXXX")" || die "cannot create a temp folder"
  # Keep npm and pip caches off the user's home folder.
  export npm_config_cache="$KIT_TMP/npm-cache"
  export npm_config_update_notifier=false npm_config_fund=false npm_config_audit=false
  export PIP_CACHE_DIR="$KIT_TMP/pip-cache"
}
clean_tmp() { [ -n "${KIT_TMP:-}" ] && rm -rf "$KIT_TMP"; KIT_TMP=""; }

open_url() {
  [ "${KIT_NO_BROWSER:-0}" = 1 ] && return 0   # for unattended test runs
  if [ "$OS" = mac ]; then open "$1" >/dev/null 2>&1
  else (xdg-open "$1" >/dev/null 2>&1 &) ; fi
}
