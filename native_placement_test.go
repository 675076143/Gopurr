package main

import (
	"os"
	"path/filepath"
	"testing"
)

func TestLegacyWindowSize(t *testing.T) {
	home := t.TempDir()
	dir := filepath.Join(home, "nsh", "io.github.gopurr.nsh.preview")
	if err := os.MkdirAll(dir, 0700); err != nil {
		t.Fatal(err)
	}
	write := func(name, text string) {
		if err := os.WriteFile(filepath.Join(dir, name), []byte(text), 0600); err != nil {
			t.Fatal(err)
		}
	}
	write("storage.json", `{"nsh.window:main":"{\"bounds\":{\"size\":{\"width\":1234,\"height\":810}}}"}`)
	if got := legacyWindowSize(home); got == nil || *got != (legacySize{1234, 810}) {
		t.Fatal(got)
	}
	write("storage.log", `["set","nsh.window:main","{\"bounds\":{\"size\":{\"width\":800,\"height\":9999}}}"]
["clear"]`)
	if got := legacyWindowSize(home); got == nil || *got != (legacySize{840, 4320}) {
		t.Fatal(got)
	}
	write("storage.log", "[\"clear\"]\n")
	if legacyWindowSize(home) != nil {
		t.Fatal("removed placement restored")
	}
}
