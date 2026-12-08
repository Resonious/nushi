//go:build !darwin && !linux

package launchwatch

// folder is nothing where the system's file events aren't read (Windows,
// whose daemon isn't shipped): a Servers menu learns of a launch file's
// change when it lists again.
type folder struct{ path string }

func watch(string, string, func(string)) *folder { return nil }

func (*folder) stop() {}
