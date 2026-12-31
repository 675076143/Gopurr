//go:build linux && cgo && standalone

package main

/*
#cgo pkg-config: gio-2.0
#include <gio/gio.h>
// Read the actual boolean on the session bus without starting a watcher.
static int tray_host_available(void) {
    GDBusConnection *bus = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, NULL);
    if (!bus) return 0;
    GVariant *reply = g_dbus_connection_call_sync(bus,
        "org.kde.StatusNotifierWatcher", "/StatusNotifierWatcher",
        "org.freedesktop.DBus.Properties", "Get",
        g_variant_new("(ss)", "org.kde.StatusNotifierWatcher", "IsStatusNotifierHostRegistered"),
        G_VARIANT_TYPE("(v)"), G_DBUS_CALL_FLAGS_NO_AUTO_START, 2000, NULL, NULL);
    g_object_unref(bus);
    if (!reply) return 0;
    GVariant *value;
    g_variant_get(reply, "(v)", &value);
    int available = g_variant_is_of_type(value, G_VARIANT_TYPE_BOOLEAN) && g_variant_get_boolean(value);
    g_variant_unref(value);
    g_variant_unref(reply);
    return available;
}
static void free_apps(GList *apps) { g_list_free_full(apps, g_object_unref); }
*/
import "C"

import (
	"context"
	"os/exec"
	"path/filepath"
	"sort"
	"strings"
	"unsafe"

	"gopurr/internal/applications"
)

func init() {
	standaloneApps = discoverDesktopApps
	standaloneTrayAvailable = func() bool { return C.tray_host_available() != 0 }
}

// Match GIO's desktop visibility and avoid rules for shared launchers.
func discoverDesktopApps(ctx context.Context) ([]applications.Application, error) {
	list := C.g_app_info_get_all()
	defer C.free_apps(list)
	names := map[string]string{}
	for node := list; node != nil; node = node.next {
		if err := ctx.Err(); err != nil {
			return nil, err
		}
		info := (*C.GAppInfo)(unsafe.Pointer(node.data))
		if C.g_app_info_should_show(info) == 0 {
			continue
		}
		program := C.GoString(C.g_app_info_get_executable(info))
		if !filepath.IsAbs(program) && strings.Contains(program, "/") {
			continue
		}
		path, err := exec.LookPath(program)
		if err != nil {
			continue
		}
		path, err = filepath.EvalSymlinks(path)
		if err != nil {
			continue
		}
		base := filepath.Base(path)
		switch base {
		case "env", "sh", "dash", "bash", "zsh", "flatpak", "snap", "java", "node", "wine", "wine64", "gtk-launch", "xdg-open", "systemd-run", "portable", "perl", "ruby":
			continue
		}
		if strings.HasPrefix(base, "python") || strings.HasPrefix(base, "electron") {
			continue
		}
		name := C.GoString(C.g_app_info_get_display_name(info))
		if old, ok := names[path]; !ok || name < old {
			names[path] = name
		}
	}
	result := make([]applications.Application, 0, len(names))
	for path, name := range names {
		result = append(result, applications.Application{Name: name, Path: path, Executable: path})
	}
	sort.Slice(result, func(i, j int) bool {
		a, b := strings.ToLower(result[i].Name), strings.ToLower(result[j].Name)
		if a == b {
			return result[i].Path < result[j].Path
		}
		return a < b
	})
	return result, nil
}
