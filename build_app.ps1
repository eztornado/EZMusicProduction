# EZMusicProduction — build para Windows: engine + Flutter + paquete.
# Gemelo Windows de build_app.sh (issue #1). Requiere:
#   - CMake y "Desktop development with C++" de Visual Studio 2022
#     (incluye toolchain ARM64 para -Arch arm64).
#   - Flutter 3.29.x en PATH (pubspec fija Dart ^3.7.0).
# El script debe ejecutarse en un host de la misma arquitectura que -Arch:
# MSVC no cruza x64<->ARM64 y flutter compila la UI para su host.
#
# Uso:
#   powershell -ExecutionPolicy Bypass -File build_app.ps1               # x64
#   powershell -ExecutionPolicy Bypass -File build_app.ps1 -Arch arm64
#   powershell -ExecutionPolicy Bypass -File build_app.ps1 -Zip          # x64 + zip
param(
    [ValidateSet('x64', 'arm64')]
    [string]$Arch = 'x64',
    [switch]$Zip
)

$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot

# Validacion temprana del host: MSVC/Flutter no cruzan x64<->ARM64 (la UI
# compila para el host y el engine va con -Arch). Sin esta comprobacion,
# un host que no coincide produce un bundle mixto que solo falla al abrir
# el engine, no en el build. En ARM64 con PowerShell x64 emulado (WOW64),
# PROCESSOR_ARCHITECTURE reporta AMD64: el host real esta en
# PROCESSOR_ARCHITEW6432, que es la variable consultada primero.
$rawArch = if ($env:PROCESSOR_ARCHITEW6432) { $env:PROCESSOR_ARCHITEW6432 } else { $env:PROCESSOR_ARCHITECTURE }
$hostArch = switch ($rawArch) {
    'AMD64' { 'x64' }
    'ARM64' { 'arm64' }
    default { "$rawArch".ToLower() }
}
if ($hostArch -ne $Arch) {
    throw "La arquitectura del host ($hostArch; detectada de PROCESSOR_ARCHITEW6432/PROCESSOR_ARCHITECTURE, que evita el falso AMD64 de la emulacion WOW64) no coincide con -Arch ($Arch): ejecuta el script en un host $Arch."
}

# Version de Flutter coherente con el generador: x64 compila con
# 3.29.x (pubspec fija Dart ^3.7.0); arm64 exige >=3.50 (primer estable
# con mapeo de generador VS 18). Falla antes de compilar nada.
$minFlutter = if ($Arch -eq 'x64') { [version]'3.29.0' } else { [version]'3.50.0' }
$flutterBanner = (flutter --version | Select-Object -First 1)
if ($flutterBanner -notmatch 'Flutter\s+(\d+\.\d+\.\d+)') {
    throw "No se pudo determinar la version de Flutter: $flutterBanner"
}
if ([version]$Matches[1] -lt $minFlutter) {
    throw "Flutter $($Matches[1]) es anterior al minimo $minFlutter exigido por -Arch $Arch (docs/design/windows-build.md)."
}

$VSArch = if ($Arch -eq 'x64') { 'x64' } else { 'ARM64' }
# Generador VS por arch: el componente ARM64 de VS 2022 no existe; en
# hosts/imagenes ARM64 se requiere VS 18 2026 (misma eleccion que la
# matriz de windows-ci.yml y docs/design/windows-build.md).
$VSGen = if ($Arch -eq 'x64') { 'Visual Studio 17 2022' } else { 'Visual Studio 18 2026' }
$BUILD_DIR = "build-windows-$Arch"

Write-Output "=== 0/3 Configure engine ($VSArch, FluidSynth estatico, SF2 only) ==="
# FluidSynth estatico y sin libsndfile: engine autocontenido en una sola
# cadence_engine.dll, sin dependencias del sistema (patron del universal
# de macOS). SF2 only; SF3 no esta soportado en Windows.
$cmakeArgs = @(
    '-S', '.',
    '-B', $BUILD_DIR,
    '-G', $VSGen,
    '-A', $VSArch,
    '-DCMAKE_BUILD_TYPE=Release',
    '-DBUILD_SHARED_LIBS=OFF',
    '-DCADENCE_SF3=OFF'
)
cmake @cmakeArgs

Write-Output "=== 1/3 Engine (C++/JUCE) ==="
$nproc = (Get-CimInstance Win32_ComputerSystem).NumberOfLogicalProcessors
cmake --build $BUILD_DIR --config Release --target cadence_engine_shared -j $nproc

Write-Output "=== 2/3 Flutter (UI) ==="
Push-Location ui
try {
    # Versionado dinamico estilo Ubuntu: YY.MM.DD.N (N = build del dia),
    # mismos ficheros de contador que build_app.sh.
    $VER_DATE = Get-Date -Format 'yy.MM.dd'
    $COUNTER_FILE = Join-Path (Get-Location) '.build_version_count'
    $LAST_DATE_FILE = Join-Path (Get-Location) '.build_version_date'
    $LAST_DATE = ''
    if (Test-Path $LAST_DATE_FILE) {
        $LAST_DATE = (Get-Content $LAST_DATE_FILE -Raw).Trim()
    }
    if ($LAST_DATE -eq $VER_DATE) {
        $N = 0
        if (Test-Path $COUNTER_FILE) {
            # Trim: el fichero puede venir de build_app.sh (LF) o llevar BOM;
            # sin Trim, [int] aborta con $ErrorActionPreference='Stop'.
            $raw = (Get-Content $COUNTER_FILE -Raw)
            if (-not [int]::TryParse("$raw".Trim(), [ref]$N)) { $N = 0 }
        }
        $N = $N + 1
    } else {
        $N = 1
    }
    # ASCII explicito: PS 5.1 (ANSI por defecto) puede emitir BOM y romper
    # la siguiente lectura.
    Set-Content -Path $LAST_DATE_FILE -Value $VER_DATE -Encoding ascii
    Set-Content -Path $COUNTER_FILE -Value $N -Encoding ascii
    $VERSION = "$VER_DATE.$N"
    New-Item -ItemType Directory -Force -Path lib/generated | Out-Null
    $versionDart = "// GENERADO por build_app.ps1 - no editar a mano." + [char]10 +
        "const String kAppVersion = '" + $VERSION + "';" + [char]10
    # Sin BOM (PowerShell 5 no tiene utf8NoBOM; .NET lo permite siempre).
    $noBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText((Join-Path (Get-Location) 'lib/generated/version.dart'), $versionDart, $noBom)
    Write-Output "version: $VERSION"

    flutter pub get
    # La UI compila para el host (ver validacion al inicio). Sin
    # --target-platform: Flutter >= 3.50 ya no la acepta para Windows
    # (exit 64); el target se deriva del host, como en la CI.
    flutter build windows --release
} finally {
    Pop-Location
}

Write-Output "=== 3/3 Package (engine DLL junto al exe) ==="
$exe = Get-ChildItem -Path 'ui/build/windows' -Recurse -Filter 'cadence_ui.exe' |
    Where-Object { $_.FullName -like '*Release*' } |
    Select-Object -First 1
if (-not $exe) {
    throw "No se encontro cadence_ui.exe bajo ui/build/windows"
}
$BUNDLE = $exe.DirectoryName
Write-Output "Bundle: $BUNDLE"
# FluidSynth va estatico: una sola DLL, sin runtime DLLs adicionales.
Copy-Item (Join-Path $BUILD_DIR 'engine/Release/cadence_engine.dll') $BUNDLE -Force

if ($Zip) {
    $zipPath = Join-Path $PSScriptRoot "EZMusicProduction-windows-$Arch.zip"
    if (Test-Path $zipPath) { Remove-Item $zipPath -Force }
    # Comprimir el directorio (no un wildcard): con '$BUNDLE\*' PS aplana
    # el contenido y deja fuera subdirectorios (data/). Igual que el CI,
    # el zip incluye el directorio del bundle.
    Compress-Archive -Path $BUNDLE -DestinationPath $zipPath
    Write-Output "Zip: $zipPath"
}

Write-Output "=== Done ==="
Write-Output "App: $BUNDLE"
