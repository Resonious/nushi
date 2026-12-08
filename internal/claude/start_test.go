package claude

import (
	"encoding/json"
	"os"
	"slices"
	"testing"

	acp "github.com/afrase/acp-go/unstable"

	"github.com/afrase/claude-acp-go/claudeacp"
)

// Fork-at goes to whatever agent the harness started: Nushi's Go agent,
// which takes the extension from any client (docs/facts/claude.md), so
// its name isn't asked.
func TestForkAtNeedsNoName(t *testing.T) {
	for _, info := range []*acp.Implementation{{Name: claudeacp.Name}, {Name: "another"}, nil} {
		at := harness.ForkAt(&acp.InitializeResponse{AgentInfo: info})
		if at == nil {
			t.Fatalf("%+v: no fork-at", info)
		}
		// The agent reads it as written: a wrong shape forks the whole session.
		got, err := json.Marshal(at("m1"))
		if want := `{"jetbrains":{"air":{"fork":{"messageId":"m1","version":1}}}}`; err != nil || string(got) != want {
			t.Errorf("%+v: fork-at's _meta %s, want %s", info, got, want)
		}
	}
}

// The Go agent is this executable's subcommand, in the daemon's folder,
// with the chat's environment and claude's path as the agent reads it.
func TestTheGoAgentsCommand(t *testing.T) {
	env := []string{"PATH=/bin", "HOME=/h"}
	cmd, err := goCommand("/data", "/bin/claude", env)
	self, _ := os.Executable()
	if err != nil || !slices.Equal(cmd.Args, []string{self, "claude-acp"}) || cmd.Dir != "/data" {
		t.Errorf("args %q in %q", cmd.Args, cmd.Dir)
	}
	if want := []string{"PATH=/bin", "HOME=/h", "CLAUDE_CODE_EXECUTABLE=/bin/claude"}; !slices.Equal(cmd.Env, want) {
		t.Errorf("env %q", cmd.Env)
	}
	if len(env) != 2 {
		t.Errorf("the chat's environment changed: %q", env)
	}
}
