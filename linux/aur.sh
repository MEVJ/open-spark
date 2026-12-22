#!/bin/bash
# Writes the AUR recipe for openspark-bin.
# Usage: aur.sh <version> <openspark-version.tar.gz> <folder>
set -euo pipefail
version=$1
sum=$(sha256sum "$2" | cut -d' ' -f1)
out=$3
id=io.github.mevj.openspark
mkdir -p "$out"
cat > "$out/PKGBUILD" <<PKGBUILD
# Maintainer: MEVJ <6565647+MEVJ@users.noreply.github.com>
pkgname=openspark-bin
pkgver=$version
pkgrel=1
pkgdesc='A private harness for your own AI models'
arch=('x86_64')
url='https://github.com/MEVJ/open-spark'
license=('MIT')
depends=('gtk3' 'libsecret')
optdepends=('poppler: reading PDF files'
            'gnome-keyring: keeping API keys safe, if no other keyring runs')
provides=('openspark')
conflicts=('openspark')
options=('!strip' '!debug')
source=("https://github.com/MEVJ/open-spark/releases/download/v\$pkgver/openspark-\$pkgver.tar.gz"
        "https://raw.githubusercontent.com/MEVJ/open-spark/v\$pkgver/linux/runner/icon.png"
        "https://raw.githubusercontent.com/MEVJ/open-spark/v\$pkgver/LICENSE")
sha256sums=('$sum'
            '$(sha256sum linux/runner/icon.png | cut -d' ' -f1)'
            '$(sha256sum LICENSE | cut -d' ' -f1)')

package() {
  install -d "\$pkgdir/opt/openspark" "\$pkgdir/usr/bin"
  cp -r "openspark-\$pkgver/." "\$pkgdir/opt/openspark/"
  ln -s /opt/openspark/open_spark "\$pkgdir/usr/bin/openspark"
  install -Dm644 icon.png "\$pkgdir/usr/share/pixmaps/$id.png"
  install -Dm644 LICENSE "\$pkgdir/usr/share/licenses/\$pkgname/LICENSE"
  install -Dm644 /dev/stdin "\$pkgdir/usr/share/applications/$id.desktop" <<DESKTOP
[Desktop Entry]
Type=Application
Name=Open Spark
Comment=A private harness for your own AI models
Exec=openspark
Icon=$id
Categories=Utility;Chat;
StartupWMClass=$id
DESKTOP
}
PKGBUILD
echo "Wrote $out/PKGBUILD"
