package githubapi

import (
	"cmp"
	"context"
	"errors"
	"strings"
)

// The writes are GraphQL mutations, each one request (GitHub counts five
// points of its secondary limit for one), a second apart.

const replyMutation = `mutation Reply($thread: ID!, $body: String!) {
  addPullRequestReviewThreadReply(input: {pullRequestReviewThreadId: $thread, body: $body}) { clientMutationId }
}`

// Reply adds a reply to a review thread.
func (c *Client) Reply(ctx context.Context, thread, body string) error {
	_, err := c.graphql(ctx, replyMutation, replyVars{Body: body, Thread: thread}, new(any))
	return err
}

const resolveMutation = `mutation Resolve($thread: ID!) {
  resolveReviewThread(input: {threadId: $thread}) { thread { isResolved } }
}`

const unresolveMutation = `mutation Unresolve($thread: ID!) {
  unresolveReviewThread(input: {threadId: $thread}) { thread { isResolved } }
}`

// Resolve resolves a review thread, or unresolves it.
func (c *Client) Resolve(ctx context.Context, thread string, resolve bool) error {
	doc := resolveMutation
	if !resolve {
		doc = unresolveMutation
	}
	_, err := c.graphql(ctx, doc, threadVars{Thread: thread}, new(any))
	return err
}

const commentMutation = `mutation Comment($subject: ID!, $body: String!) {
  addComment(input: {subjectId: $subject, body: $body}) { clientMutationId }
}`

// Comment adds a comment to a pull request's or an issue's conversation
// (subject is its node id).
func (c *Client) Comment(ctx context.Context, subject, body string) error {
	_, err := c.graphql(ctx, commentMutation, commentVars{Body: body, Subject: subject}, new(any))
	return err
}

const editPullMutation = `mutation EditPull($input: UpdatePullRequestInput!) {
  updatePullRequest(input: $input) { pullRequest { id } }
}`

// EditPull sets a pull request's title or description (pull is its node
// id); a nil one isn't sent, so GitHub leaves it.
func (c *Client) EditPull(ctx context.Context, pull string, title, body *string) error {
	if title == nil && body == nil {
		return errors.New("an edit of nothing")
	}
	in := editPullInput{Body: body, PullRequestID: pull, Title: title}
	_, err := c.graphql(ctx, editPullMutation, editPullVars{Input: in}, new(any))
	return err
}

// Draft is a comment of a review not yet sent: on Line (from StartLine,
// if it's more than one) of Path's Side ("left" for the base, "right" for
// the head).
type Draft struct {
	Path, Side, Body string
	Line, StartLine  int
}

// Review is a review to submit: Event is "comment", "approve" or
// "request_changes".
type Review struct {
	Pull, HeadOID string // the pull request's node id, and the head the drafts are on
	// Pending is my review already pending on GitHub (made in the
	// browser), which the drafts join; "" makes one.
	Pending     string
	Event, Body string
	Drafts      []Draft
}

const reviewMutation = `mutation Review($pull: ID!, $commit: GitObjectID!, $event: PullRequestReviewEvent!, $body: String, $threads: [DraftPullRequestReviewThread]) {
  addPullRequestReview(input: {pullRequestId: $pull, commitOID: $commit, event: $event, body: $body, threads: $threads}) { pullRequestReview { id } }
}`

const threadMutation = `mutation Thread($review: ID!, $path: String!, $line: Int!, $side: DiffSide!, $startLine: Int, $startSide: DiffSide, $body: String!) {
  addPullRequestReviewThread(input: {pullRequestReviewId: $review, path: $path, line: $line, side: $side, startLine: $startLine, startSide: $startSide, body: $body}) { thread { id } }
}`

const submitMutation = `mutation Submit($review: ID!, $event: PullRequestReviewEvent!, $body: String) {
  submitPullRequestReview(input: {pullRequestReviewId: $review, event: $event, body: $body}) { pullRequestReview { id } }
}`

// SubmitReview sends a review with its drafts as threads: one mutation,
// or, when I have a review pending on GitHub, a thread each for the
// drafts not in it yet and then its submission (pending.go). GitHub
// refuses a draft whose lines aren't in the diff, and an approval of my
// own pull request.
func (c *Client) SubmitReview(ctx context.Context, r Review) error {
	event := strings.ToUpper(r.Event)
	switch event {
	case "COMMENT", "APPROVE", "REQUEST_CHANGES":
	default:
		return errors.New("a review comments, approves or requests changes")
	}
	if event != "APPROVE" && strings.TrimSpace(r.Body) == "" && len(r.Drafts) == 0 && r.Pending == "" {
		return errors.New("an empty review")
	}
	var body *string // null when there's none
	if r.Body != "" {
		body = &r.Body
	}
	if r.Pending == "" {
		threads := make([]reviewThread, 0, len(r.Drafts))
		for _, d := range r.Drafts {
			threads = append(threads, d.thread())
		}
		v := reviewVars{Body: body, Commit: r.HeadOID, Event: event, Pull: r.Pull, Threads: threads}
		_, err := c.graphql(ctx, reviewMutation, v, new(any))
		return err
	}
	return c.joinPending(ctx, r, event, body)
}

// thread is d as a review's thread: a span's start only when it starts
// above its line.
func (d Draft) thread() reviewThread {
	side := strings.ToUpper(cmp.Or(d.Side, "right"))
	t := reviewThread{Body: d.Body, Line: d.Line, Path: d.Path, Side: side}
	if d.StartLine > 0 && d.StartLine < d.Line {
		t.StartLine, t.StartSide = d.StartLine, side
	}
	return t
}
