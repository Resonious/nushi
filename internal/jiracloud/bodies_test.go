package jiracloud

import (
	"io"
	"net/http"
	"testing"

	"github.com/afrase/nushi/internal/model"
)

// Every request body goes out byte for byte as it always has: keys in
// order, a field's value in the shape its type takes, no fields at all
// when none is filled, a page's token only after the first.
func TestBodiesBytes(t *testing.T) {
	f := newFake(t)
	var got []string
	keep := func(answer string) http.HandlerFunc {
		return func(w http.ResponseWriter, r *http.Request) {
			b, _ := io.ReadAll(r.Body)
			got = append(got, string(b))
			_, _ = w.Write([]byte(answer))
		}
	}
	f.routes["POST /rest/api/3/issue/A-1/transitions"] = keep(``)
	f.routes["POST /rest/api/3/issue/A-1/comment"] = keep(`{"id":"1"}`)
	pages := 0
	f.routes["POST /rest/api/3/search/jql"] = func(w http.ResponseWriter, r *http.Request) {
		pages++
		answer := `{"issues":[{"key":"A-1","fields":{}}],"nextPageToken":"tok2"}`
		if pages > 1 {
			answer = `{"issues":[{"key":"A-2","fields":{}}]}`
		}
		keep(answer)(w, r)
	}
	c := f.client()
	tr := model.JiraTransition{ID: "41", Fields: []model.JiraField{
		{ID: "resolution", Type: "resolution"}, {ID: "components", Type: "array:component"}, {ID: "labels", Type: "array:string"},
		{ID: "assignee", Type: "user"}, {ID: "customfield_1", Type: "text"}, {ID: "customfield_2", Type: "number"},
		{ID: "customfield_3", Type: "number"}, {ID: "duedate", Type: "date"}, {ID: "customfield_4", Type: "string"}, {ID: "empty", Type: "string"},
	}}
	values := map[string]string{"resolution": "1", "components": "7", "labels": "a b", "assignee": "acc-1", "customfield_1": "**x**",
		"customfield_2": "2.5", "customfield_3": "many", "duedate": "2026-01-02", "customfield_4": "s", "empty": "", "nope": "x"}
	if err := c.Transition(t.Context(), "A-1", tr, values); err != nil {
		t.Fatal(err)
	}
	if err := c.Transition(t.Context(), "A-1", model.JiraTransition{ID: "11"}, nil); err != nil {
		t.Fatal(err)
	}
	if _, err := c.AddComment(t.Context(), "A-1", "hi"); err != nil {
		t.Fatal(err)
	}
	if _, err := c.Search(t.Context(), "project = A", 5); err != nil {
		t.Fatal(err)
	}
	want := []string{
		`{"fields":{"assignee":{"accountId":"acc-1"},"components":[{"id":"7"}],` +
			`"customfield_1":{"type":"doc","version":1,"content":[{"type":"paragraph","content":[{"type":"text","text":"x","marks":[{"type":"strong"}]}]}]},` +
			`"customfield_2":2.5,"customfield_3":{"id":"many"},"customfield_4":"s","duedate":"2026-01-02","labels":["a","b"],"resolution":{"id":"1"}},` +
			`"transition":{"id":"41"}}`,
		`{"transition":{"id":"11"}}`,
		`{"body":{"type":"doc","version":1,"content":[{"type":"paragraph","content":[{"type":"text","text":"hi"}]}]}}`,
		`{"fields":["summary","status","priority","assignee"],"jql":"project = A","maxResults":5}`,
		`{"fields":["summary","status","priority","assignee"],"jql":"project = A","maxResults":4,"nextPageToken":"tok2"}`,
	}
	if len(got) != len(want) {
		t.Fatalf("sent %d: %q", len(got), got)
	}
	for i := range want {
		if got[i] != want[i] {
			t.Errorf("%d:\n got %s\nwant %s", i, got[i], want[i])
		}
	}
}
