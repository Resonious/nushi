package api

import (
	"context"
	"errors"

	"connectrpc.com/connect"

	"github.com/afrase/nushi/internal/features/remote"
	nushiv1 "github.com/afrase/nushi/internal/gen/nushi/v1"
	"github.com/afrase/nushi/internal/model"
)

func (s *server) GetRemote(context.Context, *connect.Request[nushiv1.GetRemoteRequest]) (*connect.Response[nushiv1.GetRemoteResponse], error) {
	return connect.NewResponse(&nushiv1.GetRemoteResponse{Remote: remoteProto(s.Remote.Get())}), nil
}

func (s *server) SetRemote(_ context.Context, req *connect.Request[nushiv1.SetRemoteRequest]) (*connect.Response[nushiv1.SetRemoteResponse], error) {
	return done[nushiv1.SetRemoteResponse](s.Remote.Set(req.Msg.On, req.Msg.Relay), invalid)
}

func (s *server) StartPairing(context.Context, *connect.Request[nushiv1.StartPairingRequest]) (*connect.Response[nushiv1.StartPairingResponse], error) {
	qr, err := s.Remote.StartPairing()
	if err != nil {
		return nil, refused(err)
	}
	link, err := remote.PairingLink(qr)
	if err != nil {
		return nil, connect.NewError(connect.CodeInternal, err)
	}
	return connect.NewResponse(&nushiv1.StartPairingResponse{Qr: qr, Link: link}), nil
}

func (s *server) ConfirmPairing(_ context.Context, req *connect.Request[nushiv1.ConfirmPairingRequest]) (*connect.Response[nushiv1.ConfirmPairingResponse], error) {
	return done[nushiv1.ConfirmPairingResponse](s.Remote.ConfirmPairing(req.Msg.Code, req.Msg.Allow, req.Msg.Here), notFound)
}

func (s *server) RevokeDevice(_ context.Context, req *connect.Request[nushiv1.RevokeDeviceRequest]) (*connect.Response[nushiv1.RevokeDeviceResponse], error) {
	return done[nushiv1.RevokeDeviceResponse](s.Remote.Revoke(req.Msg.Id), notFound)
}

func (s *server) MarkDeviceKnown(_ context.Context, req *connect.Request[nushiv1.MarkDeviceKnownRequest]) (*connect.Response[nushiv1.MarkDeviceKnownResponse], error) {
	return done[nushiv1.MarkDeviceKnownResponse](s.Remote.MarkDeviceKnown(req.Msg.Id), notFound)
}

func (s *server) ResetRemote(_ context.Context, req *connect.Request[nushiv1.ResetRemoteRequest]) (*connect.Response[nushiv1.ResetRemoteResponse], error) {
	kept, again, err := s.Remote.Reset(req.Msg.Lost)
	if errors.Is(err, remote.ErrNotPaired) {
		return nil, notFound(err)
	}
	if err != nil {
		return nil, connect.NewError(connect.CodeInternal, err)
	}
	return connect.NewResponse(&nushiv1.ResetRemoteResponse{Kept: kept, PairAgain: again}), nil
}

// webKind is every device's Device.kind: each is the web app (ADR 0054).
// The app (v0.52.0 and since) labels a device by it, "" as an iPhone app.
const webKind = "web"

// remoteProto is r for the API. The id goes in Remote.id, not
// Remote.rendezvous: a phone from before the Noise key moved on a revoke
// moves to rendezvous with the key it pinned, which the new id doesn't
// answer, and would be cut off (ADR 0034's 2026-11-04 amendment).
func remoteProto(r model.Remote) *nushiv1.Remote {
	out := &nushiv1.Remote{On: r.On, Relay: r.Relay, State: r.State, Error: r.Error, Id: r.Rendezvous, Key: r.Key}
	for _, d := range r.Devices {
		out.Devices = append(out.Devices, &nushiv1.Device{Id: d.ID, Name: d.Name, Paired: d.Paired.UnixMilli(),
			LastSeen: unixMs(d.LastSeen), Connected: d.Connected, Kind: webKind, Push: d.Push != nil, Unconfirmed: d.Unconfirmed})
	}
	if p := r.Pairing; p != nil {
		out.Pairing = &nushiv1.Pairing{Name: p.Name, Code: p.Code}
	}
	if rs := r.Reset; rs != nil {
		out.WasReset = &nushiv1.RemoteReset{At: rs.At.UnixMilli(), Files: rs.Files, ByHand: rs.ByHand, PairAgain: rs.PairAgain, Unfinished: rs.Unfinished, NotMoved: rs.NotMoved}
	}
	return out
}
