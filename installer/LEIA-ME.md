# Gerar os instaladores

Tudo sai na pasta `dist/`. A versão vem da linha `version:` de `app/pubspec.yaml`
(aumente também o número depois do `+`: o Android exige para atualizar).

## Publicar uma versão (o caminho normal)

```powershell
powershell -ExecutionPolicy Bypass -File installer\publicar.ps1 "O que mudou nesta versão"
```

Aumenta o número da versão, compila Android, Windows e Linux, envia o código e
cria a versão no GitHub. Os apps instalados avisam na próxima abertura. Para escolher o
número: `-Versao 1.1.0`.

Só na primeira vez: `winget install GitHub.cli`, abrir outro terminal e
`gh auth login`.

O Linux é compilado no Ubuntu 24.04 do WSL, preparado como na seção Linux. Para
publicar sem ele: `-SemLinux`.

As seções abaixo servem para gerar os arquivos sem publicar.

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

Sem ela, o APK usa a chave de teste do seu PC. Para distribuir e atualizar, crie
a chave **uma vez**:

```powershell
powershell -ExecutionPolicy Bypass -File installer\criar-chave.ps1
```

O script cria `voltz.jks` e `key.properties` em `app\android` (o Git ignora os
dois) e uma cópia em `Voltz-chave`, na sua pasta de usuário. Guarde essa cópia
também fora do PC: sem a chave, não dá para atualizar os aparelhos onde o app já
está instalado.

Para compilar em outro PC, copie os dois arquivos para `app\android`.

## Linux (Ubuntu 24.04, instalado ou no WSL)

No Windows, instale o Ubuntu uma vez, no PowerShell:

```powershell
wsl --install -d Ubuntu-24.04
```

Depois, dentro do Ubuntu, também uma vez só:

```bash
sudo apt update
sudo apt install clang cmake ninja-build pkg-config libgtk-3-dev libmpv-dev rsync git curl unzip xz-utils
git clone --depth 1 -b 3.50.3 https://github.com/flutter/flutter.git ~/flutter
curl https://sh.rustup.rs -sSf | sh -s -- -y
echo 'export PATH="$HOME/flutter/bin:$HOME/.cargo/bin:$PATH"' >> ~/.bashrc
source ~/.bashrc
```

O `3.50.3` é a versão do Flutter usada no Windows. Ao atualizar lá, atualize aqui.

Para compilar, a partir da pasta do projeto (no WSL, ela fica em `/mnt/c/...`):

```bash
bash installer/build-linux.sh
```

Saem dois arquivos em `dist`: o `.deb`, para o Ubuntu 24.04 ou mais novo, e o
`.tar.gz`, para as outras distribuições (as instruções vão dentro dele).

## Login com o Google

O app lê a credencial de `google-login.json`, na pasta do projeto, ao compilar.
Ela não vai para o git. Sem ela, o app compila, mas não mostra o login, e o
`publicar.ps1` não publica.

Para gerar outra: Google Cloud, projeto VoltzCine, **Google Auth Platform >
Clients**, tipo **TVs and Limited Input devices**, e baixar o JSON na hora de
criar. Trocar a credencial desconecta todo mundo: cada um entra de novo.
