//go:build !darwin && !windows && (!linux || android)

package core

import "net/netip"

// TUN services are not offered on these platforms.
func checkTunRoutes(int, []netip.Prefix) error { return nil }
