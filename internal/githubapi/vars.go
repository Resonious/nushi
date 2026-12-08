package githubapi

// The variables of each GraphQL query and mutation, as the request's
// "variables" object. Fields are declared in their keys' sorted order,
// the order they have always gone out in (TestVariablesBytes).

// repoVars are a repository's: Blobs'.
type repoVars struct {
	Name  string `json:"name"`
	Owner string `json:"owner"`
}

// numberVars are a pull request's or an issue's by its number: Pull's,
// Issue's, MergeText's and Commits'.
type numberVars struct {
	Name   string `json:"name"`
	Number int    `json:"number"`
	Owner  string `json:"owner"`
}

// pageVars are numberVars and the cursor after the page read last, null
// for the first: Viewed's.
type pageVars struct {
	After *string `json:"after"`
	numberVars
}

// threadsVars are Pull's next page of review threads.
type threadsVars struct {
	After string `json:"after"`
	ID    string `json:"id"`
}

// pendingVars are a pending review's next page of comments, after null
// for the first.
type pendingVars struct {
	After  *string `json:"after"`
	Review string  `json:"review"`
}

// pullVars name a pull request by its node id: DisableAuto's and
// Dequeue's.
type pullVars struct {
	Pull string `json:"pull"`
}

// enqueueVars are Enqueue's: the pull request, at its head.
type enqueueVars struct {
	Head string `json:"head"`
	Pull string `json:"pull"`
}

// mergeVars are Merge's and EnableAuto's (MergeInput.vars): a queue's
// have no method, title or body, a rebase's no title or body.
type mergeVars struct {
	Body   *string `json:"body,omitempty"`
	Head   string  `json:"head"`
	Method *string `json:"method,omitempty"`
	Pull   string  `json:"pull"`
	Title  *string `json:"title,omitempty"`
}

// viewedVars are MarkViewed's and UnmarkViewed's.
type viewedVars struct {
	Path string `json:"path"`
	Pull string `json:"pull"`
}

// reactionVars are AddReaction's and RemoveReaction's.
type reactionVars struct {
	Content string `json:"content"`
	Subject string `json:"subject"`
}

// replyVars are Reply's.
type replyVars struct {
	Body   string `json:"body"`
	Thread string `json:"thread"`
}

// threadVars are Resolve's and Unresolve's.
type threadVars struct {
	Thread string `json:"thread"`
}

// commentVars are Comment's.
type commentVars struct {
	Body    string `json:"body"`
	Subject string `json:"subject"`
}

// editPullVars are EditPull's: an UpdatePullRequestInput.
type editPullVars struct {
	Input editPullInput `json:"input"`
}

// editPullInput is an UpdatePullRequestInput; a part left nil isn't sent,
// so GitHub leaves it.
type editPullInput struct {
	Body          *string `json:"body,omitempty"`
	PullRequestID string  `json:"pullRequestId"`
	Title         *string `json:"title,omitempty"`
}

// reviewVars are Review's: a review submitted with its drafts as
// threads, its body null when it has none.
type reviewVars struct {
	Body    *string        `json:"body"`
	Commit  string         `json:"commit"`
	Event   string         `json:"event"`
	Pull    string         `json:"pull"`
	Threads []reviewThread `json:"threads"`
}

// reviewThread is a DraftPullRequestReviewThread: a draft on Line, from
// StartLine when it spans more than one.
type reviewThread struct {
	Body      string `json:"body"`
	Line      int    `json:"line"`
	Path      string `json:"path"`
	Side      string `json:"side"`
	StartLine int    `json:"startLine,omitempty"`
	StartSide string `json:"startSide,omitempty"`
}

// addThreadVars are Thread's: a reviewThread added to review.
type addThreadVars struct {
	Body      string `json:"body"`
	Line      int    `json:"line"`
	Path      string `json:"path"`
	Review    string `json:"review"`
	Side      string `json:"side"`
	StartLine int    `json:"startLine,omitempty"`
	StartSide string `json:"startSide,omitempty"`
}

// submitVars are Submit's: a pending review sent, its body null when it
// has none.
type submitVars struct {
	Body   *string `json:"body"`
	Event  string  `json:"event"`
	Review string  `json:"review"`
}

// inboxVars are Inbox's three searches and, with a number of days, each
// without its date (the All ones, else left out).
type inboxVars struct {
	Assigned    string `json:"assigned"`
	AssignedAll string `json:"assignedAll,omitempty"`
	Mine        string `json:"mine"`
	MineAll     string `json:"mineAll,omitempty"`
	Review      string `json:"review"`
	ReviewAll   string `json:"reviewAll,omitempty"`
}

// itemsVars are Items' variables, named for the aliases its query makes
// (r0o and r0n a repository's owner and name, i2 an item's number), so
// their names are only known as it's built.
type itemsVars map[string]itemsVar

// itemsVar is one of Items' variables: a repoPart or an itemNumber.
type itemsVar interface{ itemsVar() }

// repoPart is a repository's owner or name, in Items' variables.
type repoPart string

// itemNumber is an item's number, in Items' variables.
type itemNumber int

func (repoPart) itemsVar()   {}
func (itemNumber) itemsVar() {}
