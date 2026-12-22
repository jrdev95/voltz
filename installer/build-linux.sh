#!/usr/bin/env bash
# Gera o .deb e o .tar.gz do Voltz. Rode no Linux ou no WSL (Ubuntu/Debian).
# Uso:  bash installer/build-linux.sh
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
version=$(sed -n 's/^version:[[:space:]]*\([0-9.]*\).*/\1/p' "$root/app/pubspec.yaml")
dist=$root/dist
work=${TB_WORK:-$HOME/.cache/voltz-build}
arch=$(dpkg --print-architecture)
mkdir -p "$dist" "$work"

if [ -z "${TB_BUNDLE:-}" ]; then
    flutter=$(command -v flutter || true)
    case "$flutter" in
        "" | /mnt/*)
            echo "Falta o Flutter para Linux (o do Windows não serve no WSL)." >&2
            echo "Veja o passo a passo em installer/LEIA-ME.md." >&2
            exit 1 ;;
    esac
    faltam=()
    for p in rsync clang cmake ninja-build pkg-config libgtk-3-dev libmpv-dev; do
        dpkg -s "$p" >/dev/null 2>&1 || faltam+=("$p")
    done
    if [ ${#faltam[@]} -gt 0 ]; then
        echo "Instale antes:  sudo apt install ${faltam[*]}" >&2
        exit 1
    fi
    # Compila numa cópia: em /mnt/c é muito lento e misturaria os arquivos
    # gerados com os do Windows. target/ e build/ da cópia são reaproveitados.
    rsync -a --delete \
        --exclude /target --exclude /dist --exclude /_to_delete \
        --exclude /app/build --exclude /app/.dart_tool \
        --exclude /app/.flutter-plugins-dependencies \
        --exclude ephemeral \
        "$root/" "$work/src/"
    (cd "$work/src/app" && flutter pub get && flutter build linux --release)
    case "$arch" in arm64) farch=arm64 ;; *) farch=x64 ;; esac
    TB_BUNDLE=$work/src/app/build/linux/$farch/release/bundle
fi
[ -x "$TB_BUNDLE/voltz" ] || { echo "Não achei $TB_BUNDLE/voltz" >&2; exit 1; }

name=voltz-$version-linux-$arch
stage=$(mktemp -d "$work/pkg.XXXXXX")
trap 'rm -rf "$stage"' EXIT

# --- .tar.gz: extrair e rodar ./voltz
mkdir "$stage/tar"
cp -r "$TB_BUNDLE" "$stage/tar/voltz"
tar -C "$stage/tar" --owner=0 --group=0 -czf "$dist/$name.tar.gz" voltz

# --- .deb
deb=$stage/deb
install -d "$deb/DEBIAN" "$deb/opt" "$deb/usr/bin" "$deb/usr/share/applications" \
    "$deb/usr/share/icons/hicolor/512x512/apps"
cp -r "$TB_BUNDLE" "$deb/opt/voltz"
ln -s /opt/voltz/voltz "$deb/usr/bin/voltz"
install -m 644 "$root/installer/linux/voltz.desktop" "$deb/usr/share/applications/"
install -m 644 "$root/installer/linux/voltz.png" "$deb/usr/share/icons/hicolor/512x512/apps/"
chmod -R u=rwX,go=rX "$deb"
cat >"$deb/DEBIAN/control" <<EOF
Package: voltz
Version: $version
Section: video
Priority: optional
Architecture: $arch
Maintainer: Voltz <voltz@localhost>
Installed-Size: $(du -sk "$deb/opt" | cut -f1)
Depends: libc6, libstdc++6, libgtk-3-0t64 | libgtk-3-0, libmpv2 | libmpv1, xdg-utils
Description: Filmes e séries com mais pares e menos espera
 Reproduz torrents enquanto baixa, com trackers públicos sempre atualizados.
EOF
dpkg-deb --build --root-owner-group "$deb" "$dist/$name.deb" >/dev/null

echo "Pronto:"
echo "  $dist/$name.deb       (sudo apt install ./$name.deb)"
echo "  $dist/$name.tar.gz    (extrair e rodar ./voltz)"
