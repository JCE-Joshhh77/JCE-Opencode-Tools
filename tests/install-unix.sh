#!/usr/bin/env bash
# Offline installer probes; no real config, package installs, or process cleanup.
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
sandbox=$(mktemp -d)
sandbox=$(cd "$sandbox" && pwd -P)
trap 'status=$?; if [ "$status" -ne 0 ] && [ -f "$sandbox/log" ]; then cat "$sandbox/log" >&2; fi; rm -rf "$sandbox"; exit "$status"' EXIT
installer="$sandbox/install.sh"
cp "$root/install.sh" "$installer"
export HOME="$sandbox/home" XDG_CONFIG_HOME="$sandbox/xdg" TMPDIR="$sandbox/tmp"
export PATH="$sandbox/bin:/usr/bin:/bin" OPENCODE_JCE_SKIP_PROCESS_CLEANUP=1
export OPENCODE_JCE_INSTALL_SOURCE_DIR="$sandbox/checkout with spaces"
config="$XDG_CONFIG_HOME/opencode"
shim="$HOME/.bun/bin/opencode-jce"
checkout="$OPENCODE_JCE_INSTALL_SOURCE_DIR"
mkdir -p "$TMPDIR" "$sandbox/bin" "$checkout"/{config,scripts,src,schemas} "$config/cli" "$(dirname "$shim")" "$HOME/.config/opencode"
touch "$checkout"/{package.json,tsconfig.json,scripts/merge-config.ts,src/index.ts}
printf 'src/index.ts\r\n' > "$checkout/config/cli-payload.txt"
printf 'original config\n' > "$config/opencode.json"
printf 'original payload\n' > "$config/cli/original"
printf 'original shim\n' > "$shim"
touch "$shim.bunx"
printf 'untouched home config\n' > "$HOME/.config/opencode/opencode.json"

cat > "$sandbox/bin/uname" <<'EOF'
#!/bin/sh
case "$1" in -s) echo "${TEST_OS:-Linux}" ;; -m) echo x86_64 ;; *) exit 1 ;; esac
EOF
cat > "$sandbox/bin/opencode" <<'EOF'
#!/bin/sh
[ "$1" = --version ] || exit 1
echo "${TEST_VERSION:-1.14.48}"
EOF
cat > "$sandbox/bin/bun" <<'EOF'
#!/bin/sh
case "$1 $2" in
  '--version ') echo 1.3.14 ;;
  'install --ignore-scripts')
    [ "$TEST_PHASE" != deps-fail ] || exit 10
    mkdir node_modules ;;
  'run '*'/merge-config.ts')
    [ -d "$4/cli/node_modules" ] || exit 11
    printf '%s\n' "$OPENCODE_JCE_OPENCODE_MAJOR" > "$4/opencode.json"
    [ "$TEST_PHASE" != merge-fail ] || exit 12 ;;
  'run '*'/index.ts')
    case "$3" in
      --version)
        case "$2" in
          *.install.*) ;;
          *) [ "$TEST_PHASE" != activation-fail ] || exit 13 ;;
        esac
        echo 3.10.2 ;;
      factory) exit 14 ;;
      *) exit 15 ;;
    esac ;;
  *) exit 16 ;;
esac
EOF
cat > "$sandbox/bin/npm" <<'EOF'
#!/bin/sh
[ "$1 $2" = 'cache add' ] || exit 1
case "$3" in *server-memory) exit 1 ;; esac
EOF
cat > "$sandbox/bin/git" <<'EOF'
#!/bin/sh
echo 'Unexpected Git invocation' >&2
exit 1
EOF
cat > "$sandbox/bin/mv" <<'EOF'
#!/bin/sh
case "${TEST_PHASE:-ok}:$1:$2" in move-fail:*/opencode/cli:*.backup.*/cli) exit 17 ;; esac
exec /bin/mv "$@"
EOF
chmod +x "$sandbox/bin/"*

run() {
    if bash "$installer" </dev/null >"$sandbox/log" 2>&1; then
        result=0
    else
        result=$?
    fi
}

preserved() {
    [ "$(cat "$config/opencode.json")" = 'original config' ]
    [ "$(cat "$config/cli/original")" = 'original payload' ]
    [ "$(cat "$shim")" = 'original shim' ]
    [ -e "$shim.bunx" ]
    [ -z "$(ls -A "$TMPDIR")" ]
    [ -f "$checkout/src/index.ts" ]
}

TEST_PHASE=ok OPENCODE_JCE_OPENCODE_MAJOR=2 run
[ "$result" -ne 0 ]
grep -q 'requested OpenCode V2' "$sandbox/log"
preserved

TEST_VERSION=3.0.0 TEST_PHASE=ok OPENCODE_JCE_OPENCODE_MAJOR= run
[ "$result" -ne 0 ]
grep -q 'No matching OpenCode executable' "$sandbox/log"
preserved

TEST_PHASE=ok OPENCODE_JCE_OPENCODE_MAJOR=1 OPENCODE_JCE_INSTALL_SOURCE_DIR= run
[ "$result" -ne 0 ]
grep -q 'OPENCODE_JCE_INSTALL_SOURCE_DIR is empty' "$sandbox/log"
preserved

TEST_PHASE=deps-fail OPENCODE_JCE_OPENCODE_MAJOR=1 run
[ "$result" -ne 0 ]
grep -q 'bun install --ignore-scripts failed' "$sandbox/log"
preserved

TEST_PHASE=move-fail OPENCODE_JCE_OPENCODE_MAJOR=1 run
[ "$result" -ne 0 ]
preserved

TEST_PHASE=merge-fail OPENCODE_JCE_OPENCODE_MAJOR=1 run
[ "$result" -ne 0 ]
grep -q 'no manual fallback' "$sandbox/log"
preserved

TEST_PHASE=activation-fail OPENCODE_JCE_OPENCODE_MAJOR=1 run
[ "$result" -ne 0 ]
grep -q 'Activated JCE CLI could not start' "$sandbox/log"
preserved

# macOS Git stub exists but fails to run, as before CLT installation.
TEST_OS=Darwin TEST_PHASE=ok OPENCODE_JCE_OPENCODE_MAJOR=1 \
    bash -c 'source "$1"; OS=macos; PKG_MGR=none; install_git' _ "$installer" >"$sandbox/log" 2>&1 && exit 1
grep -q 'xcode-select --install' "$sandbox/log"
preserved

cp "$sandbox/bin/opencode" "$sandbox/bin/opencode2"
mv "$sandbox/bin/opencode" "$sandbox/opencode"
TEST_PHASE=ok OPENCODE_JCE_OPENCODE_MAJOR=1 run
[ "$result" -ne 0 ]
preserved

TEST_VERSION=2.5.1 TEST_PHASE=ok OPENCODE_JCE_OPENCODE_MAJOR=2 run
[ "$result" -eq 0 ] || { cat "$sandbox/log"; exit 1; }
[ "$(cat "$config/opencode.json")" = 2 ]
[ ! -e "$config/cli/original" ] && [ -d "$config/cli/node_modules" ]
grep -q 'original payload' "$config".backup.*/cli/original
[ "$(TEST_PHASE=ok "$shim" --version)" = 3.10.2 ] && [ -e "$shim.bunx" ]
[ "$(cat "$HOME/.config/opencode/opencode.json")" = 'untouched home config' ]
[ -f "$checkout/src/index.ts" ] && [ ! -e "$checkout/node_modules" ]
[ -z "$(ls -A "$TMPDIR")" ]
grep -q 'Start OpenCode with: opencode2' "$sandbox/log"
grep -q '1 MCP package(s) could not be cached' "$sandbox/log"
grep -q 'server startup and connections were not checked' "$sandbox/log"

# Fresh install failure removes partial config, not just the staged payload.
mv "$sandbox/opencode" "$sandbox/bin/opencode"
fresh="$sandbox/fresh"
TEST_PHASE=merge-fail OPENCODE_JCE_OPENCODE_MAJOR=1 XDG_CONFIG_HOME="$fresh" run
[ "$result" -ne 0 ] && [ ! -e "$fresh/opencode" ]
grep -q 'Installation rolled back' "$sandbox/log"
mkdir -p "$fresh/opencode"
printf 'original without CLI\n' > "$fresh/opencode/opencode.json"
TEST_PHASE=merge-fail OPENCODE_JCE_OPENCODE_MAJOR=1 XDG_CONFIG_HOME="$fresh" run
[ "$result" -ne 0 ]
[ "$(cat "$fresh/opencode/opencode.json")" = 'original without CLI' ]
[ ! -e "$fresh/opencode/cli" ]
TEST_PHASE=ok OPENCODE_JCE_OPENCODE_MAJOR=1 XDG_CONFIG_HOME="$fresh" run
[ "$result" -eq 0 ] || { cat "$sandbox/log"; exit 1; }
[ "$(cat "$fresh/opencode/opencode.json")" = 1 ]
[ -d "$fresh/opencode/cli/node_modules" ]
[ -z "$(ls -A "$TMPDIR")" ]

# Pipe mode is used by curl | bash; it must still invoke main.
if TEST_PHASE=ok OPENCODE_JCE_OPENCODE_MAJOR=2 bash <"$installer" >"$sandbox/log" 2>&1; then
    exit 1
fi
grep -q 'requested OpenCode V2' "$sandbox/log"

# An optional LSP failure must not trigger a separate config writer.
TEST_PHASE=ok bash -c 'source "$1"; merge_lsp_to_opencode_config' _ "$root/install.sh" >"$sandbox/log" 2>&1
grep -q 'no direct config fallback was used' "$sandbox/log"
[ "$(cat "$config/opencode.json")" = 2 ]
echo 'Unix installer: 15 isolated probes passed'
