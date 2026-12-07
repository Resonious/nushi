package codex

import (
	"os"
	"slices"
	"testing"
)

// The Go agent is this executable's subcommand, in the daemon's folder,
// with the chat's environment and codex's path as the agent reads it.
func TestTheGoAgentsCommand(t *testing.T) {
	env := []string{"PATH=/bin", "HOME=/h"}
	cmd, err := goCommand("/data", "/bin/codex", env)
	self, _ := os.Executable()
	if err != nil || !slices.Equal(cmd.Args, []string{self, "codex-acp"}) || cmd.Dir != "/data" {
		t.Errorf("args %q in %q", cmd.Args, cmd.Dir)
	}
	if want := []string{"PATH=/bin", "HOME=/h", "CODEX_PATH=/bin/codex"}; !slices.Equal(cmd.Env, want) {
		t.Errorf("env %q", cmd.Env)
	}
	if len(env) != 2 {
		t.Errorf("the chat's environment changed: %q", env)
	}
}
