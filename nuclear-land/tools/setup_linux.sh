#!/bin/bash
# Set up an Ubuntu/Debian machine to build and test Nuclear Land: ACME from apt, and VICE 3.10
# (the version the tests are written against) built from source with the headless UI, ROMs
# included, into /opt/vice-3.10. x64sc and c1541 are linked into /usr/local/bin, where
# tests/vice.py and tools/make_disk.py find them on the PATH. No display or xvfb is needed.
#
# Takes 5-10 minutes the first time; skips the VICE build when /opt/vice-3.10 is already there.
# Runs as root, or with sudo for the steps that need it. Needs downloads.sourceforge.net and
# gigenet.dl.sourceforge.net (the mirror is pinned so the hosts are known in advance).
#
# Usage: tools/setup_linux.sh
set -e
SUDO=""
[ "$(id -u)" -eq 0 ] || SUDO="sudo"
VICE=vice-3.10
SHA256=8e5bac18cbcb9f192380ad3ef881f8790f5b75c41d7b3da65d831985d864d6d1

if [ ! -x /opt/$VICE/bin/x64sc ]; then
  $SUDO apt-get update
  $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y acme build-essential pkg-config \
    flex bison dos2unix xa65 libpng-dev zlib1g-dev curl
  work=$(mktemp -d)
  cd "$work"
  curl -fsSL -o $VICE.tar.gz \
    "https://downloads.sourceforge.net/project/vice-emu/releases/$VICE.tar.gz?use_mirror=gigenet"
  echo "$SHA256  $VICE.tar.gz" | sha256sum -c -
  tar xzf $VICE.tar.gz
  cd $VICE
  # headless: no GTK, no display; no sound or network libraries (the tests use -sounddev dummy)
  ./configure --enable-headlessui --without-pulse --without-alsa --without-libcurl \
    --disable-pdf-docs --disable-html-docs --prefix=/opt/$VICE > configure.log
  make -j"$(nproc)" > make.log
  $SUDO make install > install.log
  cd /
  rm -rf "$work"
fi
$SUDO ln -sf /opt/$VICE/bin/x64sc /usr/local/bin/x64sc
$SUDO ln -sf /opt/$VICE/bin/c1541 /usr/local/bin/c1541
echo "ready: $(command -v acme) $(command -v x64sc) $(command -v c1541)"
