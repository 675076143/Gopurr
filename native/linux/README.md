# Linux desktop preview

The GTK 3 host uses the existing authenticated native backend. It supports local YAML and subscription import, activation, refresh, policy groups, latency tests, modes, a tray menu and the MCP backend. It does not implement the NSH editors, mesh UI, global hotkeys or updater.

Install the Go version in go.mod, Python 3 with PyGObject, GTK 3 and Ayatana AppIndicator 3 introspection bindings. Plasma 6 uses kreadconfig6, kwriteconfig6 and dbus-send for KIO. Other desktops use GSettings and need the GNOME proxy schemas and a writable session dconf database. Applications ignoring these settings need an explicit proxy or TUN.

Run `make native-linux` and launch `bin/linux/gopurr` as your desktop user. Closing the window hides it. Use the Quit button or tray to exit. Data lives under `$XDG_CONFIG_HOME/Gopurr` (normally `~/.config/Gopurr`). For MCP use `bin/linux/gopurr-desktop --mcp`.

## Optional systemd core

Only use this with a trusted build and the default home directory. The system service runs as your UID with CAP_NET_ADMIN. The account controls its configuration and can change machine-wide routing and DNS. Use a local account with a home available at boot. Do not run the desktop as root.

After the first launch install the reviewed binary and template as administrator.

```sh
sudo install -Dm755 bin/linux/gopurr-desktop /usr/local/lib/gopurr/gopurr-desktop
sudo install -Dm644 native/linux/gopurr@.service /etc/systemd/system/gopurr@.service
sudo systemctl daemon-reload
```

Choose 启用 TUN 服务 and authorize systemd via polkit. Then enable TUN. The service starts at boot and can keep running after the window exits. To remove it, turn off TUN and select 停用 TUN 服务, or run `sudo systemctl disable --now "gopurr@$(id -u).service"`. Update the installed core separately when upgrading the desktop.
