//go:build !android

package sysproxy

import (
	"context"
	"fmt"
	"net"
	"net/url"
	"os"
	"os/exec"
	"strconv"
	"strings"
	"time"
)

var plasma = strings.Contains(":"+os.Getenv("XDG_CURRENT_DESKTOP")+":", ":KDE:")
var keys = [...]string{"httpProxy", "httpsProxy", "socksProxy", "ProxyType"}

func kdeCommand(program string, args ...string) (string, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	b, err := exec.CommandContext(ctx, program, args...).Output()
	if err != nil {
		return "", fmt.Errorf("%s: %w", program, err)
	}
	return strings.TrimSuffix(string(b), "\n"), nil
}

func kdeArgs(key string) []string {
	return []string{"--file", "kioslaverc", "--group", "Proxy Settings", "--key", key}
}

func kdeCurrent() (State, error) {
	s := State{Supported: true, Service: "kioslaverc", ProtocolsKnown: true}
	for i, key := range keys {
		value, err := kdeCommand("kreadconfig6", kdeArgs(key)...)
		if err != nil {
			return State{}, err
		}
		s.KDE[i] = value
	}
	s.Enabled = s.KDE[3] == "1"
	for i := range s.Protocols {
		u, err := url.Parse(strings.Replace(s.KDE[i], " ", ":", 1))
		if err != nil || u.User != nil {
			continue
		}
		port, _ := strconv.Atoi(u.Port())
		s.Protocols[i] = Endpoint{Enabled: s.Enabled, Server: u.Hostname(), Port: port}
	}
	s.Server, s.Port = s.Protocols[0].Server, s.Protocols[0].Port
	return s, nil
}

func kdeWrite(values [4]string) error {
	for i, key := range keys {
		args := kdeArgs(key)
		if values[i] == "" {
			args = append(args, "--delete")
		} else {
			args = append(args, "--", values[i])
		}
		if _, err := kdeCommand("kwriteconfig6", args...); err != nil {
			return err
		}
	}
	_, err := kdeCommand("dbus-send", "--session", "--type=signal", "/KIO/Scheduler", "org.kde.KIO.Scheduler.reparseSlaveConfiguration", "string:")
	return err
}

func kdeState(host string, port int) State {
	addr := net.JoinHostPort(host, strconv.Itoa(port))
	return State{Service: "kioslaverc", ProtocolsKnown: true, Enabled: true, KDE: [4]string{"http://" + addr, "http://" + addr, "socks://" + addr, "1"}}
}
