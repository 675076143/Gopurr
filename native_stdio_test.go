package main

import (
	"bufio"
	"context"
	"encoding/json"
	"io"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
	"time"
)

func TestStdioConcurrent(t *testing.T) {
	input, w := io.Pipe()
	r, output := io.Pipe()
	defer r.Close()
	defer w.Close()
	done := make(chan error, 1)
	go func() {
		done <- serveStdio(input, output, func(ctx context.Context, method string, params json.RawMessage) (any, error) {
			if method == "host.events" {
				<-ctx.Done()
				return nil, ctx.Err()
			}
			return params, nil
		})
	}()
	go func() {
		io.WriteString(w, "bad\n"+`{"id":1,"method":"host.events"}`+"\n")
		json.NewEncoder(w).Encode(stdioRequest{2, "desktop.prefs.save", json.RawMessage(`"` + strings.Repeat("x", 2<<20) + `"`)})
	}()
	lines := bufio.NewReader(r)
	for _, id := range []uint64{0, 2} {
		b, err := lines.ReadBytes('\n')
		var result struct {
			ID     uint64
			Result string
			Error  string
		}
		if err != nil || json.Unmarshal(b, &result) != nil || result.ID != id || (id == 2 && len(result.Result) != 2<<20) || (id == 0 && result.Error == "") {
			t.Fatal(id, err)
		}
	}
	w.Close()
	go io.Copy(io.Discard, r)
	defer output.Close()
	select {
	case err := <-done:
		if err != nil {
			t.Fatal(err)
		}
	case <-time.After(time.Second):
		t.Fatal("EOF did not cancel event poll")
	}
}

func TestProfileSave(t *testing.T) {
	path := filepath.Join(t.TempDir(), "节点.yaml")
	const body = "rules: [MATCH]\n"
	for _, tc := range []struct {
		path, body string
		valid      bool
	}{{"relative", body, false}, {path, body, true}, {path, "", false}} {
		b, _ := json.Marshal(map[string]string{"path": tc.path, "content": tc.body})
		if _, err := saveProfileExport(b); (err == nil) != tc.valid {
			t.Fatal(tc, err)
		}
	}
	if b, err := os.ReadFile(path); err != nil || string(b) != body {
		t.Fatal(string(b), err)
	}
	// Windows privacy is a DACL, not a POSIX mode. Go reports a regular file as 0666.
	if info, err := os.Stat(path); err != nil || (runtime.GOOS != "windows" && info.Mode().Perm() != 0600) {
		t.Fatal(info, err)
	}
}
