// Package freehandskills reads the skills Freehand uses in a folder
// (Freehand 0.1.3; docs/facts/freehand.md):
//   - yours: $FREEHAND_HOME/skills ("user", default ~/.freehand/skills);
//   - the project's, loaded only once Freehand trusts the folder
//     (`projects` in config.json): .agents/skills ("shared") and
//     .freehand/skills ("project") in the repository's root (when in git)
//     and in the folder itself;
//   - a later root wins a name in Freehand (cwd's .freehand/skills, then
//     cwd's .agents/skills, then the repository root's .freehand/skills
//     and .agents/skills, then yours);
//   - front matter is optional: name falls back to the skill's folder,
//     and a skill without a description still loads;
//   - `disable-model-invocation: true` keeps a skill out of the model's
//     context while leaving it as a /name command ("user-invocable-only");
//   - Freehand has no setting to turn a skill off.
//
// Freehand follows symlinks; Nushi leaves a project's linked roots out
// (ADR 0052's rule). Nothing here runs Freehand.
package freehandskills

import (
	"cmp"
	"context"
	"errors"
	"fmt"
	"path/filepath"

	"github.com/afrase/nushi/internal/freehand"
	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/realpath"
	"github.com/afrase/nushi/internal/skillfile"
)

// Freehand reads Freehand's skills.
type Freehand struct{}

type root struct {
	path, source string
	project      bool
}

// roots are the skills folders Freehand reads for folder (a real path),
// the one that wins a name first.
func roots(folder string) []root {
	bases := []string{folder}
	if top := skillfile.Top(folder); top != "" && top != folder {
		bases = append(bases, top)
	}
	var out []root
	for _, base := range bases {
		if !skillfile.Linked(base, ".freehand/skills") {
			out = append(out, root{path: filepath.Join(base, ".freehand", "skills"), source: "project", project: true})
		}
		if !skillfile.Linked(base, ".agents/skills") {
			out = append(out, root{path: filepath.Join(base, ".agents", "skills"), source: "shared", project: true})
		}
	}
	return append(out, root{path: filepath.Join(freehand.Home(), "skills"), source: "user"})
}

// List returns Freehand's skills in folder, the shared ones among them;
// the project's are marked "untrusted" until Freehand trusts the folder.
func (Freehand) List(_ context.Context, folder string) (model.Skills, error) {
	out := model.Skills{
		ReadsShared: true,
		NoSwitch:    "Freehand has no setting to turn a skill off.",
	}
	resolved := realpath.Of(folder)
	trust := freehand.Trusts(resolved)
	seen := map[string]bool{}
	for _, r := range roots(resolved) {
		for _, f := range skillfile.List(r.path) {
			name := cmp.Or(f.Name, f.Entry)
			if seen[name] && (trust || !r.project) {
				continue
			}
			s := model.Skill{
				Name: name, Description: f.Description, Source: r.source,
				Path: f.Dir, Linked: f.Linked, State: "on",
				Tokens: skillfile.Tokens(name + f.Description),
			}
			switch {
			case r.project && !trust:
				s.State = "untrusted"
			case f.NoModel:
				s.State = "user-invocable-only"
				seen[name] = true
			default:
				seen[name] = true
			}
			out.Skills = append(out.Skills, s)
		}
	}
	return out, nil
}

// SetSkillOn is refused: Freehand has no setting to turn a skill off.
func (f Freehand) SetSkillOn(ctx context.Context, folder, source, name string, _ bool) error {
	l, _ := f.List(ctx, folder)
	s, ok := l.Find(source, name)
	if !ok {
		return fmt.Errorf("Freehand has no %s skill %q here", source, name)
	}
	if s.State == "untrusted" {
		return errors.New("Freehand loads this folder's skills only once you trust it in freehand")
	}
	return errors.New("Freehand has no setting to turn a skill off")
}

// Own are the places Freehand's own skill folders are in: each non-linked
// .freehand/skills Freehand reads here and your skills folder.
func (Freehand) Own(folder string) (project, yours []string) {
	for _, r := range roots(realpath.Of(folder)) {
		switch r.source {
		case "user":
			yours = append(yours, r.path)
		case "project":
			project = append(project, r.path)
		}
	}
	return project, yours
}
