package api

import (
	"context"
	"errors"

	"connectrpc.com/connect"

	"github.com/afrase/nushi/internal/features/servers"
	nushiv1 "github.com/afrase/nushi/internal/gen/nushi/v1"
)

// The dev servers (ADR 0098) are this computer's only: they're in
// macOnly. No call takes a command: only a launch file's entries run,
// picked by name or place and the hash of the entry as shown.

func (s *server) ListServers(_ context.Context, req *connect.Request[nushiv1.ListServersRequest]) (*connect.Response[nushiv1.ListServersResponse], error) {
	l, err := s.Servers.List(req.Msg.ChatId)
	if err != nil {
		return nil, refused(err)
	}
	out := &nushiv1.ListServersResponse{Folder: l.Folder}
	for _, r := range l.Rows {
		out.Servers = append(out.Servers, devServerProto(r))
	}
	for _, f := range l.Files {
		lf := &nushiv1.LaunchFile{Path: f.Path, FromMain: f.FromMain}
		if f.Err != nil {
			lf.Error = f.Err.Error()
		}
		out.Files = append(out.Files, lf)
	}
	return connect.NewResponse(out), nil
}

func (s *server) StartServer(ctx context.Context, req *connect.Request[nushiv1.StartServerRequest]) (*connect.Response[nushiv1.StartServerResponse], error) {
	m := req.Msg
	if m.Hash == "" {
		return nil, invalid(errors.New("no hash of the entry as shown"))
	}
	pick := servers.Pick{Hash: m.Hash}
	switch e := m.Entry.(type) {
	case *nushiv1.StartServerRequest_Name:
		pick.Name = e.Name
	case *nushiv1.StartServerRequest_Index:
		pick.Index = int(e.Index)
	default:
		return nil, invalid(errors.New("no entry named"))
	}
	r, err := s.Servers.Start(ctx, m.ChatId, pick)
	if err != nil {
		return nil, refused(err)
	}
	return connect.NewResponse(&nushiv1.StartServerResponse{Server: devServerProto(r)}), nil
}

func (s *server) StopServer(_ context.Context, req *connect.Request[nushiv1.StopServerRequest]) (*connect.Response[nushiv1.StopServerResponse], error) {
	return done[nushiv1.StopServerResponse](s.Servers.Stop(req.Msg.ChatId, req.Msg.ServerId), refused)
}

func (s *server) StopAllServers(_ context.Context, req *connect.Request[nushiv1.StopAllServersRequest]) (*connect.Response[nushiv1.StopAllServersResponse], error) {
	return done[nushiv1.StopAllServersResponse](s.Servers.StopAll(req.Msg.ChatId), refused)
}

// WatchServerLog sends a server's output for its logs drawer (ADR 0100):
// its log, then what it writes, then ended once it has.
func (s *server) WatchServerLog(ctx context.Context, req *connect.Request[nushiv1.WatchServerLogRequest], stream *connect.ServerStream[nushiv1.WatchServerLogResponse]) error {
	var sendErr error
	ended, err := s.Servers.Watch(req.Msg.ChatId, req.Msg.ServerId, ctx.Done(), func(b []byte) bool {
		sendErr = stream.Send(&nushiv1.WatchServerLogResponse{Data: b})
		return sendErr == nil
	})
	switch {
	case err != nil:
		return notFound(err)
	case sendErr != nil || !ended:
		return sendErr
	}
	return stream.Send(&nushiv1.WatchServerLogResponse{Ended: true})
}

var serverStates = map[servers.State]nushiv1.DevServerState{
	servers.Stopped:      nushiv1.DevServerState_DEV_SERVER_STATE_STOPPED,
	servers.Starting:     nushiv1.DevServerState_DEV_SERVER_STATE_STARTING,
	servers.Running:      nushiv1.DevServerState_DEV_SERVER_STATE_RUNNING,
	servers.NotAnswering: nushiv1.DevServerState_DEV_SERVER_STATE_NOT_ANSWERING,
	servers.Failed:       nushiv1.DevServerState_DEV_SERVER_STATE_FAILED,
}

func devServerProto(r servers.Row) *nushiv1.DevServer {
	return &nushiv1.DevServer{Name: r.Name, NameOk: r.NameOK, Index: int32(r.Index), Source: r.Source.Path, FromMain: r.Source.FromMain,
		Command: r.Command, Program: r.Program, Args: r.Args, Cwd: r.Cwd, Env: r.Env, FlaggedEnv: r.Flagged, Url: r.URL, Port: int32(r.Port),
		Attach: r.Attach, Problem: r.Problem, State: serverStates[r.State], Error: r.Error, Output: r.Output, ServerId: r.ServerID, Changed: r.Changed, Hash: r.Hash,
		LogId: r.LogID, PortGuessed: r.PortGuessed, NoTab: r.NoTab}
}
