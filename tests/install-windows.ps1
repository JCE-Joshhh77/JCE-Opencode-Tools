# Run with Windows PowerShell 5.1: powershell -NoProfile -NonInteractive -File tests/install-windows.ps1
$ErrorActionPreference = 'Stop'
$installer = Join-Path (Split-Path -Parent $PSScriptRoot) 'install.ps1'
$tokens = $null
$errors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($installer, [ref]$tokens, [ref]$errors)
if ($errors) { throw ($errors -join "`n") }
foreach ($definition in $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
    . ([scriptblock]::Create($definition.Extent.Text))
}

function Assert($condition, $what) { if (-not $condition) { throw "Assertion failed: $what" } }
function Assert-Fails([scriptblock]$action, $like) {
    try { & $action } catch { Assert ($_.Exception.Message -like $like) "Unexpected error: $_"; return }
    throw "Expected an error matching $like"
}
function New-FixtureDir($path) { [IO.Directory]::CreateDirectory($path) | Out-Null }
function New-FixtureFile($path, $text) { New-FixtureDir (Split-Path -Parent $path); [IO.File]::WriteAllText($path, $text) }

$root = Join-Path $env:TEMP ([IO.Path]::GetRandomFileName())
$before = @{}
$names = 'USERPROFILE','APPDATA','XDG_CONFIG_HOME','OPENCODE_JCE_INSTALL_SOURCE_DIR','OPENCODE_JCE_OPENCODE_MAJOR','OPENCODE_JCE_ALLOW_UNVERIFIED_DOWNLOAD','Path','CI'
foreach ($name in $names) { $before[$name] = [Environment]::GetEnvironmentVariable($name) }
try {
    $env:USERPROFILE = Join-Path $root 'home'
    $env:APPDATA = Join-Path $root 'appdata'
    $env:XDG_CONFIG_HOME = Join-Path $root 'fresh xdg'
    $env:CI = 'true'
    $env:OPENCODE_JCE_OPENCODE_MAJOR = $null
    $env:OPENCODE_JCE_ALLOW_UNVERIFIED_DOWNLOAD = $null
    $homeConfig = Join-Path $env:USERPROFILE '.config\opencode\opencode.json'
    New-FixtureFile $homeConfig 'untouched'
    $ConfigDir = Detect-OpenCodeConfig
    Assert ($ConfigDir -eq (Join-Path $env:XDG_CONFIG_HOME 'opencode')) 'fresh XDG wins over existing home config'
    Assert (-not (Test-InteractiveConsole)) 'CI must not prompt'

    $bin = Join-Path $root 'mock-bin'
    New-FixtureFile (Join-Path $bin 'opencode.cmd') "@echo off`r`necho 1.14.48"
    $second = Join-Path $bin 'opencode2.cmd'
    New-FixtureFile $second "@echo off`r`necho opencode v1.14.48"
    $env:Path = "$bin;$env:SystemRoot\System32"
    Assert ((Select-OpenCodeVersion).Major -eq '1') 'auto-detect verified V1'
    Assert-Fails { Find-OpenCodeCli 2 } '*No matching OpenCode V2 executable*'
    New-FixtureFile $second "@echo off`r`necho opencode v2.5.1`r`nexit /b 7"
    Assert-Fails { Find-OpenCodeCli 2 } '*No matching OpenCode V2 executable*'
    New-FixtureFile $second "@echo off`r`necho opencode v2.5.1"
    Assert ((Find-OpenCodeCli 2).Name -eq 'opencode2') 'verified V2 alternative'
    $env:OPENCODE_JCE_OPENCODE_MAJOR = '3'
    Assert-Fails { Select-OpenCodeVersion } '*must be 1 or 2*'
    $JceBinDir = Join-Path $root 'no-bun'
    Assert-Fails { Install-Bun } '*Bun bootstrap has no pinned checksum*'
    'PASS: actual Windows command resolution, major/exit checking, CI, XDG, Bun opt-in'

    $source = Join-Path $root 'checkout [source]'
    $env:OPENCODE_JCE_INSTALL_SOURCE_DIR = $source
    $TempDir = Join-Path $root 'unused release'
    New-FixtureFile (Join-Path $source 'config\cli-payload.txt') 'src/index.ts'
    New-FixtureFile (Join-Path $source 'src\index.ts') 'new-payload'
    New-FixtureFile (Join-Path $source 'scripts\merge-config.ts') 'fixture'
    New-FixtureFile (Join-Path $source 'package.json') '{}'
    New-FixtureFile (Join-Path $source 'tsconfig.json') '{}'
    New-FixtureDir (Join-Path $source 'schemas')
    $sourceHash = (Get-FileHash -LiteralPath (Join-Path $source 'src\index.ts')).Hash
    $config = Join-Path $ConfigDir 'opencode.json'
    $existingCli = Join-Path $ConfigDir 'cli\src\index.ts'
    $shim = Join-Path $env:USERPROFILE '.bun\bin\opencode-jce.cmd'
    $legacyShim = Join-Path $env:APPDATA 'npm\opencode-jce.ps1'
    $unrelated = Join-Path $ConfigDir 'user-custom.txt'
    New-FixtureFile $config 'old-config'
    New-FixtureFile $existingCli 'old-payload'
    New-FixtureFile $shim 'old-shim'
    New-FixtureFile $legacyShim 'old-legacy-shim'
    New-FixtureFile $unrelated 'user-content'

    function Add-UserPath($dir) {} # Do not write user registry PATH.
    function Invoke-NativeCommand($exe, [string[]]$arguments) {
        if ($arguments[0] -eq 'install') {
            Assert ((Get-Content $existingCli) -eq 'old-payload') 'dependencies precede payload activation'
            Assert ((Get-Content $config) -eq 'old-config') 'dependencies precede config merge'
            Assert ((Get-Content $shim) -eq 'old-shim') 'dependencies precede shim replacement'
            if ($mode -eq 'dependency') { throw 'dependency failure' }
            New-FixtureDir (Join-Path $PWD 'node_modules')
        } elseif ($exe -eq $shim -and $mode -eq 'shim') { throw 'shim failure' }
    }
    # Leave the real Deploy-ConfigSafe in use; fake Bun returns a real native exit code.
    $env:OPENCODE_JCE_OPENCODE_MAJOR = '1'
    foreach ($mode in 'dependency','merge','shim','success') {
        $exitCode = if ($mode -eq 'merge') { 8 } else { 0 }
        # bun run <script> <source> <target>
        $mockBun = "@echo off`r`nif not exist `"%~4\cli\node_modules`" exit /b 90`r`n> `"%~4\opencode.json`" echo merged-config`r`n> `"%~4\cli.json`" echo newly-added`r`nexit /b $exitCode"
        New-FixtureFile (Join-Path $bin 'bun.cmd') $mockBun
        if ($mode -eq 'success') {
            Deploy-Config
            Assert ((Get-Content $config) -eq 'merged-config') 'successful merge committed'
            Assert ((Get-Content $existingCli) -eq 'new-payload') 'new payload active'
            Assert ((Get-Content $shim -Raw) -match 'bun run') 'new shim active'
        } else {
            $pattern = if ($mode -eq 'merge') { '*Configuration merge failed (exit 8)*' } else { "*$mode failure*" }
            Assert-Fails { Deploy-Config } $pattern
            Assert ((Get-Content $config) -eq 'old-config') 'old config intact/restored'
            Assert ((Get-Content $existingCli) -eq 'old-payload') 'previous payload intact/restored'
            Assert ((Get-Content $shim) -eq 'old-shim') 'previous shim intact/restored'
            Assert ((Get-Content $legacyShim) -eq 'old-legacy-shim') 'legacy shim intact/restored'
            Assert (-not (Test-Path -LiteralPath (Join-Path $ConfigDir 'cli.json'))) 'new config files removed on failure'
        }
        Assert ((Get-Content $unrelated) -eq 'user-content') 'unrelated config untouched'
        Assert ((Get-Content $homeConfig) -eq 'untouched') 'fallback home config untouched'
        Assert ((Get-FileHash -LiteralPath (Join-Path $source 'src\index.ts')).Hash -eq $sourceHash) 'checkout content unchanged'
        Assert (-not (Test-Path -LiteralPath (Join-Path $source 'node_modules'))) 'checkout dependencies untouched'
        "PASS: $mode path"
    }
} finally {
    foreach ($name in $names) { [Environment]::SetEnvironmentVariable($name, $before[$name]) }
    if (Test-Path -LiteralPath $root) { Remove-Item -LiteralPath $root -Recurse -Force }
}
