package opencode

import (
	"cmp"
	"encoding/json"
	"strings"

	"github.com/afrase/nushi/internal/model"
)

// subagentTool is the title opencode gives its subagent tool's call; a
// subagent's own call to it is titled "<its session's title>: subagent".
const subagentTool = "subagent"

// ToolCall reads opencode's subagent call: its input names the subagent's
// type (agent), its task (prompt) and a description, which opencode also
// titles the subagent's session with and which titles the call here in
// place of the tool's bare name. An update without the input leaves them
// as they were. opencode can't reach a subagent from the client (nothing
// over ACP stops one or passes it a message: docs/facts/opencode.md), so
// the call has no AgentID.
func (Harness) ToolCall(it *model.Item, _ map[string]any, input json.RawMessage) (ownText bool) {
	named := it.Title == subagentTool || strings.HasSuffix(it.Title, ": "+subagentTool)
	if it.ToolKind != "think" || !named && it.Agent == "" {
		return false
	}
	var in struct {
		Agent       string `json:"agent"`
		Description string `json:"description"`
		Prompt      string `json:"prompt"`
	}
	_ = json.Unmarshal(input, &in)
	it.Agent = cmp.Or(in.Agent, it.Agent, subagentTool)
	it.Prompt = cmp.Or(in.Prompt, it.Prompt)
	if named && in.Description != "" {
		it.Title = in.Description
	}
	return false
}
