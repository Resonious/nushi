package claudeskills

import (
	"encoding/json"
	"testing"

	"github.com/afrase/nushi/internal/model"
)

// A plugin's switch is on or off only when it is true or false; any
// other value still names the plugin, so the project's settings decide
// where it is changed.
func TestPluginSwitch(t *testing.T) {
	var project settings
	if err := json.Unmarshal([]byte(`{"enabledPlugins":{"on@m":true,"off@m":false,"word@m":"yes","none@m":null}}`), &project); err != nil {
		t.Fatal(err)
	}
	for id, want := range map[string][2]bool{"on@m": {true, true}, "off@m": {false, true}, "word@m": {}, "none@m": {}, "gone@m": {}} {
		if on, ok := project.pluginOn(id); on != want[0] || ok != want[1] {
			t.Errorf("%s: %v %v, want %v", id, on, ok, want)
		}
	}
	files := []settings{project, {}}
	for id, want := range map[string]string{"word@m": "local", "none@m": "local", "gone@m": "user"} {
		if got := pluginScope(files, model.Plugin{ID: id, Scope: "user"}); got != want {
			t.Errorf("%s: %s, want %s", id, got, want)
		}
	}
}
