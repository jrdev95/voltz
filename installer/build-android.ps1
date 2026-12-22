# Gera os APKs do Voltz (o mesmo APK serve para celular e Android TV).
# Uso:  powershell -ExecutionPolicy Bypass -File installer\build-android.ps1 [-Instalar]
param([switch]$Instalar)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$app = Join-Path $root 'app'
$dist = Join-Path $root 'dist'
New-Item -ItemType Directory -Force $dist | Out-Null
$version = ((Select-String -Path "$app\pubspec.yaml" -Pattern '^version:\s*([0-9.]+)').Matches[0].Groups[1].Value)

function Run($exe, [string[]]$arguments) {
    & $exe @arguments
    if ($LASTEXITCODE -ne 0) { throw "Falhou: $exe $($arguments -join ' ')" }
}
if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    throw 'O comando flutter não foi encontrado no PATH.'
}

Push-Location $app
try {
    Run 'flutter' @('pub', 'get')
    Run 'flutter' @('build', 'apk', '--release', '--split-per-abi')
} finally { Pop-Location }

$from = Join-Path $app 'build\app\outputs\flutter-apk'
foreach ($abi in 'arm64-v8a', 'armeabi-v7a', 'x86_64') {
    $src = Join-Path $from "app-$abi-release.apk"
    if (Test-Path $src) {
        $dst = Join-Path $dist "Voltz-$version-android-$abi.apk"
        Copy-Item $src $dst -Force
        Write-Host "APK: $dst" -ForegroundColor Green
    }
}
if (-not (Test-Path (Join-Path $app 'android\key.properties'))) {
    Write-Host 'Assinado com a chave de teste deste PC. Para distribuir, veja installer\LEIA-ME.md.' -ForegroundColor Yellow
}
if ($Instalar) {
    $adb = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
    if (-not (Test-Path $adb)) { $adb = 'adb' }
    # Todos os processadores que o aparelho aceita, do preferido ao último.
    # Muitas TVs são de 32 bits, e emuladores x86 podem rodar ARM por tradução.
    $abis = (& $adb shell getprop ro.product.cpu.abilist | Out-String).Trim() -split ','
    if (-not $abis[0]) { throw 'Nenhum aparelho conectado, ou mais de um (confira com: adb devices).' }
    $apk = $abis | ForEach-Object { Join-Path $dist "Voltz-$version-android-$_.apk" } |
        Where-Object { Test-Path $_ } | Select-Object -First 1
    if (-not $apk) {
        throw "Este aparelho só aceita: $($abis -join ', '). No emulador, crie um com imagem x86_64 ou ARM."
    }
    Write-Host "Instalando $(Split-Path $apk -Leaf)"
    Run $adb @('install', '-r', $apk)
}
