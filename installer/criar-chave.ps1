# Cria a chave definitiva de assinatura do Voltz para Android. Rode UMA vez.
# Uso:  powershell -ExecutionPolicy Bypass -File installer\criar-chave.ps1
$ErrorActionPreference = 'Stop'
$android = Join-Path (Split-Path $PSScriptRoot -Parent) 'app\android'
$jks = Join-Path $android 'voltz.jks'
$props = Join-Path $android 'key.properties'

# Trocar de chave impede atualizar os aparelhos: nunca sobrescreve.
foreach ($f in $jks, $props) {
    if (Test-Path $f) { throw "Já existe: $f. A chave já foi criada; nada foi alterado." }
}

# O keytool vem com o Android Studio, mas não costuma estar no PATH.
$keytool = @(
    "$env:ProgramFiles\Android\Android Studio\jbr\bin\keytool.exe",
    "$env:LOCALAPPDATA\Programs\Android Studio\jbr\bin\keytool.exe",
    "$env:JAVA_HOME\bin\keytool.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $keytool) {
    $cmd = Get-Command keytool -ErrorAction SilentlyContinue
    if ($cmd) { $keytool = $cmd.Source }
}
if (-not $keytool) { throw 'Não achei o keytool. Ele vem com o Android Studio.' }

# Senha forte sorteada aqui no PC, só com letras e números: o arquivo
# key.properties interpreta alguns símbolos e quebraria.
$chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789'
$rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
$password = ''
$byte = New-Object byte[] 1
while ($password.Length -lt 32) {
    $rng.GetBytes($byte)
    # Descarta a sobra para todos os caracteres terem a mesma chance.
    if ($byte[0] -lt 256 - (256 % $chars.Length)) { $password += $chars[$byte[0] % $chars.Length] }
}

Write-Host 'Criando a chave (leva alguns segundos)...'
$env:VOLTZ_KEY_PASS = $password
try {
    & $keytool -genkeypair -keystore $jks -storetype PKCS12 -alias voltz -keyalg RSA -keysize 4096 `
        -validity 10000 -dname 'CN=Voltz' -storepass:env VOLTZ_KEY_PASS -keypass:env VOLTZ_KEY_PASS
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path $jks)) { throw 'O keytool não conseguiu criar a chave.' }
} finally { Remove-Item Env:\VOLTZ_KEY_PASS }

$text = "storeFile=voltz.jks`nstorePassword=$password`nkeyAlias=voltz`nkeyPassword=$password`n"
[IO.File]::WriteAllText($props, $text)

# Cópia fora da pasta do projeto, para não se perder numa limpeza.
$copy = Join-Path $HOME 'Voltz-chave'
New-Item -ItemType Directory -Force $copy | Out-Null
$copy = Join-Path $copy (Get-Date -Format 'yyyy-MM-dd-HHmmss')
New-Item -ItemType Directory $copy | Out-Null
Copy-Item $jks, $props $copy

Write-Host ''
Write-Host 'Chave criada. Os próximos APKs já saem assinados com ela.' -ForegroundColor Green
Write-Host "Cópia dos dois arquivos: $copy"
Write-Host 'Guarde essa pasta também FORA do PC (pendrive ou cofre de senhas).' -ForegroundColor Yellow
Write-Host 'Não envie esses arquivos a ninguém: quem os tiver pode criar atualizações falsas do Voltz.' -ForegroundColor Yellow
