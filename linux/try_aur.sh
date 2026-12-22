#!/bin/bash
# Builds and installs the AUR recipe in dist/aur on a fresh Arch Linux, with the
# files from dist instead of the release, and writes its .SRCINFO.
set -euo pipefail
cd "$(dirname "$0")/.."
cp dist/openspark-*.tar.gz linux/runner/icon.png LICENSE dist/aur/
docker run --rm -v "$PWD/dist/aur:/aur" archlinux:latest bash -euo pipefail -c '
  pacman -Syu --noconfirm --needed base-devel xorg-server-xvfb >/dev/null
  useradd -m builder
  echo "builder ALL=(ALL) NOPASSWD: ALL" > /etc/sudoers.d/builder
  cp -r /aur /home/builder/aur && chown -R builder /home/builder/aur
  su builder -c "cd ~/aur && makepkg --printsrcinfo > .SRCINFO && makepkg -si --noconfirm"
  pacman -Ql openspark-bin | grep -E "bin/openspark|applications/"
  xvfb-run -a dbus-run-session -- bash -c "openspark & sleep 10; kill \$!"
  cp /home/builder/aur/.SRCINFO /aur/
'
rm dist/aur/*.tar.gz dist/aur/icon.png dist/aur/LICENSE
cat dist/aur/.SRCINFO
