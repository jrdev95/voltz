# Gerar os instaladores

Tudo sai na pasta `dist/`. A versão vem da linha `version:` de `app/pubspec.yaml`
(aumente também o número depois do `+`: o Android exige para atualizar).

## Windows

```powershell
winget install JRSoftware.InnoSetup      # só na primeira vez
powershell -ExecutionPolicy Bypass -File installer\build-windows.ps1
```

Gera o instalador (`-setup.exe`) e a versão portátil (`.zip`). O instalador não é
assinado digitalmente, então o SmartScreen pode avisar na primeira execução
("Mais informações" > "Executar assim mesmo").

## Android e Android TV

Precisa do Android SDK (vem com o Android Studio). Confira com `flutter doctor`.

```powershell
powershell -ExecutionPolicy Bypass -File installer\build-android.ps1
powershell -ExecutionPolicy Bypass -File installer\build-android.ps1 -Instalar
```

Qual APK usar: `arm64-v8a` para celulares atuais, `armeabi-v7a` para muitas TVs e
TV boxes, `x86_64` para emuladores. O `-Instalar` escolhe sozinho pelo aparelho
conectado.

Conectar a TV: Configurações > Sobre > toque 7 vezes em "Versão"; ligue a
"Depuração USB/de rede" nas opções do desenvolvedor; depois
`adb connect IP-DA-TV:5555`.

### Chave definitiva

Sem isso, o APK usa a chave de teste do seu PC. Para distribuir, crie uma chave
**uma vez** e guarde uma cópia: sem ela, não dá para atualizar o app instalado.

```powershell
keytool -genkeypair -v -keystore app\android\voltz.jks -alias voltz -keyalg RSA -keysize 4096 -validity 10000
```

Crie `app\android\key.properties` (já ignorado pelo Git):

```
storeFile=voltz.jks
storePassword=SUA_SENHA
keyAlias=voltz
keyPassword=SUA_SENHA
```

## Linux (ou WSL no Windows)

```bash
sudo apt install clang cmake ninja-build pkg-config libgtk-3-dev libmpv-dev rsync git curl unzip xz-utils
git clone --depth 1 -b stable https://github.com/flutter/flutter.git ~/flutter
curl https://sh.rustup.rs -sSf | sh
export PATH="$HOME/flutter/bin:$HOME/.cargo/bin:$PATH"
bash installer/build-linux.sh
```
