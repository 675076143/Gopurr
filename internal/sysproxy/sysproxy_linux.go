//go:build !android

package sysproxy

import (
	"context"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"strconv"
	"strings"
	"time"
)

const schema = "org.gnome.system.proxy"

var protocols = [...]string{"http", "https", "socks"}
var supported = hasSettings()

func hasSettings() bool {
	if os.Getenv("DBUS_SESSION_BUS_ADDRESS") == "" {
		return false
	}
	if plasma {
		for _, name := range []string{"kreadconfig6", "kwriteconfig6", "dbus-send"} {
			if _, err := exec.LookPath(name); err != nil {
				return false
			}
		}
		return true
	}
	_, err := setting("get", "", "mode")
	return err == nil
}
func Service() (string, error) {
	if !supported {
		return "", errors.New("desktop proxy provider unavailable")
	}
	if plasma {
		return "kioslaverc", nil
	}
	return schema, nil
}
func SetTimeout(time.Duration) {}
func setting(op, proto, key string, value ...string) (string, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Second)
	defer cancel()
	name := schema
	if proto != "" {
		name += "." + proto
	}
	b, err := exec.CommandContext(ctx, "gsettings", append([]string{op, name, key}, value...)...).Output()
	if err != nil {
		return "", fmt.Errorf("gsettings %s %s %s: %w", op, name, key, err)
	}
	return strings.TrimSpace(string(b)), nil
}
func Current() (State, error) {
	if !supported {
		return State{}, nil
	}
	if plasma {
		return kdeCurrent()
	}
	mode, err := setting("get", "", "mode")
	if err != nil {
		return State{}, err
	}
	s := State{Supported: true, Service: schema, ProtocolsKnown: true, Enabled: mode == "'manual'", PACEnabled: mode == "'auto'"}
	for i, p := range protocols {
		host, err := setting("get", p, "host")
		if err != nil {
			return State{}, err
		}
		port, err := setting("get", p, "port")
		if err != nil {
			return State{}, err
		}
		n, err := strconv.Atoi(port)
		if err != nil {
			return State{}, err
		}
		if len(host) < 2 || host[0] != '\'' || host[len(host)-1] != '\'' || strings.ContainsAny(host[1:len(host)-1], "'\\") {
			return State{}, errors.New("unexpected GSettings proxy host")
		}
		s.Protocols[i] = Endpoint{Enabled: s.Enabled, Server: host[1 : len(host)-1], Port: n}
	}
	s.Server, s.Port = s.Protocols[0].Server, s.Protocols[0].Port
	return s, nil
}
func writeSettings(s State) error {
	mode := "none"
	if s.PACEnabled {
		mode = "auto"
	} else if s.Enabled {
		mode = "manual"
	}
	for i, p := range protocols {
		e := s.Protocols[i]
		if _, err := setting("set", p, "host", "'"+e.Server+"'"); err != nil {
			return err
		}
		if _, err := setting("set", p, "port", strconv.Itoa(e.Port)); err != nil {
			return err
		}
	}
	_, err := setting("set", "", "mode", mode)
	return err
}
func Enable(port int) error { return Apply("127.0.0.1", port) }
func Apply(server string, port int) error {
	if port < 1 || port > 65535 || strings.ContainsAny(server, "'\\") {
		return errors.New("invalid proxy endpoint")
	}
	if plasma {
		return Restore(kdeState(server, port))
	}
	s := State{Service: schema, Enabled: true, ProtocolsKnown: true}
	for i := range s.Protocols {
		s.Protocols[i] = Endpoint{Enabled: true, Server: server, Port: port}
	}
	return Restore(s)
}
func Restore(s State) error {
	if !supported || !s.ProtocolsKnown {
		return errors.New("missing desktop proxy state")
	}
	before, err := Current()
	if err != nil {
		return err
	}
	if before.Service != s.Service {
		return errors.New("different desktop proxy provider")
	}
	if plasma {
		err = kdeWrite(s.KDE)
		if err == nil {
			after, readErr := Current()
			if readErr == nil && after.KDE == s.KDE {
				return nil
			}
			err = errors.Join(readErr, errors.New("KIO proxy change did not persist"))
		}
		return errors.Join(err, kdeWrite(before.KDE))
	}
	if err = writeSettings(s); err == nil {
		var after State
		after, err = Current()
		if err == nil && after.Enabled == s.Enabled && after.PACEnabled == s.PACEnabled && after.Protocols == s.Protocols {
			return nil
		}
		if err == nil {
			err = errors.New("GSettings proxy change did not persist")
		}
	}
	return errors.Join(err, writeSettings(before))
}
func Disable() error {
	if plasma {
		s, err := Current()
		if err != nil {
			return err
		}
		s.KDE[3] = "0"
		return Restore(s)
	}
	_, err := setting("set", "", "mode", "none")
	return err
}
