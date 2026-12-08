package githubapi

import (
	"encoding/json"
	"io"
	"net/http"
	"testing"

	"github.com/afrase/nushi/internal/model"
)

// sent routes op to a handler that keeps each request's variables as
// they were written and gives the answers in turn (the last one again
// after them).
func (f *fake) sent(op string, answers ...string) *[]string {
	var got []string
	f.route("graphql "+op, func(w http.ResponseWriter, r *http.Request) {
		body, _ := io.ReadAll(r.Body)
		var q struct {
			Variables json.RawMessage `json:"variables"`
		}
		_ = json.Unmarshal(body, &q)
		f.mu.Lock()
		got = append(got, string(q.Variables))
		answer := answers[min(len(got), len(answers))-1]
		f.mu.Unlock()
		_, _ = w.Write([]byte(answer))
	})
	return &got
}

// Every query's and mutation's variables go out byte for byte as they
// always have: keys in order, a nil cursor or body as null, an optional
// input left out rather than sent empty.
func TestVariablesBytes(t *testing.T) {
	f := newFake(t)
	const none = `{"data":{}}`
	reply, resolve, comment, edit := f.sent("Reply", none), f.sent("Resolve", none), f.sent("Comment", none), f.sent("EditPull", none)
	react, review, thread, submit := f.sent("AddReaction", none), f.sent("Review", none), f.sent("Thread", none), f.sent("Submit", none)
	pending := f.sent("PendingReview",
		`{"data":{"node":{"state":"PENDING","comments":{"pageInfo":{"hasNextPage":true,"endCursor":"c1"},"nodes":[]}}}}`,
		`{"data":{"node":{"state":"PENDING","comments":{"pageInfo":{"hasNextPage":false},"nodes":[]}}}}`)
	merge, auto, noAuto := f.sent("Merge", none), f.sent("EnableAuto", none), f.sent("DisableAuto", none)
	enqueue, dequeue, viewedSet := f.sent("Enqueue", none), f.sent("Dequeue", none), f.sent("MarkViewed", none)
	viewed := f.sent("Viewed",
		`{"data":{"repository":{"pullRequest":{"files":{"pageInfo":{"hasNextPage":true,"endCursor":"f1"},"nodes":[]}}}}}`,
		`{"data":{"repository":{"pullRequest":{"files":{"pageInfo":{"hasNextPage":false},"nodes":[]}}}}}`)
	pull := f.sent("PullRequest", `{"data":{"repository":{"pullRequest":{"id":"PR_1","threads":{"pageInfo":{"hasNextPage":true,"endCursor":"t1"},"nodes":[]}}}}}`)
	threads := f.sent("Threads", `{"data":{"node":{"threads":{"pageInfo":{"hasNextPage":false},"nodes":[]}}}}`)
	issue, mergeText, commits := f.sent("Issue", none), f.sent("MergeText", none), f.sent("Commits", none)
	blobs, inbox, items := f.sent("Blobs", none), f.sent("Inbox", none), f.sent("Items", none)
	c := f.client()
	ctx := t.Context()
	title, empty := "Fix the login loop", ""
	drafts := []Draft{{Path: "a.go", Line: 4, Body: "Why?"}, {Path: "b.go", Side: "left", Line: 9, StartLine: 7, Body: "Gone"}}
	steps := []error{
		c.Reply(ctx, "T1", "Done"),
		c.Resolve(ctx, "T1", true),
		c.Comment(ctx, "PR_1", "Thanks"),
		c.EditPull(ctx, "PR_1", &title, nil),
		c.EditPull(ctx, "PR_1", nil, &empty),
		c.EditPull(ctx, "PR_1", &title, &empty),
		c.React(ctx, "IC_1", "thumbs_up", true),
		c.SubmitReview(ctx, Review{Pull: "PR_1", HeadOID: "h1", Event: "comment", Drafts: drafts}),
		c.SubmitReview(ctx, Review{Pull: "PR_1", HeadOID: "h1", Event: "approve", Body: "Good"}),
		c.SubmitReview(ctx, Review{Pull: "PR_1", HeadOID: "h1", Pending: "PRR_1", Event: "comment", Drafts: drafts}),
		c.Merge(ctx, MergeInput{Pull: "PR_1", HeadOID: "h1", Method: "squash", Title: "T", Body: ""}),
		c.Merge(ctx, MergeInput{Pull: "PR_1", HeadOID: "h1", Method: "rebase"}),
		c.EnableAutoMerge(ctx, MergeInput{Pull: "PR_1", HeadOID: "h1", Queue: true}),
		c.EnableAutoMerge(ctx, MergeInput{Pull: "PR_1", HeadOID: "h1"}),
		c.DisableAutoMerge(ctx, "PR_1"),
		c.Enqueue(ctx, "PR_1", "h1"),
		c.Dequeue(ctx, "PR_1"),
		c.SetViewed(ctx, "PR_1", "a.go", true),
	}
	_, _, err := c.Viewed(ctx, "o/r", 7)
	steps = append(steps, err)
	_, err = c.Pull(ctx, "o/r", 7)
	steps = append(steps, err)
	for i, err := range steps {
		if err != nil {
			t.Fatal(i, err)
		}
	}
	// Reads whose answers are empty: only what they asked matters here.
	_, _ = c.Issue(ctx, "o/r", 7)
	_, _ = c.MergeText(ctx, "o/r", 7)
	_, _ = c.Commits(ctx, "o/r", 7)
	_, _ = c.Blobs(ctx, "o/r", []BlobAt{{Commit: "h1", Path: "a.go"}})
	_, _ = c.Inbox(ctx, InboxFilter{})
	_, _ = c.Inbox(ctx, InboxFilter{Days: 30, Wide: []string{"review", "mine", "assigned"}, Owners: []string{"o"}})
	if _, _, err := c.Items(ctx, []model.GitHubRef{{Repo: "a/b", Number: 1}, {Repo: "c/d", Number: 12}, {Repo: "a/b", Number: 3}}); err != nil {
		t.Fatal(err)
	}

	const ib = `is:open archived:false sort:updated-desc`
	const ibo = ib + ` user:o`
	for _, c := range []struct {
		name string
		got  *[]string
		want []string
	}{
		{"Reply", reply, []string{`{"body":"Done","thread":"T1"}`}},
		{"Resolve", resolve, []string{`{"thread":"T1"}`}},
		{"Comment", comment, []string{`{"body":"Thanks","subject":"PR_1"}`}},
		{"EditPull", edit, []string{
			`{"input":{"pullRequestId":"PR_1","title":"Fix the login loop"}}`,
			`{"input":{"body":"","pullRequestId":"PR_1"}}`,
			`{"input":{"body":"","pullRequestId":"PR_1","title":"Fix the login loop"}}`,
		}},
		{"AddReaction", react, []string{`{"content":"THUMBS_UP","subject":"IC_1"}`}},
		{"Review", review, []string{
			`{"body":null,"commit":"h1","event":"COMMENT","pull":"PR_1","threads":[` +
				`{"body":"Why?","line":4,"path":"a.go","side":"RIGHT"},` +
				`{"body":"Gone","line":9,"path":"b.go","side":"LEFT","startLine":7,"startSide":"LEFT"}]}`,
			`{"body":"Good","commit":"h1","event":"APPROVE","pull":"PR_1","threads":[]}`,
		}},
		{"PendingReview", pending, []string{`{"after":null,"review":"PRR_1"}`, `{"after":"c1","review":"PRR_1"}`}},
		{"Thread", thread, []string{
			`{"body":"Why?","line":4,"path":"a.go","review":"PRR_1","side":"RIGHT"}`,
			`{"body":"Gone","line":9,"path":"b.go","review":"PRR_1","side":"LEFT","startLine":7,"startSide":"LEFT"}`,
		}},
		{"Submit", submit, []string{`{"body":null,"event":"COMMENT","review":"PRR_1"}`}},
		{"Merge", merge, []string{
			`{"body":"","head":"h1","method":"SQUASH","pull":"PR_1","title":"T"}`,
			`{"head":"h1","method":"REBASE","pull":"PR_1"}`,
		}},
		{"EnableAuto", auto, []string{`{"head":"h1","pull":"PR_1"}`, `{"body":"","head":"h1","method":"","pull":"PR_1","title":""}`}},
		{"DisableAuto", noAuto, []string{`{"pull":"PR_1"}`}},
		{"Enqueue", enqueue, []string{`{"head":"h1","pull":"PR_1"}`}},
		{"Dequeue", dequeue, []string{`{"pull":"PR_1"}`}},
		{"MarkViewed", viewedSet, []string{`{"path":"a.go","pull":"PR_1"}`}},
		{"Viewed", viewed, []string{`{"after":null,"name":"r","number":7,"owner":"o"}`, `{"after":"f1","name":"r","number":7,"owner":"o"}`}},
		{"PullRequest", pull, []string{`{"name":"r","number":7,"owner":"o"}`}},
		{"Threads", threads, []string{`{"after":"t1","id":"PR_1"}`}},
		{"Issue", issue, []string{`{"name":"r","number":7,"owner":"o"}`}},
		{"MergeText", mergeText, []string{`{"name":"r","number":7,"owner":"o"}`}},
		{"Commits", commits, []string{`{"name":"r","number":7,"owner":"o"}`}},
		{"Blobs", blobs, []string{`{"name":"r","owner":"o"}`}},
		{"Inbox", inbox, []string{
			`{"assigned":"is:issue ` + ib + ` assignee:@me","mine":"is:pr ` + ib + ` author:@me","review":"is:pr ` + ib + ` user-review-requested:@me"}`,
			`{"assigned":"is:issue ` + ibo + ` assignee:@me","assignedAll":"is:issue ` + ibo + ` assignee:@me",` +
				`"mine":"is:pr ` + ibo + ` author:@me","mineAll":"is:pr ` + ibo + ` author:@me",` +
				`"review":"is:pr ` + ibo + ` user-review-requested:@me","reviewAll":"is:pr ` + ibo + ` user-review-requested:@me"}`,
		}},
		{"Items", items, []string{`{"i0":1,"i1":12,"i2":3,"r0n":"b","r0o":"a","r1n":"d","r1o":"c"}`}},
	} {
		if len(*c.got) != len(c.want) {
			t.Errorf("%s: sent %d times, want %d: %q", c.name, len(*c.got), len(c.want), *c.got)
			continue
		}
		for i, w := range c.want {
			if (*c.got)[i] != w {
				t.Errorf("%s %d:\n got %s\nwant %s", c.name, i, (*c.got)[i], w)
			}
		}
	}
}

// A request is the operation's name, the document and its variables, in
// that order.
func TestRequestBytes(t *testing.T) {
	f := newFake(t)
	var got string
	f.route("graphql Dequeue", func(w http.ResponseWriter, r *http.Request) {
		body, _ := io.ReadAll(r.Body)
		got = string(body)
		_, _ = w.Write([]byte(`{"data":{}}`))
	})
	if err := f.client().Dequeue(t.Context(), "PR_1"); err != nil {
		t.Fatal(err)
	}
	want := `{"operationName":"Dequeue","query":"mutation Dequeue($pull: ID!) {\n  dequeuePullRequest(input: {id: $pull}) { mergeQueueEntry { id } }\n}",` +
		`"variables":{"pull":"PR_1"}}`
	if got != want {
		t.Fatalf("\n got %s\nwant %s", got, want)
	}
}
