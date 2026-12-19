//go:build !android

package sysproxy

import (
	"os"
	"os/exec"
	"testing"
)

// Re-exec under a private bus and dconf database. Never use the caller's settings.
func TestLinuxProxyRoundTrip(t *testing.T) {
	if os.Getenv("GOPURR_TEST_PRIVATE_BUS") != "1" {
		for _, bin := range []string{"dbus-run-session", "gsettings"} {
			if _, err := exec.LookPath(bin); err != nil {
				t.Skip(err)
			}
		}
		home := t.TempDir()
		cmd := exec.Command("dbus-run-session", "--", os.Args[0], "-test.run=^TestLinuxProxyRoundTrip$")
		cmd.Env = []string{"PATH=" + os.Getenv("PATH"), "HOME=" + home, "XDG_CONFIG_HOME=" + home, "XDG_RUNTIME_DIR=" + t.TempDir(), "GOPURR_TEST_PRIVATE_BUS=1"}
		if out, err := cmd.CombinedOutput(); err != nil {
			t.Fatalf("%v: %s", err, out)
		}
		return
	}
	if !supported {
		t.Skip("GSettings schemas unavailable")
	}
	if plasma {
		if err := kdeWrite([4]string{"http://localhost 1234", "", "", "2"}); err != nil {
			t.Fatal(err)
		}
	} else {
		if _, err := setting("set", "", "mode", "auto"); err != nil {
			t.Fatal(err)
		}
	}
	before, err := Current()
	if err != nil || (!plasma && !before.PACEnabled) || (plasma && before.KDE[3] != "2") {
		t.Fatal(before, err)
	}
	c := NewController()
	if err := c.Enable(17890, &before); err != nil {
		t.Fatal(err)
	}
	if got, err := Current(); err != nil || !got.OwnedBy(17890) {
		t.Fatal(got, err)
	}
	if err := c.Restore(17890, &before); err != nil {
		t.Fatal(err)
	}
	if got, err := Current(); err != nil || got != before {
		t.Fatal(got, err)
	}
}

func TestPlasmaProxyRoundTrip(t *testing.T) {
	for _, tool := range []string{"kreadconfig6", "kwriteconfig6", "dbus-run-session", "dbus-send"} {
		if _, err := exec.LookPath(tool); err != nil {
			t.Skip(err)
		}
	}
	home := t.TempDir()
	cmd := exec.Command("dbus-run-session", "--", os.Args[0], "-test.run=^TestLinuxProxyRoundTrip$")
	cmd.Env = []string{"PATH=" + os.Getenv("PATH"), "HOME=" + home, "XDG_CONFIG_HOME=" + home, "XDG_RUNTIME_DIR=" + t.TempDir(), "XDG_CURRENT_DESKTOP=KDE", "GOPURR_TEST_PRIVATE_BUS=1"}
	if out, err := cmd.CombinedOutput(); err != nil {
		t.Fatalf("%v: %s", err, out)
	}
}
