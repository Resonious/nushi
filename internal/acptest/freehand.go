package acptest

import "encoding/json"

// Freehand makes an Agent answer as `nushid freehand-acp` (wrapping
// freehand 0.1.3 `freehand acp`) does where Nushi's features follow it
// (docs/facts/freehand.md): it names itself "fake-freehand", advertises
// loadSession, image, embeddedContext and http MCP with no
// sessionCapabilities (no list, fork, delete or close), offers model and
// reasoning_effort config options, and returns invalid params (-32602)
// "Session not found." for a session it doesn't have.

// freehandAnswer is the answer to f in place of the plain fake's result,
// where Freehand's differs: its initialize, and its options with a
// session opened or loaded and after one is set.
func (a *Agent) freehandAnswer(f frame, opened string, result any) any {
	switch f.Method {
	case "initialize":
		return a.withSignIn(freehandInit())
	case "session/new", "session/fork":
		return freehandSession(opened)
	case "session/load":
		return map[string]any{"configOptions": freehandOptions("", "")}
	case "session/set_config_option":
		var set struct{ ConfigID, Value string }
		_ = json.Unmarshal(f.Params, &set)
		return map[string]any{"configOptions": freehandOptions(set.ConfigID, set.Value)}
	}
	return result
}

func freehandInit() map[string]any {
	return map[string]any{
		"protocolVersion": 1,
		"agentInfo":       map[string]any{"name": "fake-freehand", "version": "0.1.3"},
		"agentCapabilities": map[string]any{
			"loadSession":        true,
			"promptCapabilities": map[string]any{"image": true, "embeddedContext": true},
			"mcpCapabilities":    map[string]any{"http": true, "sse": false},
		},
		"authMethods": []any{},
	}
}

func freehandSession(id string) map[string]any {
	return map[string]any{
		"sessionId":     id,
		"configOptions": freehandOptions("", ""),
	}
}

func freehandOptions(set, value string) []map[string]any {
	opts := []map[string]any{
		{
			"id":           "model",
			"name":         "Model",
			"category":     "model",
			"type":         "select",
			"currentValue": "fh-alpha",
			"options": []map[string]any{
				{"value": "fh-alpha", "name": "FH Alpha"},
				{"value": "fh-beta", "name": "FH Beta"},
			},
		},
		{
			"id":           "reasoning_effort",
			"name":         "Reasoning effort",
			"category":     "thought_level",
			"type":         "select",
			"currentValue": "high",
			"options": []map[string]any{
				{"value": "low", "name": "Low"},
				{"value": "medium", "name": "Medium"},
				{"value": "high", "name": "High"},
			},
		},
	}
	for _, o := range opts {
		if o["id"] == set {
			o["currentValue"] = value
		}
	}
	return opts
}
