#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
home=$(mktemp -d)
trap 'rm -rf -- "$home"' EXIT
env -i HOME="$home" PATH="$PATH" XDG_RUNTIME_DIR="$home" GOPURR_AUTOSTART=0 \
  NSH_TEST_LIFECYCLE="${NSH_TEST_LIFECYCLE:-0}" GOPURR_CAPTURE_TEST="${GOPURR_CAPTURE_TEST:-0}" GDK_BACKEND=x11 LANG=C.UTF-8 LIBGL_ALWAYS_SOFTWARE=1 unshare -Urn \
  sh -ec 'ip link set lo up; xvfb-run -a -s "-screen 0 1280x900x24" dbus-run-session -- timeout 35 python3 -u scripts/smoke-linux-tray.py'
