# shellcheck shell=bash
# One-time setup of runtime/<os-arch>/ for macOS and Linux. Sourced by kit-unix.sh.
# Each component writes its own marker (.done-<name>), so an interrupted setup resumes
# where it stopped. runtime/<os-arch>/.ready is written only when everything worked.

setup_runtime() {
  [ -f "$RT/.ready" ] && return 0
  step "First run on this system ($PLAT): setting up runtime/$PLAT (one time only)"
  say "    Only the files for $PLAT are downloaded. Other systems set themselves up when you run the kit there."
  need_tool curl "Install curl with your package manager and run again."
  need_tool tar  "Install tar and run again."
  mkdir -p "$RT"
  make_tmp
  trap 'clean_tmp' EXIT

  setup_python
  setup_node
  build_shims
  setup_git
  setup_freellmapi
  setup_claude_code
  write_wrappers

  date -u +%Y-%m-%dT%H:%M:%SZ > "$RT/.ready"
  clean_tmp
  trap - EXIT
  step "Setup for $PLAT finished."
}

done_mark() { [ -f "$RT/.done-$1" ]; }
mark_done() { date -u +%Y-%m-%dT%H:%M:%SZ > "$RT/.done-$1"; }

# ---------- Python ----------
setup_python() {
  done_mark python && return 0
  step "Python $PY_VERSION"
  local triple
  case "$PLAT" in
    mac-arm64)   triple=aarch64-apple-darwin ;;
    mac-x64)     triple=x86_64-apple-darwin ;;
    linux-x64)   triple=x86_64-unknown-linux-gnu ;;
    linux-arm64) triple=aarch64-unknown-linux-gnu ;;
  esac
  local var="PY_SHA256_${triple//-/_}"
  local file="cpython-$PY_VERSION+$PY_TAG-$triple-install_only.tar.gz"
  local url="https://github.com/astral-sh/python-build-standalone/releases/download/$PY_TAG/${file//+/%2B}"
  download "$url" "$KIT_TMP/$file" "${!var}"
  mkdir -p "$KIT_TMP/py" && tar -xzf "$KIT_TMP/$file" -C "$KIT_TMP/py" || die "could not unpack Python"
  copy_tree "$KIT_TMP/py/python" "$RT/python"
  "$RT/python/bin/python3" -c 'import sys, ssl, sqlite3; print("    python", sys.version.split()[0], "ok")' \
    || die "Python does not run from this drive. On Linux, check the drive is not mounted with 'noexec'."
  mark_done python
}

# ---------- Node.js ----------
setup_node() {
  done_mark node && return 0
  step "Node.js $NODE_VERSION"
  local nplat
  case "$PLAT" in
    mac-arm64) nplat=darwin-arm64 ;;  mac-x64) nplat=darwin-x64 ;;
    linux-x64) nplat=linux-x64 ;;     linux-arm64) nplat=linux-arm64 ;;
  esac
  local var="NODE_SHA256_${nplat//-/_}"
  local file="node-v$NODE_VERSION-$nplat.tar.gz"
  download "https://nodejs.org/dist/v$NODE_VERSION/$file" "$KIT_TMP/$file" "${!var}"
  tar -xzf "$KIT_TMP/$file" -C "$KIT_TMP" || die "could not unpack Node.js"
  copy_tree "$KIT_TMP/node-v$NODE_VERSION-$nplat" "$RT/node"
  "$RT/node/bin/node" -e 'console.log("    node", process.version, "ok")' || die "Node.js does not run from this drive"
  mark_done node
}

# npm/npx are symlinks in the Node download; on the kit drive they are plain copies that
# cannot find their own files. These shims (in host temp, where links work) call them correctly.
build_shims() {
  local s="$KIT_TMP/shim"
  mkdir -p "$s"
  ln -sf "$RT/node/bin/node" "$s/node"
  printf '#!/bin/sh\nexec "%s" "%s" "$@"\n' "$RT/node/bin/node" "$RT/node/lib/node_modules/npm/bin/npm-cli.js" > "$s/npm"
  printf '#!/bin/sh\nexec "%s" "%s" "$@"\n' "$RT/node/bin/node" "$RT/node/lib/node_modules/npm/bin/npx-cli.js" > "$s/npx"
  ln -sf "$RT/python/bin/python3" "$s/python3"
  ln -sf "$RT/python/bin/python3" "$s/python"
  chmod +x "$s/npm" "$s/npx"
  export PATH="$s:$PATH"
}

# ---------- Git (conda-forge build via micromamba) ----------
setup_git() {
  done_mark git && return 0
  step "Git ($GIT_CONDA_SPEC)"
  local mplat
  case "$PLAT" in
    mac-arm64) mplat=osx-arm64 ;;  mac-x64) mplat=osx-64 ;;
    linux-x64) mplat=linux-64 ;;   linux-arm64) mplat=linux-aarch64 ;;
  esac
  local var="MAMBA_SHA256_${mplat//-/_}"
  download "https://github.com/mamba-org/micromamba-releases/releases/download/$MAMBA_VERSION/micromamba-$mplat" \
    "$KIT_TMP/micromamba" "${!var}"
  chmod +x "$KIT_TMP/micromamba"
  local env="$KIT_TMP/gitenv"
  say "    resolving git and its libraries (conda-forge) ..."
  "$KIT_TMP/micromamba" create -y -q -r "$KIT_TMP/mroot" -p "$env" -c conda-forge --override-channels "$GIT_CONDA_SPEC" >/dev/null \
    || die "could not install git with micromamba"

  # Shrink it: ~150 entries in libexec/git-core are links to the git binary (git runs those
  # commands internally), and copying them as files would add ~500 MB. Docs and perl go too.
  local gi f t
  gi="$(ls -i "$env/bin/git" | awk '{print $1}')"
  for f in "$env"/libexec/git-core/*; do
    if [ -L "$f" ]; then
      t="$(readlink "$f")"; [ "$(basename "$t")" = git ] && rm -f "$f"
    elif [ "$(ls -i "$f" | awk '{print $1}')" = "$gi" ] && [ "$(basename "$f")" != git ]; then
      rm -f "$f"
    fi
  done
  rm -rf "$env/share/doc" "$env/share/man" "$env/man" "$env/share/locale" "$env/share/info" \
         "$env/share/gitweb" "$env/include" "$env/lib/perl5" "$env/share/perl5" "$env"/bin/perl* 2>/dev/null
  copy_tree "$env" "$RT/git"
  GIT_EXEC_PATH="$RT/git/libexec/git-core" "$RT/git/bin/git" --version >/dev/null || die "git does not run from this drive"
  mark_done git
}

# ---------- FreeLLMAPI server ----------
setup_freellmapi() {
  done_mark freellmapi && return 0
  step "FreeLLMAPI $FREELLMAPI_TAG (built for $PLAT; takes a few minutes)"
  local tgz="$KIT_TMP/freellmapi.tar.gz"
  download "https://codeload.github.com/tashfeenahmed/freellmapi/tar.gz/refs/tags/$FREELLMAPI_TAG" "$tgz" "$FREELLMAPI_SHA256"
  mkdir -p "$KIT_TMP/fl" && tar -xzf "$tgz" -C "$KIT_TMP/fl" || die "could not unpack FreeLLMAPI"
  local src; src="$(ls -d "$KIT_TMP"/fl/freellmapi-*)"
  (
    cd "$src" || exit 1
    say "    installing build dependencies ..."
    npm ci --no-audit --no-fund --loglevel=error >"$KIT_TMP/fl-ci.log" 2>&1 || { tail -20 "$KIT_TMP/fl-ci.log"; exit 1; }
    say "    building server and dashboard ..."
    npm run build:server >"$KIT_TMP/fl-build.log" 2>&1 && npm run build -w client >>"$KIT_TMP/fl-build.log" 2>&1 \
      || { tail -20 "$KIT_TMP/fl-build.log"; exit 1; }
  ) || die "FreeLLMAPI build failed (log above)"

  # Keep only what runs: compiled server, built dashboard, production dependencies.
  local d="$KIT_TMP/fl-deploy"
  mkdir -p "$d/server" "$d/client"
  cp -R "$src/server/dist" "$d/server/dist"
  cp -R "$src/client/dist" "$d/client/dist"
  cp "$src/package-lock.json" "$d/server/package-lock.json"
  node -e '
    const fs = require("fs");
    const p = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
    delete p.dependencies["@freellmapi/shared"];   // type-only at build time
    delete p.devDependencies; p.scripts = {};
    fs.writeFileSync(process.argv[2], JSON.stringify(p, null, 2));
  ' "$src/server/package.json" "$d/server/package.json" || die "could not prepare the FreeLLMAPI package"
  (cd "$d/server" && npm install --omit=dev --no-audit --no-fund --loglevel=error >"$KIT_TMP/fl-prod.log" 2>&1) \
    || { tail -20 "$KIT_TMP/fl-prod.log"; die "installing FreeLLMAPI runtime dependencies failed"; }
  printf '%s\n' "$FREELLMAPI_TAG" > "$d/VERSION"
  copy_tree "$d" "$RT/freellmapi"
  mark_done freellmapi
}

# ---------- Claude Code CLI ----------
setup_claude_code() {
  done_mark claude-code && return 0
  step "Claude Code $CLAUDE_CODE_VERSION"
  local p="$KIT_TMP/cc"
  mkdir -p "$p"
  (cd "$p" && npm install --prefix "$p" --no-save --no-audit --no-fund --loglevel=error \
      "@anthropic-ai/claude-code@$CLAUDE_CODE_VERSION" >"$KIT_TMP/cc.log" 2>&1) \
    || { tail -20 "$KIT_TMP/cc.log"; die "installing Claude Code failed"; }
  # The ~300 MB program is installed three times (platform package, bin/claude.exe, .bin link).
  # Only bin/claude.exe is used; drop the other copies.
  [ -f "$p/node_modules/@anthropic-ai/claude-code/bin/claude.exe" ] || die "Claude Code installed, but its program file is missing"
  rm -rf "$p/node_modules/.bin" "$p"/node_modules/@anthropic-ai/claude-code-*
  copy_tree "$p/node_modules" "$RT/claude-code/node_modules"
  local exe="$RT/claude-code/node_modules/@anthropic-ai/claude-code/bin/claude.exe"
  [ -f "$exe" ] || die "Claude Code installed, but its program file is missing"
  CLAUDE_CONFIG_DIR="$KIT_TMP/cc-config" DISABLE_AUTOUPDATER=1 "$exe" --version >/dev/null 2>&1 \
    || die "Claude Code does not run from this drive"
  mark_done claude-code
}

# ---------- small launchers in runtime/<os-arch>/bin ----------
# They locate everything relative to themselves, so the kit can move to any drive or path.
write_wrappers() {
  local b="$RT/bin"
  mkdir -p "$b"
  local head='#!/bin/sh
D="$(cd "$(dirname "$0")/.." && pwd -P)"'
  printf '%s\nexec "$D/node/bin/node" "$@"\n' "$head" > "$b/node"
  printf '%s\nexec "$D/node/bin/node" "$D/node/lib/node_modules/npm/bin/npm-cli.js" "$@"\n' "$head" > "$b/npm"
  printf '%s\nexec "$D/node/bin/node" "$D/node/lib/node_modules/npm/bin/npx-cli.js" "$@"\n' "$head" > "$b/npx"
  printf '%s\nexec "$D/python/bin/python3" "$@"\n' "$head" > "$b/python3"
  printf '%s\nexec "$D/python/bin/python3" "$@"\n' "$head" > "$b/python"
  printf '%s\nexec "$D/python/bin/python3" -m pip "$@"\n' "$head" > "$b/pip"
  printf '%s\nexec "$D/python/bin/python3" -m pip "$@"\n' "$head" > "$b/pip3"
  cat > "$b/git" <<'EOF'
#!/bin/sh
D="$(cd "$(dirname "$0")/.." && pwd -P)"
export GIT_EXEC_PATH="$D/git/libexec/git-core"
export GIT_TEMPLATE_DIR="$D/git/share/git-core/templates"
[ -f "$D/git/ssl/cacert.pem" ] && export GIT_SSL_CAINFO="$D/git/ssl/cacert.pem"
exec "$D/git/bin/git" "$@"
EOF
  printf '%s\nexport DISABLE_AUTOUPDATER=1\nexec "$D/claude-code/node_modules/@anthropic-ai/claude-code/bin/claude.exe" "$@"\n' "$head" > "$b/claude"
  chmod +x "$b"/* 2>/dev/null || true
}
