#!/bin/bash
# Installs the .rpm in dist on a fresh Fedora and opens it.
set -euo pipefail
cd "$(dirname "$0")/.."
docker run --rm -v "$PWD/dist:/dist:ro" fedora:latest bash -euo pipefail -c '
  cat /etc/fedora-release
  dnf install -y /dist/openspark-*.rpm xorg-x11-server-Xvfb xprop dbus-daemon \
    mesa-dri-drivers desktop-file-utils >/dev/null
  rpm -qi openspark
  rpm -ql openspark | grep -vE "^/opt"
  desktop-file-validate /usr/share/applications/io.github.mevj.openspark.desktop
  Xvfb :99 -screen 0 1400x1000x24 & export DISPLAY=:99
  sleep 2
  dbus-run-session -- openspark & app=$!
  sleep 15
  # The desktop finds the name and icon by this, so it must be the name of the
  # menu entry.
  id=$(xprop -name "Open Spark" WM_CLASS)
  echo "$id"
  [[ "$id" == *\"io.github.mevj.openspark\"* ]]
  kill $app
  dnf remove -y openspark >/dev/null
  [ ! -e /opt/openspark ]
'
