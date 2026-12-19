//go:build !darwin && !windows && (!linux || android)

package service

func ForDataDir(string) bool { return false }
