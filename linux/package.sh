#!/bin/bash
# Packs the app for Linux. First run "flutter build linux --release".
set -euo pipefail
cd "$(dirname "$0")/.."

version=$(sed -nE 's/^version: *([0-9.]+).*/\1/p' pubspec.yaml)
bundle=build/linux/x64/release/bundle
id=io.github.mevj.openspark
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p dist

# For any distribution: unpack it and start open_spark.
mkdir "$work/tar"
cp -r "$bundle" "$work/tar/openspark-$version"
tar czf "dist/openspark-$version.tar.gz" -C "$work/tar" "openspark-$version"

# For Debian, Ubuntu and systems based on them.
root=$work/deb
mkdir -p "$root"/{DEBIAN,opt,usr/bin,usr/share/applications,usr/share/pixmaps,usr/share/doc/openspark}
cp -r "$bundle" "$root/opt/openspark"
ln -s /opt/openspark/open_spark "$root/usr/bin/openspark"
cp linux/runner/icon.png "$root/usr/share/pixmaps/$id.png"
cp LICENSE "$root/usr/share/doc/openspark/copyright"
cat > "$root/usr/share/applications/$id.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Open Spark
Comment=A private harness for your own AI models
Exec=openspark
Icon=$id
Categories=Utility;Chat;
StartupWMClass=$id
DESKTOP
# The newest C library function that anything in the app uses.
libc=$(find "$bundle" -type f \( -name '*.so' -o -name open_spark \) -exec objdump -T {} + |
  grep -oE 'GLIBC_[0-9.]+' | cut -d_ -f2 | sort -uV | tail -1)
cat > "$root/DEBIAN/control" <<CONTROL
Package: openspark
Version: $version
Architecture: amd64
Maintainer: MEVJ <6565647+MEVJ@users.noreply.github.com>
Homepage: https://github.com/MEVJ/open-spark
Section: utils
Priority: optional
Depends: libc6 (>= $libc), libstdc++6, libgtk-3-0t64 | libgtk-3-0, libsecret-1-0
Recommends: gnome-keyring | kwalletmanager, poppler-utils
Description: Private harness for your own AI models
 Works with any OpenAI-compatible server.
CONTROL
chmod -R u+rwX,go+rX,go-w "$root"
dpkg-deb --root-owner-group --build "$root" "dist/openspark-$version.deb"
dpkg-deb --info "dist/openspark-$version.deb"

# For Fedora, tried on one when GitHub builds it.
bash linux/rpm.sh "$version" "$root" "$libc"
if [ "${CI:-}" = true ]; then bash linux/try_rpm.sh; fi

# For any distribution, as one file that starts with a double click.
app=$work/AppDir
cp -r "$bundle" "$app"
cp linux/runner/icon.png "$app/$id.png"
sed 's/^Exec=.*/Exec=open_spark/' "$root/usr/share/applications/$id.desktop" > "$app/$id.desktop"
cat > "$app/AppRun" <<'APPRUN'
#!/bin/sh
here=$(dirname "$(readlink -f "$0")")
exec "$here/open_spark" "$@"
APPRUN
chmod +x "$app/AppRun"
tool=$work/appimagetool
curl -fsSL -o "$tool" https://github.com/AppImage/appimagetool/releases/download/1.9.1/appimagetool-x86_64.AppImage
echo "ed4ce84f0d9caff66f50bcca6ff6f35aae54ce8135408b3fa33abfc3cb384eb0  $tool" | sha256sum -c
chmod +x "$tool"
ARCH=x86_64 "$tool" --appimage-extract-and-run --no-appstream "$app" "dist/openspark-$version.AppImage"

# For Arch Linux and the systems based on it: the recipe for the AUR, which
# installs the .tar.gz above from the release.
bash linux/aur.sh "$version" "dist/openspark-$version.tar.gz" dist/aur
