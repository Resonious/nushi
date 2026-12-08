//go:build unix

package freehand

import (
	"context"
	"os"
	"path/filepath"
	"testing"
	"time"

	"github.com/afrase/nushi/internal/testcheck"
)

// A `freehand models` that runs past its time is ended with what it
// started (procgroup.Bound): one that left a process holding its stdout
// can't keep the run, and the chat's pickers, waiting on it.
func TestListModelsEndsWhatItStartedAtItsTime(t *testing.T) {
	bin := filepath.Join(t.TempDir(), CLI)
	testcheck.Write(t, bin, "#!/bin/sh\nsleep 30 &\nsleep 30\n")
	testcheck.NoErr(t, os.Chmod(bin, 0o700))
	start := time.Now()
	_, err := listModels(context.Background(), bin, 200*time.Millisecond)
	if err == nil {
		t.Error("a run past its time listed models")
	}
	// The timeout, and Bound's second for what's left to let go of stdout,
	// with room for a slow machine; not the 30 s the grandchild sleeps.
	if took := time.Since(start); took > 5*time.Second {
		t.Errorf("took %v", took)
	}
}
