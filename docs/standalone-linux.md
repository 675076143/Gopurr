# Linux standalone desktop

This experimental build uses the NSH 0.12.0 Linux runner and the Go backend
from Gopurr 0.6.154 (37d24a4). It runs the existing TSX desktop without
building the Rust host. The original Linux build remains available.

## Choose a package

* `scripts/standalone-linux.sh --lab` (default) builds
  `.cache/lab-out/GopurrLab.tar.gz`. Launch `GopurrLab/GopurrLab`. It keeps
  its own settings, subscriptions, startup entry and port in a separate
  profile under `$XDG_CONFIG_HOME/GopurrLab`. It cannot manage the production
  service. Proxy and routing changes can still affect the entire machine.
* `scripts/standalone-linux.sh --production` builds
  `.cache/production-out/Gopurr.tar.gz`. Launch `Gopurr/Gopurr`. This is a
  development build sharing the installed Linux application's ID, data
  directory, migration snapshot, lock, login entry and core. Use it only
  when ready to open your existing profiles. If the installed frontend holds
  the lock, it receives the activation and supported import links, and the
  second frontend exits. To switch frontends, quit the previous desktop
  normally first. Do not stop or replace the system service for this switch.

Extract the whole archive, keep nsh/ beside the executable and use a stable
path for login startup. NSH registers gopurr:// and clash:// handlers.
Neither development build enables updates. The Rust host
remains available via `make native-linux`.

## Service compatibility

The production profile follows the Linux desktop's XDG config directory.
The systemd unit is scoped to the login account's default
`~/.config/Gopurr` directory. A custom XDG directory does not control that
service. The backend checks the enabled unit and core status, including
the socket, privilege and protocol versions. A marketing version difference
can set the update hint even when both protocol versions match. The
standalone package never installs a unit or replaces a privileged binary
during launch. Refer to native/linux/README.md for provisioning.

`scripts/smoke-standalone-service.sh` uses bubblewrap and a disposable
network, PID namespace, private HOME and unit marker. It launches a copy of
the existing core with the unit's arguments and exercises detection,
activation, TUN routing, exit and reconnect to the same PID. It takes an
optional absolute path to the core executable. It does not test host polkit,
systemd enable/disable, upgrades or boot behavior.

## Build and verify

Use Linux x86_64, Go 1.27.5, Python 3, a C compiler, pkg-config and GIO
development files. NSH needs the GTK runtime. NSH FileDialog uses the native GTK or portal picker with the picker
capability. YAML export writes a private file through Go only after selection. The tray probe reads IsStatusNotifierHostRegistered through GIO. Without an available tray, closing the
window requests shutdown. With a tray it asks before the first hide.
Unsaved changes must be saved or discarded before quitting.

From the repository root with Go on PATH:

```sh
NSH_BOOTSTRAP_EMBEDS=none bash scripts/bootstrap-nsh.sh
scripts/standalone-linux.sh
export GOCACHE="$PWD/.cache/build" GOMODCACHE="$PWD/.cache/mod"
go test -tags standalone,with_gvisor . ./internal/autostart ./internal/nativehost ./internal/applications
scripts/smoke-standalone-linux.sh
dbus-run-session -- python3 scripts/smoke-native-desktop.py --stdio --bundle .cache/lab-out/GopurrLab
.cache/lab-out/GopurrLab/GopurrLab
```

The GUI check requires xvfb-run, xauth and dbus-run-session. It uses a
temporary home, checks a multi-megabyte Unicode request, GIO discovery,
snapshot acceptance, a show event and clean exit. The backend check uses an
isolated configuration and a real local SOCKS5 connection. It checks kernel
stop/start, preferences, eight page models, profiles, invalid input,
backup and persistence after restarting. It never requests proxy, TUN or
service changes. Test those separately on a disposable desktop before release.

## Linux host comparison

The source comparison uses the GTK host in native/linux at 37d24a4.
The upgrade fixture uses the installed 0.6.151 executable and UI.

| GTK responsibility | Standalone implementation | Coverage |
| --- | --- | --- |
| desktop.dispatch and desktop.event | Shared desktop client, Go stdio RPC and long polling | Eight page models, real core, preference events, backup and rollback |
| Application rules | GIO enumeration in Go with the same shared-launcher exclusions | Smoke test scans desktop files |
| Open and save | NSH FileDialog and Go private profile export | Profile export validated. Portal choice depends on desktop |
| Clipboard, external links and reveal | NSH Clipboard and Go shell helpers | Linux has no concealed clipboard contract in either host |
| Title bar and placement | Linux inset 0, minimum 840×560, NSH restoreBounds | Legacy 1100×740 test. Old placement is imported once from storage.json and completed storage.log records |
| Activation and URL schemes | Application.launch, secondInstance, reopen, UrlScheme and the existing Go lock | Cold page selection, second launch to rules and gopurr:// import |
| Close, restart and dirty edits | TSX closePress, quitRequest and draft guards | Normal exit, background startup, tray activation and updater restart |
| Login, proxy, TUN and core | Existing Go implementation and frontend executable path | Isolated GSettings, network namespaces and service marker. No real login or polkit changes |
| MCP and systemd provisioning | Relative links to bundled backend and template | Legacy activation through the old filename tested after upgrade |
| Updates | NSH signed manifest and runner restart after Go shutdown | Full download, delta-only, fallback and bad signature |

Run `scripts/smoke-linux-tray.sh` after building the Lab package. It needs
Python GObject, Pillow with XCB, Xvfb, iproute2 and user namespaces.
It creates a temporary StatusNotifierWatcher on a private session bus.
Set `GOPURR_CAPTURE_TEST=1` to save the rules and import screens under .cache.
The test checks a window change, so inspect the captures for the actual text.

### Test the patched NSH Linux runtime

The experimental runtime is based on longbridge/nsh
`0064e89a3be62702e178e30bb02a22e1f5b13005`. Apply the NSH patch to
that checkout first. From Gopurr, with the NSH tree next to this repository:

```sh
(cd ../nsh-lab && CARGO_PROFILE_DEV_DEBUG=0 cargo build --locked -p nsh-linux-app --no-default-features --features js,editor,plot,highlight,updater,svg,net)
export NSH_LINUX_RUNNER="$PWD/../nsh-lab/target/debug/nsh-linux-app"
scripts/standalone-linux.sh --lab
NSH_TEST_LIFECYCLE=1 scripts/smoke-linux-tray.sh
scripts/smoke-linux-teardown.sh
```

Only Lab accepts a runner override. The extracted Lab directory and
`GopurrLab-custom.tar.gz` contain the replacement. `GopurrLab.tar.gz`
keeps the stock runner. Production and release continue using pinned NSH.

* Tray.supportsAvailability enables registration and loss callbacks. On
  panel loss a hidden window reopens. Older runners use the Go GIO probe.
* The writer awaits child.drain() on quota errors and retries the rejected
  chunk. A stalled drain times out in five seconds. Older runners retry
  with a timer. The 1 MiB stdin queue and 8 MiB stdout line limit remain.
* The backend opts into 1800 ms of Unix teardown grace. The teardown test
  creates a private network, D-Bus session, Xvfb display and temporary
  config. It verifies proxy restoration after Application.quit() without
  host.shutdown. SIGKILL or a host crash can still bypass cleanup.
* The old storage directory and relative archive links are still handled
  here. Tray availability cannot guarantee visibility in a particular panel.

Neither Linux host provides system-wide shortcut registration. A separate
product decision is needed for Wayland portal permissions and bindings.

## Integration notes

The stdio transport uses newline-delimited JSON, request IDs, a single
ordered stdin writer and up to 32 concurrent backend calls. The event poll
waits up to 15 seconds without blocking the other calls. Messages are limited
to 32 MiB. NSH accepts 1 MiB of queued input, so writes are chunked and retry
only quota errors. The frontend assembles stdout chunks because NSH's line
mode stops at 8 MiB. Session environment keys must be explicitly granted.
The Linux desktop scan uses GIO with the standalone build tag.

A forced VM exit can kill the child process group without a graceful shutdown.
Normal quit waits for the Go process before exiting or restarting. The UI
reports unexpected backend exits and does not replay pending mutations.
The tray probe checks for a registered StatusNotifier host. It cannot confirm
that a particular desktop panel actually displays the icon.

## Linux network regression

Run `scripts/smoke-standalone-network.sh` after packaging. It requires
unprivileged user and network namespaces, /dev/net/tun, iproute2, gsettings
and dbus-run-session. It creates a private bus, HOME and dummy uplink. It
checks GSettings restoration, the actual route through Meta, removal of
the interface and restoration of policy rules. It does not install or touch
the system service. Keep the with_gvisor build tag even when adding other
tags. Without it the kernel can proxy normally but cannot start its TUN.

This check targets the Lab package. Test reuse of a separate managed core
with the service check above.

## Release and update verification

Linux CI runs `make native-linux-release`. This builds the production profile
with the updater enabled in the staging tree only. The output is
`.cache/release-linux/Gopurr-<version>-linux-x86_64.tar.gz`. The archive
contains `gopurr/gopurr` and `gopurr/nsh/assets/gopurr-desktop`. Keep the
whole extracted directory together. The versioned release archive includes relative links for the old
top-level backend, service template, README and icons. Preserve the links
when moving the installed directory. The systemd installation path is unchanged.

The Linux installation ID stays `io.github.csic21.Gopurr`. The updater uses
the shared manifest ID, GitHub repository and public key from native/ui/nsh.json.
The publish workflow signs the combined manifest. Packaging alone does not
publish or sign a release.

After building, run `python3 scripts/smoke-linux-update.py` with Xvfb, xauth
and dbus-run-session installed. It generates a temporary key, serves a
tampered manifest followed by the signed manifest on loopback, and removes
the full downloads before running the UI. The test verifies a delta between
two standalone builds, relaunch, Go reconnection and a preserved data file.
It does not cover migration from an installed Rust host.

## Upgrade from the Linux Rust host

After `make native-linux-release`, run the following with a trusted, extracted
0.6.151 installation. The default source is ~/.local/opt/Gopurr.

```sh
scripts/smoke-linux-legacy.sh ~/.local/opt/Gopurr full
scripts/smoke-linux-legacy.sh ~/.local/opt/Gopurr delta
scripts/smoke-linux-legacy.sh ~/.local/opt/Gopurr fallback
```

These tests require bubblewrap with user namespaces, Xvfb, xauth, libXtst,
iproute2, tar and dbus-run-session. The wrapper mounts both builds read-only,
creates a disposable home and private network, and copies the legacy app
before substituting a local feed and temporary public key. The old GTK UI
runs in English at 1x. The clicks target its 0.6.151 download and restart
buttons. Adjust the coordinates if the old dialog changes.

The delta base is rebuilt from the copy including its local feed. Delta mode
removes the full download. Fallback mode changes one byte of whitespace
after building the base and leaves the full archive available. Always
publish the full archive alongside patches. The target archive stays
unchanged and must restore the production public key. The test shuts down
the new Go backend through its activation endpoint.
