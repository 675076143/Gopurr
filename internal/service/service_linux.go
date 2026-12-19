//go:build !android

package service

import (
	"errors"
	"fmt"
	"os"
	"os/exec"
	"os/user"
	"path/filepath"
	"strings"
)

func Available() bool { _, err := exec.LookPath("systemctl"); return err == nil }
func unit() string    { return fmt.Sprintf("gopurr@%d.service", os.Getuid()) }
func defaultHome(dir string) bool {
	u, err := user.Current()
	return err == nil && filepath.Clean(dir) == filepath.Join(u.HomeDir, ".config", "Gopurr")
}
func Installed() bool {
	_, err := os.Stat(filepath.Join("/etc/systemd/system/multi-user.target.wants", unit()))
	return err == nil
}
func ForDataDir(dir string) bool { return defaultHome(dir) && Installed() }
func control(args ...string) error {
	out, err := exec.Command("systemctl", append(args, unit())...).CombinedOutput()
	if err != nil {
		return fmt.Errorf("systemctl %s: %w: %s", args[0], err, strings.TrimSpace(string(out)))
	}
	return nil
}
func Install(_ string, dir string) error {
	if !defaultHome(dir) {
		return errors.New("systemd requires ~/.config/Gopurr")
	}
	if _, err := os.Stat("/usr/local/lib/gopurr/gopurr-desktop"); err != nil {
		return errors.New("请先安装 Gopurr systemd 服务文件和内核")
	}
	return control("enable", "--now")
}
func Uninstall(dir string) error {
	if !ForDataDir(dir) {
		return errors.New("no system service for this home")
	}
	return control("disable", "--now")
}
func EnsureRunning() error {
	if control("is-active", "--quiet") == nil {
		return nil
	}
	return control("start")
}
func StopRunning() error { return control("stop") }
func Restart(dir string) error {
	if !ForDataDir(dir) {
		return errors.New("no system service for this home")
	}
	return control("restart")
}
