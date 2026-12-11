# Main program for windows.bat (Windows PowerShell 5.1 or newer).
# Installs Claude Desktop if missing. Existing Claude apps, settings and policies are left alone.
# Claude Desktop is started without gateway environment variables.
param([Parameter(Mandatory = $true)][string]$Kit)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'   # Invoke-WebRequest is 10x slower with the progress bar
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

function Say([string]$m)  { Write-Host $m }
function Step([string]$m) { Write-Host "==> $m" -ForegroundColor Green }
function Warn([string]$m) { Write-Host "!!  $m" -ForegroundColor Yellow }
function Fail([string]$m) { Write-Host "ERROR: $m" -ForegroundColor Red; exit 1 }

# ---------- paths ----------
$Kit = (Resolve-Path -LiteralPath $Kit).Path.TrimEnd('\')
$Scripts = Join-Path $Kit 'scripts'
$Models  = Join-Path $Kit 'models'
$Data    = Join-Path $Kit 'data'
$Work    = Join-Path $Kit 'workspace'

$cpu = $env:PROCESSOR_ARCHITEW6432; if (-not $cpu) { $cpu = $env:PROCESSOR_ARCHITECTURE }
if ($cpu -eq 'ARM64') { Warn 'Windows on ARM: using the x64 tools, which Windows runs through emulation.' }
elseif ($cpu -ne 'AMD64') { Fail "unsupported CPU: $cpu (64-bit Windows is required)" }
$Plat = 'windows-x64'
$RT = Join-Path $Kit "runtime\$Plat"
$Utf8 = New-Object System.Text.UTF8Encoding($false)   # no BOM: the same files are read by bash

# ---------- settings files ----------
$V = @{}
foreach ($line in [IO.File]::ReadAllLines((Join-Path $Scripts 'versions.env'))) {
  $l = $line.Trim()
  if ($l -eq '' -or $l.StartsWith('#')) { continue }
  $i = $l.IndexOf('='); if ($i -gt 0) { $V[$l.Substring(0, $i)] = $l.Substring($i + 1) }
}

function Read-KV([string]$file, [string]$key) {
  if (-not (Test-Path -LiteralPath $file)) { return '' }
  $val = ''
  foreach ($line in [IO.File]::ReadAllLines($file)) { if ($line.StartsWith("$key=")) { $val = $line.Substring($key.Length + 1).Trim() } }
  return $val
}
function Write-KV([string]$file, [string]$key, [string]$value) {
  $lines = @()
  if (Test-Path -LiteralPath $file) { $lines = @([IO.File]::ReadAllLines($file) | Where-Object { -not $_.StartsWith("$key=") }) }
  $lines += "$key=$value"
  [IO.File]::WriteAllText($file, (($lines -join "`n") + "`n"), $Utf8)
}

# ---------- checks ----------
try { $probe = Join-Path $Kit ".kit-write-test.$PID"; [IO.File]::WriteAllText($probe, 'x'); Remove-Item -LiteralPath $probe }
catch { Fail "the kit folder is read-only here ($Kit)" }
try {
  # DriveInfo answers at once; Get-Volume takes about 2 seconds.
  $fs = ([IO.DriveInfo]$Kit.Substring(0, 3)).DriveFormat
  if ($fs -eq 'FAT32' -or $fs -eq 'FAT') { Warn 'This drive is FAT32: files over 4 GB fail and it is slow. exFAT is recommended.' }
} catch { }
foreach ($d in @("$Models\freellmapi", "$Data\logs", "$Data\run", "$Data\claude-config", "$Data\claude-desktop", $Work)) {
  New-Item -ItemType Directory -Force -Path $d | Out-Null
}

# ---------- downloads ----------
function Get-Download([string]$url, [string]$out, [string]$sha) {
  if ((Test-Path -LiteralPath $out) -and $sha -and ((Get-FileHash -Algorithm SHA256 -LiteralPath $out).Hash.ToLower() -eq $sha)) { return }
  Say "    downloading $(Split-Path $out -Leaf) ..."
  $part = "$out.part"
  $ok = $false
  for ($try = 1; $try -le 3 -and -not $ok; $try++) {
    try { Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $part; $ok = $true }
    catch { if ($try -eq 3) { Fail "download failed: $url ($($_.Exception.Message))" }; Start-Sleep -Seconds 2 }
  }
  if ($sha) {
    $got = (Get-FileHash -Algorithm SHA256 -LiteralPath $part).Hash.ToLower()
    if ($got -ne $sha) { Remove-Item -LiteralPath $part -Force; Fail "checksum mismatch for $(Split-Path $out -Leaf): expected $sha, got $got" }
  }
  Move-Item -LiteralPath $part -Destination $out -Force
}

# Copy a folder assembled in %TEMP% into the kit. robocopy copes with long node_modules paths.
function Copy-Tree([string]$src, [string]$dst) {
  $partial = "$dst.partial"
  if (Test-Path -LiteralPath $partial) { Remove-Tree $partial }
  # /R:0 /W:0: on exFAT robocopy cannot set the "archive" attribute on many files (ERROR 87). The
  # file itself is copied and the exit code stays below 8, but every retry waits, which turned
  # copying Node.js (2,000 files) to a USB stick from under a minute into more than an hour.
  & robocopy.exe $src $partial /E /NFL /NDL /NJH /NJS /NP /R:0 /W:0 | Out-Null
  if ($LASTEXITCODE -ge 8) { Fail "copy to the kit failed (robocopy code $LASTEXITCODE; is the drive full?)" }
  if (Test-Path -LiteralPath $dst) { Remove-Tree $dst }
  Rename-Item -LiteralPath $partial -NewName (Split-Path $dst -Leaf)
}
function Remove-Tree([string]$path) {
  # rmdir alone fails on paths longer than 260 characters; mirroring an empty folder does not.
  $empty = Join-Path $env:TEMP "claude-kit-empty-$PID"
  New-Item -ItemType Directory -Force -Path $empty | Out-Null
  # /R:1 /W:1: robocopy's default is a million retries 30 seconds apart, so one locked file would hang it.
  & robocopy.exe $empty $path /MIR /NFL /NDL /NJH /NJS /NP /R:1 /W:1 | Out-Null
  Remove-Item -LiteralPath $path -Recurse -Force -ErrorAction SilentlyContinue
  Remove-Item -LiteralPath $empty -Force -ErrorAction SilentlyContinue
}

function Invoke-Npm([string]$where, [string]$log, [string[]]$npmArgs) {
  Push-Location $where
  try {
    & cmd.exe /d /c "npm $($npmArgs -join ' ') > `"$log`" 2>&1"
    if ($LASTEXITCODE -ne 0) { Get-Content -LiteralPath $log -Tail 20 | Write-Host; Fail "npm $($npmArgs[0]) failed in $where" }
  } finally { Pop-Location }
}

function Test-Done([string]$n) { Test-Path -LiteralPath (Join-Path $RT ".done-$n") }
function Set-Done([string]$n) { [IO.File]::WriteAllText((Join-Path $RT ".done-$n"), (Get-Date -Format o), $Utf8) }

# ---------- one-time setup of runtime\windows-x64 ----------
function Install-Runtime {
  if (Test-Path -LiteralPath (Join-Path $RT '.ready')) { return }
  Step "First run on this system ($Plat): setting up runtime\$Plat (one time only)"
  Say  '    Only the Windows files are downloaded. Other systems set themselves up when you run the kit there.'
  if (-not (Get-Command tar.exe -ErrorAction SilentlyContinue)) { Fail 'tar.exe is missing: Windows 10 version 1803 or newer is required.' }
  New-Item -ItemType Directory -Force -Path $RT | Out-Null
  $T = Join-Path $env:TEMP ("claude-kit-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
  New-Item -ItemType Directory -Force -Path $T | Out-Null
  $env:npm_config_cache = "$T\npm-cache"; $env:npm_config_update_notifier = 'false'
  $env:npm_config_fund = 'false'; $env:npm_config_audit = 'false'; $env:PIP_CACHE_DIR = "$T\pip-cache"
  try {
    # Python
    if (-not (Test-Done python)) {
      Step "Python $($V.PY_VERSION)"
      $file = "cpython-$($V.PY_VERSION)+$($V.PY_TAG)-x86_64-pc-windows-msvc-install_only.tar.gz"
      Get-Download "https://github.com/astral-sh/python-build-standalone/releases/download/$($V.PY_TAG)/$($file.Replace('+','%2B'))" "$T\$file" $V.PY_SHA256_x86_64_pc_windows_msvc
      New-Item -ItemType Directory -Force -Path "$T\py" | Out-Null
      & tar.exe -xzf "$T\$file" -C "$T\py"; if ($LASTEXITCODE -ne 0) { Fail 'could not unpack Python' }
      Copy-Tree "$T\py\python" "$RT\python"
      & "$RT\python\python.exe" -c "import sys, ssl, sqlite3; print('    python', sys.version.split()[0], 'ok')"
      if ($LASTEXITCODE -ne 0) { Fail 'Python does not run from this drive' }
      Set-Done python
    }
    # Node.js
    if (-not (Test-Done node)) {
      Step "Node.js $($V.NODE_VERSION)"
      $file = "node-v$($V.NODE_VERSION)-win-x64.zip"
      Get-Download "https://nodejs.org/dist/v$($V.NODE_VERSION)/$file" "$T\$file" $V.NODE_SHA256_win_x64
      & tar.exe -xf "$T\$file" -C $T; if ($LASTEXITCODE -ne 0) { Fail 'could not unpack Node.js' }
      Copy-Tree "$T\node-v$($V.NODE_VERSION)-win-x64" "$RT\node"
      & "$RT\node\node.exe" -e "console.log('    node', process.version, 'ok')"
      if ($LASTEXITCODE -ne 0) { Fail 'Node.js does not run from this drive' }
      Set-Done node
    }
    # Git for Windows, portable (also provides bash.exe for Claude Code)
    if (-not (Test-Done git)) {
      Step "Git ($($V.PORTABLEGIT_FILE))"
      $exe = "$T\$($V.PORTABLEGIT_FILE)"
      Get-Download "https://github.com/git-for-windows/git/releases/download/$($V.PORTABLEGIT_TAG)/$($V.PORTABLEGIT_FILE)" $exe $V.PORTABLEGIT_SHA256
      $p = Start-Process -FilePath $exe -ArgumentList @("-o`"$T\git`"", '-y') -Wait -PassThru -WindowStyle Hidden
      if ($p.ExitCode -ne 0) { Fail 'could not unpack PortableGit' }
      Copy-Tree "$T\git" "$RT\git"
      & "$RT\git\cmd\git.exe" --version | Out-Null; if ($LASTEXITCODE -ne 0) { Fail 'git does not run from this drive' }
      Set-Done git
    }
    $env:PATH = "$RT\node;$RT\python;$RT\python\Scripts;$RT\git\cmd;$env:PATH"
    # FreeLLMAPI server
    if (-not (Test-Done freellmapi)) {
      Step "FreeLLMAPI $($V.FREELLMAPI_TAG) (built for Windows; takes a few minutes)"
      Get-Download "https://codeload.github.com/tashfeenahmed/freellmapi/tar.gz/refs/tags/$($V.FREELLMAPI_TAG)" "$T\freellmapi.tar.gz" $V.FREELLMAPI_SHA256
      New-Item -ItemType Directory -Force -Path "$T\fl" | Out-Null
      & tar.exe -xzf "$T\freellmapi.tar.gz" -C "$T\fl"; if ($LASTEXITCODE -ne 0) { Fail 'could not unpack FreeLLMAPI' }
      $src = (Get-ChildItem -Directory "$T\fl" | Select-Object -First 1).FullName
      Say '    installing build dependencies ...'
      Invoke-Npm $src "$T\fl-ci.log" @('ci', '--loglevel=error')
      Say '    building server and dashboard ...'
      Invoke-Npm $src "$T\fl-build1.log" @('run', 'build:server')
      Invoke-Npm $src "$T\fl-build2.log" @('run', 'build', '-w', 'client')
      $d = "$T\fl-deploy"
      New-Item -ItemType Directory -Force -Path "$d\server", "$d\client" | Out-Null
      Copy-Item -Recurse "$src\server\dist" "$d\server\dist"
      Copy-Item -Recurse "$src\client\dist" "$d\client\dist"
      Copy-Item "$src\package-lock.json" "$d\server\package-lock.json"
      & "$RT\node\node.exe" -e "const fs=require('fs');const p=JSON.parse(fs.readFileSync(process.argv[1],'utf8'));delete p.dependencies['@freellmapi/shared'];delete p.devDependencies;p.scripts={};fs.writeFileSync(process.argv[2],JSON.stringify(p,null,2));" "$src\server\package.json" "$d\server\package.json"
      if ($LASTEXITCODE -ne 0) { Fail 'could not prepare the FreeLLMAPI package' }
      Invoke-Npm "$d\server" "$T\fl-prod.log" @('install', '--omit=dev', '--loglevel=error')
      [IO.File]::WriteAllText("$d\VERSION", $V.FREELLMAPI_TAG, $Utf8)
      Copy-Tree $d "$RT\freellmapi"
      Set-Done freellmapi
    }
    # Claude Code CLI
    if (-not (Test-Done claude-code)) {
      Step "Claude Code $($V.CLAUDE_CODE_VERSION)"
      New-Item -ItemType Directory -Force -Path "$T\cc" | Out-Null
      Invoke-Npm "$T\cc" "$T\cc.log" @('install', '--prefix', "`"$T\cc`"", '--no-save', '--loglevel=error', "@anthropic-ai/claude-code@$($V.CLAUDE_CODE_VERSION)")
      # The ~300 MB program is installed twice (platform package and bin\claude.exe); keep only bin\claude.exe.
      if (-not (Test-Path -LiteralPath "$T\cc\node_modules\@anthropic-ai\claude-code\bin\claude.exe")) { Fail 'Claude Code installed, but its program file is missing' }
      Remove-Item -Recurse -Force -ErrorAction SilentlyContinue "$T\cc\node_modules\.bin"
      Get-ChildItem -Directory "$T\cc\node_modules\@anthropic-ai" -Filter 'claude-code-*' | Remove-Item -Recurse -Force
      Copy-Tree "$T\cc\node_modules" "$RT\claude-code\node_modules"
      $exe = "$RT\claude-code\node_modules\@anthropic-ai\claude-code\bin\claude.exe"
      if (-not (Test-Path -LiteralPath $exe)) { Fail 'Claude Code installed, but its program file is missing' }
      Set-Done claude-code
    }
    # Small .cmd launchers in runtime\windows-x64\bin (paths are relative, so the drive letter can change)
    $b = "$RT\bin"; New-Item -ItemType Directory -Force -Path $b | Out-Null
    $w = @{
      'node.cmd'    = '@"%~dp0..\node\node.exe" %*'
      'npm.cmd'     = '@"%~dp0..\node\node.exe" "%~dp0..\node\node_modules\npm\bin\npm-cli.js" %*'
      'npx.cmd'     = '@"%~dp0..\node\node.exe" "%~dp0..\node\node_modules\npm\bin\npx-cli.js" %*'
      'python.cmd'  = '@"%~dp0..\python\python.exe" %*'
      'python3.cmd' = '@"%~dp0..\python\python.exe" %*'
      'pip.cmd'     = '@"%~dp0..\python\python.exe" -m pip %*'
      'git.cmd'     = '@"%~dp0..\git\cmd\git.exe" %*'
      'bash.cmd'    = '@"%~dp0..\git\bin\bash.exe" %*'
      'claude.cmd'  = "@set DISABLE_AUTOUPDATER=1`r`n@`"%~dp0..\claude-code\node_modules\@anthropic-ai\claude-code\bin\claude.exe`" %*"
    }
    foreach ($k in $w.Keys) { [IO.File]::WriteAllText("$b\$k", $w[$k] + "`r`n", [Text.Encoding]::ASCII) }
    [IO.File]::WriteAllText((Join-Path $RT '.ready'), (Get-Date -Format o), $Utf8)
    Step "Setup for $Plat finished."
  } finally {
    Remove-Item -LiteralPath $T -Recurse -Force -ErrorAction SilentlyContinue
    foreach ($n in 'npm_config_cache','npm_config_update_notifier','npm_config_fund','npm_config_audit','PIP_CACHE_DIR') { Remove-Item "Env:$n" -ErrorAction SilentlyContinue }
  }
}

Install-Runtime

# ---------- settings shared by every OS (kept by reset) ----------
$KitEnv = "$Models\freellmapi\kit.env"
$Db = "$Models\freellmapi\freeapi.db"
$PidFile = "$Data\run\gateway.pid"
$Log = "$Data\logs\freellmapi.log"
$Node = "$RT\node\node.exe"
if (-not (Read-KV $KitEnv 'ENCRYPTION_KEY')) {
  Step 'Creating the encryption key for your provider keys (models\freellmapi\kit.env)'
  Write-KV $KitEnv 'ENCRYPTION_KEY' ((& $Node -e "console.log(require('crypto').randomBytes(32).toString('hex'))").Trim())
}
if (-not (Read-KV $KitEnv 'KIT_PORT')) { Write-KV $KitEnv 'KIT_PORT' $V.KIT_DEFAULT_PORT }
$Port = [int](Read-KV $KitEnv 'KIT_PORT')
$Base = "http://127.0.0.1:$Port"

function Test-Gateway { try { Invoke-WebRequest -UseBasicParsing -TimeoutSec 3 "$Base/api/ping" | Out-Null; $true } catch { $false } }
function Test-PortFree([int]$p) {
  try { $l = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback, $p); $l.Start(); $l.Stop(); $true } catch { $false }
}

# ---------- gateway ----------
$StartedHere = $false
function Start-Gateway {
  if (Test-Path -LiteralPath $PidFile) {
    $parts = ([IO.File]::ReadAllText($PidFile)).Trim() -split '\s+'
    if ($parts[0] -eq $env:COMPUTERNAME -and (Get-Process -Id ([int]$parts[1]) -ErrorAction SilentlyContinue) -and (Test-Gateway)) {
      Step "Gateway already running ($Base), reusing it"; return
    }
    if ($parts[0] -ne $env:COMPUTERNAME) {
      Warn "The kit was last running on '$($parts[0])' and was not shut down cleanly there."
      Warn 'If that computer still has it open, quit it there first: two computers must not use the same database at once.'
      if ((Read-Host 'Continue on this computer? [y/N]') -notmatch '^(y|yes)$') { exit 1 }
    }
    Remove-Item -LiteralPath $PidFile -Force
  }
  if (-not (Test-PortFree $Port)) {
    Fail "port $Port is already used by another program. Change KIT_PORT in models\freellmapi\kit.env (then re-import the Claude Desktop config) or close that program."
  }
  Step "Starting FreeLLMAPI gateway on $Base"
  $vars = @{
    NODE_ENV = 'production'; HOST = '127.0.0.1'; PORT = "$Port"; ENCRYPTION_KEY = (Read-KV $KitEnv 'ENCRYPTION_KEY')
    FREEAPI_DB_PATH = $Db; CLIENT_DIST = "$RT\freellmapi\client\dist"; FREEAPI_ENV_PATH = "$Data\run\no-dotenv"
    FREELLMAPI_INSTALL_METHOD = 'portable-kit'
  }
  foreach ($k in $vars.Keys) { Set-Item "Env:$k" $vars[$k] }
  try {
    $p = Start-Process -FilePath $Node -ArgumentList 'dist\index.js' -WorkingDirectory "$RT\freellmapi\server" `
      -WindowStyle Hidden -RedirectStandardOutput $Log -RedirectStandardError "$Data\logs\freellmapi-errors.log" -PassThru
  } finally { foreach ($k in $vars.Keys) { Remove-Item "Env:$k" -ErrorAction SilentlyContinue } }
  [IO.File]::WriteAllText($PidFile, "$env:COMPUTERNAME $($p.Id) $Port", $Utf8)
  $script:StartedHere = $true
  for ($i = 0; -not (Test-Gateway); $i++) {
    if ($p.HasExited -or $i -gt 90) {
      Get-Content -LiteralPath $Log, "$Data\logs\freellmapi-errors.log" -Tail 15 -ErrorAction SilentlyContinue | Write-Host
      Remove-Item -LiteralPath $PidFile -Force -ErrorAction SilentlyContinue
      Fail 'the gateway did not start (logs: data\logs\)'
    }
    Start-Sleep -Seconds 1
  }
  Say '    gateway is up'
}
function Stop-Gateway {
  if (-not $script:StartedHere) { return }
  if (Test-Path -LiteralPath $PidFile) {
    $gwPid = [int](([IO.File]::ReadAllText($PidFile)).Trim() -split '\s+')[1]
    Stop-Process -Id $gwPid -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $PidFile -Force -ErrorAction SilentlyContinue
  }
  $script:StartedHere = $false
  Say 'Gateway stopped.'
}

# ---------- unified key ----------
function Test-Key([string]$k) {
  try { Invoke-WebRequest -UseBasicParsing -TimeoutSec 10 -Headers @{ Authorization = "Bearer $k" } "$Base/v1/models" | Out-Null; $true } catch { $false }
}
function Confirm-Key {
  $script:Key = Read-KV $KitEnv 'UNIFIED_KEY'
  if ($script:Key -and (Test-Key $script:Key)) { return }
  if ($script:Key) { Warn 'The saved FreeLLMAPI key is no longer accepted.' }
  Step 'One-time FreeLLMAPI setup in your browser'
  Say '    1. Create the dashboard account (first visit only).'
  Say '    2. Keys page: add API keys for the free providers you want (Groq, Gemini, ...).'
  Say "    3. Copy your unified key (starts with 'freellmapi-') and paste it here."
  if ($env:KIT_NO_BROWSER -ne '1') { Start-Process "$Base/" }
  Say "    Dashboard: $Base/"
  while ($true) {
    $k = (Read-Host 'Paste the FreeLLMAPI key (or press Enter to skip for now)') -replace '\s', ''
    if (-not $k) { $script:Key = ''; Warn 'Skipped: Claude Code cannot use the gateway until you add the key (menu option 4).'; return }
    if (Test-Key $k) { Write-KV $KitEnv 'UNIFIED_KEY' $k; $script:Key = $k; Say '    key saved in models\freellmapi\kit.env'; return }
    Warn 'That key was not accepted by the gateway. Try again.'
  }
}

# ---------- Claude Desktop (optional; the kit never configures it for you) ----------
$DesktopJson = "$Data\claude-desktop\freellmapi-gateway.json"
function Write-DesktopConfig {
  if (-not $script:Key) { Remove-Item -LiteralPath $DesktopJson -ErrorAction SilentlyContinue; return }
  $json = "{`n  `"inferenceProvider`": `"gateway`",`n  `"inferenceGatewayBaseUrl`": `"$Base`",`n  `"inferenceGatewayApiKey`": `"$($script:Key)`",`n  `"inferenceGatewayAuthScheme`": `"bearer`"`n}`n"
  [IO.File]::WriteAllText($DesktopJson, $json, $Utf8)
}
function Show-DesktopHelp {
  Say ''
  Say 'Use the gateway in your own Claude Desktop (optional, your choice)'
  Say '  Option 2 already opens a separate kit window that uses the gateway. Only do this if you'
  Say '  want the gateway inside your normal Claude app. Claude Desktop has two modes: your normal'
  Say "  Claude.ai sign-in, or a third-party gateway. Each mode keeps its own chat list; switching"
  Say "  hides the other mode's chats but does not delete them, and you can switch back."
  Say '  To add the gateway: Claude Desktop > Developer > Configure Third-Party Inference >'
  Say '  Import configuration, and pick:'
  Say "     $DesktopJson"
  Say '  Or type the values in by hand:'
  Say '     Inference provider: Gateway'
  Say "     Gateway base URL:   $Base        (no /v1 at the end)"
  $shown = $script:Key; if (-not $shown) { $shown = '<add your FreeLLMAPI key first: option 4>' }
  Say "     API key:            $shown"
  Say '  Keep this kit window open while you use it: the gateway runs here.'
  Say ''
}
# Is Claude Desktop installed? The program file is checked first (fast); the Start menu
# (slower) catches installs whose program file cannot be read.
function Find-Desktop {
  $exe = Find-DesktopExe
  if ($exe) { return $exe }
  $exe = "$env:LOCALAPPDATA\AnthropicClaude\claude.exe"
  if (Test-Path -LiteralPath $exe) { return $exe }
  $app = Get-StartApps -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq 'Claude' } | Select-Object -First 1
  if ($app) { return "shell:AppsFolder\$($app.AppID)" }
}

function Install-Desktop {
  if (Find-Desktop) { return $true }
  try {
    Step 'Claude Desktop is missing. Installing it now.'
    $arch = if ($cpu -eq 'ARM64') { 'arm64' } else { 'x64' }
    $temp = Join-Path $env:TEMP ("claude-desktop-" + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $temp | Out-Null
    $package = Join-Path $temp 'Claude.msix'
    $url = "$($V['CLAUDE_DESKTOP_DOWNLOAD'])/win32/$arch/msix/latest/redirect"
    Say '    downloading Claude.msix ...'
    Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $package -TimeoutSec 600 | Out-Null
    # Check that Anthropic signed it before installing; Windows then validates it again and
    # installs it for the current user only.
    $sig = Get-AuthenticodeSignature -LiteralPath $package
    if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch '(^|, )O="?Anthropic, PBC"?(,|$)') {
      throw "the downloaded package is not signed by Anthropic (signature: $($sig.Status))"
    }
    if (-not (Find-Desktop)) { Add-AppxPackage -Path $package }
    Step 'Claude Desktop is installed.'
    return $true
  } catch {
    Warn "Claude Desktop setup failed: $($_.Exception.Message)"
    return $false
  } finally {
    if ($temp) { Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue }
  }
}

# The program file of the installed Claude Desktop: the MSIX (Store/installer) package first,
# then the older per-user Squirrel install. Empty if neither is there.
function Find-DesktopExe {
  $msix = Get-AppxPackage -Name 'Claude' -ErrorAction SilentlyContinue |
    Where-Object { $_.PackageFamilyName -eq 'Claude_pzs8sxrjxfjjc' } |
    Sort-Object { [version]$_.Version } -Descending | Select-Object -First 1
  if ($msix) {
    $exe = Join-Path $msix.InstallLocation 'app\claude.exe'
    if (Test-Path -LiteralPath $exe) { return $exe }
  }
  $squirrel = Get-ChildItem -Directory -LiteralPath "$env:LOCALAPPDATA\AnthropicClaude" -Filter 'app-*' -ErrorAction SilentlyContinue |
    Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'claude.exe') } |
    Sort-Object { try { [version]$_.Name.Substring(4) } catch { [version]'0.0' } } -Descending | Select-Object -First 1
  if ($squirrel) { return (Join-Path $squirrel.FullName 'claude.exe') }
}

# The kit window: a second Claude Desktop instance whose data lives in data\claude-desktop\windows\.
# On Windows the app keeps gateway-mode data in %LOCALAPPDATA%\Claude-3p whatever --user-data-dir
# says, and moves an old %APPDATA%\Claude-3p into it. So the kit starts claude.exe directly with
# LOCALAPPDATA and APPDATA pointing into the kit, for that one process only. Your own Claude app,
# its sign-in and its chats are separate and are never started or changed by the kit.
$KitWin      = "$Data\claude-desktop\windows"
$KitProfile  = "$KitWin\Claude"
$KitLocal    = "$KitWin\LocalAppData"
$KitRoaming  = "$KitWin\AppData"
$Kit3p       = "$KitLocal\Claude-3p"

function Test-KitWindowRunning {
  $needle = "--user-data-dir=$KitProfile"
  $procs = Get-CimInstance Win32_Process -Filter "Name = 'claude.exe'" -ErrorAction SilentlyContinue
  foreach ($p in $procs) {
    if ($p.CommandLine -and $p.CommandLine.IndexOf($needle, [StringComparison]::OrdinalIgnoreCase) -ge 0) { return $true }
  }
  return $false
}

# Point the kit window at the gateway. Written before every start because the app re-seals the
# key for this computer, which another computer cannot read.
# The kit window runs as your installed Claude package, so two settings keep it off shared state:
#   isLocalDevMcpEnabled=false  otherwise it registers its Chrome-extension native host under
#                               HKCU\Software\...\NativeMessagingHosts, pointing your browsers at the kit.
#   disableAutoUpdates=true     otherwise it updates your installed Claude package (your own app
#                               still updates itself as usual).
#   desktopHome=no-vm           chat without the Cowork VM. The VM service is a Windows service that
#                               looks for the VM in your real %LOCALAPPDATA%\Claude-3p, not the kit's,
#                               so the VM cannot start from the kit (and would download ~9 GB for nothing).
function Write-KitWindowConfig {
  $lib = "$Kit3p\configLibrary"
  $idFile = "$Data\claude-desktop\kit-window-id"
  $id = ''
  if (Test-Path -LiteralPath $idFile) { $id = ([IO.File]::ReadAllText($idFile)).Trim() }
  if ($id -notmatch '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$') {
    $id = [Guid]::NewGuid().ToString()
    [IO.File]::WriteAllText($idFile, "$id`n", $Utf8)
  }
  foreach ($d in @($KitProfile, $KitRoaming, $lib)) { New-Item -ItemType Directory -Force -Path $d | Out-Null }
  [IO.File]::WriteAllText("$lib\_meta.json",
    "{`"appliedId`":`"$id`",`"entries`":[{`"id`":`"$id`",`"name`":`"FreeLLMAPI (portable kit)`",`"provider`":`"gateway`"}]}`n", $Utf8)
  $json = "{`n  `"inferenceProvider`": `"gateway`",`n  `"inferenceGatewayBaseUrl`": `"$Base`",`n" +
          "  `"inferenceGatewayApiKey`": `"$($script:Key)`",`n  `"inferenceGatewayAuthScheme`": `"bearer`",`n" +
          "  `"isLocalDevMcpEnabled`": false,`n  `"disableAutoUpdates`": true,`n  `"desktopHome`": `"no-vm`"`n}`n"
  [IO.File]::WriteAllText("$lib\$id.json", $json, $Utf8)
}

function Open-Desktop {
  if (-not $script:Key) { Warn 'Add your FreeLLMAPI key first (option 4).'; return }
  if (-not (Install-Desktop)) { return }
  $exe = Find-DesktopExe
  if (-not $exe) {
    Warn 'Claude Desktop is installed, but its program file could not be found, so the kit window cannot open.'
    Show-DesktopHelp
    return
  }
  # Never start a second copy on the same data folder: two copies writing the same chats can damage them.
  if (Test-KitWindowRunning) { Say "The kit's Claude window is already open. Switch to it (it uses the gateway models)."; return }
  try { Write-KitWindowConfig } catch { Warn "Could not write the kit window settings in ${Kit3p}: $($_.Exception.Message)"; return }
  Step "Opening the kit's Claude window (gateway $Base)"
  Say  "    Data folder: $KitWin"
  Say  '    Your own Claude app is not changed and keeps its own chats.'
  # Start claude.exe itself (not the Start-menu entry): only a direct start passes the environment on.
  # Its output goes to a log file; otherwise it holds on to this console and prints into the menu.
  $set  = @{ LOCALAPPDATA = $KitLocal; APPDATA = $KitRoaming }
  $drop = @('ANTHROPIC_BASE_URL', 'ANTHROPIC_AUTH_TOKEN', 'ANTHROPIC_API_KEY', 'CLAUDE_CONFIG_DIR', 'CLAUDE_USER_DATA_DIR')
  $saved = @{}
  foreach ($n in @($set.Keys) + $drop) { $saved[$n] = [Environment]::GetEnvironmentVariable($n, 'Process') }
  try {
    foreach ($n in $set.Keys) { [Environment]::SetEnvironmentVariable($n, $set[$n], 'Process') }
    foreach ($n in $drop) { [Environment]::SetEnvironmentVariable($n, $null, 'Process') }
    Start-Process -FilePath $exe -ArgumentList "`"--user-data-dir=$KitProfile`"" -WorkingDirectory $KitWin `
      -RedirectStandardOutput "$Data\logs\claude-desktop.log" -RedirectStandardError "$Data\logs\claude-desktop-errors.log" | Out-Null
  } catch {
    Warn "Could not start Claude Desktop ($exe): $($_.Exception.Message)"; Show-DesktopHelp
  } finally {
    foreach ($n in $saved.Keys) { [Environment]::SetEnvironmentVariable($n, $saved[$n], 'Process') }
  }
}

# ---------- Claude Code terminal (isolated from your own %USERPROFILE%\.claude) ----------
function Open-KitTerminal {
  if (-not $script:Key) { Warn 'Add your FreeLLMAPI key first (option 4).'; return }
  $cmd = "$Data\run\kit-shell.cmd"
  $lines = @(
    '@echo off', 'title Claude Code (portable kit)',
    "set `"PATH=$RT\bin;$RT\git\cmd;%PATH%`"",
    "set `"ANTHROPIC_BASE_URL=$Base`"",
    "set `"ANTHROPIC_AUTH_TOKEN=$($script:Key)`"", 'set "ANTHROPIC_API_KEY="',
    "set `"CLAUDE_CONFIG_DIR=$Data\claude-config`"",
    "set `"CLAUDE_CODE_GIT_BASH_PATH=$RT\git\bin\bash.exe`"",
    'set "CLAUDE_CODE_AUTO_MODE_SERVER=0"', 'set "DISABLE_AUTOUPDATER=1"',
    "set `"npm_config_cache=$Data\npm-cache`"", "set `"PIP_CACHE_DIR=$Data\pip-cache`"",
    "cd /d `"$Work`"",
    'echo Claude Code terminal: type claude to start. Close this window when done.',
    'echo Uses the FreeLLMAPI gateway and the kit''s own settings (data\claude-config), not your own .claude folder.'
  )
  [IO.File]::WriteAllText($cmd, ($lines -join "`r`n") + "`r`n", [Text.Encoding]::ASCII)
  Start-Process cmd.exe -ArgumentList @('/k', "`"$cmd`"")
}

# ---------- main ----------
try {
  if (-not (Install-Desktop)) { Warn 'Use option 2 to retry Claude Desktop setup.' }
  Start-Gateway
  Confirm-Key
  Write-DesktopConfig
  while ($true) {
    Say ''
    Say "Claude Code portable kit  ($Plat, gateway $Base)"
    Say '  [1] Open the FreeLLMAPI dashboard (providers, keys, models)'
    Say "  [2] Open the kit's Claude Desktop window (uses the gateway; chats stay in the kit)"
    Say '  [3] Claude Code terminal (uses the gateway)'
    Say '  [4] Set or change the FreeLLMAPI key'
    Say '  [5] How to use the gateway in your own Claude Desktop instead'
    Say '  [q] Stop the gateway and quit'
    $c = Read-Host 'Choice'
    switch ($c) {
      '1' { Start-Process "$Base/"; Say "Dashboard: $Base/" }
      '2' { Open-Desktop }
      '3' { Open-KitTerminal }
      '4' { Write-KV $KitEnv 'UNIFIED_KEY' ''; Confirm-Key; Write-DesktopConfig }
      '5' { Show-DesktopHelp }
      { $_ -in 'q', 'Q' } { return }
    }
  }
} finally {
  Stop-Gateway
}
