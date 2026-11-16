param([switch]$NoBrowser)
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$localUrl = 'http://localhost:4173/zh/'

function Test-GradeFlowReady {
    $response = $null
    $reader = $null
    try {
        # Keep the loopback probe independent of system proxy and IPv6 settings.
        $request = [System.Net.HttpWebRequest]::Create('http://127.0.0.1:4173/zh/')
        $request.Proxy = $null
        $request.Timeout = 2000
        $request.ReadWriteTimeout = 2000
        $response = $request.GetResponse()
        $reader = New-Object System.IO.StreamReader($response.GetResponseStream())
        $html = $reader.ReadToEnd()
        return [int]$response.StatusCode -eq 200 -and $html.Contains('assets/app.js') -and $html.Contains('gradeflow-ui.js')
    } catch { return $false } finally {
        if ($reader) { $reader.Dispose() }
        if ($response) { $response.Dispose() }
    }
}

try {
    if (-not (Test-GradeFlowReady)) {
        $listener = Get-NetTCPConnection -LocalPort 4173 -State Listen -ErrorAction SilentlyContinue
        if ($listener) { throw 'Port 4173 is being used by another service. Close that service or run GradeFlow manually on another port.' }
        $nodeBinary = Get-Command node.exe -ErrorAction SilentlyContinue
        if (-not $nodeBinary) { throw 'Node.js was not found. Install Node.js 22.13 or later, then run this launcher again.' }
        if (-not (Test-Path -LiteralPath (Join-Path $projectRoot 'assets/ui/gradeflow-ui.js'))) {
            throw 'The UI build is missing. In this folder, run npm ci and npm run build first.'
        }
        $logDirectory = Join-Path $projectRoot '.local'
        New-Item -ItemType Directory -Force -Path $logDirectory | Out-Null
        $serverProcess = Start-Process -FilePath $nodeBinary.Source -WorkingDirectory $projectRoot -ArgumentList @('--env-file-if-exists=.env', 'scripts/server.mjs') -WindowStyle Hidden -RedirectStandardOutput (Join-Path $logDirectory 'local-server.stdout.log') -RedirectStandardError (Join-Path $logDirectory 'local-server.stderr.log') -PassThru
        @{ pid = $serverProcess.Id; url = $localUrl; startedAt = [DateTimeOffset]::Now.ToString('o') } | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $logDirectory 'local-server.json') -Encoding UTF8
        $ready = $false
        for ($attempt = 0; $attempt -lt 20; $attempt++) {
            if (Test-GradeFlowReady) { $ready = $true; break }
            if ($serverProcess.HasExited) { throw 'The server exited. See .local/local-server.stderr.log.' }
            Start-Sleep -Milliseconds 250
        }
        if (-not $ready) { throw 'The local server did not respond. See .local/local-server.stderr.log.' }
    }
    Write-Host "GradeFlow is ready: $localUrl"
    if (-not $NoBrowser) { Start-Process $localUrl }
    exit 0
} catch {
    Write-Host $_.Exception.Message -ForegroundColor Red
    exit 1
}
