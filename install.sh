#!/usr/bin/env bash
set -euo pipefail

# ═══════════════════════════════════════════════════════════════
# OpenCode JCE — Installer
# Install JCE for an existing OpenCode CLI.
# ═══════════════════════════════════════════════════════════════

VERSION="3.10.2"
REPO_URL="https://github.com/JCETools-Petra/JCE-Opencode-Tools.git"
TEMP_DIR=""
INSTALL_WORK_DIR=""
CONFIG_BACKUP=""
SHIM_STAGE_DIR=""
INSTALL_PENDING=0

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color
BOLD='\033[1m'

# Status tracking
LSP_INSTALLED=0

# ─── Helper Functions ─────────────────────────────────────────

print_banner() {
    echo -e "${CYAN}"
    echo "╔══════════════════════════════════════════╗"
    echo "║      OpenCode JCE Installer v${VERSION}     ║"
    echo "╠══════════════════════════════════════════╣"
    echo "║  Requires a matching OpenCode CLI       ║"
    echo "║  Configuring: Agents, Profiles, MCP, LSP║"
    echo "╚══════════════════════════════════════════╝"
    echo -e "${NC}"
}

info() { echo -e "${BLUE}[INFO]${NC} $1"; }
success() { echo -e "${GREEN}[✓]${NC} $1"; }
warn() { echo -e "${YELLOW}[!]${NC} $1"; }
error() { echo -e "${RED}[✗]${NC} $1"; exit 1; }
skip() { echo -e "${YELLOW}[SKIP]${NC} $1"; }

offer_factory_droid_install() {
    local factory_dir="$1"
    if ! command -v droid &>/dev/null; then
        warn "Droid CLI not found. Factory Droid plugin install cancelled."
        info "Install Factory Droid first, then rerun this installer or 'opencode-jce update':"
        info "  curl -fsSL https://app.factory.ai/cli | sh"
        info "Alternative: npm install -g droid"
        return
    fi

    info "Installing/updating Factory Droid plugin..."
    droid plugin marketplace add "${factory_dir}" \
        || warn "Droid marketplace add failed or already exists; continuing."
    local plugin_id="jce-opencode-tools@$(basename "$factory_dir")"
    if droid plugin install "$plugin_id"; then
        success "Factory Droid plugin installed/updated."
    else
        warn "Factory Droid plugin install failed or already exists; trying update."
        droid plugin update "$plugin_id" \
            && success "Factory Droid plugin already installed; updated existing install." \
            || warn "Factory Droid plugin update failed. Run: droid plugin update $plugin_id"
    fi
}

ensure_fish_bun_path() {
    local bun_bin="${HOME}/.bun/bin"
    local fish_config_dir="${XDG_CONFIG_HOME:-$HOME/.config}/fish"
    local fish_config="${fish_config_dir}/config.fish"
    local marker="# OpenCode JCE: Bun global bin"

    if ! command -v fish &>/dev/null && [ ! -d "$fish_config_dir" ]; then
        return
    fi

    mkdir -p "$fish_config_dir" || return 1
    touch "$fish_config" || return 1

    if grep -Fq "$marker" "$fish_config" || grep -Fq "set -gx PATH \"$bun_bin\" \$PATH" "$fish_config"; then
        return
    fi

    cat >> "$fish_config" <<EOF || return 1

$marker
if not contains "$bun_bin" \$PATH
    set -gx PATH "$bun_bin" \$PATH
end
EOF
    success "Fish PATH configured: $bun_bin"
}

detect_opencode_config() {
    CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/opencode"
    [[ "$CONFIG_DIR" = /* ]] || error "OpenCode config directory must be absolute: $CONFIG_DIR"
    # Normalize lexical aliases before checking path ancestors and checkout overlap.
    local rest="${CONFIG_DIR#/}" part normalized=""
    while [ -n "$rest" ]; do
        part="${rest%%/*}"
        if [ "$rest" = "$part" ]; then rest=""; else rest="${rest#*/}"; fi
        case "$part" in
            ''|.) ;;
            ..) error "OpenCode config path must not contain '..': $CONFIG_DIR" ;;
            *) normalized="$normalized/$part" ;;
        esac
    done
    CONFIG_DIR="$normalized"
}

backup_existing_config() {
    if [ ! -d "$CONFIG_DIR" ]; then return 0; fi

    local timestamp
    timestamp=$(date +%Y-%m-%d_%H%M%S)
    local backup_dir="${CONFIG_DIR}.backup.${timestamp}"
    local backup_index=1
    while [ -e "$backup_dir" ] || [ -L "$backup_dir" ]; do
        backup_dir="${CONFIG_DIR}.backup.${timestamp}.${backup_index}"
        backup_index=$((backup_index + 1))
    done

    info "Backing up existing config to: $backup_dir"
    local entry
    mkdir -m 700 "$backup_dir" || error "Could not create config backup directory."
    # Move the old CLI into the backup at activation instead of copying dependencies.
    if ! (
        shopt -s dotglob nullglob
        for entry in "$CONFIG_DIR"/*; do
            [ "${entry##*/}" != cli ] || continue
            cp -pPR "$entry" "$backup_dir/" || exit 1
        done
    ); then
        error "Backup failed. Aborting to protect existing config."
    fi
    CONFIG_BACKUP="$backup_dir"
    success "Config snapshot created: $backup_dir"
}

cleanup_install() {
    local status=$?
    trap - EXIT
    trap '' INT TERM
    if [ "$INSTALL_PENDING" = 1 ]; then
        # The atomic shim rename is the commit point. Until then the old shim is untouched.
        if [ -e "$SHIM_STAGE_DIR/opencode-jce" ]; then
            if ! rollback_config; then
                warn "Automatic rollback failed. Recovery files: $INSTALL_WORK_DIR ${CONFIG_BACKUP:-}"
                INSTALL_WORK_DIR=""
            else
                warn "Installation rolled back; existing shims untouched."
            fi
        fi
        [ "$status" -ne 0 ] || status=1
    fi
    local dir
    for dir in "$SHIM_STAGE_DIR" "$INSTALL_WORK_DIR" "$TEMP_DIR"; do
        [ -z "$dir" ] || rm -rf "$dir" || warn "Could not remove temporary directory: $dir"
    done
    exit "$status"
}

rollback_config() {
    if [ -n "$CONFIG_BACKUP" ] && [ ! -e "$CONFIG_BACKUP/cli" ] && [ -d "$CONFIG_DIR/cli" ] && [ -d "$INSTALL_WORK_DIR/cli" ]; then
        # The original CLI move failed; no merge or config mutation has run.
        return 0
    fi
    if [ -e "$CONFIG_DIR" ]; then
        mv "$CONFIG_DIR" "$INSTALL_WORK_DIR/failed-config" || return 1
    fi
    if [ -n "$CONFIG_BACKUP" ]; then
        mv "$CONFIG_BACKUP" "$CONFIG_DIR" || return 1
    fi
}

detect_os() {
    case "$(uname -s)" in
        Linux*)  OS="linux";;
        Darwin*) OS="macos";;
        MINGW*|MSYS*|CYGWIN*) 
            echo -e "${YELLOW}Detected Windows via Git Bash/MSYS.${NC}"
            echo "Please use PowerShell instead:"
            echo -e "${CYAN}  irm https://raw.githubusercontent.com/JCETools-Petra/JCE-Opencode-Tools/main/install.ps1 | iex${NC}"
            exit 0
            ;;
        *) error "Unsupported OS: $(uname -s)";;
    esac

    ARCH="$(uname -m)"
    case "$ARCH" in
        x86_64|amd64) ARCH="x64";;
        aarch64|arm64) ARCH="arm64";;
        *) error "Unsupported architecture: $ARCH";;
    esac

    info "Detected: ${OS} (${ARCH})"
}

detect_package_manager() {
    if [ "$OS" = "macos" ]; then
        if command -v brew &>/dev/null; then
            PKG_MGR="brew"
        else
            PKG_MGR="none"
        fi
    elif [ "$OS" = "linux" ]; then
        if command -v apt-get &>/dev/null; then
            PKG_MGR="apt"
        elif command -v dnf &>/dev/null; then
            PKG_MGR="dnf"
        elif command -v pacman &>/dev/null; then
            PKG_MGR="pacman"
        else
            PKG_MGR="none"
        fi
    fi
    info "Package manager: ${PKG_MGR}"
}

verify_jce_cli_payload() {
    local dir="$1"
    local manifest="$dir/config/cli-payload.txt"
    [ -f "$manifest" ] || error "CLI payload manifest missing: $manifest"
    local missing=()
    local file
    while IFS= read -r file || [ -n "$file" ]; do
        file="${file%$'\r'}"
        [ -n "$file" ] || continue
        case "$file" in \#*) continue ;; esac
        [ -f "$dir/$file" ] || missing+=("$file")
    done < "$manifest"
    if [ -n "${missing[*]:-}" ]; then
        error "CLI payload is incomplete; missing: ${missing[*]}"
    fi
}

terminate_stale_opencode_processes() {
    [ "${OPENCODE_JCE_SKIP_PROCESS_CLEANUP:-}" = "1" ] && return 0
    command -v ps >/dev/null 2>&1 || return 0
    local current_pid="$$"
    local pids=()
    while IFS= read -r line; do
        local pid command
        pid="$(printf '%s' "$line" | awk '{print $1}')"
        command="$(printf '%s' "$line" | cut -d' ' -f3-)"
        [ -n "$pid" ] || continue
        [ "$pid" = "$current_pid" ] && continue
        printf '%s' "$command" | grep -Eq 'opencode-jce(.cmd|.ps1|.exe)? .*update|src/index\.ts .*update' && continue
        local canonical_cli
        canonical_cli="$(cd "$CONFIG_DIR/cli" 2>/dev/null && pwd -P || true)"
        if { [ -n "$canonical_cli" ] && printf '%s' "$command" | grep -Fq "$canonical_cli/src/plugin/index.ts"; } || { [ -n "$canonical_cli" ] && printf '%s' "$command" | grep -Fq "$canonical_cli/src/mcp/context-keeper.ts"; }; then
            pids+=("$pid")
        fi
    done < <(ps -axo pid=,ppid=,command= 2>/dev/null || true)
    if [ -n "${pids[*]:-}" ]; then
        if kill -TERM "${pids[@]}" 2>/dev/null; then
            info "Requested shutdown of ${#pids[@]} stale OpenCode process(es)."
        else
            warn "Some stale OpenCode processes may still be running. Restart OpenCode to reload JCE."
        fi
    fi
}

# ─── Installation Steps ──────────────────────────────────────

install_git() {
    info "Checking Git..."
    local ver
    if ver=$(git --version 2>/dev/null); then
        ver="${ver##* }"
        skip "Git ($ver) already installed"
        return
    fi

    info "Installing Git..."
    case "$PKG_MGR" in
        brew)   brew install git;;
        apt)    sudo apt-get update && sudo apt-get install -y git;;
        dnf)    sudo dnf install -y git;;
        pacman) sudo pacman -S --noconfirm git;;
        none)
            if [ "$OS" = "macos" ]; then
                error "Git is unavailable. Run 'xcode-select --install', complete setup, then rerun this installer."
            else
                error "No package manager found. Please install Git manually."
            fi
            ;;
    esac

    if git --version &>/dev/null; then
        success "Git installed: $(git --version | awk '{print $3}')"
    else
        error "Git installation failed"
    fi
}

install_bun() {
    info "Checking Bun..."
    if command -v bun &>/dev/null; then
        local ver
        ver=$(bun --version) || error "Bun is on PATH but could not report its version."
        skip "Bun v${ver} already installed"
        return
    fi

    if [ "${OPENCODE_JCE_ALLOW_UNVERIFIED_DOWNLOAD:-}" != "1" ]; then
        error "Bun auto-install is disabled because bun.sh/install has no pinned checksum. Install Bun manually from https://bun.sh/docs/installation or rerun with OPENCODE_JCE_ALLOW_UNVERIFIED_DOWNLOAD=1."
    fi

    info "Installing Bun..."
    local bun_installer="${TEMP_DIR}/bun-install.sh"
    curl -fsSL https://bun.sh/install -o "$bun_installer"
    bash "$bun_installer"

    # Source the updated profile to get bun in PATH
    export BUN_INSTALL="${HOME}/.bun"
    export PATH="${BUN_INSTALL}/bin:${PATH}"

    if command -v bun &>/dev/null; then
        success "Bun installed: v$(bun --version)"
    else
        error "Bun installation failed. Please restart your terminal and re-run."
    fi
}

select_opencode_version() {
    local requested="${OPENCODE_JCE_OPENCODE_MAJOR:-}" executable output detected
    case "$requested" in 1|2|"") ;; *) error "OPENCODE_JCE_OPENCODE_MAJOR must be 1 or 2." ;; esac
    if [ -z "$requested" ] && [ -t 0 ]; then
        read -rp "OpenCode major [1/2/auto]: " requested || error "No OpenCode major selected."
        case "$requested" in 1|2) ;; auto|"") requested="" ;; *) error "Choose 1, 2, or auto." ;; esac
    fi

    local version_pattern='^([Oo]pen[Cc]ode[[:blank:]]+)?v?([12])\.[0-9]+\.[0-9]+([+-][[:alnum:].+-]+)?$'
    for executable in opencode opencode2; do
        command -v "$executable" >/dev/null || continue
        output="$("$executable" --version 2>/dev/null)" || continue
        output="${output%$'\r'}"
        [[ "$output" =~ $version_pattern ]] || continue
        detected="${BASH_REMATCH[2]}"
        [ "$executable" != opencode2 ] || [ "$detected" = 2 ] || continue
        if [ -z "$requested" ] || [ "$requested" = "$detected" ]; then
            OPENCODE_COMMAND="$executable"
            export OPENCODE_JCE_OPENCODE_MAJOR="$detected"
            success "Verified $executable --version: $output (OpenCode V$detected)"
            return
        fi
        warn "$executable reported $output; requested OpenCode V$requested."
    done
    error "No matching OpenCode executable found. Install OpenCode ${requested:+V$requested }from https://opencode.ai/download and put it on PATH, then rerun."
}

load_install_source() {
    if [ "${OPENCODE_JCE_INSTALL_SOURCE_DIR+x}" = x ]; then
        local source
        [ -n "$OPENCODE_JCE_INSTALL_SOURCE_DIR" ] || error "OPENCODE_JCE_INSTALL_SOURCE_DIR is empty."
        source="$(cd -- "$OPENCODE_JCE_INSTALL_SOURCE_DIR" && pwd -P)" || error "Invalid checkout source directory."
        [ -f "$source/scripts/merge-config.ts" ] && [ -f "$source/src/index.ts" ] && [ -f "$source/config/cli-payload.txt" ] \
            || error "Checkout source has no JCE installer payload: $source"
        case "$CONFIG_DIR/" in "$source/"*) error "Install config target overlaps checkout source." ;; esac
        case "$source/" in "$CONFIG_DIR/"*) error "Checkout source overlaps install config target." ;; esac
        case "$HOME/.bun/bin/" in "$source/"*) error "Bun shim target overlaps checkout source." ;; esac
        info "Using explicit checkout source: $source"
        SOURCE_DIR="$source"
        return
    fi

    install_git
    info "Fetching JCE release v${VERSION}..."
    local release_sha actual_sha
    release_sha="$(git ls-remote "$REPO_URL" "refs/tags/v${VERSION}^{}" "refs/tags/v${VERSION}" 2>/dev/null | awk '/\^\{\}$/ {print $1; found=1} !found && $2 !~ /\^\{\}$/ {fallback=$1} END {if (!found) print fallback}' | tail -n1)"
    [ -n "$release_sha" ] || error "Release tag v${VERSION} has no resolvable commit SHA; refusing unverified install."
    local release_dir="$TEMP_DIR/release"
    git clone --depth 1 --branch "v${VERSION}" "$REPO_URL" "$release_dir" || error "Failed to clone release v${VERSION}."
    actual_sha="$(git -C "$release_dir" rev-parse HEAD)"
    [ "$actual_sha" = "$release_sha" ] || error "Release integrity check failed for v${VERSION}."
    SOURCE_DIR="$release_dir"
}

deploy_config() {
    local bun_bin="$HOME/.bun/bin" lock_name
    local install_dir="${CONFIG_DIR}/cli"
    [ ! -L "$CONFIG_DIR" ] && { [ ! -e "$CONFIG_DIR" ] || [ -d "$CONFIG_DIR" ]; } \
        || error "Config target is not a regular directory: $CONFIG_DIR"
    [ ! -L "$install_dir" ] && { [ ! -e "$install_dir" ] || [ -d "$install_dir" ]; } \
        || error "CLI target is not a regular directory: $install_dir"

    info "Staging JCE payload and dependencies..."
    INSTALL_WORK_DIR="$(mktemp -d "${CONFIG_DIR}.install.XXXXXXXXXX")"
    local staging_dir="$INSTALL_WORK_DIR/cli"
    mkdir -p "$staging_dir"
    cp -pPR "$SOURCE_DIR/src" "$SOURCE_DIR/schemas" "$SOURCE_DIR/config" "$SOURCE_DIR/scripts" "$staging_dir/"
    cp -p "$SOURCE_DIR/package.json" "$SOURCE_DIR/tsconfig.json" "$staging_dir/"
    for lock_name in bun.lock bun.lockb package-lock.json; do
        if [ -f "$SOURCE_DIR/$lock_name" ]; then cp -p "$SOURCE_DIR/$lock_name" "$staging_dir/"; fi
    done
    verify_jce_cli_payload "$staging_dir"
    if ! (cd "$staging_dir" && bun install --ignore-scripts); then
        error "bun install --ignore-scripts failed in CLI staging directory"
    fi
    if [ ! -d "$staging_dir/node_modules" ]; then
        error "CLI staging missing node_modules after bun install"
    fi
    bun run "$staging_dir/src/index.ts" --version || error "Staged JCE CLI could not start."

    # Prepare the shim on the same filesystem as its final destination.
    mkdir -p "$bun_bin"
    [ ! -d "$bun_bin/opencode-jce" ] || error "Shim target is a directory: $bun_bin/opencode-jce"
    SHIM_STAGE_DIR="$(mktemp -d "$bun_bin/.opencode-jce.install.XXXXXXXXXX")"
    printf '#!/usr/bin/env bash\nexec bun run %q "$@"\n' "$install_dir/src/index.ts" > "$SHIM_STAGE_DIR/opencode-jce"
    chmod 755 "$SHIM_STAGE_DIR/opencode-jce"

    backup_existing_config
    INSTALL_PENDING=1
    mkdir -p "$CONFIG_DIR"
    if [ -d "$install_dir" ]; then mv "$install_dir" "$CONFIG_BACKUP/cli"; fi
    mv "$staging_dir" "$install_dir" || error "Could not activate staged CLI."
    # Run the shared merge against the final directory so generated paths are correct.
    bun run "$install_dir/scripts/merge-config.ts" "$install_dir/config" "$CONFIG_DIR" \
        || error "OpenCode V${OPENCODE_JCE_OPENCODE_MAJOR} config merge failed; no manual fallback."
    "$SHIM_STAGE_DIR/opencode-jce" --version || error "Activated JCE CLI could not start."
    [ ! -d "$bun_bin/opencode-jce" ] && mv -f "$SHIM_STAGE_DIR/opencode-jce" "$bun_bin/opencode-jce" \
        || error "Could not activate JCE shim."
    INSTALL_PENDING=0
    export PATH="$bun_bin:$PATH"
    success "Configuration and CLI installed at: $CONFIG_DIR"

    ensure_fish_bun_path || warn "Could not configure Fish PATH. Add $bun_bin to PATH manually."
    if "$bun_bin/opencode-jce" factory export --output "$CONFIG_DIR/factory-jce" --clean --sync-personal; then
        success "Factory Droid plugin package exported to: $CONFIG_DIR/factory-jce"
        offer_factory_droid_install "$CONFIG_DIR/factory-jce"
    else
        warn "Factory Droid export failed. Run 'opencode-jce factory export' after install."
    fi
    terminate_stale_opencode_processes
}

# API keys are managed by OpenCode CLI directly - no setup needed here

precache_mcp_packages() {
    echo ""
    info "Pre-downloading MCP server packages..."

    if ! command -v npm &>/dev/null; then
        warn "npm not found; skipping MCP package cache. npm-backed MCP servers may require Node.js/npm on PATH."
        return
    fi

    # List of MCP packages to pre-cache (npm package names)
    local -a MCP_PACKAGES=(
        "@modelcontextprotocol/server-github"
        "@modelcontextprotocol/server-memory"
        "@playwright/mcp@latest"
        "@modelcontextprotocol/server-sequential-thinking"
    )

    local cached_count=0
    local failed_count=0

    for pkg in "${MCP_PACKAGES[@]}"; do
        local short_name="${pkg##*/}"
        echo -n "  Caching ${short_name}... "

        # Use npm cache add to download without executing
        if npm cache add "$pkg" &>/dev/null; then
            echo -e "${GREEN}✅${NC}"
            cached_count=$((cached_count + 1))
        else
            echo -e "${YELLOW}⚠️${NC}"
            failed_count=$((failed_count + 1))
        fi
    done

    echo ""
    if [ "$cached_count" -gt 0 ]; then
        success "$cached_count MCP package(s) pre-cached."
    fi
    if [ "$failed_count" -gt 0 ]; then
        warn "$failed_count MCP package(s) could not be cached. They may require downloads on first use."
    fi
}

install_system_packages() {
    case "$PKG_MGR" in
        apt)    sudo apt-get update && sudo apt-get install -y "$@";;
        dnf)    sudo dnf install -y "$@";;
        pacman) sudo pacman -S --noconfirm "$@";;
        brew)   brew install "$@";;
        *)      return 1;;
    esac
}

ensure_cargo() {
    if command -v cargo &>/dev/null; then return 0; fi
    info "Rust/Cargo is required for this LSP. Installing Rust toolchain..."
    case "$PKG_MGR" in
        apt)    install_system_packages curl build-essential pkg-config libssl-dev;;
        dnf)    install_system_packages curl gcc gcc-c++ make openssl-devel;;
        pacman) install_system_packages curl base-devel openssl;;
        brew)   install_system_packages rust; return 0;;
        *)      return 1;;
    esac
    if [ "${OPENCODE_JCE_ALLOW_UNVERIFIED_DOWNLOAD:-}" != "1" ]; then
        error "Rustup auto-install is disabled because sh.rustup.rs has no pinned checksum. Install Rust manually from https://rustup.rs or rerun with OPENCODE_JCE_ALLOW_UNVERIFIED_DOWNLOAD=1."
    fi
    local rustup_installer="${TEMP_DIR}.rustup-init.sh"
    curl --proto '=https' --tlsv1.2 -fsSL https://sh.rustup.rs -o "$rustup_installer"
    sh "$rustup_installer" -y
    export PATH="${HOME}/.cargo/bin:${PATH}"
    command -v cargo &>/dev/null
}

ensure_go() {
    if command -v go &>/dev/null; then return 0; fi
    info "Go is required for gopls. Installing Go..."
    case "$PKG_MGR" in
        apt)    install_system_packages golang-go;;
        dnf)    install_system_packages golang;;
        pacman) install_system_packages go;;
        brew)   install_system_packages go;;
        *)      return 1;;
    esac
    command -v go &>/dev/null
}

ensure_ruby() {
    if command -v gem &>/dev/null; then return 0; fi
    info "RubyGems is required for Solargraph. Installing Ruby..."
    case "$PKG_MGR" in
        apt)    install_system_packages ruby ruby-dev build-essential;;
        dnf)    install_system_packages ruby ruby-devel gcc make;;
        pacman) install_system_packages ruby base-devel;;
        brew)   install_system_packages ruby;;
        *)      return 1;;
    esac
    command -v gem &>/dev/null
}

ensure_dotnet() {
    if command -v dotnet &>/dev/null; then return 0; fi
    info ".NET SDK is required for csharp-ls. Installing .NET SDK..."
    case "$PKG_MGR" in
        apt)    install_system_packages dotnet-sdk-8.0 || install_system_packages dotnet-sdk-7.0;;
        dnf)    install_system_packages dotnet-sdk-8.0 || install_system_packages dotnet-sdk-7.0;;
        pacman) install_system_packages dotnet-sdk;;
        brew)   install_system_packages dotnet-sdk;;
        *)      return 1;;
    esac
    command -v dotnet &>/dev/null
}

ensure_elixir() {
    if command -v mix &>/dev/null; then return 0; fi
    info "Elixir/Mix is required for elixir-ls. Installing Elixir..."
    case "$PKG_MGR" in
        apt)    install_system_packages elixir erlang;;
        dnf)    install_system_packages elixir erlang;;
        pacman) install_system_packages elixir erlang;;
        brew)   install_system_packages elixir;;
        *)      return 1;;
    esac
    command -v mix &>/dev/null
}

ensure_coursier() {
    if command -v cs &>/dev/null; then return 0; fi
    info "Coursier is required for Metals. Installing Coursier..."
    local jce_bin="${HOME}/.local/bin"
    mkdir -p "$jce_bin"
    local cs_arch
    case "$ARCH" in
        x64)    cs_arch="x86_64";;
        arm64)  cs_arch="aarch64";;
        *)      warn "Unsupported architecture for Coursier: $ARCH"; return 1;;
    esac
    local cs_url="https://github.com/coursier/launchers/raw/master/cs-${cs_arch}-pc-linux.gz"
    curl -fLo "$jce_bin/cs.gz" "$cs_url" || return 1
    gunzip -f "$jce_bin/cs.gz"
    chmod 755 "$jce_bin/cs"
    export PATH="$jce_bin:$PATH"
    command -v cs &>/dev/null
}

install_rust_analyzer() {
    if ! command -v rustup &>/dev/null; then
        ensure_cargo || return 1
    fi

    if command -v rustup &>/dev/null; then
        rustup component add rust-analyzer
        return
    fi

    case "$PKG_MGR" in
        apt)    sudo apt-get update && sudo apt-get install -y rust-analyzer;;
        dnf)    sudo dnf install -y rust-analyzer;;
        pacman) sudo pacman -S --noconfirm rust-analyzer;;
        brew)   brew install rust-analyzer;;
        *)      return 1;;
    esac
}

install_jdtls_linux() {
    if ! command -v java &>/dev/null; then
        case "$PKG_MGR" in
            apt)    sudo apt-get update && sudo apt-get install -y openjdk-21-jre-headless;;
            dnf)    sudo dnf install -y java-21-openjdk-headless;;
            pacman) sudo pacman -S --noconfirm jre-openjdk;;
            *)      warn "Java runtime not found; install JDK 21 before jdtls if this fails.";;
        esac
    fi

    local jce_bin="${HOME}/.local/bin"
    local lsp_dir="${HOME}/.local/share/opencode-jce/lsp/jdtls"
    local archive="${TEMP_DIR}/jdtls-latest.tar.gz"
    mkdir -p "$TEMP_DIR"
    mkdir -p "$jce_bin" "$lsp_dir"
    curl -fsSL "https://download.eclipse.org/jdtls/snapshots/jdt-language-server-latest.tar.gz" -o "$archive"
    tar -xzf "$archive" -C "$lsp_dir"
    local launcher
    launcher=$(find "$lsp_dir/plugins" -name 'org.eclipse.equinox.launcher_*.jar' -print -quit)
    [ -n "$launcher" ] || return 1
    cat > "$jce_bin/jdtls" <<EOF
#!/usr/bin/env sh
JDTLS_HOME="$lsp_dir"
JDTLS_LAUNCHER="$launcher"
exec java \
  -Declipse.application=org.eclipse.jdt.ls.core.id1 \
  -Dosgi.bundles.defaultStartLevel=4 \
  -Declipse.product=org.eclipse.jdt.ls.core.product \
  -Dlog.protocol=true \
  -Dlog.level=ALL \
  -Xmx1G \
  --add-modules=ALL-SYSTEM \
  --add-opens java.base/java.util=ALL-UNNAMED \
  --add-opens java.base/java.lang=ALL-UNNAMED \
  -jar "\$JDTLS_LAUNCHER" \
  -configuration "\$JDTLS_HOME/config_linux" \
  -data "\$HOME/.jdtls-workspace" \
  "\$@"
EOF
    chmod 755 "$jce_bin/jdtls"
    export PATH="$jce_bin:$PATH"
    command -v jdtls &>/dev/null
}

install_csharp_ls() {
    ensure_dotnet || return 1
    dotnet tool install -g csharp-ls || dotnet tool update -g csharp-ls
    export PATH="${HOME}/.dotnet/tools:${PATH}"
    command -v csharp-ls &>/dev/null
}

install_marksman_linux() {
    local jce_bin="${HOME}/.local/bin"
    mkdir -p "$jce_bin"

    local os_arch
    case "$(uname -m)" in
        x86_64|amd64) os_arch="x64";;
        aarch64|arm64) os_arch="arm64";;
        *) os_arch="";;
    esac

    if [ -n "$os_arch" ]; then
        local url="https://github.com/artempyanykh/marksman/releases/latest/download/marksman-linux-${os_arch}"
        if curl -fsSL "$url" -o "$jce_bin/marksman"; then
            chmod 755 "$jce_bin/marksman"
            export PATH="$jce_bin:$PATH"
            command -v marksman &>/dev/null && return 0
        fi
    fi

    if command -v cargo &>/dev/null; then
        cargo install marksman
        return
    fi

    return 1
}

download_github_release_asset() {
    local repo="$1"
    local asset_pattern="$2"
    local output="$3"
    local api_url="https://api.github.com/repos/${repo}/releases/latest"
    local asset_url
    asset_url=$(curl -fsSL "$api_url" | grep -Eo '"browser_download_url": "[^"]+"' | cut -d'"' -f4 | grep -E "$asset_pattern" | head -n 1)
    [ -n "$asset_url" ] || return 1
    curl -fsSL "$asset_url" -o "$output"
}

install_kotlin_language_server_linux() {
    local jce_bin="${HOME}/.local/bin"
    local install_dir="${HOME}/.local/share/opencode-jce/lsp/kotlin-language-server"
    local archive="${TEMP_DIR}/kotlin-language-server.zip"
    mkdir -p "$TEMP_DIR" "$jce_bin"

    command -v unzip &>/dev/null || lsp_system_install_command unzip unzip unzip unzip >/dev/null || return 1
    if ! command -v unzip &>/dev/null; then
        eval "$(lsp_system_install_command unzip unzip unzip unzip)" || return 1
    fi

    download_github_release_asset "fwcd/kotlin-language-server" 'server\.zip$' "$archive"
    rm -rf "$install_dir"
    mkdir -p "$install_dir"
    unzip -q "$archive" -d "$install_dir"
    local server_bin
    server_bin=$(find "$install_dir" -type f -path '*/bin/kotlin-language-server' -print -quit)
    [ -n "$server_bin" ] || return 1
    chmod 755 "$server_bin"
    ln -sf "$server_bin" "$jce_bin/kotlin-language-server"
    export PATH="$jce_bin:$PATH"
    command -v kotlin-language-server &>/dev/null
}

install_dart_linux() {
    case "$PKG_MGR" in
        apt)
            sudo apt-get update
            sudo apt-get install -y apt-transport-https ca-certificates curl gnupg
            sudo install -d -m 0755 /usr/share/keyrings
            curl -fsSL https://dl-ssl.google.com/linux/linux_signing_key.pub | sudo gpg --dearmor -o /usr/share/keyrings/dart.gpg
            echo "deb [signed-by=/usr/share/keyrings/dart.gpg arch=$(dpkg --print-architecture)] https://storage.googleapis.com/download.dartlang.org/linux/debian stable main" | sudo tee /etc/apt/sources.list.d/dart_stable.list >/dev/null
            sudo apt-get update && sudo apt-get install -y dart
            ;;
        *) lsp_system_install_command dart dart dart dart >/dev/null || return 1; eval "$(lsp_system_install_command dart dart dart dart)";;
    esac
}

install_gopls() {
    ensure_go || return 1
    go install golang.org/x/tools/gopls@latest
    export PATH="${HOME}/go/bin:${PATH}"
    command -v gopls &>/dev/null
}

install_solargraph() {
    ensure_ruby || return 1
    gem install solargraph
    command -v solargraph &>/dev/null
}

install_taplo() {
    ensure_cargo || return 1
    cargo install taplo-cli --features lsp
    export PATH="${HOME}/.cargo/bin:${PATH}"
    command -v taplo &>/dev/null
}

install_elixir_ls() {
    ensure_elixir || return 1
    mix local.hex --force
    mix archive.install hex elixir_ls --force
    command -v elixir-ls &>/dev/null || command -v elixir_ls &>/dev/null
}

install_metals() {
    ensure_coursier || return 1
    cs install metals
    export PATH="${HOME}/.local/share/coursier/bin:${HOME}/.local/bin:${PATH}"
    command -v metals &>/dev/null
}

install_terraform_ls_linux() {
    local jce_bin="${HOME}/.local/bin"
    local archive="${TEMP_DIR}/terraform-ls.zip"
    mkdir -p "$TEMP_DIR" "$jce_bin"

    command -v unzip &>/dev/null || lsp_system_install_command unzip unzip unzip unzip >/dev/null || return 1
    if ! command -v unzip &>/dev/null; then
        eval "$(lsp_system_install_command unzip unzip unzip unzip)" || return 1
    fi

    download_github_release_asset "hashicorp/terraform-ls" "linux_${ARCH}\.zip$" "$archive"
    unzip -qo "$archive" -d "$jce_bin"
    chmod 755 "$jce_bin/terraform-ls"
    export PATH="$jce_bin:$PATH"
    command -v terraform-ls &>/dev/null
}

install_zls_linux() {
    local jce_bin="${HOME}/.local/bin"
    local archive="${TEMP_DIR}/zls.tar.xz"
    local asset_arch
    case "$ARCH" in
        x64) asset_arch="x86_64";;
        arm64) asset_arch="aarch64";;
        *) return 1;;
    esac
    mkdir -p "$TEMP_DIR" "$jce_bin"

    download_github_release_asset "zigtools/zls" "${asset_arch}-linux.*\.tar\.xz$" "$archive"
    tar -xJf "$archive" -C "$TEMP_DIR"
    local zls_bin
    zls_bin=$(find "$TEMP_DIR" -type f -name zls -print -quit)
    [ -n "$zls_bin" ] || return 1
    install -m 0755 "$zls_bin" "$jce_bin/zls"
    export PATH="$jce_bin:$PATH"
    command -v zls &>/dev/null
}

lsp_system_install_command() {
    local apt_pkg="$1"
    local dnf_pkg="${2:-$apt_pkg}"
    local pacman_pkg="${3:-$apt_pkg}"
    local brew_pkg="${4:-$apt_pkg}"

    if [ "$OS" = "macos" ]; then
        echo "brew install ${brew_pkg}"
        return
    fi

    case "$PKG_MGR" in
        apt)    echo "sudo apt-get update && sudo apt-get install -y ${apt_pkg}";;
        dnf)    echo "sudo dnf install -y ${dnf_pkg}";;
        pacman) echo "sudo pacman -S --noconfirm ${pacman_pkg}";;
        *)      return 1;;
    esac
}

lsp_install_command() {
    case "$1" in
        0)  echo "npm install -g pyright";;
        1)  echo "npm install -g typescript-language-server typescript";;
        2)  echo "install_rust_analyzer";;
        3)  echo "install_gopls";;
        4)  echo "npm install -g dockerfile-language-server-nodejs";;
        5)  echo "npm install -g sql-language-server";;
        6)  [ "$OS" = "macos" ] && echo "brew install jdtls" || echo "install_jdtls_linux";;
        7)  lsp_system_install_command clangd clang-tools-extra clang llvm;;
        8)  echo "npm install -g intelephense";;
        9)  echo "install_solargraph";;
        10) echo "install_csharp_ls";;
        11) echo "npm install -g bash-language-server";;
        12) echo "npm install -g yaml-language-server";;
        13) echo "npm install -g vscode-langservers-extracted";;
        14) echo "npm install -g vscode-langservers-extracted";;
        15)
            if [ "$OS" = "macos" ]; then
                echo "brew install kotlin-language-server"
            else
                echo "install_kotlin_language_server_linux"
            fi
            ;;
        16) [ "$OS" = "macos" ] && echo "brew install dart" || echo "install_dart_linux";;
        17) lsp_system_install_command lua-language-server lua-language-server lua-language-server lua-language-server;;
        18) echo "npm install -g svelte-language-server";;
        19) echo "npm install -g @vue/language-server";;
        20) [ "$OS" = "macos" ] && echo "brew install hashicorp/tap/terraform-ls" || echo "install_terraform_ls_linux";;
        21) echo "npm install -g @tailwindcss/language-server";;
        22)
            if [ "$OS" = "macos" ]; then
                echo "brew install zls"
            else
                echo "install_zls_linux"
            fi
            ;;
        23) [ "$OS" = "macos" ] && echo "brew install marksman" || echo "install_marksman_linux";;
        24) echo "install_taplo";;
        25) echo "npm install -g graphql-language-service-cli";;
        26)
            if [ "$OS" = "macos" ]; then
                echo "brew install elixir-ls"
            else
                echo "install_elixir_ls"
            fi
            ;;
        27)
            if [ "$OS" = "macos" ]; then
                echo "brew install metals"
            else
                echo "install_metals"
            fi
            ;;
        *)  return 1;;
    esac
}

select_and_install_lsp() {
    echo ""
    echo -e "${CYAN}╔══════════════════════════════════════════╗${NC}"
    echo -e "${CYAN}║       LSP Server Installation            ║${NC}"
    echo -e "${CYAN}╠══════════════════════════════════════════╣${NC}"
    echo -e "${CYAN}║                                          ║${NC}"
    echo -e "${CYAN}║  Select LSP servers to install:          ║${NC}"
    echo -e "${CYAN}║                                          ║${NC}"

    # Define LSP servers
    local -a LSP_NAMES=("Python" "TypeScript" "Rust" "Go" "Docker" "SQL" "Java" "C/C++" "PHP" "Ruby" "C#" "Bash" "YAML" "HTML" "CSS" "Kotlin" "Dart" "Lua" "Svelte" "Vue" "Terraform" "Tailwind CSS" "Zig" "Markdown" "TOML" "GraphQL" "Elixir" "Scala")
    local -a LSP_CMDS=("pyright-langserver" "typescript-language-server" "rust-analyzer" "gopls" "docker-langserver" "sql-language-server" "jdtls" "clangd" "intelephense" "solargraph" "csharp-ls" "bash-language-server" "yaml-language-server" "vscode-html-language-server" "vscode-css-language-server" "kotlin-language-server" "dart" "lua-language-server" "svelteserver" "vue-language-server" "terraform-ls" "tailwindcss-language-server" "zls" "marksman" "taplo" "graphql-lsp" "elixir-ls" "metals")

    # Show list with status
    local -a ALREADY_INSTALLED=()
    for i in "${!LSP_NAMES[@]}"; do
        local num=$((i + 1))
        local name="${LSP_NAMES[$i]}"
        local cmd="${LSP_CMDS[$i]}"
        if command -v "$cmd" &>/dev/null; then
            echo -e "${CYAN}║${NC}  ${GREEN}[✓]${NC} ${num}. ${name}  ${BOLD}(already installed)${NC}"
            ALREADY_INSTALLED+=("$i")
        else
            echo -e "${CYAN}║${NC}  [ ] ${num}. ${name}"
        fi
    done

    echo -e "${CYAN}║                                          ║${NC}"
    echo -e "${CYAN}║  ${BOLD}a${NC}${CYAN} = Install all    ${BOLD}s${NC}${CYAN} = Skip all          ║${NC}"
    echo -e "${CYAN}║  Or enter numbers: ${BOLD}1,2,4${NC}${CYAN}                 ║${NC}"
    echo -e "${CYAN}╚══════════════════════════════════════════╝${NC}"
    echo ""

    # Detect if stdin is a terminal (interactive) or piped
    local lsp_choice=""
    if [ -t 0 ]; then
        # Interactive terminal — ask user
        read -rp "  Your choice: " lsp_choice
    else
        # Non-interactive (piped via curl | bash) — cannot read input
        warn "Non-interactive mode detected (piped install)."
        warn "LSP selection requires interactive terminal."
        echo ""
        info "To install LSP servers later, run:"
        echo -e "  ${CYAN}opencode-jce setup${NC}          # interactive setup wizard"
        echo -e "  ${CYAN}opencode-jce setup --merge-lsp${NC}  # auto-detect installed LSPs"
        echo ""
        info "Skipping LSP installation. Initial config merge already detected installed LSPs."
        return
    fi

    # Parse choice
    local -a selected=()

    case "$lsp_choice" in
        [aA])
            # Select all that are not already installed
            for i in "${!LSP_NAMES[@]}"; do
                local is_installed=false
                for j in "${ALREADY_INSTALLED[@]:-}"; do
                    if [ "$i" = "$j" ]; then
                        is_installed=true
                        break
                    fi
                done
                if [ "$is_installed" = false ]; then
                    selected+=("$i")
                fi
            done
            ;;
        [sS]|"")
            info "Skipping LSP installation."
            return
            ;;
        *)
            # Parse comma-separated numbers
            IFS=',' read -ra nums <<< "$lsp_choice"
            for num in "${nums[@]}"; do
                num=$(echo "$num" | tr -d ' ')
                if [[ "$num" =~ ^[0-9]+$ ]] && [ "$num" -ge 1 ] && [ "$num" -le "${#LSP_NAMES[@]}" ]; then
                    local idx=$((num - 1))
                    # Skip if already installed
                    local is_installed=false
                    for j in "${ALREADY_INSTALLED[@]:-}"; do
                        if [ "$idx" = "$j" ]; then
                            is_installed=true
                            break
                        fi
                    done
                    if [ "$is_installed" = false ]; then
                        selected+=("$idx")
                    else
                        skip "${LSP_NAMES[$idx]} already installed, skipping."
                    fi
                else
                    warn "Invalid selection: $num (skipped)"
                fi
            done
            ;;
    esac

    if [ -z "${selected[*]:-}" ]; then
        info "No new LSP servers to install."
        return
    fi

    echo ""
    info "Installing ${#selected[@]} LSP server(s)..."
    echo ""

    local installed_count=0
    local failed_count=0

    for idx in "${selected[@]}"; do
        local name="${LSP_NAMES[$idx]}"
        local install_cmd
        install_cmd=$(lsp_install_command "$idx") || install_cmd=""

        echo -n "  Installing ${name}... "

        if [ -z "$install_cmd" ]; then
            echo -e "${YELLOW}⚠️  Failed${NC}"
            warn "  No install command available for ${name} on ${OS}/${PKG_MGR}."
            failed_count=$((failed_count + 1))
            continue
        fi

        # Run install command
        if eval "$install_cmd" &>/dev/null; then
            echo -e "${GREEN}✅${NC}"
            installed_count=$((installed_count + 1))
        else
            echo -e "${YELLOW}⚠️  Failed${NC}"
            warn "  Command: $install_cmd"
            failed_count=$((failed_count + 1))
        fi
    done

    LSP_INSTALLED=$installed_count

    echo ""
    if [ "$installed_count" -gt 0 ]; then
        success "$installed_count LSP server(s) installed successfully."
    fi
    if [ "$failed_count" -gt 0 ]; then
        warn "$failed_count LSP server(s) failed to install. You can install them manually later."
    fi

    # Merge installed LSP servers into opencode.json
    merge_lsp_to_opencode_config
}

merge_lsp_to_opencode_config() {
    info "Merging LSP config into opencode.json..."
    if "$HOME/.bun/bin/opencode-jce" setup --merge-lsp; then
        success "LSP servers merged into opencode.json."
    else
        warn "LSP merge failed. Run 'opencode-jce setup --merge-lsp' manually; no direct config fallback was used."
    fi
}

print_summary() {
    echo ""
    success "OpenCode JCE installed for OpenCode V${OPENCODE_JCE_OPENCODE_MAJOR}."
    info "MCP configuration merged; server startup and connections were not checked."
    if [ "$LSP_INSTALLED" -gt 0 ]; then
        info "${LSP_INSTALLED} LSP install command(s) succeeded."
    fi
    info "Start OpenCode with: $OPENCODE_COMMAND"
    info "If opencode-jce is not on PATH, add $HOME/.bun/bin or restart your terminal."
}

# ─── Main ─────────────────────────────────────────────────────

main() {
    print_banner
    detect_os
    detect_package_manager
    echo ""

    detect_opencode_config
    info "Config directory: $CONFIG_DIR"
    select_opencode_version

    trap cleanup_install EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    TEMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/opencode-jce-install.XXXXXXXXXX")"
    # Match shared merge preflight: refuse symlinked config ancestors before copying or moving anything.
    local path="$CONFIG_DIR"
    while [ "$path" != / ]; do
        [ ! -L "$path" ] || error "Refusing symlinked config path: $path"
        path="${path%/*}"
        path="${path:-/}"
    done
    load_install_source
    install_bun
    mkdir -p "${CONFIG_DIR%/*}"
    deploy_config
    precache_mcp_packages
    select_and_install_lsp
    print_summary
}

if [ "${BASH_SOURCE[0]:-$0}" = "$0" ]; then
    main "$@"
fi
