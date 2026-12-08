package dartcheck

import (
	"errors"
	"slices"
	"testing"
)

// Run checks the roots it is given, app/lib when none, and its exit code
// says what it found: 0 nothing, 1 a use, 2 an error.
func TestRun(t *testing.T) {
	var seen []string
	none := func(root string) ([]Use, error) { seen = append(seen, root); return nil, nil }
	if code := Run("x", "hint", nil, none); code != 0 || !slices.Equal(seen, []string{"app/lib"}) {
		t.Errorf("no roots: %d, checked %q", code, seen)
	}
	seen = nil
	if code := Run("x", "hint", []string{"a", "b"}, none); code != 0 || !slices.Equal(seen, []string{"a", "b"}) {
		t.Errorf("two roots: %d, checked %q", code, seen)
	}
	one := func(string) ([]Use, error) { return []Use{{Path: "a.dart", Line: 1, What: "w"}}, nil }
	if code := Run("x", "hint", []string{"a"}, one); code != 1 {
		t.Errorf("a use: %d", code)
	}
	failing := func(string) ([]Use, error) { return nil, errors.New("no") }
	if code := Run("x", "hint", []string{"a"}, failing); code != 2 {
		t.Errorf("an error: %d", code)
	}
}
