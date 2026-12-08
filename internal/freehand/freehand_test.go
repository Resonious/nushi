package freehand

import (
	"errors"
	"fmt"
	"io"
	"path/filepath"
	"reflect"
	"strings"
	"testing"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/nushi/internal/model"
)

var harness Harness

func TestInfo(t *testing.T) {
	want := model.HarnessInfo{Name: "freehand", Title: "Freehand", Resume: "freehand --resume"}
	if got := harness.Info(); !reflect.DeepEqual(got, want) {
		t.Errorf("got %+v", got)
	}
}

// The errors are Freehand 0.1.3's own, from session/load.
func TestGone(t *testing.T) {
	invalid := func(message string) error {
		return fmt.Errorf("session/load: %w", &acp.Error{Code: acp.ErrorCodeInvalidParams, Message: message})
	}
	for _, c := range []struct {
		err  error
		want bool
	}{
		{invalid("Session not found."), true},
		{invalid("cwd does not match the saved session directory."), false},
		{invalid("Invalid sessionId."), false},
		{&acp.Error{Code: acp.ErrorCodeResourceNotFound, Message: "Session not found."}, false},
		{errors.New("session not found"), false},
		{nil, false},
	} {
		if got := harness.Gone(c.err); got != c.want {
			t.Errorf("Gone(%v) = %v, want %v", c.err, got, c.want)
		}
	}
}

// Home follows FREEHAND_HOME, else ~/.freehand.
func TestHome(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)
	t.Setenv("FREEHAND_HOME", "")
	if got, want := Home(), filepath.Join(home, ".freehand"); got != want {
		t.Errorf("default Home = %s, want %s", got, want)
	}
	custom := filepath.Join(home, "custom-fh")
	t.Setenv("FREEHAND_HOME", custom)
	if got := Home(); got != custom {
		t.Errorf("FREEHAND_HOME Home = %s, want %s", got, custom)
	}
}

// With no freehand on PATH, initialize says so in the words the other
// bridges use for a missing CLI, not Go's exec error.
func TestServeBridgeWithoutFreehand(t *testing.T) {
	t.Setenv("PATH", t.TempDir())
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
	_, err := conn.Initialize(t.Context(), &acp.InitializeRequest{ProtocolVersion: 1})
	if err == nil || !strings.Contains(err.Error(), "Freehand isn't installed: there's no freehand on PATH") {
		t.Errorf("initialize = %v", err)
	}
	_ = conn.Close()
	_ = cToBWriter.Close()
	<-served
}
