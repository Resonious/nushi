package terminals

import (
	"os"
	"strconv"
)

// shellFolder is the folder sh's shell is in now, read from /proc
// without cgo; "" when it can't be read.
func shellFolder(sh Shell) string {
	p, ok := sh.(interface{ Pid() int })
	if !ok || p.Pid() <= 0 {
		return ""
	}
	dir, err := os.Readlink("/proc/" + strconv.Itoa(p.Pid()) + "/cwd")
	if err != nil {
		return ""
	}
	return dir
}
