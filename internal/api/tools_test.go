package api

import (
	"context"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/afrase/nushi/internal/testcheck"
	"github.com/afrase/nushi/internal/tools"
)

// The answers tools-mcp reads go out byte for byte as they always have:
// a list's instructions before its tools (an empty list as []), a call's
// isError before its text.
func TestToolsAnswerBytes(t *testing.T) {
	ts := tools.New()
	key := ts.Key(tools.Grant{Chat: "c", Agent: "fake"})
	socket, _ := Handlers(Services{}, ts, "tok")
	srv := httptest.NewServer(socket)
	t.Cleanup(srv.Close)
	post := func(path, body string) string {
		req, err := http.NewRequestWithContext(context.Background(), http.MethodPost, srv.URL+path, strings.NewReader(body))
		testcheck.NoErr(t, err)
		req.Header.Set("Authorization", "Bearer "+key)
		resp, err := http.DefaultClient.Do(req)
		testcheck.NoErr(t, err)
		defer resp.Body.Close() //nolint:errcheck // read whole below
		b, err := io.ReadAll(resp.Body)
		testcheck.NoErr(t, err)
		return string(b)
	}
	if got, want := post("/tools/list", "{}"), `{"instructions":"","tools":[]}`+"\n"; got != want {
		t.Errorf("list: %q, want %q", got, want)
	}
	if got := post("/tools/call", `{"name":"nope","arguments":{}}`); !strings.HasPrefix(got, `{"isError":true,"text":"`) {
		t.Errorf("call: %q", got)
	}
}
