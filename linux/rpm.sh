#!/bin/bash
# Packs the app for Fedora from the folders of the .deb, which package.sh makes:
# rpm.sh <version> <folder> <glibc version>
set -euo pipefail
cd "$(dirname "$0")/.."
version=$1 files=$(realpath "$2") libc=$3
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# The app's own libraries in /opt are left as they are, and aren't offered to
# or asked from other packages.
cat > "$work/openspark.spec" <<SPEC
%global debug_package %{nil}
%global __os_install_post %{nil}
%global _build_id_links none
Name: openspark
Version: $version
Release: 1
Summary: Private harness for your own AI models
License: MIT
URL: https://github.com/MEVJ/open-spark
AutoReqProv: no
# Flutter opens the graphics libraries by itself, so nothing else asks for them.
Requires: glibc >= $libc, libstdc++, gtk3, libsecret, libglvnd-egl, libglvnd-gles
Recommends: poppler-utils

%description
Works with any OpenAI-compatible server.

%install
mkdir -p %{buildroot}
cp -a "$files/opt" "$files/usr" %{buildroot}/

%files
/opt/openspark
/usr/bin/openspark
/usr/share/applications/io.github.mevj.openspark.desktop
/usr/share/pixmaps/io.github.mevj.openspark.png
/usr/share/doc/openspark
SPEC
rpmbuild -bb --target x86_64 --define "_topdir $work/rpm" "$work/openspark.spec"
cp "$work"/rpm/RPMS/x86_64/*.rpm "dist/openspark-$version.rpm"
