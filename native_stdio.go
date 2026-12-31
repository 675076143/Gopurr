package main

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"io"
	"sync"
	"time"

	"gopurr/internal/nativehost"
)

type stdioRequest struct {
	ID     uint64          `json:"id"`
	Method string          `json:"method"`
	Params json.RawMessage `json:"params"`
}

type stdioReply struct {
	ID     uint64 `json:"id"`
	Result any    `json:"result"`
	Error  string `json:"error,omitempty"`
}

// The only peer is the spawning frontend. Keep long polls off the request
// reader, but serialize complete replies so their bytes cannot interleave.
func serveStdio(in io.Reader, out io.Writer, dispatch nativehost.Handler) error {
	ctx, cancel := context.WithCancel(context.Background())
	var workers sync.WaitGroup
	defer cancel()
	var writeMu sync.Mutex
	var writeErr error
	write := func(reply stdioReply) {
		data, err := json.Marshal(reply)
		if err != nil || len(data) > nativehost.MaxMessage {
			data, _ = json.Marshal(stdioReply{ID: reply.ID, Error: "invalid or oversized RPC response"})
		}
		writeMu.Lock()
		defer writeMu.Unlock()
		if writeErr == nil {
			_, writeErr = out.Write(append(data, '\n'))
			if writeErr != nil {
				cancel()
			}
		}
	}
	slots := make(chan struct{}, 32)
	lines := bufio.NewScanner(in)
	lines.Buffer(make([]byte, 4096), nativehost.MaxMessage+1)
readLoop:
	for lines.Scan() {
		var req stdioRequest
		if json.Unmarshal(lines.Bytes(), &req) != nil || req.ID == 0 || req.Method == "" {
			write(stdioReply{ID: req.ID, Error: "invalid request"})
			continue
		}
		select {
		case slots <- struct{}{}:
		case <-ctx.Done():
			break readLoop
		default:
			write(stdioReply{ID: req.ID, Error: "too many outstanding RPCs"})
			continue
		}
		workers.Add(1)
		go func() {
			defer workers.Done()
			defer func() { <-slots }()
			callCtx, done := context.WithTimeout(ctx, 150*time.Second)
			defer done()
			result, err := dispatch(callCtx, req.Method, req.Params)
			reply := stdioReply{ID: req.ID, Result: result}
			if err != nil {
				reply.Error = err.Error()
				reply.Result = nil
			}
			write(reply)
		}()
	}
	cancel()
	workers.Wait()
	return errors.Join(lines.Err(), writeErr)
}
