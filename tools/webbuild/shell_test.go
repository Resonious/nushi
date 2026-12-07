package main

import (
	"os"
	"strings"
	"testing"
)

// The page's stylesheet keeps the browser from selecting the page's own
// elements (Flutter drawing into #app sets nothing of the kind, and an
// iPhone's Safari then selected the whole page), and gives editable fields
// their selection and callout back, or Flutter's hidden input couldn't
// take typing or a paste. Why the app couldn't start stays selectable.
func TestPageNotSelectable(t *testing.T) {
	css, err := os.ReadFile("../../app/web/app.css")
	if err != nil {
		t.Fatal(err)
	}
	flat := strings.Join(strings.Fields(string(css)), " ")
	for _, rule := range []string{
		`html, body, #app { -webkit-user-select: none; user-select: none; -webkit-touch-callout: none; }`,
		`input, textarea, [contenteditable="true"] { -webkit-user-select: text; user-select: text; -webkit-touch-callout: default; }`,
		`#loading { -webkit-user-select: text; user-select: text; }`,
	} {
		if !strings.Contains(flat, rule) {
			t.Errorf("app.css lacks %q", rule)
		}
	}
}
