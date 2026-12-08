package e2e

import (
	"context"
	"slices"
	"testing"
	"time"

	"connectrpc.com/connect"

	"github.com/afrase/nushi/internal/acptest"
	nushiv1 "github.com/afrase/nushi/internal/gen/nushi/v1"
	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/store"
	"github.com/afrase/nushi/internal/testcheck"
)

// Start over through the API (remote access off): every device unpaired,
// a new VAPID key, and Remote saying it was reset by hand, naming the
// devices to pair again; a lost device that isn't paired is refused.
func TestResetRemoteThroughTheAPI(t *testing.T) {
	ctx := context.Background()
	dataDir := t.TempDir()
	testcheck.NoErr(t, store.New(dataDir).SaveDevices([]model.Device{
		{ID: "d1", Name: "Laptop browser", Key: make([]byte, 32), Paired: time.Now().Add(-time.Hour)},
		{ID: "d2", Name: "Work tablet", Key: make([]byte, 32), Paired: time.Now()},
	}))
	a := open(t, startDaemon(t, dataDir, &acptest.History{}))
	key := must(a.c.GetPushKey(ctx, connect.NewRequest(&nushiv1.GetPushKeyRequest{}))).Key

	if _, err := a.c.ResetRemote(ctx, connect.NewRequest(&nushiv1.ResetRemoteRequest{Lost: "gone"})); connect.CodeOf(err) != connect.CodeNotFound {
		t.Fatalf("a device that isn't paired: %v", err)
	}
	reset := must(a.c.ResetRemote(ctx, connect.NewRequest(&nushiv1.ResetRemoteRequest{})))
	if len(reset.Kept) != 0 || !slices.Equal(reset.PairAgain, []string{"Laptop browser", "Work tablet"}) {
		t.Fatalf("reset: %v", reset)
	}
	r := must(a.c.GetRemote(ctx, connect.NewRequest(&nushiv1.GetRemoteRequest{}))).Remote
	if len(r.Devices) != 0 || r.WasReset == nil || !r.WasReset.ByHand || r.WasReset.Unfinished ||
		!slices.Equal(r.WasReset.PairAgain, reset.PairAgain) || len(r.WasReset.Files) != 0 {
		t.Fatalf("after the reset: %v", r)
	}
	if k := must(a.c.GetPushKey(ctx, connect.NewRequest(&nushiv1.GetPushKeyRequest{}))).Key; k == key || k == "" {
		t.Error("the push key stayed")
	}
}
