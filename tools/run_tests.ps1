$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false

$repo = Split-Path -Parent $PSScriptRoot
$godot = Join-Path $repo 'godot/Godot.exe'
if (-not (Test-Path -LiteralPath $godot -PathType Leaf)) {
    $command = Get-Command godot -CommandType Application -ErrorAction SilentlyContinue
    if (-not $command) {
        Write-Host 'Godot non trovato: installa godot/Godot.exe o aggiungi godot al PATH.'
        exit 1
    }
    $godot = $command.Source
}

$tests = @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter 'test_*.gd' -File | Sort-Object Name)
if ($tests.Count -eq 0) {
    Write-Host 'Nessun test trovato.'
    exit 1
}

$failed = @()
foreach ($test in $tests) {
    # Godot.exe su Windows è una GUI: la pipeline fa attendere anche
    # PowerShell quando sarebbe altrimenti avviato in modo asincrono.
    $output = @(& $godot --headless --path $repo --script "res://tools/$($test.Name)" 2>&1 |
        ForEach-Object { "$_" })
    $code = $LASTEXITCODE
    $issues = @($output | ForEach-Object { "$_" } | Where-Object { $_ -match 'SCRIPT ERROR|\bFAIL\b' })
    Write-Host ("{0}: exit {1}, SCRIPT ERROR {2}, FAIL {3}" -f $test.Name, $code,
        @($issues -match 'SCRIPT ERROR').Count, @($issues -match '\bFAIL\b').Count)
    foreach ($line in $issues) { Write-Host "  $line" }
    if ($code -ne 0 -or $issues.Count -ne 0) {
        $failed += $test.Name
        if ($issues.Count -eq 0) { $output | ForEach-Object { Write-Host "  $_" } }
    }
}

$passed = $tests.Count - $failed.Count
if ($failed.Count -gt 0) {
    Write-Host "$passed/$($tests.Count) - Falliti: $($failed -join ', ')"
    exit 1
}
Write-Host "$passed/$($tests.Count) TUTTI VERDI"
