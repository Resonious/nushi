package model

// KeptSide is what a chat's record keeps of its open side chat, so that a
// daemon restart brings it back (ADR 0027's amendment of 2026-12-02): its
// session, which the agent keeps with the conversation (no text of it is
// kept here), where it forked from the chat, and its own mode (its picks
// are the record's SidePicks). While it is kept its session isn't among
// the chat's Throwaway ones; whatever ends it puts it back there, or
// archives it.
type KeptSide struct {
	// SessionID is the side chat's session on the chat's agent, which is
	// its id too.
	SessionID string
	// ForkedAt is the id of the chat's last item the side chat forked
	// with; "" when the chat had none.
	ForkedAt string `json:",omitempty"`
	// Mode is the side chat's own, put back on its session as it opens
	// again.
	Mode string `json:",omitempty"`
	// Empty says a clean stop of the daemon (or of the side chat, with no
	// app following) saw no message sent in it: one that can't come back
	// then ends. Not known (a crash), it is archived instead.
	Empty bool `json:",omitempty"`
}
