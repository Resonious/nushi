package jiracloud

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/afrase/nushi/internal/adf"
	"github.com/afrase/nushi/internal/mdwrite"
	"github.com/afrase/nushi/internal/model"
)

// issueFields are what the issue view shows (the site's acceptance
// criteria field joins them).
var issueFields = []string{"summary", "status", "issuetype", "priority", "assignee", "reporter", "created", "updated",
	"labels", "description", "parent", "subtasks", "issuelinks", "attachment"}

type rawRef struct {
	Key    string `json:"key"`
	Fields struct {
		Summary   string    `json:"summary"`
		Status    rawStatus `json:"status"`
		IssueType struct {
			Name string `json:"name"`
		} `json:"issuetype"`
	} `json:"fields"`
}

func (r rawRef) ref() model.JiraIssueRef {
	return model.JiraIssueRef{Key: r.Key, Summary: r.Fields.Summary, Type: r.Fields.IssueType.Name,
		Status: r.Fields.Status.Name, StatusCategory: r.Fields.Status.Category.Key}
}

type rawDetail struct {
	Reporter    *rawUser        `json:"reporter"`
	Created     jiraTime        `json:"created"`
	Labels      []string        `json:"labels"`
	Description json.RawMessage `json:"description"`
	Parent      *rawRef         `json:"parent"`
	Subtasks    []rawRef        `json:"subtasks"`
	IssueLinks  []struct {
		Type struct {
			Inward  string `json:"inward"`
			Outward string `json:"outward"`
		} `json:"type"`
		InwardIssue  *rawRef `json:"inwardIssue"`
		OutwardIssue *rawRef `json:"outwardIssue"`
	} `json:"issuelinks"`
	Attachment []struct {
		ID       string `json:"id"`
		Filename string `json:"filename"`
		MimeType string `json:"mimeType"`
		Size     int64  `json:"size"`
	} `json:"attachment"`
}

// Issue is an issue whole: its fields, comments (the latest 100) and
// remote links, text as Markdown. The three are asked at once (the
// fields after the site's acceptance criteria field, looked up once).
// The first to fail cancels the others, and its error is the answer:
// the others' would only say they were cancelled (a gone issue would
// read as an unreachable site).
func (c *Client) Issue(ctx context.Context, key string) (model.JiraIssue, error) {
	ctx, cancel := context.WithCancel(ctx)
	defer cancel()
	var (
		wg       sync.WaitGroup
		comments []rawComment
		links    []model.JiraRemoteLink
		once     sync.Once
		first    error
	)
	fail := func(err error) {
		if err != nil {
			once.Do(func() { first = err; cancel() })
		}
	}
	wg.Go(func() {
		var err error
		comments, err = c.comments(ctx, key)
		fail(err)
	})
	wg.Go(func() {
		var err error
		links, err = c.remoteLinks(ctx, key)
		fail(err)
	})
	is, names, err := c.fields(ctx, key)
	fail(err)
	wg.Wait()
	if first != nil {
		return is, first
	}
	is.RemoteLinks = links
	is.Comments = make([]model.JiraComment, 0, len(comments))
	for _, r := range slices.Backward(comments) {
		is.Comments = append(is.Comments, r.comment(names))
	}
	return is, nil
}

// fields is an issue's fields, and its attachments' names by id.
func (c *Client) fields(ctx context.Context, key string) (model.JiraIssue, map[string]string, error) {
	accept, err := c.acceptanceField(ctx)
	if err != nil {
		return model.JiraIssue{}, nil, err
	}
	fields := issueFields
	if accept != "" {
		fields = append(slices.Clip(fields), accept)
	}
	var raw struct {
		Key      string                     `json:"key"`
		Fields   json.RawMessage            `json:"fields"`
		Rendered map[string]json.RawMessage `json:"renderedFields"`
	}
	q := url.Values{"fields": {strings.Join(fields, ",")}, "expand": {"renderedFields"}}
	if err := c.do(ctx, http.MethodGet, "/rest/api/3/issue/{}", []string{key}, q, nil, &raw); err != nil {
		return model.JiraIssue{}, nil, err
	}
	base := rawIssue{Key: raw.Key}
	var d rawDetail
	var all map[string]json.RawMessage
	for _, v := range []any{&base.Fields, &d, &all} {
		if err := json.Unmarshal(raw.Fields, v); err != nil {
			return model.JiraIssue{}, nil, err
		}
	}
	is := base.listed()
	is.Reporter, is.Created, is.Labels = d.Reporter.name(), time.Time(d.Created), d.Labels
	names := map[string]string{} // attachment id -> file name
	for _, a := range d.Attachment {
		is.Attachments = append(is.Attachments, model.JiraAttachment{ID: a.ID, Name: a.Filename, MimeType: a.MimeType, Size: a.Size})
		names[a.ID] = a.Filename
	}
	media := mediaOf(names, string(raw.Rendered["description"]))
	is.Description = readable(d.Description, media)
	if accept != "" {
		media := mediaOf(names, string(raw.Rendered[accept]))
		is.AcceptanceCriteria, _ = markdown(all[accept], media) // a field of another kind than text is left out
	}
	if d.Parent != nil {
		p := d.Parent.ref()
		is.Parent = &p
	}
	for _, s := range d.Subtasks {
		is.Subtasks = append(is.Subtasks, s.ref())
	}
	for _, l := range d.IssueLinks {
		switch {
		case l.OutwardIssue != nil:
			is.Links = append(is.Links, model.JiraLink{Relation: l.Type.Outward, Issue: l.OutwardIssue.ref()})
		case l.InwardIssue != nil:
			is.Links = append(is.Links, model.JiraLink{Relation: l.Type.Inward, Issue: l.InwardIssue.ref()})
		}
	}
	return is, names, nil
}

// unreadable stands for a description or a comment whose document Nushi
// can't read (its JSON isn't ADF's shape), so the rest of the issue shows.
const unreadable = "_Nushi can't read this text._"

// readable is a description's or a comment's text as Markdown, or
// unreadable: one odd document never fails the whole issue.
func readable(raw json.RawMessage, media adf.Media) string {
	md, err := markdown(raw, media)
	if err != nil {
		return unreadable
	}
	return md
}

// markdown renders an ADF field; a field that isn't ADF (a plain string)
// is shown as it is.
func markdown(raw json.RawMessage, media adf.Media) (string, error) {
	var s string
	if json.Unmarshal(raw, &s) == nil {
		return s, nil
	}
	doc, err := adf.Parse(raw)
	if err != nil {
		return "", fmt.Errorf("an issue's text Nushi can't read: %w", err)
	}
	return adf.ToMarkdown(doc, media), nil
}

type rawComment struct {
	ID       string          `json:"id"`
	Author   *rawUser        `json:"author"`
	Body     json.RawMessage `json:"body"`
	Rendered string          `json:"renderedBody"`
	Created  jiraTime        `json:"created"`
	Updated  jiraTime        `json:"updated"`
}

func (r rawComment) comment(names map[string]string) model.JiraComment {
	return model.JiraComment{ID: r.ID, Author: r.Author.name(), Body: readable(r.Body, mediaOf(names, r.Rendered)),
		Created: time.Time(r.Created), Updated: time.Time(r.Updated)}
}

// comments are an issue's latest 100 comments, newest first, as Jira
// sent them.
func (c *Client) comments(ctx context.Context, key string) ([]rawComment, error) {
	var page struct {
		Comments []rawComment `json:"comments"`
	}
	q := url.Values{"orderBy": {"-created"}, "maxResults": {"100"}, "expand": {"renderedBody"}}
	err := c.do(ctx, http.MethodGet, "/rest/api/3/issue/{}/comment", []string{key}, q, nil, &page)
	return page.Comments, err
}

// AddComment posts markdown as a comment on an issue.
func (c *Client) AddComment(ctx context.Context, key, markdown string) (model.JiraComment, error) {
	var r rawComment
	body := commentBody{Body: adf.FromMarkdown(markdown)}
	if err := c.do(ctx, http.MethodPost, "/rest/api/3/issue/{}/comment", []string{key}, nil, body, &r); err != nil {
		return model.JiraComment{}, err
	}
	return r.comment(nil), nil
}

// commentBody is a new comment's request: its text as ADF.
type commentBody struct {
	Body adf.Node `json:"body"`
}

func (c *Client) remoteLinks(ctx context.Context, key string) ([]model.JiraRemoteLink, error) {
	var raw []struct {
		Object struct {
			Title string `json:"title"`
			URL   string `json:"url"`
		} `json:"object"`
	}
	if err := c.do(ctx, http.MethodGet, "/rest/api/3/issue/{}/remotelink", []string{key}, nil, nil, &raw); err != nil {
		return nil, err
	}
	var out []model.JiraRemoteLink
	for _, r := range raw {
		if !mdwrite.SafeLink(r.Object.URL) {
			r.Object.URL = "" // anyone with edit rights sets it: no file: or app scheme
		}
		out = append(out, model.JiraRemoteLink{Title: r.Object.Title, URL: r.Object.URL})
	}
	return out, nil
}

// maxAttachment is the largest attachment Nushi fetches.
const maxAttachment = 20 << 20

// Attachment fetches an attachment's file, 20 MB at most, and its type.
func (c *Client) Attachment(ctx context.Context, id string) ([]byte, string, error) {
	resp, err := c.send(ctx, http.MethodGet, "/rest/api/3/attachment/content/{}", []string{id}, nil, nil)
	if err != nil {
		return nil, "", err
	}
	defer func() { _ = resp.Body.Close() }()
	b, err := io.ReadAll(io.LimitReader(resp.Body, maxAttachment+1))
	if err == nil && len(b) > maxAttachment {
		err = fmt.Errorf("the attachment is over %d MB", maxAttachment>>20)
	}
	return b, resp.Header.Get("Content-Type"), err
}

var acceptanceNames = map[string]bool{"acceptance criteria": true, "acceptance criterion": true}

// acceptanceField is the id of the site's acceptance criteria field, ""
// when it has none (looked up once).
func (c *Client) acceptanceField(ctx context.Context) (string, error) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.acceptance != nil {
		return *c.acceptance, nil
	}
	var fields []struct {
		ID   string `json:"id"`
		Name string `json:"name"`
	}
	if err := c.do(ctx, http.MethodGet, "/rest/api/3/field", nil, nil, nil, &fields); err != nil {
		return "", err
	}
	id := ""
	for _, f := range fields {
		if acceptanceNames[strings.ToLower(strings.TrimSpace(f.Name))] {
			id = f.ID
			break
		}
	}
	c.acceptance = &id
	return id, nil
}

var (
	tagRE        = regexp.MustCompile(`<[^>]+>`)
	mediaIDRE    = regexp.MustCompile(`data-media-services-id="([^"]+)"`)
	attachmentRE = regexp.MustCompile(`/attachment/(?:content|thumbnail)/(\d+)`)
)

// mediaOf maps the media ids in a text's ADF to the issue's attachments,
// through the HTML Jira renders of it: ADF names Atlassian's media files,
// and the rendered tag for each has the attachment's id beside it. The
// link is adf.AttachmentScheme and the attachment's id.
func mediaOf(names map[string]string, rendered string) adf.Media {
	ids := map[string]string{}
	if s, err := strconv.Unquote(rendered); err == nil {
		rendered = s // a JSON string as it came
	}
	for _, tag := range tagRE.FindAllString(rendered, -1) {
		m, a := mediaIDRE.FindStringSubmatch(tag), attachmentRE.FindStringSubmatch(tag)
		if m != nil && a != nil {
			ids[m[1]] = a[1]
		}
	}
	return func(media string) (string, string) {
		id, ok := ids[media]
		if !ok {
			return "", ""
		}
		return names[id], adf.AttachmentScheme + id
	}
}
