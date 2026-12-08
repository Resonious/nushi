package acptest

// Freehand makes an Agent answer as freehand 0.1.3 (`freehand acp`) does
// where Nushi's features follow it (docs/facts/freehand.md): it names
// itself "fake-freehand", advertises loadSession, image, embeddedContext
// and http MCP with no sessionCapabilities (no list, fork, delete or
// close), and returns invalid params (-32602) "Session not found." for a
// session it doesn't have.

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
