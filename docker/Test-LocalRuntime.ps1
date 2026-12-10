param(
    [string]$Image = 'local/dify-sandbox:main-py3.14.10-node24.22.3',
    [switch]$ReportAll
)
$ErrorActionPreference = 'Stop'
$containerName = 'sandbox-runtime-check-' + [guid]::NewGuid().ToString('N').Substring(0, 10)
$apiKey = [guid]::NewGuid().ToString('N')
try {
    $containerId = docker run -d --name $containerName -p '127.0.0.1::8194' -e "API_KEY=$apiKey" $Image
    if ($LASTEXITCODE -ne 0) { throw 'Could not start test container' }
    $binding = docker port $containerName 8194/tcp
    $baseUrl = 'http://' + $binding.Trim()
    $ready = $false
    for ($attempt = 0; $attempt -lt 240; $attempt++) {
        try {
            $null = Invoke-RestMethod "$baseUrl/health" -TimeoutSec 2
            # /health can respond before asynchronous dependency setup finishes.
            $startupLogs = docker logs $containerName 2>&1 | Out-String
            if ($startupLogs.Contains('python dependencies sandbox initialized')) {
                $ready = $true
                break
            }
            Start-Sleep -Milliseconds 500
        } catch { Start-Sleep -Milliseconds 500 }
    }
    if (-not $ready) { throw 'Sandbox did not become healthy' }
    $cases = @(
        @{ language = 'python3'; expected = '3.14.10'; code = 'import sys; print(".".join(map(str, sys.version_info[:3])))' },
        @{ language = 'nodejs'; expected = 'v24.22.3'; code = 'console.log(process.version)' },
        @{ language = 'python3'; expected = '{"result": 42}'; code = 'import json, base64; print(json.dumps({"result": int(base64.b64decode("NDI="))}))' },
        @{ language = 'nodejs'; expected = '{"result":42}'; code = 'console.log(JSON.stringify({result:Number(Buffer.from("NDI=", "base64").toString())}))' },
        @{ language = 'nodejs'; expected = 'async-ok'; code = 'setTimeout(() => console.log("async-ok"), 10)' },
        @{ language = 'python3'; expected = 'imports-ok'; code = 'import ssl, hashlib, jinja2, msgpack; print("imports-ok")' },
        # requests imports urllib3, which probes IPv6 using socket/bind.
        @{ language = 'python3'; expected = 'network-imports-ok'; networkOnly = $true; code = 'import requests, httpx; print("network-imports-ok")' }
    )
    $passed = 0
    $failures = [System.Collections.Generic.List[string]]::new()
    foreach ($network in @($false, $true)) {
        foreach ($case in $cases) {
            if ($case.networkOnly -and -not $network) { continue }
            for ($repeat = 0; $repeat -lt 5; $repeat++) {
                $body = @{ language = $case.language; code = $case.code; preload = ''; enable_network = $network } | ConvertTo-Json -Compress
                $response = Invoke-RestMethod "$baseUrl/v1/sandbox/run" -Method Post -Headers @{'X-Api-Key' = $apiKey} -ContentType 'application/json' -Body $body -TimeoutSec 20
                if ($response.code -ne 0 -or $response.data.exit_code -ne 0 -or $response.data.error -or $response.data.stderr -or $response.data.stdout.Trim() -ne $case.expected) {
                    $failure = "Failed {0}, network={1}, expected={2}: {3}" -f $case.language, $network, $case.expected, ($response | ConvertTo-Json -Depth 6 -Compress)
                    if (-not $ReportAll) { throw $failure }
                    $failures.Add($failure)
                    continue
                }
                $passed++
            }
        }
    }
    $running = docker inspect --format '{{.State.Running}}' $containerName
    if ($running -ne 'true') { throw 'Sandbox stopped during verification' }
    if ($failures.Count -gt 0) {
        $failures | Sort-Object -Unique | Write-Output
        throw "Sandbox API results: $passed passed, $($failures.Count) failed."
    }
    Write-Output "PASS: dependency initialization completed; $passed sandbox API executions, exact runtime versions, network enabled/disabled."
} catch {
    docker logs --tail 60 $containerName 2>&1 | Out-Host
    throw
} finally {
    docker rm -f $containerName | Out-Null
}
