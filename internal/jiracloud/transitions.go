package jiracloud

import (
	"cmp"
	"context"
	"net/http"
	"net/url"
	"slices"
	"strconv"
	"strings"

	"github.com/afrase/nushi/internal/adf"
	"github.com/afrase/nushi/internal/model"
)

// Transitions are the moves an issue's workflow allows now, with the
// fields each one's screen asks for.
func (c *Client) Transitions(ctx context.Context, key string) ([]model.JiraTransition, error) {
	var raw struct {
		Transitions []struct {
			ID   string `json:"id"`
			Name string `json:"name"`
			To   struct {
				Name string `json:"name"`
			} `json:"to"`
			Fields map[string]struct {
				Required bool   `json:"required"`
				Name     string `json:"name"`
				Schema   struct {
					Type   string `json:"type"`
					Items  string `json:"items"`
					Custom string `json:"custom"`
				} `json:"schema"`
				Allowed []struct {
					ID    string `json:"id"`
					Name  string `json:"name"`
					Value string `json:"value"`
				} `json:"allowedValues"`
			} `json:"fields"`
		} `json:"transitions"`
	}
	q := url.Values{"expand": {"transitions.fields"}}
	if err := c.do(ctx, http.MethodGet, "/rest/api/3/issue/{}/transitions", []string{key}, q, nil, &raw); err != nil {
		return nil, err
	}
	var out []model.JiraTransition
	for _, t := range raw.Transitions {
		tr := model.JiraTransition{ID: t.ID, Name: t.Name, To: t.To.Name}
		for id, f := range t.Fields {
			typ := f.Schema.Type
			switch {
			case typ == "array":
				typ = "array:" + f.Schema.Items
			case strings.HasSuffix(f.Schema.Custom, ":textarea"):
				typ = "text"
			}
			fl := model.JiraField{ID: id, Name: f.Name, Type: typ, Required: f.Required}
			for _, a := range f.Allowed {
				fl.Options = append(fl.Options, model.JiraOption{ID: a.ID, Name: cmp.Or(a.Name, a.Value)})
			}
			tr.Fields = append(tr.Fields, fl)
		}
		slices.SortFunc(tr.Fields, func(a, b model.JiraField) int { // required first, then by name
			if a.Required != b.Required {
				return map[bool]int{true: -1, false: 1}[a.Required]
			}
			return strings.Compare(a.Name, b.Name)
		})
		out = append(out, tr)
	}
	return out, nil
}

// Transition moves an issue through t, with values for its fields (by
// id: an option's id, a user's account id, text as Markdown).
func (c *Client) Transition(ctx context.Context, key string, t model.JiraTransition, values map[string]string) error {
	body := transitionBody{Transition: idRef{ID: t.ID}}
	for _, f := range t.Fields {
		v, ok := values[f.ID]
		if !ok || v == "" {
			continue
		}
		if body.Fields == nil {
			body.Fields = map[string]fieldValue{}
		}
		body.Fields[f.ID] = valueOf(f, v)
	}
	return c.do(ctx, http.MethodPost, "/rest/api/3/issue/{}/transitions", []string{key}, nil, body, nil)
}

// transitionBody is a transition's request: the transition, and the
// values of its screen's fields by their ids (Jira's, a custom field's
// customfield_10010 too), left out when none is filled.
type transitionBody struct {
	Fields     map[string]fieldValue `json:"fields,omitempty"`
	Transition idRef                 `json:"transition"`
}

// fieldValue is a field's value in the shape Jira takes for its type:
// one of the types below.
type fieldValue interface{ fieldValue() }

// idRef names an option, a priority, a resolution, a version… (or a
// transition) by its id.
type idRef struct {
	ID string `json:"id"`
}

// idRefs are the ids of an array field's items.
type idRefs []idRef

// userRef names a user by account id.
type userRef struct {
	AccountID string `json:"accountId"`
}

// docValue is a text field's value: an ADF document.
type docValue adf.Node

// numberValue is a number field's value.
type numberValue float64

// wordsValue is an array of strings' value (labels).
type wordsValue []string

// textValue is a plain string's, a date's or a date-time's value.
type textValue string

func (idRef) fieldValue()       {}
func (idRefs) fieldValue()      {}
func (userRef) fieldValue()     {}
func (docValue) fieldValue()    {}
func (numberValue) fieldValue() {}
func (wordsValue) fieldValue()  {}
func (textValue) fieldValue()   {}

// valueOf is v as Jira takes a field of f's type.
func valueOf(f model.JiraField, v string) fieldValue {
	switch f.Type {
	case "text":
		return docValue(adf.FromMarkdown(v))
	case "number":
		if n, err := strconv.ParseFloat(v, 64); err == nil {
			return numberValue(n)
		}
	case "user":
		return userRef{AccountID: v}
	case "array:string":
		return wordsValue(strings.Fields(v))
	case "string", "date", "datetime":
		return textValue(v)
	}
	if strings.HasPrefix(f.Type, "array:") {
		return idRefs{{ID: v}}
	}
	return idRef{ID: v} // option, priority, resolution, version…
}
