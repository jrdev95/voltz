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
    # Todos os conectados (celular, emulador, TV): cada um com o APK dele.
    $devices = @(& $adb devices | Where-Object { $_ -match "\tdevice\s*$" } | ForEach-Object { ($_ -split "\t")[0] })
    if ($devices.Count -eq 0) { throw 'Nenhum aparelho conectado (confira com: adb devices).' }
    $failed = @()
    foreach ($d in $devices) {
        $model = (& $adb -s $d shell getprop ro.product.model | Out-String).Trim()
        # Os processadores que o aparelho aceita, do preferido ao último. Muitas
        # TVs são de 32 bits, e emuladores x86 podem rodar ARM por tradução.
        $abis = (& $adb -s $d shell getprop ro.product.cpu.abilist | Out-String).Trim() -split ','
        $apk = $abis | ForEach-Object { Join-Path $dist "Voltz-$version-android-$_.apk" } |
            Where-Object { Test-Path $_ } | Select-Object -First 1
        if (-not $apk) {
            Write-Warning "$model só aceita: $($abis -join ', '). No emulador, crie um com imagem x86_64 ou ARM."
            $failed += $model
            continue
        }
        Write-Host "Instalando $(Split-Path $apk -Leaf) em $model ($d)"
        # Um aparelho com problema não impede os outros.
        & $adb -s $d install -r $apk
        if ($LASTEXITCODE -ne 0) { $failed += $model }
    }
    if ($failed.Count -gt 0) { throw "Não instalou em: $($failed -join ', ')" }
}
