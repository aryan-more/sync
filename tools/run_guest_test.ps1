param(
    [Parameter(Mandatory = $true)]
    [string]$DeviceId,
    [ValidateRange(1024, 65535)]
    [int]$Port = 8010
)

$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$qa = Join-Path $repo 'build/guest-testing'
$null = New-Item -ItemType Directory -Force -Path $qa
$database = Join-Path $qa 'guest.db'
$python = Join-Path $repo '.venv/Scripts/python.exe'
if (!(Test-Path -LiteralPath $python)) {
    $python = (Get-Command python).Source
}
$adb = (Get-Command adb -ErrorAction SilentlyContinue).Source
if (!$adb) {
    $sdk = if ($env:ANDROID_SDK_ROOT) { $env:ANDROID_SDK_ROOT } else { $env:ANDROID_HOME }
    if (!$sdk) { $sdk = Join-Path $env:LOCALAPPDATA 'Android/Sdk' }
    $adb = Join-Path $sdk 'platform-tools/adb.exe'
}
$settings = @{
    SYPHA_MODE_DATABASE = $database
    SYPHA_TEAM_SNIPPET_DATABASE = $database
    SYPHA_WORKFLOW_DATABASE = $database
    SYPHA_PRODUCTIVITY_DATABASE = $database
    SYPHA_POSTGRES_DSN = $null
    SYPHA_REDIS_URL = $null
    SYPHA_CONNECTOR_ENCRYPTION_KEY = $null
    SYPHA_HISTORY_ENCRYPTION_KEY = $null
    SYPHA_TEAM_MEMBERS = $null
}
$prior = @{}
foreach ($key in $settings.Keys) {
    $prior[$key] = [Environment]::GetEnvironmentVariable($key, 'Process')
    [Environment]::SetEnvironmentVariable($key, $settings[$key], 'Process')
}
$bridge = $false
$server = $null
Push-Location -LiteralPath $repo
try {
    $portCheck = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, $Port)
    try { $portCheck.Start() } finally { $portCheck.Stop() }
    $bootstrap = @'
import json
import os
from pathlib import Path
from cryptography.fernet import Fernet
from backend.storage import PRODUCTIVITY_DB

keys_path = Path(os.environ[PRODUCTIVITY_DB]).with_name("encryption.json")
if not keys_path.exists():
    keys_path.write_text(json.dumps({
        "connector": Fernet.generate_key().decode(),
        "history": Fernet.generate_key().decode(),
    }))
print(keys_path.read_text())
'@
    $keyJson = $bootstrap | & $python -
    if ($LASTEXITCODE -ne 0) { throw 'Could not prepare the guest test gateway. Install backend/requirements.txt first.' }
    $keys = $keyJson | ConvertFrom-Json
    $env:SYPHA_CONNECTOR_ENCRYPTION_KEY = $keys.connector
    $env:SYPHA_HISTORY_ENCRYPTION_KEY = $keys.history

    & $adb -s $DeviceId reverse --no-rebind "tcp:$Port" "tcp:$Port"
    if ($LASTEXITCODE -ne 0) { throw "Could not forward port $Port to the selected Android device." }
    $bridge = $true
    $server = Start-Process -WindowStyle Hidden -FilePath $python -ArgumentList @(
        '-m', 'uvicorn', 'backend.app:app', '--host', '127.0.0.1', '--port', "$Port",
        '--no-proxy-headers', '--ws', 'websockets-sansio'
    ) -WorkingDirectory $repo -PassThru -RedirectStandardOutput (Join-Path $qa 'gateway.log') -RedirectStandardError (Join-Path $qa 'gateway.err')
    $ready = $false
    for ($i = 0; $i -lt 40 -and !$server.HasExited; $i++) {
        $probe = [Net.Sockets.TcpClient]::new()
        try {
            $probe.Connect('127.0.0.1', $Port)
            $ready = $true
            break
        } catch [Net.Sockets.SocketException] {
            Start-Sleep -Milliseconds 200
        } finally {
            $probe.Dispose()
        }
    }
    if (!$ready -or $server.HasExited) { throw "Test gateway failed to start. See $qa/gateway.err." }
    flutter run --debug -d $DeviceId "--dart-define=SYPHA_TEST_GATEWAY_URL=http://127.0.0.1:$Port"
    if ($LASTEXITCODE -ne 0) { throw 'Flutter failed to launch the guest test build.' }
} finally {
    if ($server -and !$server.HasExited) { Stop-Process -Id $server.Id }
    if ($bridge) { & $adb -s $DeviceId reverse --remove "tcp:$Port" }
    foreach ($key in $prior.Keys) {
        [Environment]::SetEnvironmentVariable($key, $prior[$key], 'Process')
    }
    Pop-Location
}
