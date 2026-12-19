# ===================================================================
# OpenCode JCE - Windows Installer (PowerShell)
# One command to install everything you need for OpenCode CLI
# Requires: PowerShell 5.1+
# ===================================================================

$ErrorActionPreference = "Stop"
$Version = "3.10.2"
$RepoUrl = "https://github.com/JCETools-Petra/JCE-Opencode-Tools.git"
$TempDir = Join-Path $env:TEMP "opencode-jce-install-$([System.IO.Path]::GetRandomFileName())"
$JceBinDir = Join-Path $env:USERPROFILE ".opencode-jce\bin"
$JceLspDir = Join-Path $env:LOCALAPPDATA "opencode-jce\lsp"

# ConfigDir is set by Detect-OpenCodeConfig below (after helpers are defined)
$ConfigDir = $null
$InstallerInputPiped = $MyInvocation.ExpectingInput

# Status tracking
$GitStatus = "skip"
$BunStatus = "skip"
$LspInstalled = 0

# --- Helper Functions ---

function Write-Banner {
    Write-Host ""
    Write-Host "====================================================" -ForegroundColor Cyan
    Write-Host "       OpenCode JCE Installer v$Version" -ForegroundColor Cyan
    Write-Host "====================================================" -ForegroundColor Cyan
    Write-Host "  Requires: OpenCode CLI; installs Git and Bun when enabled" -ForegroundColor Cyan
    Write-Host "  Configuring: Agents, Profiles, MCP, LSP" -ForegroundColor Cyan
    Write-Host "====================================================" -ForegroundColor Cyan
    Write-Host ""
}

function Write-Info($msg) { Write-Host "[INFO] $msg" -ForegroundColor Blue }
function Write-Ok($msg) { Write-Host "[OK] $msg" -ForegroundColor Green }
function Write-Warn($msg) { Write-Host "[!] $msg" -ForegroundColor Yellow }
function Write-Skip($msg) { Write-Host "[SKIP] $msg" -ForegroundColor Yellow }
function Write-Err($msg) { Write-Host "[FAIL] $msg" -ForegroundColor Red; exit 1 }

function Install-FactoryDroidPlugin($factoryDir) {
    if (-not (Test-Command "droid")) {
        Write-Warn "Droid CLI not found. Factory Droid plugin install cancelled."
        Write-Info "Install Factory Droid first, then rerun this installer or 'opencode-jce update':"
        Write-Info "  irm https://app.factory.ai/cli/windows | iex"
        Write-Info "Alternative: npm install -g droid"
        return
    }

    $marketplaceName = [System.IO.Path]::GetFileName($factoryDir)
    Write-Info "Installing/updating Factory Droid plugin..."
    try { Invoke-NativeCommand "droid" @("plugin", "marketplace", "add", $factoryDir) } catch { Write-Warn "Droid marketplace add failed or already exists; continuing. $($_.Exception.Message)" }
    try {
        Invoke-NativeCommand "droid" @("plugin", "install", "jce-opencode-tools@$marketplaceName")
        Write-Ok "Factory Droid plugin installed/updated."
    } catch {
        Write-Warn "Factory Droid plugin install failed or already exists; trying update. $($_.Exception.Message)"
        try {
            Invoke-NativeCommand "droid" @("plugin", "update", "jce-opencode-tools@$marketplaceName")
            Write-Ok "Factory Droid plugin already installed; updated existing install."
        } catch {
            Write-Warn "Factory Droid plugin update failed. Run: droid plugin update jce-opencode-tools@$marketplaceName. $($_.Exception.Message)"
        }
    }
}

function Add-UserPath($dir) {
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }

    $paths = @($env:Path -split ";") | Where-Object { $_ }
    $userPath = [System.Environment]::GetEnvironmentVariable("Path", "User")
    $userPaths = @($userPath -split ";") | Where-Object { $_ }
    if ($userPaths -notcontains $dir) {
        $newUserPath = if ($userPath) { "$dir;$userPath" } else { $dir }
        [System.Environment]::SetEnvironmentVariable("Path", $newUserPath, "User")
    }
    if ($paths -notcontains $dir) { $env:Path = "$dir;$env:Path" }
}

function Get-KnownCommandPath($cmd) {
    try { return (Get-Command $cmd -ErrorAction Stop).Source } catch {}

    $candidates = @(
        (Join-Path $env:USERPROFILE "go\bin\$cmd.exe"),
        (Join-Path $env:USERPROFILE ".cargo\bin\$cmd.exe"),
        (Join-Path $env:USERPROFILE ".dotnet\tools\$cmd.exe"),
        (Join-Path $JceBinDir "$cmd.cmd"),
        (Join-Path $JceBinDir "$cmd.exe"),
        "C:\Program Files\Go\bin\$cmd.exe",
        "C:\Program Files\LLVM\bin\$cmd.exe"
    )

    foreach ($path in $candidates) {
        if (Test-Path $path) { return $path }
    }

    return $null
}

function Test-Command($cmd) {
    return [bool](Get-KnownCommandPath $cmd)
}

function Invoke-InstallCommand($command) {
    $prevEA = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    cmd /c "$command" 2>$null | Out-Null
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prevEA

    # winget returns 43 when package is already installed and no upgrade exists.
    if ($code -ne 0 -and $code -ne 43) { throw "Exit code $code" }
}

function Invoke-NativeCommand($exe, [string[]]$arguments) {
    $ErrorActionPreference = "Continue"
    $global:LASTEXITCODE = -1
    $output = & $exe @arguments 2>&1
    if ($LASTEXITCODE -ne 0) { throw "$exe exited with code ${LASTEXITCODE}: $($output -join [Environment]::NewLine)" }
}

function Test-JceCliPayload($dir) {
    $manifest = Join-Path $dir "config\cli-payload.txt"
    if (-not (Test-Path -LiteralPath $manifest -PathType Leaf)) {
        throw "CLI payload manifest missing: $manifest"
    }
    $required = Get-Content -LiteralPath $manifest | Where-Object { $_.Trim() -ne "" -and -not $_.Trim().StartsWith("#") } | ForEach-Object { $_.Trim().Replace("/", "\") }
    $missing = @()
    foreach ($file in $required) {
        if (-not (Test-Path -LiteralPath (Join-Path $dir $file) -PathType Leaf)) { $missing += $file }
    }
    if ($missing.Count -gt 0) {
        throw "CLI payload is incomplete; missing: $($missing -join ', ')"
    }
}

function Install-GoLsp {
    if (-not (Get-KnownCommandPath "go")) {
        Invoke-InstallCommand "winget install -e --id GoLang.Go --accept-package-agreements --accept-source-agreements"
    }

    Add-UserPath "C:\Program Files\Go\bin"
    Add-UserPath (Join-Path $env:USERPROFILE "go\bin")

    $go = Get-KnownCommandPath "go"
    if (-not $go) { throw "Go installed but go.exe not found; restart terminal and rerun installer" }

    Write-Host "(building gopls, this can take a few minutes) " -NoNewline -ForegroundColor DarkGray
    Invoke-NativeCommand $go @("install", "golang.org/x/tools/gopls@latest")
    if (-not (Test-Command "gopls")) { throw "gopls installed but not found on PATH" }
}

function Install-Jdtls {
    Add-UserPath $JceBinDir

    if (-not (Get-KnownCommandPath "java")) {
        Invoke-InstallCommand "winget install -e --id EclipseAdoptium.Temurin.21.JDK --accept-package-agreements --accept-source-agreements"
    }

    $javaBin = Resolve-Path "C:\Program Files\Eclipse Adoptium\jdk-21*\bin" -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($javaBin) { Add-UserPath $javaBin.Path }

    if (-not (Get-KnownCommandPath "java")) { throw "Java installed but java.exe not found; restart terminal and rerun installer" }

    $dest = Join-Path $JceLspDir "jdtls"
    $launcher = Get-ChildItem (Join-Path $dest "plugins") -Filter "org.eclipse.equinox.launcher_*.jar" -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $launcher) {
        if (Test-Path $dest) { Remove-Item $dest -Recurse -Force }
        New-Item -ItemType Directory -Path $dest -Force | Out-Null
        if ($env:OPENCODE_JCE_ALLOW_UNVERIFIED_DOWNLOAD -ne "1") {
            throw "JDTLS auto-download disabled because latest snapshot has no pinned checksum. Install jdtls manually or rerun with OPENCODE_JCE_ALLOW_UNVERIFIED_DOWNLOAD=1."
        }
        $archive = Join-Path $env:TEMP "jdtls-latest.tar.gz"
        Invoke-WebRequest -Uri "https://download.eclipse.org/jdtls/snapshots/jdt-language-server-latest.tar.gz" -OutFile $archive -UseBasicParsing
        tar -xzf $archive -C $dest
    }

    $shim = Join-Path $JceBinDir "jdtls.cmd"
    $shimContent = @'
@echo off
setlocal
set JDTLS_HOME=%LOCALAPPDATA%\opencode-jce\lsp\jdtls
for %%f in ("%JDTLS_HOME%\plugins\org.eclipse.equinox.launcher_*.jar") do set JDTLS_LAUNCHER=%%f
java -Declipse.application=org.eclipse.jdt.ls.core.id1 -Dosgi.bundles.defaultStartLevel=4 -Declipse.product=org.eclipse.jdt.ls.core.product -Dlog.protocol=true -Dlog.level=ALL -Xmx1G --add-modules=ALL-SYSTEM --add-opens java.base/java.util=ALL-UNNAMED --add-opens java.base/java.lang=ALL-UNNAMED -jar "%JDTLS_LAUNCHER%" -configuration "%JDTLS_HOME%\config_win" -data "%USERPROFILE%\.jdtls-workspace" %*
'@
    Set-Content -Path $shim -Value $shimContent -Encoding ASCII

    if (-not (Test-Command "jdtls")) { throw "jdtls shim created but not found on PATH" }
}

function Install-Clangd {
    Invoke-InstallCommand "winget install -e --id LLVM.LLVM --accept-package-agreements --accept-source-agreements"
    Add-UserPath "C:\Program Files\LLVM\bin"
    if (-not (Test-Command "clangd")) { throw "LLVM installed but clangd.exe not found on PATH" }
}

function Install-CSharpLsp {
    Add-UserPath (Join-Path $env:USERPROFILE ".dotnet\tools")
    if (-not (Test-Command "csharp-ls")) {
        try {
            Invoke-InstallCommand "dotnet tool install -g csharp-ls --version 0.15.0"
        } catch {
            Invoke-InstallCommand "dotnet tool update -g csharp-ls --version 0.15.0"
        }
    }
    if (-not (Test-Command "csharp-ls")) { throw "csharp-ls installed but not found on PATH" }
}

function Install-RustAnalyzer {
    # Ensure rustup is installed
    if (-not (Test-Command "rustup")) {
        Invoke-InstallCommand "winget install -e --id Rustlang.Rustup --accept-package-agreements --accept-source-agreements"
    }

    # Add cargo bin to PATH (where rust-analyzer gets installed)
    $cargoBin = Join-Path $env:USERPROFILE ".cargo\bin"
    Add-UserPath $cargoBin

    # Refresh PATH to pick up rustup
    $env:Path = [System.Environment]::GetEnvironmentVariable("Path", "Machine") + ";" + [System.Environment]::GetEnvironmentVariable("Path", "User")

    $rustup = Get-KnownCommandPath "rustup"
    if (-not $rustup) { throw "rustup installed but not found on PATH. Restart terminal and rerun installer." }

    # Ensure a default toolchain is installed (required before adding components)
    $toolchains = & $rustup toolchain list 2>&1
    if ($toolchains -match "no installed toolchains" -or $toolchains -match "no default" -or -not ($toolchains -match "stable")) {
        Write-Host "(installing stable toolchain) " -NoNewline -ForegroundColor DarkGray
        Invoke-NativeCommand $rustup @("default", "stable")
    }

    # Install rust-analyzer component
    Invoke-NativeCommand $rustup @("component", "add", "rust-analyzer")

    if (-not (Test-Command "rust-analyzer")) {
        throw "rust-analyzer installed but not found on PATH. Restart terminal and verify."
    }
}

function Install-LuaLsp {
    Invoke-InstallCommand "winget install -e --id LuaLS.lua-language-server --accept-package-agreements --accept-source-agreements"

    # winget installs lua-language-server to various possible locations
    $possiblePaths = @(
        (Join-Path $env:LOCALAPPDATA "Programs\lua-language-server\bin"),
        (Join-Path $env:ProgramFiles "lua-language-server\bin"),
        (Join-Path ${env:ProgramFiles(x86)} "lua-language-server\bin")
    )

    $found = $false
    foreach ($p in $possiblePaths) {
        if (Test-Path $p) {
            Add-UserPath $p
            $found = $true
            break
        }
    }

    # Check winget's default install location via registry/shim
    $wingetLinks = Join-Path $env:LOCALAPPDATA "Microsoft\WinGet\Links"
    if (Test-Path $wingetLinks) { Add-UserPath $wingetLinks }

    # Search winget packages directory (where portable installs land)
    if (-not $found) {
        $wingetPkgs = Join-Path $env:LOCALAPPDATA "Microsoft\WinGet\Packages"
        if (Test-Path $wingetPkgs) {
            $luaPkg = Get-ChildItem $wingetPkgs -Directory -Filter "LuaLS.lua-language-server_*" -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($luaPkg) {
                # Find the bin directory containing lua-language-server.exe
                $luaExe = Get-ChildItem $luaPkg.FullName -Recurse -Filter "lua-language-server.exe" -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($luaExe) {
                    Add-UserPath $luaExe.DirectoryName
                    $found = $true
                }
            }
        }
    }

    # Also search common winget install location under LinkPackages
    if (-not $found) {
        $linkPkgs = Join-Path $env:LOCALAPPDATA "Microsoft\WinGet\LinkPackages"
        if (Test-Path $linkPkgs) {
            $luaExe = Get-ChildItem $linkPkgs -Recurse -Filter "lua-language-server.exe" -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($luaExe) {
                Add-UserPath $luaExe.DirectoryName
                $found = $true
            }
        }
    }

    # Refresh PATH from registry to pick up winget's changes
    $env:Path = [System.Environment]::GetEnvironmentVariable("Path", "Machine") + ";" + [System.Environment]::GetEnvironmentVariable("Path", "User")

    if (-not (Test-Command "lua-language-server")) {
        throw "lua-language-server installed but not found on PATH. Restart terminal and verify."
    }
}

# --- Auto-Detect OpenCode Config Path ---

function Detect-OpenCodeConfig {
    if ($env:XDG_CONFIG_HOME) {
        return $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath((Join-Path $env:XDG_CONFIG_HOME "opencode"))
    }
    return (Join-Path $env:USERPROFILE ".config\opencode")
}

function Test-InteractiveConsole {
    if ($InstallerInputPiped -or $env:CI -or $Host.Name -ne "ConsoleHost" -or -not [Environment]::UserInteractive) { return $false }
    foreach ($arg in [Environment]::GetCommandLineArgs() | Select-Object -Skip 1) {
        if ($arg -match '^[/-](?:f(?:ile)?|c(?:ommand)?|ec?|encodedcommand)$') { break }
        if ($arg -match '^[/-]noni' -and 'NonInteractive'.StartsWith($arg.Substring(1), [StringComparison]::OrdinalIgnoreCase)) { return $false }
    }
    try { return (-not [Console]::IsInputRedirected) -and (-not [Console]::IsOutputRedirected) } catch { return $false }
}

function Find-OpenCodeCli($requestedMajor) {
    $ErrorActionPreference = "Continue"
    foreach ($name in @("opencode", "opencode2")) {
        $command = Get-Command $name -CommandType Application,ExternalScript -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $command) { continue }
        try {
            $global:LASTEXITCODE = -1
            $output = (& $command.Source --version 2>$null | Out-String).Trim()
            if ($LASTEXITCODE -ne 0 -or $output -notmatch '^(?:opencode\s+)?v?(?<major>[12])\.\d+\.\d+(?:[-+][0-9A-Za-z.+-]+)?$') { continue }
            $major = $Matches.major
            if ($name -eq "opencode2" -and $major -ne "2") { continue }
            if ($requestedMajor -and $major -ne $requestedMajor) { continue }
            return @{ Name = $name; Major = $major; Version = $output }
        } catch { continue }
    }
    $target = if ($requestedMajor) { "V$requestedMajor" } else { "V1 or V2" }
    throw "No matching OpenCode $target executable found. Install it and confirm 'opencode --version' (or 'opencode2 --version' for V2), then rerun. See https://opencode.ai/download"
}

# --- Installation Steps ---

function Install-Git {
    Write-Info "Checking Git..."
    if (Test-Command "git") {
        $ver = (git --version) -replace "git version ", ""
        Write-Skip "Git v$ver already installed"
        $script:GitStatus = "skip"
        return
    }

    Write-Info "Installing Git via winget..."
    try {
        winget install Git.Git --accept-package-agreements --accept-source-agreements
        $env:Path = [System.Environment]::GetEnvironmentVariable("Path", "Machine") + ";" + [System.Environment]::GetEnvironmentVariable("Path", "User")

        if (Test-Command "git") {
            Write-Ok "Git installed"
            $script:GitStatus = "installed"
        } else {
            Write-Err "Git installation failed. Please install manually from https://git-scm.com"
        }
    } catch {
        Write-Err "Failed to install Git. Please install manually from https://git-scm.com"
    }
}

function Install-Bun {
    Write-Info "Checking Bun..."
    if (Test-Command "bun") {
        $ver = bun --version
        Write-Skip "Bun v$ver already installed"
        $script:BunStatus = "skip"
        return
    }

    if ($env:OPENCODE_JCE_ALLOW_UNVERIFIED_DOWNLOAD -ne "1") {
        throw "Bun bootstrap has no pinned checksum. Install Bun manually from https://bun.sh/docs/installation or explicitly set OPENCODE_JCE_ALLOW_UNVERIFIED_DOWNLOAD=1."
    }
    Write-Warn "Installing Bun with explicitly allowed unverified bootstrap..."
    try {
        Invoke-RestMethod https://bun.sh/install.ps1 | Invoke-Expression
        $bunPath = Join-Path $env:USERPROFILE ".bun\bin"
        if (Test-Path -LiteralPath $bunPath) { $env:Path = "$bunPath;$env:Path" }

        if (Test-Command "bun") {
            Write-Ok "Bun installed: v$(bun --version)"
            $script:BunStatus = "installed"
        } else {
            Write-Err "Bun installation failed. Please restart PowerShell and re-run."
        }
    } catch {
        Write-Err "Failed to install Bun: $_"
    }
}

function Get-InstallSource {
    if (Test-Path Env:OPENCODE_JCE_INSTALL_SOURCE_DIR) {
        $sourcePath = $env:OPENCODE_JCE_INSTALL_SOURCE_DIR
        if ([string]::IsNullOrWhiteSpace($sourcePath)) { throw "OPENCODE_JCE_INSTALL_SOURCE_DIR is empty." }
        $source = Get-Item -LiteralPath $sourcePath
        if (-not $source.PSIsContainer -or $source.PSProvider.Name -ne "FileSystem") {
            throw "OPENCODE_JCE_INSTALL_SOURCE_DIR must point to a local checkout directory."
        }
        Write-Info "Using explicit checkout source (not release): $($source.FullName)"
        return $source.FullName
    }
    # Install immutable release tag and verify its commit before writing config.
    Write-Info "Downloading configuration from GitHub..."
    $ErrorActionPreference = "Continue"
    $releaseRefs = @(git ls-remote $RepoUrl "refs/tags/v$Version^{}" "refs/tags/v$Version" 2>$null)
    if ($LASTEXITCODE -ne 0) { throw "Failed to resolve release tag v$Version." }
    $peeledRef = $releaseRefs | Where-Object { $_ -match '\^\{\}$' } | Select-Object -First 1
    $releaseSha = if ($peeledRef) { ($peeledRef -split "\s+")[0] } elseif ($releaseRefs.Count -gt 0) { ($releaseRefs[0] -split "\s+")[0] } else { $null }
    if ($releaseSha -notmatch '^[a-f0-9]{40}$') { throw "Release tag v$Version has no resolvable commit SHA; refusing unverified install." }
    Invoke-NativeCommand "git" @("clone", "--depth", "1", "--branch", "v$Version", $RepoUrl, $TempDir)
    $actualSha = (git -C $TempDir rev-parse HEAD 2>$null | Out-String).Trim()
    if ($LASTEXITCODE -ne 0) { throw "Failed to read release commit SHA." }
    if ($actualSha -ne $releaseSha) { throw "Release integrity check failed for v$Version." }
    Write-Ok "Repository downloaded"
    return $TempDir
}

function Copy-InstallConfigSnapshot($from, $to, [string[]]$names) {
    foreach ($name in $names) {
        $item = Get-Item -LiteralPath (Join-Path $from $name) -Force -ErrorAction SilentlyContinue
        if (-not $item) { continue }
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Refusing symlinked installer path: $($item.FullName)" }
        $destination = Join-Path $to $name
        if ($item.PSIsContainer) {
            [IO.Directory]::CreateDirectory($destination) | Out-Null
            Copy-InstallConfigSnapshot $item.FullName $destination @(Get-ChildItem -LiteralPath $item.FullName -Force | ForEach-Object Name)
        } else {
            Copy-Item -LiteralPath $item.FullName -Destination $destination -Force
        }
    }
}

function Deploy-Config {
    $TempDir = Get-InstallSource # Checkout input is never cleaned up by this function.
    $installDir = Join-Path $ConfigDir "cli"
    $bunPath = Join-Path $env:USERPROFILE ".bun\bin"
    $npmPath = Join-Path $env:APPDATA "npm"
    foreach ($destination in @($installDir, $bunPath, $npmPath)) {
        for ($path = $destination; $path; $path = Split-Path -Parent $path) {
            $item = Get-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
            if ($item -and (-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint))) {
                throw "Installer requires a non-symlink directory: $path"
            }
        }
    }
    $id = [IO.Path]::GetRandomFileName()
    $stagingDir = Join-Path (Split-Path -Parent $ConfigDir) ".jce-stage-$id"
    $backupDir = "$ConfigDir.backup.$id"
    $previousCli = Join-Path $backupDir "cli"
    $shim = Join-Path $bunPath "opencode-jce.cmd"
    $newShim = Join-Path $bunPath ".opencode-jce-$id.cmd"
    if (Test-Path Env:OPENCODE_JCE_INSTALL_SOURCE_DIR) {
        $prefix = $TempDir.TrimEnd('\') + '\'
        foreach ($path in @($ConfigDir, $bunPath, $npmPath)) {
            if (($path.TrimEnd('\') + '\').StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) {
                throw "Installer output must be outside the explicit source checkout: $path"
            }
        }
        if ($prefix.StartsWith(($ConfigDir.TrimEnd('\') + '\'), [StringComparison]::OrdinalIgnoreCase)) {
            throw "Explicit source checkout must be outside the install config directory: $ConfigDir"
        }
    }
    $oldShims = @{}
    $payloadActivated = $false
    $mergeStarted = $false
    $shimActivated = $false
    $configExisted = Test-Path -LiteralPath $ConfigDir
    # These are the destinations owned by scripts/merge-config.ts.
    $managed = @("profiles", "prompts", "skills", "mcp.json", "agents.json", "lsp.json", "opencode.json", "tui.json", "cli.json", "AGENTS.md", "fallback.json")
    $invalidPattern = '^(opencode|tui|cli)\.json\.invalid-'
    try {
        Write-Info "Staging opencode-jce payload and dependencies..."
        [IO.Directory]::CreateDirectory($stagingDir) | Out-Null
        Copy-Item -LiteralPath (Join-Path $TempDir "config") -Destination (Join-Path $stagingDir "config") -Recurse
        foreach ($name in @("src", "schemas", "scripts", "package.json", "tsconfig.json")) {
            Copy-Item -LiteralPath (Join-Path $TempDir $name) -Destination $stagingDir -Recurse
        }
        foreach ($name in @("bun.lock", "bun.lockb", "package-lock.json")) {
            $lock = Join-Path $TempDir $name
            if (Test-Path -LiteralPath $lock) { Copy-Item -LiteralPath $lock -Destination $stagingDir }
        }
        Test-JceCliPayload $stagingDir
        if (-not (Test-Path -LiteralPath (Join-Path $stagingDir "scripts\merge-config.ts") -PathType Leaf)) { throw "Staged payload is missing scripts\merge-config.ts." }
        Push-Location -LiteralPath $stagingDir
        try {
            # bun install --ignore-scripts: never run release lifecycle scripts before activation.
            Invoke-NativeCommand "bun" @("install", "--ignore-scripts")
        } finally { Pop-Location }
        if (-not (Test-Path -LiteralPath (Join-Path $stagingDir "node_modules") -PathType Container)) { throw "CLI staging missing node_modules after bun install." }
        Invoke-NativeCommand "bun" @("run", (Join-Path $stagingDir "src\index.ts"), "--version")

        [IO.Directory]::CreateDirectory($backupDir) | Out-Null
        if ($configExisted) {
            $managed += @(Get-ChildItem -LiteralPath $ConfigDir -Force | Where-Object Name -Match $invalidPattern | ForEach-Object Name)
            Copy-InstallConfigSnapshot $ConfigDir $backupDir $managed
        }
        [IO.Directory]::CreateDirectory($bunPath) | Out-Null
        $cmdPath = (Join-Path $installDir "src\index.ts").Replace('%', '%%')
        Set-Content -LiteralPath $newShim -Value "@echo off`r`nsetlocal DisableDelayedExpansion`r`nbun run `"$cmdPath`" -- %*" -Encoding ASCII
        [IO.Directory]::CreateDirectory($ConfigDir) | Out-Null
        if (Test-Path -LiteralPath $installDir) { [IO.Directory]::Move($installDir, $previousCli) }
        [IO.Directory]::Move($stagingDir, $installDir)
        $payloadActivated = $true

        $mergeStarted = $true
        Deploy-ConfigSafe (Join-Path $installDir "config") $ConfigDir
        foreach ($path in @($shim, (Join-Path $bunPath "opencode-jce"), (Join-Path $bunPath "opencode-jce.bunx"), (Join-Path $bunPath "opencode-jce.exe"), (Join-Path $npmPath "opencode-jce"), (Join-Path $npmPath "opencode-jce.ps1"), (Join-Path $npmPath "opencode-jce.cmd"))) {
            if (Test-Path -LiteralPath $path) {
                $saved = "$path.jce-backup-$id"
                [IO.File]::Move($path, $saved)
                $oldShims[$path] = $saved
            }
        }
        [IO.File]::Move($newShim, $shim)
        $shimActivated = $true
        Invoke-NativeCommand $shim @("--version")
        Add-UserPath $bunPath
    } catch {
        $failure = $_
        $recoveryErrors = @()
        if ($shimActivated) {
            try { [IO.File]::Delete($shim) } catch { $recoveryErrors += $_ }
        }
        foreach ($path in $oldShims.Keys) {
            try { [IO.File]::Move($oldShims[$path], $path) } catch { $recoveryErrors += $_ }
        }
        try {
            if ($payloadActivated) { [IO.Directory]::Move($installDir, $stagingDir) }
            if (Test-Path -LiteralPath $previousCli) { [IO.Directory]::Move($previousCli, $installDir) }
        } catch { $recoveryErrors += $_ }
        if ($mergeStarted) {
            try {
                $managed += @(Get-ChildItem -LiteralPath $ConfigDir -Force | Where-Object Name -Match $invalidPattern | ForEach-Object Name)
                foreach ($name in ($managed | Select-Object -Unique)) {
                    $path = Join-Path $ConfigDir $name
                    if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Recurse -Force }
                }
                Copy-InstallConfigSnapshot $backupDir $ConfigDir $managed
            } catch { $recoveryErrors += $_ }
        }
        if (-not $configExisted -and (Test-Path -LiteralPath $ConfigDir)) {
            try {
                if (-not (Get-ChildItem -LiteralPath $ConfigDir -Force | Select-Object -First 1)) { [IO.Directory]::Delete($ConfigDir) }
            } catch { $recoveryErrors += $_ }
        }
        if ($recoveryErrors.Count) { throw "Installation failed: $failure. Rollback errors: $($recoveryErrors -join '; '). Preserve recovery files in '$backupDir' and shim backups ending in '.jce-backup-$id'." }
        throw $failure
    } finally {
        Remove-Item -LiteralPath $stagingDir -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $newShim -Force -ErrorAction SilentlyContinue
    }
    foreach ($saved in $oldShims.Values) { Remove-Item -LiteralPath $saved -Force -ErrorAction SilentlyContinue }
    if (Test-Path -LiteralPath $previousCli) { Remove-Item -LiteralPath $previousCli -Recurse -Force -ErrorAction SilentlyContinue }
    if ($configExisted) { Write-Info "Pre-install config backup: $backupDir" } else { Remove-Item -LiteralPath $backupDir -Force -ErrorAction SilentlyContinue }
    Write-Ok "Configuration deployed to: $ConfigDir"
    Write-Ok "Verified opencode-jce shim: $shim"
}

function Deploy-ConfigSafe($sourceDir, $targetDir) {
    $mergeScript = Join-Path $targetDir "cli\scripts\merge-config.ts"
    $ErrorActionPreference = "Continue"
    $output = & bun run $mergeScript $sourceDir $targetDir 2>&1
    if ($LASTEXITCODE -ne 0) { throw "Configuration merge failed (exit $LASTEXITCODE): $($output -join [Environment]::NewLine)" }
}

function Install-LspServers {
    Write-Host ""
    Write-Host "====================================================" -ForegroundColor Cyan
    Write-Host "       LSP Server Installation" -ForegroundColor Cyan
    Write-Host "====================================================" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "  Select LSP servers to install:" -ForegroundColor White
    Write-Host ""

    # Define LSP servers
    $lspServers = @(
        @{ Num=1;  Name="Python";       Cmd="pyright-langserver";          Install="npm install -g pyright" }
        @{ Num=2;  Name="TypeScript";    Cmd="typescript-language-server";  Install="npm install -g typescript-language-server typescript" }
        @{ Num=3;  Name="Rust";          Cmd="rust-analyzer";              Install="rustup component add rust-analyzer" }
        @{ Num=4;  Name="Go";            Cmd="gopls";                      Install="winget install -e --id GoLang.Go --accept-package-agreements --accept-source-agreements" }
        @{ Num=5;  Name="Docker";        Cmd="docker-langserver";          Install="npm install -g dockerfile-language-server-nodejs" }
        @{ Num=6;  Name="SQL";           Cmd="sql-language-server";        Install="npm install -g sql-language-server" }
        @{ Num=7;  Name="Java";          Cmd="jdtls";                      Install="winget install -e --id EclipseAdoptium.Temurin.21.JDK --accept-package-agreements --accept-source-agreements" }
        @{ Num=8;  Name="C/C++";         Cmd="clangd";                     Install="winget install -e --id LLVM.LLVM --accept-package-agreements --accept-source-agreements" }
        @{ Num=9;  Name="PHP";           Cmd="intelephense";               Install="npm install -g intelephense" }
        @{ Num=10; Name="Ruby";          Cmd="solargraph";                 Install="gem install solargraph" }
        @{ Num=11; Name="C#";            Cmd="csharp-ls";                  Install="dotnet tool install -g csharp-ls --version 0.15.0" }
        @{ Num=12; Name="Bash";          Cmd="bash-language-server";       Install="npm install -g bash-language-server" }
        @{ Num=13; Name="YAML";          Cmd="yaml-language-server";       Install="npm install -g yaml-language-server" }
        @{ Num=14; Name="HTML";          Cmd="vscode-html-language-server"; Install="npm install -g vscode-langservers-extracted" }
        @{ Num=15; Name="CSS";           Cmd="vscode-css-language-server";  Install="npm install -g vscode-langservers-extracted" }
        @{ Num=16; Name="Kotlin";        Cmd="kotlin-language-server";     Install="winget install -e --id fwcd.KotlinLanguageServer --accept-package-agreements --accept-source-agreements" }
        @{ Num=17; Name="Dart";          Cmd="dart";                       Install="winget install -e --id Google.DartSDK --accept-package-agreements --accept-source-agreements" }
        @{ Num=18; Name="Lua";           Cmd="lua-language-server";        Install="winget install -e --id LuaLS.lua-language-server --accept-package-agreements --accept-source-agreements" }
        @{ Num=19; Name="Svelte";        Cmd="svelteserver";               Install="npm install -g svelte-language-server" }
        @{ Num=20; Name="Vue";           Cmd="vue-language-server";        Install="npm install -g @vue/language-server" }
        @{ Num=21; Name="Terraform";     Cmd="terraform-ls";               Install="winget install -e --id HashiCorp.terraform-ls --accept-package-agreements --accept-source-agreements" }
        @{ Num=22; Name="Tailwind CSS";  Cmd="tailwindcss-language-server"; Install="npm install -g @tailwindcss/language-server" }
        @{ Num=23; Name="Zig";           Cmd="zls";                        Install="winget install -e --id zigtools.zls --accept-package-agreements --accept-source-agreements" }
        @{ Num=24; Name="Markdown";      Cmd="marksman";                   Install="winget install -e --id Artempyanykh.Marksman --accept-package-agreements --accept-source-agreements" }
        @{ Num=25; Name="TOML";          Cmd="taplo";                      Install="cargo install taplo-cli --features lsp" }
        @{ Num=26; Name="GraphQL";       Cmd="graphql-lsp";                Install="npm install -g graphql-language-service-cli" }
        @{ Num=27; Name="Elixir";        Cmd="elixir-ls";                  Install="npm install -g @elixir-tools/next-ls" }
        @{ Num=28; Name="Scala";         Cmd="metals";                     Install="cs install metals" }
    )

    # Show list with status
    $alreadyInstalled = @()
    foreach ($lsp in $lspServers) {
        $num = "$($lsp.Num)".PadLeft(2)
        if (Test-Command $lsp.Cmd) {
            Write-Host "  [OK] $num. $($lsp.Name)" -ForegroundColor Green -NoNewline
            Write-Host "  (already installed)" -ForegroundColor DarkGray
            $alreadyInstalled += $lsp.Num
        } else {
            Write-Host "  [ ] $num. $($lsp.Name)" -ForegroundColor White
        }
    }

    Write-Host ""
    Write-Host "  a = Install all    s = Skip all" -ForegroundColor Yellow
    Write-Host "  Or enter numbers:  1,2,4" -ForegroundColor Yellow
    Write-Host ""

    if (-not (Test-InteractiveConsole)) {
        Write-Warn "Non-interactive mode detected."
        Write-Info "Skipping LSP installation. Merging any already-installed LSPs..."
        Merge-LspToOpenCodeConfig
        return
    }

    $choice = Read-Host "  Your choice"

    # Parse choice
    $selected = @()

    switch -Regex ($choice) {
        "^[aA]$" {
            foreach ($lsp in $lspServers) {
                if ($alreadyInstalled -notcontains $lsp.Num) {
                    $selected += $lsp
                }
            }
        }
        "^[sS]?$" {
            Write-Info "Skipping LSP installation."
            Merge-LspToOpenCodeConfig
            return
        }
        default {
            $nums = $choice -split "," | ForEach-Object { $_.Trim() }
            foreach ($n in $nums) {
                if ($n -match "^\d+$") {
                    $num = [int]$n
                    $lsp = $lspServers | Where-Object { $_.Num -eq $num }
                    if ($lsp) {
                        if ($alreadyInstalled -contains $num) {
                            Write-Skip "$($lsp.Name) already installed, skipping."
                        } else {
                            $selected += $lsp
                        }
                    } else {
                        Write-Warn "Invalid selection: $n (skipped)"
                    }
                }
            }
        }
    }

    if ($selected.Count -eq 0) {
        Write-Info "No new LSP servers to install."
        Merge-LspToOpenCodeConfig
        return
    }

    Write-Host ""
    Write-Info "Installing $($selected.Count) LSP server(s)..."
    Write-Host ""

    $installedCount = 0
    $failedCount = 0

    foreach ($lsp in $selected) {
        Write-Host "  Installing $($lsp.Name)... " -NoNewline
        try {
            switch ($lsp.Name) {
                "Rust" { Install-RustAnalyzer }
                "Go" { Install-GoLsp }
                "Java" { Install-Jdtls }
                "C/C++" { Install-Clangd }
                "C#" { Install-CSharpLsp }
                "Lua" { Install-LuaLsp }
                default {
                    Invoke-InstallCommand $lsp.Install
                    if (-not (Test-Command $lsp.Cmd)) { throw "$($lsp.Cmd) not found after install" }
                }
            }
            Write-Host "[OK]" -ForegroundColor Green
            $installedCount++
        } catch {
            Write-Host "[FAIL]" -ForegroundColor Yellow
            Write-Warn "  Command: $($lsp.Install)"
            Write-Warn "  Error: $($_.Exception.Message)"
            $failedCount++
        }
    }

    $script:LspInstalled = $installedCount

    Write-Host ""
    if ($installedCount -gt 0) {
        Write-Ok "$installedCount LSP server(s) installed successfully."
    }
    if ($failedCount -gt 0) {
        Write-Warn "$failedCount LSP server(s) failed. Install them manually later."
    }

    # Merge installed LSP servers into opencode.json
    Merge-LspToOpenCodeConfig
}

function Merge-LspToOpenCodeConfig {
    Write-Info "Merging LSP config into opencode.json..."

    $installDir = Join-Path $ConfigDir "cli"
    if (Test-Path (Join-Path $installDir "src\index.ts")) {
        try {
            $prevEA = $ErrorActionPreference
            $ErrorActionPreference = "Continue"
            $output = bun run (Join-Path $installDir "src\index.ts") setup --merge-lsp 2>&1
            $ErrorActionPreference = $prevEA
            if ($LASTEXITCODE -ne 0) { throw "LSP merge failed (exit $LASTEXITCODE): $output" }
            Write-Ok "LSP servers merged into opencode.json"
        } catch {
            Write-Warn "Could not merge LSP config. Run 'opencode-jce setup --merge-lsp' manually."
        }
    } else {
        Write-Warn "CLI not found for LSP merge. Run 'opencode-jce setup --merge-lsp' after install."
    }
}

function Write-Summary($openCode) {
    Write-Host ""
    Write-Host "====================================================" -ForegroundColor Green
    Write-Host "       OpenCode JCE - Installed!" -ForegroundColor Green
    Write-Host "====================================================" -ForegroundColor Green

    if (Test-Path Env:OPENCODE_JCE_INSTALL_SOURCE_DIR) {
        Write-Host "  [INFO] Source       - explicit checkout" -ForegroundColor Yellow
    } elseif ($GitStatus -eq "installed") {
        Write-Host "  [OK] Git            - installed" -ForegroundColor Green
    } else {
        Write-Host "  [OK] Git            - already present" -ForegroundColor Green
    }

    if ($BunStatus -eq "installed") {
        Write-Host "  [OK] Bun            - installed" -ForegroundColor Green
    } else {
        Write-Host "  [OK] Bun            - already present" -ForegroundColor Green
    }

    Write-Host "  [OK] OpenCode CLI   - $($openCode.Name): $($openCode.Version)" -ForegroundColor Green
    Write-Host "  [OK] OpenCode V$($openCode.Major) config merged" -ForegroundColor Green
    Write-Host "  [INFO] MCP runtime connectivity not checked" -ForegroundColor Yellow
    if ($LspInstalled -gt 0) {
        Write-Host "  [OK] LSP Servers    - $LspInstalled installed" -ForegroundColor Green
    }
    Write-Host "====================================================" -ForegroundColor Green
    Write-Host ""
    Write-Host "  Get started:  $($openCode.Name)" -ForegroundColor White
    Write-Host "  Manage:       opencode-jce --help" -ForegroundColor White
    Write-Host ""

    if ($BunStatus -eq "installed") {
        Write-Warn "You may need to restart PowerShell for PATH changes to take effect."
    }

}

function Select-OpenCodeVersion {
    $requested = $env:OPENCODE_JCE_OPENCODE_MAJOR
    if ($requested -and $requested -notin @("1", "2")) { throw "OPENCODE_JCE_OPENCODE_MAJOR must be 1 or 2." }
    if (-not $requested -and (Test-InteractiveConsole)) {
        $choice = Read-Host "OpenCode major [1/2/d (detect)]"
        if ($choice -in @("1", "2")) { $requested = $choice }
        elseif ($choice -and $choice -ne "d") { throw "Invalid selection. Choose 1, 2, or d." }
    }
    return (Find-OpenCodeCli $requested)
}

# --- Main ---
if ($PSVersionTable.PSVersion -lt [version]"5.1") { Write-Err "PowerShell 5.1+ required. Current: $($PSVersionTable.PSVersion)" }

Write-Banner
$previousMajor = $env:OPENCODE_JCE_OPENCODE_MAJOR
$previousExitCode = $global:LASTEXITCODE
try {
    $openCode = Select-OpenCodeVersion
    $env:OPENCODE_JCE_OPENCODE_MAJOR = $openCode.Major
    $ConfigDir = Detect-OpenCodeConfig
    Write-Info "Using $($openCode.Name): $($openCode.Version)"
    Write-Info "Config directory: $ConfigDir"
    if (-not (Test-Path Env:OPENCODE_JCE_INSTALL_SOURCE_DIR)) {
        Install-Git
    }
    Install-Bun
    Deploy-Config
    if (Test-InteractiveConsole) {
        try {
            $factoryDir = Join-Path $ConfigDir "factory-jce"
            Invoke-NativeCommand "bun" @("run", (Join-Path $ConfigDir "cli\src\index.ts"), "--", "factory", "export", "--output", $factoryDir, "--clean", "--sync-personal")
            Write-Ok "Factory Droid plugin package exported to: $factoryDir"
            Install-FactoryDroidPlugin $factoryDir
        } catch { Write-Warn "Factory Droid export failed. Run 'opencode-jce factory export' after install. $($_.Exception.Message)" }
        Install-LspServers
    } else { Write-Info "Non-interactive mode: skipped optional Factory Droid and LSP installation." }
    Write-Summary $openCode
} finally {
    $env:OPENCODE_JCE_OPENCODE_MAJOR = $previousMajor
    $global:LASTEXITCODE = $previousExitCode
    if (-not (Test-Path Env:OPENCODE_JCE_INSTALL_SOURCE_DIR) -and (Test-Path -LiteralPath $TempDir)) {
        Remove-Item -LiteralPath $TempDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}
