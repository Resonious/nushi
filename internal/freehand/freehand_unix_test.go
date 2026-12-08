//go:build unix

package freehand

import (
	"io"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"testing"
	"time"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/testcheck"
)

// `freehand acp` stays in the bridge's process group, as a bridge's CLI
// does (agentproc.Pipe): the daemon stops a bridge by killing its group,
// which then takes Freehand and what it started too. In a group of its
// own, a Freehand slow to exit outlived the stop. Once the client goes,
// the bridge has ended it.
func TestServeBridgeKeepsFreehandInItsGroup(t *testing.T) {
	bin := t.TempDir()
	pidFile := filepath.Join(t.TempDir(), "pid")
	// Not `acp` (`freehand models`): nothing listed. `acp`: its pid, then
	// it reads its input to the end and exits, as Freehand does.
	testcheck.Write(t, filepath.Join(bin, CLI), "#!/bin/sh\n[ \"$1\" = acp ] || exit 0\necho $$ > '"+pidFile+"'\ncat >/dev/null\n")
	testcheck.NoErr(t, os.Chmod(filepath.Join(bin, CLI), 0o755))
	t.Setenv("PATH", bin+string(os.PathListSeparator)+os.Getenv("PATH"))
	t.Setenv("FREEHAND_HOME", t.TempDir())
	old := warnTo
	t.Cleanup(func() { warnTo = old })

	cToBReader, cToBWriter := io.Pipe()
	bToCReader, bToCWriter := io.Pipe()
	served := make(chan struct{})
	go func() {
		defer close(served)
		ServeBridge(cToBReader, bToCWriter, io.Discard)
	}()
	conn := acp.NewAgentConn(bToCReader, cToBWriter, func(*acp.AgentConn) acp.Client { return &recordingClient{} })
	go func() { _, _ = conn.Initialize(t.Context(), &acp.InitializeRequest{ProtocolVersion: 1}) }() // the stub never answers

	var pid int
	testcheck.Wait(t, "freehand acp to start", func() bool {
		b, err := os.ReadFile(pidFile)
		if err != nil || !strings.HasSuffix(string(b), "\n") {
			return false
		}
		pid, err = strconv.Atoi(strings.TrimSpace(string(b)))
		return err == nil
	})
	t.Cleanup(func() { _ = syscall.Kill(pid, syscall.SIGKILL) })
	if g, err := syscall.Getpgid(pid); err != nil || g != syscall.Getpgrp() {
		t.Errorf("freehand acp's group %d (%v), the bridge's %d", g, err, syscall.Getpgrp())
	}

	_ = conn.Close()
	_ = cToBWriter.Close()
	select {
	case <-served:
	case <-time.After(10 * time.Second):
		t.Fatal("the bridge did not end with its client")
	}
	if !testcheck.Eventually(func() bool { return syscall.Kill(pid, 0) != nil }) {
		t.Error("freehand acp outlived the bridge")
	}
}
