package launchfile

import (
	"encoding/json"
	"errors"
)

// own is an entry's "nushi" object, the keys of Nushi's own (ADR 0095's
// one object; Claude desktop ignores a key it doesn't know).
type own struct {
	// noPort: the server listens on no port (a queue's worker): no port
	// is found or checked, and it runs while its program does.
	noPort bool
	// noTab: starting it opens no browser tab, even once it answers.
	noTab bool
}

// decodeOwn reads an entry's "nushi" (nil when absent): an object of
// "noPort" and "noTab", each true or false. Any other key is refused, so
// a misspelt one isn't silently ignored.
func decodeOwn(raw json.RawMessage) (own, error) {
	var o own
	if raw == nil {
		return o, nil
	}
	var fields map[string]json.RawMessage
	if err := json.Unmarshal(raw, &fields); err != nil || fields == nil {
		return o, errors.New(`"nushi" must be an object`)
	}
	for k, v := range fields {
		var into *bool
		switch k {
		case "noPort":
			into = &o.noPort
		case "noTab":
			into = &o.noTab
		default:
			return o, errors.New(`"nushi" takes only "noPort" and "noTab"`)
		}
		if string(v) == "null" || json.Unmarshal(v, into) != nil {
			return o, errors.New(`"nushi"'s "noPort" and "noTab" must be true or false, unquoted`)
		}
	}
	return o, nil
}

// own is c's "nushi" with its rules beside the entry's keys: noPort needs
// a command (hasCommand), and goes with no set port (0 is unset, as
// everywhere) and no url. autoPort is let be: Claude desktop, reading the
// same entry, still guesses a port for it.
func (c config) own(hasCommand bool, port int) (own, error) {
	o, err := decodeOwn(c.nushi)
	switch {
	case err != nil:
		return o, err
	case o.noPort && !hasCommand:
		return o, errors.New(`"noPort" needs a command to run`)
	case o.noPort && (port != 0 || c.url != nil):
		return o, errors.New(`"noPort" can't go with a set "port" or a "url": a server with no port has neither`)
	}
	return o, nil
}
