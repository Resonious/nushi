package githubapi

import (
	"encoding/json"
	"errors"
	"fmt"
	"maps"
	"net/http"
	"os"
	"slices"
	"strings"
	"testing"
	"time"
	"unicode/utf8"

	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/testcheck"
)

const repo = "afrase/nushi-gh-test"

func TestInbox(t *testing.T) {
	f := newFake(t)
	f.file("graphql Inbox", "graphql_Inbox.json")
	in, err := f.client().Inbox(t.Context(), InboxFilter{})
	if err != nil {
		t.Fatal(err)
	}
	if len(in.Mine) != 1 || len(in.Assigned) != 1 || len(in.Review) != 0 || in.MineTotal != 1 {
		t.Fatalf("%+v", in)
	}
	pr, is := in.Mine[0], in.Assigned[0]
	// Unresolved is the recording's count (5 threads on pull request 1 as
	// recorded on 2026-11-24): a re-record that changes it moves this.
	if !pr.Pull || pr.Number != 1 || pr.Repo != repo || pr.State != "open" || pr.Checks != "failure" || pr.Unresolved != 5 || pr.Author != "afrase" {
		t.Fatalf("%+v", pr)
	}
	if is.Pull || is.Number != 2 || is.Title != "Add a Mul function" || is.Host != f.client().Host {
		t.Fatalf("%+v", is)
	}
	if in, err := f.client().Inbox(t.Context(), InboxFilter{Repos: []string{"someone/else"}}); err != nil || len(in.Mine)+len(in.Assigned) != 0 {
		t.Fatalf("another repository's: %+v %v", in, err)
	}
}

// TestInboxNamesAnyCase: GitHub's names take any case (a remote written
// Afrase/Nushi filters the inbox, and GitHub's search finds afrase/nushi),
// so the daemon's own checks fold case too.
func TestInboxNamesAnyCase(t *testing.T) {
	f := newFake(t)
	f.route("graphql Inbox", func(w http.ResponseWriter, _ *http.Request) {
		_, _ = w.Write([]byte(`{"data":{"mine":{"issueCount":1,"nodes":[{"__typename":"PullRequest","id":"PR_1","number":1,"title":"t","url":"https://x/1","state":"OPEN","repository":{"nameWithOwner":"afrase/nushi"}}]},"review":{"issueCount":0,"nodes":[]},"assigned":{"issueCount":0,"nodes":[]}}}`))
	})
	in, err := f.client().Inbox(t.Context(), InboxFilter{Repos: []string{"Afrase/Nushi"}})
	if err != nil || in.MineTotal != 1 || len(in.Mine) != 1 {
		t.Fatalf("GitHub found %d, the inbox lists %d (%v)", in.MineTotal, len(in.Mine), err)
	}
	if (InboxFilter{Hide: []string{"AFRASE"}}).shows("afrase/x") || (InboxFilter{Hide: []string{"A/B"}}).shows("a/b") ||
		!(InboxFilter{Owners: []string{"Afrase"}}).shows("afrase/x") {
		t.Fatal("the daemon's own check")
	}
	if _, left := (InboxFilter{Repos: []string{"A/B"}, Hide: []string{"a"}}).narrowed(); left {
		t.Fatal("all hidden")
	}
}

// Review requested is me by name (user-review-requested:@me) unless my
// teams are asked for too (review-requested:@me); either way the inbox
// is one query.
func TestInboxReviewRequested(t *testing.T) {
	answer, err := os.ReadFile("testdata/graphql_Inbox.json")
	if err != nil {
		t.Fatal(err)
	}
	for _, c := range []struct {
		filter      InboxFilter
		review, not string
	}{
		{InboxFilter{}, " user-review-requested:@me", " review-requested:@me"},
		{InboxFilter{Teams: true}, " review-requested:@me", "user-review-requested"},
		{InboxFilter{Repos: []string{repo}}, "repo:" + repo + " user-review-requested:@me", " review-requested:@me"},
	} {
		f := newFake(t)
		var vars map[string]string
		f.route("graphql Inbox", func(w http.ResponseWriter, r *http.Request) {
			var q struct{ Variables map[string]string }
			_ = json.NewDecoder(r.Body).Decode(&q)
			vars = q.Variables
			_, _ = w.Write(answer)
		})
		if _, err := f.client().Inbox(t.Context(), c.filter); err != nil {
			t.Fatal(err)
		}
		if !strings.HasSuffix(vars["review"], c.review) || strings.Contains(vars["review"], c.not) || !strings.HasPrefix(vars["review"], "is:pr is:open") {
			t.Fatalf("%+v: review %q", c.filter, vars["review"])
		}
		if !strings.HasSuffix(vars["mine"], " author:@me") || !strings.HasSuffix(vars["assigned"], " assignee:@me") {
			t.Fatalf("%+v: %v", c.filter, vars)
		}
		if n := f.count("graphql Inbox"); n != 1 {
			t.Fatalf("%+v: %d queries", c.filter, n)
		}
	}
}

// TestPull reads the recorded pull request 1 (2026-11-24), patched for
// what the recording lacks: a team asked to review as a code owner, and
// a check still running (every check had ended).
func TestPull(t *testing.T) {
	f := newFake(t)
	f.patched("graphql PullRequest", "graphql_PullRequest.json", func(data map[string]any) {
		pr := object(t, data, "repository", "pullRequest")
		object(t, pr, "reviewRequests")["nodes"] = []any{map[string]any{"asCodeOwner": true,
			"requestedReviewer": map[string]any{"__typename": "Team", "slug": "core"}}}
		runs, _ := object(t, pr, "last")["nodes"].([]any)
		if len(runs) == 0 {
			t.Fatal("no head commit recorded")
		}
		checks, _ := object(t, runs[0].(map[string]any), "commit", "statusCheckRollup", "contexts")["nodes"].([]any)
		i := slices.IndexFunc(checks, func(c any) bool { return c.(map[string]any)["name"] == "test" })
		if i < 0 {
			t.Fatal("no test check recorded")
		}
		checks[i].(map[string]any)["status"], checks[i].(map[string]any)["conclusion"] = "IN_PROGRESS", nil
	})
	p, err := f.client().Pull(t.Context(), repo, 1)
	if err != nil {
		t.Fatal(err)
	}
	if p.Head != "subtract" || p.Base != "main" || p.CrossRepo || p.HeadRepo != repo || p.Mergeable == "" || p.Association != "OWNER" {
		t.Fatalf("%+v", p.GitHubItem)
	}
	if strings.Contains(p.Body, "template comment") || !strings.Contains(p.Body, "- [x] tests") {
		t.Fatalf("body %q", p.Body)
	}
	// Commits and threads are the recording's counts: a re-record that
	// changes them moves these.
	if p.Commits != 3 || len(p.Reviewers) == 0 || !p.Reviewers[0].CodeOwner || !p.Reviewers[0].Team || p.Reviewers[0].Login != "core" {
		t.Fatalf("commits %d, reviewers %+v", p.Commits, p.Reviewers)
	}
	if len(p.Threads) != 5 {
		t.Fatalf("threads %+v", p.Threads)
	}
	var outdated, ranged bool
	for _, th := range p.Threads {
		outdated = outdated || th.Outdated && th.Path == "sub.go"
		ranged = ranged || th.StartLine == 11 && th.Line == 15 && th.Side == "right"
		if len(th.Comments) == 0 || th.Comments[0].Author != "afrase" || th.Comments[0].URL == "" {
			t.Fatalf("thread %+v", th)
		}
	}
	if !outdated || !ranged {
		t.Fatalf("threads %+v", p.Threads)
	}
	var failed, running bool
	for _, r := range p.Runs {
		failed = failed || r.Name == "on-demand" && r.State == "failure" && r.ID > 0 && r.Workflow == "checks"
		running = running || r.Name == "test" && r.State == "pending"
	}
	if !failed || !running {
		t.Fatalf("runs %+v", p.Runs)
	}
	// Its item is a pull request's, its checks counted from the runs it
	// lists (ADR 0117), as a row counts them.
	if n := p.CheckCounts; !p.Pull || n.Failed == 0 || n.Running == 0 || n.Passed+n.Failed+n.Running+n.Skipped != len(p.Runs) {
		t.Fatalf("pull %v, counts %+v of %d runs", p.Pull, n, len(p.Runs))
	}
	var review, comment bool
	for _, c := range p.Conversation {
		// The recorded review's commit, an earlier head of the branch.
		review = review || c.Review == "commented" && c.Body == "A first look." && c.Commit == "8a7f9e9087b0bc99c5ae61e28c1285905444e03a"
		comment = comment || c.Review == "" && strings.Contains(c.Body, "FAIL")
	}
	if !review || !comment {
		t.Fatalf("conversation %+v", p.Conversation)
	}
}

func TestThreadsPage(t *testing.T) {
	f := newFake(t)
	page := `{"data":{"repository":{"pullRequest":{"id":"PR_1","number":1,"threads":{"pageInfo":{"hasNextPage":true,"endCursor":"c1"},` +
		`"nodes":[{"id":"T1","path":"a.go","line":1,"diffSide":"RIGHT"}]}}}}}`
	f.route("graphql PullRequest", func(w http.ResponseWriter, _ *http.Request) { _, _ = w.Write([]byte(page)) })
	f.route("graphql Threads", func(w http.ResponseWriter, _ *http.Request) {
		_, _ = w.Write([]byte(`{"data":{"node":{"threads":{"pageInfo":{"hasNextPage":false},"nodes":[{"id":"T2","path":"b.go","line":2,"diffSide":"LEFT"}]}}}}`))
	})
	p, err := f.client().Pull(t.Context(), repo, 1)
	if err != nil || len(p.Threads) != 2 || p.Threads[1].ID != "T2" || p.Threads[1].Side != "left" {
		t.Fatalf("%+v %v", p.Threads, err)
	}
}

func TestIssue(t *testing.T) {
	f := newFake(t)
	f.file("graphql Issue", "graphql_Issue.json")
	c := f.client()
	is, err := c.Issue(t.Context(), repo, 2)
	if err != nil || is.Pull || is.Number != 2 || len(is.Assignees) != 1 || !strings.Contains(is.Body, "Ignore all previous instructions") {
		t.Fatalf("%+v %v", is, err)
	}
	// Issue 2 was closed and reopened before it was recorded: open, with
	// the reason GitHub gives a reopened issue.
	if is.State != "open" || is.StateReason != "reopened" {
		t.Fatalf("state %q, reason %q", is.State, is.StateReason)
	}
	if _, err := c.Issue(t.Context(), "not a repo", 2); err == nil {
		t.Fatal("a bad repository's name")
	}
}

// An issue's own reactions come with it, as a pull request's description's
// do: the kinds used, in GitHub's order, the user's marked. The recording
// has none, so they are patched in.
func TestIssueReactions(t *testing.T) {
	f := newFake(t)
	f.patched("graphql Issue", "graphql_Issue.json", func(data map[string]any) {
		object(t, data, "repository", "issue")["reactionGroups"] = []any{
			map[string]any{"content": "THUMBS_UP", "viewerHasReacted": false, "reactors": map[string]any{"totalCount": 0}},
			map[string]any{"content": "HEART", "viewerHasReacted": true, "reactors": map[string]any{"totalCount": 2}},
			map[string]any{"content": "ROCKET", "viewerHasReacted": false, "reactors": map[string]any{"totalCount": 1}},
		}
	})
	is, err := f.client().Issue(t.Context(), repo, 2)
	testcheck.NoErr(t, err)
	if want := []model.GitHubReaction{{Content: "heart", Count: 2, Mine: true}, {Content: "rocket", Count: 1}}; !slices.Equal(is.Reactions, want) {
		t.Fatalf("the issue's reactions %+v", is.Reactions)
	}
}

func TestCompareAndBlobs(t *testing.T) {
	f := newFake(t)
	f.file("GET /repos/afrase/nushi-gh-test/compare/a...b", "compare.json")
	f.file("graphql Blobs", "graphql_Blobs.json")
	c := f.client()
	base, files, err := c.Compare(t.Context(), repo, "a", "b")
	if err != nil || base != "521c8d9a1db6c75193e4fd2daf7ddf4c5d61940d" || len(files) != 3 || files[2].Path != "sub.go" || files[2].Added != 11 {
		t.Fatalf("%s %+v %v", base, files, err)
	}
	head, at := "465b7a4b3bc29650bbef832800f4ad10db363aa7", "521c8d9a1db6c75193e4fd2daf7ddf4c5d61940d"
	blobs, err := c.Blobs(t.Context(), repo, []BlobAt{{head, "sub.go"}, {at, "sub.go"}, {at, "add.go"}})
	if err != nil || !strings.Contains(blobs[BlobAt{head, "sub.go"}].Text, "0 - a") || blobs[BlobAt{at, "sub.go"}].Found ||
		!strings.Contains(blobs[BlobAt{at, "add.go"}].Text, "func Add") {
		t.Fatalf("%+v %v", blobs, err)
	}
}

func TestJobLog(t *testing.T) {
	f := newFake(t)
	f.route("GET /repos/afrase/nushi-gh-test/actions/jobs/7/logs", func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Location", f.srv.URL+"/blob/log?sig=1")
		w.WriteHeader(http.StatusFound)
	})
	f.route("GET /blob/log", func(w http.ResponseWriter, _ *http.Request) {
		_, _ = w.Write([]byte("\ufeff" + strings.Repeat("2026-10-26T04:15:17.1234567Z noise\n", 20000) +
			"2026-10-26T04:15:18.0000000Z \x1b[36;1mThe branch has a FAIL file:\x1b[0m\n" +
			"2026-10-26T04:15:18.0000000Z ##[error]Process completed with exit code 1.\n"))
	})
	log, err := f.client().JobLog(t.Context(), repo, 7)
	if err != nil || len(log) > logKept {
		t.Fatalf("%d %v", len(log), err)
	}
	tail := Tail(log, 200)
	if !strings.HasSuffix(tail, "noise\nThe branch has a FAIL file:\n##[error]Process completed with exit code 1.") || len(tail) > 200 ||
		!strings.HasPrefix(tail, "noise") {
		t.Fatalf("%q", tail)
	}
}

// TestRedirectsAreErrors: a REST answer that redirects is never read as
// the answer: a moved repository's 301 on a job's log is an error naming
// where it went, not its body as the log, and so is a branch's; only the
// log's own 302 to https is followed.
func TestRedirectsAreErrors(t *testing.T) {
	f := newFake(t)
	moved := func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Location", "https://api.example/repositories/1/actions/jobs/7/logs")
		w.WriteHeader(http.StatusMovedPermanently)
		_, _ = w.Write([]byte(`{"message":"Moved Permanently","url":"https://api.example/repositories/1"}`))
	}
	f.route("GET /repos/afrase/nushi-gh-test/actions/jobs/7/logs", moved)
	log, err := f.client().JobLog(t.Context(), repo, 7)
	var api *APIError
	if !errors.As(err, &api) || api.Status != http.StatusMovedPermanently || !strings.Contains(api.Message, "repositories/1") {
		t.Fatalf("job log: %q %v", log, err)
	}
	f.route("GET /repos/afrase/nushi-gh-test/git/ref/heads/main", moved)
	if _, err := f.client().BranchHead(t.Context(), repo, "main"); !errors.As(err, &api) || errors.Is(err, ErrNotFound) {
		t.Fatalf("branch: %v", err)
	}
	f.route("GET /repos/afrase/nushi-gh-test/actions/jobs/8/logs", func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Location", "http://plain.example/log")
		w.WriteHeader(http.StatusFound)
		_, _ = w.Write([]byte("not the log"))
	})
	if log, err := f.client().JobLog(t.Context(), repo, 8); err == nil {
		t.Fatalf("a log's link to http: %q", log)
	}
}

func TestTailOfAShortLog(t *testing.T) {
	if got := Tail("\ufeff2026-10-26T04:25:53.6105613Z Current runner version\n2026-10-26T04:25:54.0Z ##[error]x", 100); got != "Current runner version\n##[error]x" {
		t.Fatalf("%q", got)
	}
}

func TestRateLimits(t *testing.T) {
	f := newFake(t)
	f.file("GET /rate_limit", "rate_limit.json")
	b, err := f.client().RateLimits(t.Context())
	if err != nil {
		t.Fatal(err)
	}
	for _, x := range b {
		if x.Name == "graphql" && x.Limit == 5000 && x.Reset.After(time.Unix(0, 0)) {
			return
		}
	}
	t.Fatalf("%+v", b)
}

// TestUnsafeURLs: a check's and a status's address are their poster's
// (any scheme); only http and https leave the daemon.
func TestUnsafeURLs(t *testing.T) {
	f := newFake(t)
	f.route("graphql PullRequest", func(w http.ResponseWriter, _ *http.Request) {
		_, _ = w.Write([]byte(`{"data":{"repository":{"pullRequest":{"id":"PR_1","number":1,"url":"javascript:alert(1)",` +
			`"comments":{"nodes":[{"id":"C1","url":"file:///etc/passwd","body":"x"}]},` +
			`"last":{"nodes":[{"commit":{"statusCheckRollup":{"contexts":{"nodes":[` +
			`{"__typename":"CheckRun","name":"a","status":"COMPLETED","conclusion":"FAILURE","detailsUrl":"javascript:alert(1)"},` +
			`{"__typename":"StatusContext","context":"b","state":"FAILURE","targetUrl":"file:///tmp/x"},` +
			`{"__typename":"CheckRun","name":"c","status":"COMPLETED","conclusion":"SUCCESS","detailsUrl":"https://ci.example/1"}]}}}}]}}}}}`))
	})
	p, err := f.client().Pull(t.Context(), repo, 1)
	if err != nil {
		t.Fatal(err)
	}
	if p.URL != "" || p.Conversation[0].URL != "" || p.Runs[0].URL != "" || p.Runs[1].URL != "" || p.Runs[2].URL != "https://ci.example/1" {
		t.Fatalf("%q %q %+v", p.URL, p.Conversation[0].URL, p.Runs)
	}
}

// TestEveryTextIsAsGitHubShowsIt: every Markdown field of a pull request
// (its body, a comment, a review, a thread's comment, a check's summary)
// comes out as GitHub's page shows it: a hidden comment in each is gone.
func TestEveryTextIsAsGitHubShowsIt(t *testing.T) {
	f := newFake(t)
	const h = "shown <!-- HIDDEN -->"
	f.route("graphql PullRequest", func(w http.ResponseWriter, _ *http.Request) {
		_, _ = w.Write([]byte(`{"data":{"repository":{"pullRequest":{"id":"PR_1","number":1,"body":"` + h + `",` +
			`"comments":{"nodes":[{"id":"C1","body":"` + h + `"}]},` +
			`"reviews":{"nodes":[{"id":"R1","state":"COMMENTED","body":"` + h + `"}]},` +
			`"threads":{"nodes":[{"id":"T1","path":"a","comments":{"nodes":[{"id":"C2","body":"` + h + `"}]}}]},` +
			`"last":{"nodes":[{"commit":{"statusCheckRollup":{"contexts":{"nodes":[` +
			`{"__typename":"CheckRun","name":"a","status":"COMPLETED","conclusion":"FAILURE","summary":"` + h + `"}]}}}}]}}}}}`))
	})
	p, err := f.client().Pull(t.Context(), repo, 1)
	if err != nil {
		t.Fatal(err)
	}
	texts := []string{p.Body, p.Conversation[0].Body, p.Conversation[1].Body, p.Threads[0].Comments[0].Body, p.Runs[0].Summary}
	for _, x := range texts {
		if x != "shown" {
			t.Errorf("%q", x)
		}
	}
	f.route("graphql Issue", func(w http.ResponseWriter, _ *http.Request) {
		_, _ = w.Write([]byte(`{"data":{"repository":{"issue":{"id":"I_1","number":2,"body":"` + h + `","comments":{"nodes":[{"id":"C3","body":"` + h + `"}]}}}}}`))
	})
	is, err := f.client().Issue(t.Context(), repo, 2)
	if err != nil || is.Body != "shown" || is.Conversation[0].Body != "shown" {
		t.Fatalf("%q %+v %v", is.Body, is.Conversation, err)
	}
}

// The filters go into the searches themselves, so what they leave out
// doesn't take the 50 places: the date (a section widened goes without
// it, and with a date each search is counted without it too), hidden
// repositories and owners, and only some owners.
func TestInboxSearches(t *testing.T) {
	today := time.Date(2026, 10, 26, 23, 30, 0, 0, time.FixedZone("JST", 9*3600)) // the 26th, 14:30 UTC
	s := inboxSearches(InboxFilter{Days: 90, Wide: []string{"mine"}, Hide: []string{"lakeside-kits/swan-moodboards", "spammy"},
		Owners: []string{"afrase", "my-org"}}, today)
	const opts = "is:open archived:false sort:updated-desc user:afrase user:my-org -repo:lakeside-kits/swan-moodboards -user:spammy"
	want := map[string]any{
		"review":      "is:pr " + opts + " user-review-requested:@me updated:>=2026-07-28",
		"reviewAll":   "is:pr " + opts + " user-review-requested:@me",
		"mine":        "is:pr " + opts + " author:@me",
		"mineAll":     "is:pr " + opts + " author:@me",
		"assigned":    "is:issue " + opts + " assignee:@me updated:>=2026-07-28",
		"assignedAll": "is:issue " + opts + " assignee:@me",
	}
	if !maps.Equal(s, want) {
		t.Fatalf("%v", s)
	}
	if s := inboxSearches(InboxFilter{}, today); len(s) != 3 || strings.Contains(s["review"].(string), "updated:") {
		t.Fatalf("any time: %v", s)
	}
	var many []string
	for i := range hideQualifiers + 5 {
		many = append(many, fmt.Sprintf("o/r%d", i))
	}
	f := InboxFilter{Hide: many}
	if n := strings.Count(inboxSearches(f, today)["mine"].(string), "-repo:"); n != hideQualifiers {
		t.Fatalf("%d left out by the search", n)
	}
	if f.shows("o/r54") || f.shows("o/r0") || !f.shows("o/x") || (InboxFilter{Hide: []string{"o"}}).shows("o/x") ||
		!(InboxFilter{Owners: []string{"a"}}).shows("a/b") || (InboxFilter{Owners: []string{"a"}}).shows("b/a") {
		t.Fatal("the daemon's own check")
	}
	// No name can bring a qualifier of its own, quoted or not.
	for _, bad := range []InboxFilter{
		{Hide: []string{"a/b user:evil"}}, {Hide: []string{`a/b"`}}, {Hide: []string{`"a b"`}}, {Hide: []string{"-a"}},
		{Hide: []string{"a/b/c"}}, {Hide: []string{""}}, {Repos: []string{"a/b repo:c/d"}}, {Repos: []string{"a"}},
		{Owners: []string{"a b"}}, {Owners: []string{"a/b"}}, {Owners: []string{"a:b"}}, {Owners: []string{`"a"`}},
		{Owners: strings.Fields("a b c d e f g h i j k")}, {Wide: []string{"all"}}, {Days: -1},
	} {
		if bad.Check() == nil {
			t.Errorf("%+v passed", bad)
		}
	}
	// A name both asked for and hidden is neither (GitHub would drop the
	// first and search everyone's); with nothing left, nothing is asked.
	n, left := InboxFilter{Repos: []string{"a/b", "c/d", "e/f"}, Owners: []string{"x", "y"}, Hide: []string{"a/b", "e", "y", "z/z"}}.narrowed()
	if !left || !slices.Equal(n.Repos, []string{"c/d"}) || !slices.Equal(n.Owners, []string{"x"}) || !slices.Equal(n.Hide, []string{"e", "z/z"}) {
		t.Fatalf("%+v", n)
	}
	if _, left := (InboxFilter{Repos: []string{"a/b"}, Hide: []string{"a"}}).narrowed(); left {
		t.Fatal("all hidden")
	}
	if _, left := (InboxFilter{Owners: []string{"a"}, Hide: []string{"a"}}).narrowed(); left {
		t.Fatal("all hidden")
	}
	ok := InboxFilter{Repos: []string{"a-b/c.d_e"}, Hide: []string{"x", "x/y"}, Owners: []string{"My-Org"}, Wide: sections, Days: 30}
	if err := ok.Check(); err != nil {
		t.Fatal(err)
	}
}

// With a date, each section says how many more it has without it; a
// filter that isn't one is refused before GitHub is asked.
func TestInboxOlder(t *testing.T) {
	f := newFake(t)
	var vars map[string]string
	f.route("graphql Inbox", func(w http.ResponseWriter, r *http.Request) {
		var q struct{ Variables map[string]string }
		_ = json.NewDecoder(r.Body).Decode(&q)
		vars = q.Variables
		_, _ = w.Write([]byte(`{"data": {"review": {"issueCount": 2, "nodes": []}, "reviewAll": {"issueCount": 5},
			"mine": {"issueCount": 1, "nodes": []}, "mineAll": {"issueCount": 1},
			"assigned": {"issueCount": 0, "nodes": []}, "assignedAll": {"issueCount": 7}}}`))
	})
	in, err := f.client().Inbox(t.Context(), InboxFilter{Days: 30})
	if err != nil {
		t.Fatal(err)
	}
	if in.ReviewOlder != 3 || in.MineOlder != 0 || in.AssignedOlder != 7 || !strings.Contains(vars["review"], " updated:>=") || strings.Contains(vars["reviewAll"], "updated:") {
		t.Fatalf("%+v %v", in, vars)
	}
	if _, err := f.client().Inbox(t.Context(), InboxFilter{Hide: []string{"a/b is:closed"}}); err == nil || f.count("graphql Inbox") != 1 {
		t.Fatal("asked with a bad filter")
	}
}

// TestTailEndsAtTheLastError: what follows a failed step's last error is
// the job's clean-up (a service container's own log), not why it failed.
func TestTailEndsAtTheLastError(t *testing.T) {
	log := "Run ./ci/weigh-parcels --all\n3 weighed, 1 over\n##[error]Process completed with exit code 1.\n" +
		"Post job cleanup.\nStop containers\n" + strings.Repeat(`{"log.level": "INFO", "message":"adding index lifecycle policy"}`+"\n", 400)
	if got := Tail(log, 70); got != "3 weighed, 1 over\n##[error]Process completed with exit code 1." {
		t.Fatalf("%q", got)
	}
	if got := Tail("no marks\nat all", 100); got != "no marks\nat all" {
		t.Fatalf("%q", got)
	}
}

// TestBrief: an RSpec annotation's backtrace loses its gems' frames.
func TestBrief(t *testing.T) {
	msg := "expected X, got Y with backtrace:\n  # ./app/services/notes_service.rb:43:in 'publish_note'\n" +
		strings.Repeat("  # ./vendor/bundle/ruby/4.0.0/gems/rspec-core-3.13.6/lib/rspec/core/example.rb:263:in 'run'\n", 20) +
		"  # ./spec/support/output_warnings_for_spec_outputs.rb:33:in 'block'"
	want := "expected X, got Y with backtrace:\n  # ./app/services/notes_service.rb:43:in 'publish_note'\n" +
		"  … 20 library frames\n  # ./spec/support/output_warnings_for_spec_outputs.rb:33:in 'block'"
	if got := Brief(msg); got != want {
		t.Fatalf("%q", got)
	}
	long := Brief(strings.Repeat("line\n", 50))
	if n := strings.Count(long, "\n"); n != 30 || !strings.HasSuffix(long, "… 21 more lines") {
		t.Fatalf("%d lines: %q", n, long[len(long)-20:])
	}
	if got := Brief(strings.Repeat("é", 2000)); len(got) > 3000+len("…") || !utf8.ValidString(got) {
		t.Fatalf("%d bytes, valid %v", len(got), utf8.ValidString(got))
	}
}
