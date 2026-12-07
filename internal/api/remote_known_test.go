package api

import (
	"context"
	"net"
	"testing"
	"time"

	"connectrpc.com/connect"

	"github.com/afrase/nushi/internal/features/remote"
	nushiv1 "github.com/afrase/nushi/internal/gen/nushi/v1"
	"github.com/afrase/nushi/internal/model"
	"github.com/afrase/nushi/internal/store"
	"github.com/afrase/nushi/internal/testcheck"
	"github.com/afrase/nushi/relay"
)

// A device paired without the Mac's Allow says so in Remote, and It's
// mine (MarkDeviceKnown) clears it; a device's channel can't.
func TestMarkDeviceKnownThroughTheAPI(t *testing.T) {
	st := store.New(t.TempDir())
	testcheck.NoErr(t, st.SaveDevices([]model.Device{{ID: "d1", Name: "Spare tablet", Key: make([]byte, 32), Paired: time.Now(), Unconfirmed: true}}))
	rs, err := remote.New(st, &relay.Dialer{}, func(net.Conn) {}, func() func() { return func() {} }, func(model.Event) {})
	testcheck.NoErr(t, err)
	t.Cleanup(rs.Close)
	ctx := context.Background()
	unconfirmed := func(c interface {
		GetRemote(context.Context, *connect.Request[nushiv1.GetRemoteRequest]) (*connect.Response[nushiv1.GetRemoteResponse], error)
	}) bool {
		r, err := c.GetRemote(ctx, connect.NewRequest(&nushiv1.GetRemoteRequest{}))
		testcheck.NoErr(t, err)
		return r.Msg.Remote.Devices[0].Unconfirmed
	}
	device := asDevice(t, ForDevices(Services{Remote: rs}), "d1")
	if _, err := device.MarkDeviceKnown(ctx, connect.NewRequest(&nushiv1.MarkDeviceKnownRequest{Id: "d1"})); connect.CodeOf(err) != connect.CodePermissionDenied {
		t.Errorf("a device marking itself known: %v", err)
	}
	mac := client(t, New(Services{Remote: rs}))
	if !unconfirmed(mac) {
		t.Fatal("not marked")
	}
	if _, err := mac.MarkDeviceKnown(ctx, connect.NewRequest(&nushiv1.MarkDeviceKnownRequest{Id: "gone"})); connect.CodeOf(err) != connect.CodeNotFound {
		t.Errorf("an unknown device: %v", err)
	}
	if _, err := mac.MarkDeviceKnown(ctx, connect.NewRequest(&nushiv1.MarkDeviceKnownRequest{Id: "d1"})); err != nil {
		t.Fatal(err)
	}
	if unconfirmed(mac) {
		t.Error("still marked")
	}
}
