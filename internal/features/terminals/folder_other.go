//go:build !linux

package terminals

// shellFolder is "" where a shell's folder can't be read cheaply without
// cgo (macOS's needs proc_pidinfo, Windows's another process's memory):
// a tab comes back in the folder it opened in.
func shellFolder(Shell) string { return "" }
