//go:build !android

package core

import (
	"net/netip"

	"github.com/sagernet/netlink"
	"golang.org/x/sys/unix"
)

func init() {
	daemonNetAdmin = func() bool {
		var data [2]unix.CapUserData
		header := unix.CapUserHeader{Version: unix.LINUX_CAPABILITY_VERSION_3}
		return unix.Capget(&header, &data[0]) == nil && data[0].Effective&(1<<unix.CAP_NET_ADMIN) != 0
	}
}
func checkTunRoutes(index int, expected []netip.Prefix) error {
	var observed []netip.Prefix
	for _, family := range []int{netlink.FAMILY_V4, netlink.FAMILY_V6} {
		routes, err := netlink.RouteListFiltered(family, &netlink.Route{LinkIndex: index}, netlink.RT_FILTER_OIF|netlink.RT_FILTER_TABLE)
		if err != nil {
			return err
		}
		for _, r := range routes {
			if r.Type != unix.RTN_UNICAST {
				continue
			}
			if r.Dst == nil {
				if family == netlink.FAMILY_V4 {
					observed = append(observed, netip.PrefixFrom(netip.IPv4Unspecified(), 0))
				} else {
					observed = append(observed, netip.PrefixFrom(netip.IPv6Unspecified(), 0))
				}
			} else if prefix, err := netip.ParsePrefix(r.Dst.String()); err == nil {
				observed = append(observed, prefix)
			}
		}
	}
	return checkRouteCoverage(expected, observed)
}
