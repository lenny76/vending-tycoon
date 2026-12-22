$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

# Riscarica e verifica il motore Godot 4.8 per il progetto (autonomo).
# Usato da setup.bat; il binario non va su GitHub (>100MB), quindi lo
# ricostruiamo qui al bisogno.

$root = Split-Path -Parent $PSScriptRoot
$dest = Join-Path $root "godot"
$exe  = Join-Path $dest "Godot.exe"

if (Test-Path $exe) {
    Write-Host "Godot già presente in godot\Godot.exe — nulla da fare."
    exit 0
}

$url      = "https://github.com/godotengine/godot/releases/download/4.8-stable/Godot_v4.8-stable_win64.exe.zip"
$zip      = Join-Path $env:TEMP "Godot_v4.8-stable_win64.exe.zip"
$expected = "a7e86c1dcbf8a1846f5f26c3d35a2bdd222459b5fc74c52f13f4422941e38001"

Write-Host "Scarico Godot 4.8 stable (win64)..."
Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing

$actual = (Get-FileHash -Path $zip -Algorithm SHA256).Hash.ToLower()
if ($actual -ne $expected) {
    throw "SHA256 non valido. Atteso $expected, ottenuto $actual"
}
Write-Host "SHA256 verificato OK. Estraggo..."

New-Item -ItemType Directory -Force -Path $dest | Out-Null
Expand-Archive -Path $zip -DestinationPath $dest -Force

$src = Join-Path $dest "Godot_v4.8-stable_win64.exe"
if (Test-Path $src) { Move-Item -Force $src $exe }

Remove-Item $zip -ErrorAction SilentlyContinue
Write-Host "Fatto: godot\Godot.exe pronto. Ora usa play.bat."