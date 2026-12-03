package e2e

import (
	"testing"

	"github.com/afrase/nushi/internal/acptest"
	nushiv1 "github.com/afrase/nushi/internal/gen/nushi/v1"
	"github.com/afrase/nushi/internal/testcheck"
)

// opencode 2.4's tasks left running, on the fake playing them as a run of
// opencode 2.4.3 showed (docs/facts/opencode.md): a subagent, which always
// runs in the background now, and a shell moved there. The call completes
// at once and the turn ends; when the task ends, opencode replies on its
// own with no usage report after it. The chat shows that reply as the
// agent working on its own, and once nothing more has come for opencode's
// quiet (held here, ended by the test) the chat is idle again, with no
// verdict. The subagent's row shows it running past the turn's end, its
// child session's steps under it, then done with its last words as its
// result.
func TestAnOpencodeBackgroundTask(t *testing.T) {
	history, quiet := &acptest.History{}, &graces{}
	d := startDaemon(t, t.TempDir(), history, quiet.holdQuiet)
	a := open(t, d)
	for _, c := range []struct{ prompt, call, said, reply, running, ended string }{
		{"run a background subagent",
			"The subagent is working in the background (sessionID: ses_child_of_call_1_0). You will receive a <background-result kind=\"subagent\"> message when it goes idle.",
			"It counts in the background.", "The subagent found two files.",
			"agent general:Do a small job:running::Count the files.:\nstep call_1_0:::Counting.",
			"agent general:Do a small job:done:Two files.:Count the files.:\nstep call_1_0:::Counting.\nstep call_1_0:::Two files."},
		{"run a background shell",
			"Command moved to the background (shell ID: sh_fake1).\nPID: 4242\nOutput is streaming to: shell/sh_fake1.out",
			"It runs in the background.", "The command printed done.", "", ""},
	} {
		id := a.start(&nushiv1.StartChatRequest{Agent: "opencode", Folder: t.TempDir()})
		a.send(id, c.prompt)
		if ended := a.waitFor("the turn's end", turnEnded(id)).GetStatus().GetEnded(); ended != nushiv1.TurnEnd_TURN_END_DONE {
			t.Errorf("%s: the turn ended %v", c.prompt, ended)
		}
		if !testcheck.Eventually(func() bool { return subagentView(a.get(id).Items) == c.running }) {
			t.Errorf("%s: after the turn the subagent is:\n%s\nwant:\n%s", c.prompt, subagentView(a.get(id).Items), c.running)
		}
		if !history.EndBackground(a.get(id).Chat.SessionId) {
			t.Fatalf("%s: nothing left running", c.prompt)
		}
		until(t, "its reply on its own", func() bool {
			snap := a.get(id)
			return snap.Status.OwnTurn && lastItem(snap).Text == c.reply
		})
		until(t, "its own turn's end", func() bool {
			quiet.end()
			return !a.get(id).Status.OwnTurn
		})
		snap := a.get(id)
		want := "USER_MESSAGE:" + c.prompt + ":\nTOOL_CALL:" + c.call + ":completed\nAGENT_MESSAGE:" + c.said +
			":\nNOTICE:On its own, after a background task:own_turn\nTHOUGHT:A result came.:\nAGENT_MESSAGE:" + c.reply + ":"
		if got := topLevel(snap.Items); got != want || snap.Status.Busy {
			t.Errorf("%s (status %v):\n%s\nwant:\n%s", c.prompt, snap.Status, got, want)
		}
		if got := subagentView(snap.Items); got != c.ended {
			t.Errorf("%s: the subagent is:\n%s\nwant:\n%s", c.prompt, got, c.ended)
		}
	}
}
