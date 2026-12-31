#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
old=${1:-$HOME/.local/opt/Gopurr}
mode=${2:-full}
bwrap --unshare-all --die-with-parent --ro-bind /usr /usr --ro-bind /etc /etc \
  --symlink usr/bin /bin --symlink usr/lib /lib --symlink usr/lib /lib64 \
  --dev /dev --proc /proc --tmpfs /run --tmpfs /tmp --tmpfs /root \
  --ro-bind "$old" /old --ro-bind "$PWD/.cache/nsh" /test/.cache/nsh \
  --ro-bind "$PWD/.cache/release-linux" /test/.cache/release-linux \
  --ro-bind "$PWD/native/ui/nsh.json" /test/native/ui/nsh.json \
  --ro-bind "$PWD/scripts/smoke-linux-legacy.py" /test/test.py --chdir /test \
  --clearenv --setenv PATH /usr/bin --setenv HOME /root --setenv LANG C.UTF-8 \
  --setenv XDG_CURRENT_DESKTOP GNOME --setenv GDK_BACKEND x11 \
  --setenv GOPURR_AUTOSTART 0 --setenv LIBGL_ALWAYS_SOFTWARE 1 \
  -- timeout 150 xvfb-run -a -s '-screen 0 1280x900x24' dbus-run-session -- python3 -u test.py /old "$mode"
