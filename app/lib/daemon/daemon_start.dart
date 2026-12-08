part of 'daemon.dart';

/// Starting, opening and moving chats, past a folder's trust card.
extension DaemonStart on Daemon {
  /// [agent]'s sign-in through its own login, as it stands (ADR 0145).
  SignInRun signInOf(String agent) =>
      signIns[agent] ??= SignInRun(client, agent);

  /// Whether a chat with [agent] may start or move into [folder] (doing
  /// [action]): when the folder brings code for it to run that nobody trusted,
  /// [trustAsk] shows it and this waits for "Start anyway", which the
  /// daemon remembers, or Cancel.
  Future<bool> _mayRun(String folder, TrustFor action, String agent) async {
    if (folder.isEmpty) return true;
    while (true) {
      final check = await client.checkFolder(
        CheckFolderRequest(folder: folder, agent: agent),
      );
      if (check.runs.isEmpty) return true;
      final ask = TrustAsk(folder, action, check.runs, agent);
      // The phone's chat screen has no trust card (ADR 0153).
      if (remote && action == TrustFor.move) throw TrustOnComputer(ask);
      final start = await _ask(ask);
      // A folder without a key is for this start only.
      if (!start || check.key.isEmpty) return start;
      try {
        await client.trustFolder(
          TrustFolderRequest(folder: folder, agent: agent, key: check.key),
        );
        return true;
      } on connect.ConnectException catch (e) {
        if (e.code != connect.Code.aborted) rethrow; // changed: look again
      }
    }
  }

  /// Shows [ask]'s trust card, in place of one shown, and gives its answer.
  Future<bool> _ask(TrustAsk ask) async {
    trustAsk?.decide(start: false);
    trustAsk = ask;
    settingsOpen = null; // the card is in the window, under Settings
    _changed();
    final start = await ask.answer.future;
    if (trustAsk == ask) {
      trustAsk = null;
      _changed();
    }
    return start;
  }

  /// Where the user is: a start that ends elsewhere doesn't take them
  /// to its chat.
  (String?, Place) get _place => (selectedId, place);

  /// Starts a chat with [agent] in [folder], or in a scratch folder of its
  /// own (''); never in a worktree unless asked, as nothing is remembered
  /// (the "New worktree" chip moves it). A chat on a Jira [issue] remembers
  /// it and takes its worktree choice; its box gets only the issue's
  /// link, from New chat (putIssueLink; the agent's tools say the rest).
  /// A pull request's head that brings code
  /// of its own asks too, once the daemon has checked it out (ADR 0023).
  /// Gives the new chat's id, shown or not, or null when the trust card
  /// said no.
  Future<String?> startChat(String folder, String agent, {IssueChat? issue}) =>
      _starting(folder, agent, TrustFor.start, () async {
        StartChatResponse resp;
        try {
          var shown = '';
          while (true) {
            resp = await client.startChat(
              StartChatRequest(
                agent: agent,
                folder: folder,
                worktree: issue?.worktree ?? false,
                jiraSite: issue?.github == null ? issue?.site : null,
                jiraKey: issue?.github == null ? issue?.key : null,
                github: issue?.github,
                branch:
                    issue != null &&
                        issue.worktree &&
                        folder.isNotEmpty &&
                        issue.github?.pull != true
                    ? issue.branch
                    : null,
                headRunsKey: shown,
              ),
            );
            if (resp.headRuns.isEmpty) break;
            final pull = issue?.github;
            final ask = TrustAsk(
              resp.headFolder,
              TrustFor.start,
              resp.headRuns,
              agent,
              shownAs: pull == null ? null : 'Pull request #${pull.number}',
            );
            if (!await _ask(ask)) return null;
            shown = resp.headRunsKey;
          }
        } on connect.ConnectException catch (e) {
          if (refusedFor(e, 'agent_start')) {
            cantStart[agent] = _startWhy(e) ?? e.message;
          }
          rethrow;
        }
        cantStart.remove(agent);
        final chat = chats[resp.chatId] ??= ChatState(resp.chatId, folder);
        // Now, not at its event, which may come later: what's written in its
        // box from here on is kept.
        drafts?.attach(chat);
        return resp.chatId;
      });

  /// Opens [session], one of [agent]'s sessions that isn't a chat, as a
  /// chat in [asked] (its own folder for ''), and shows it.
  Future<void> openSession(String asked, String agent, FoundSession session) {
    final folder = asked.isEmpty ? session.folder : asked;
    return _starting(folder, agent, TrustFor.open, () async {
      final resp = await client.openAgentSession(
        OpenAgentSessionRequest(
          agent: agent,
          folder: folder,
          sessionId: session.sessionId,
          title: session.title,
        ),
      );
      chats[resp.chatId] ??= ChatState(resp.chatId, folder);
      return resp.chatId;
    });
  }

  /// Starts or opens a chat in [folder] with [agent] through [body], once
  /// the trust card allows it for [why], showing it as starting meanwhile.
  /// The chat [body] gives is picked, but not if the user went elsewhere
  /// meanwhile: a trust card or another chat they're on stays. Gives its
  /// id, or null when a trust card said no.
  Future<String?> _starting(
    String folder,
    String agent,
    TrustFor why,
    Future<String?> Function() body,
  ) async {
    starting = folder;
    startingAgent = agent;
    _changed();
    try {
      if (!await _mayRun(folder, why, agent)) return null;
      final before = _place;
      final id = await body();
      if (id != null && _place == before && trustAsk == null) select(id);
      return id;
    } finally {
      starting = null;
      startingAgent = null;
      _changed();
    }
  }

  /// Moves a chat to [folder], or to a new worktree of its repository
  /// ([worktree]), and says whether it did (not when the user cancelled).
  Future<bool> moveChat(
    ChatState chat,
    String folder, {
    bool worktree = false,
  }) async {
    if (!await _mayRun(folder, TrustFor.move, chat.agent)) return false;
    await client.moveChat(
      MoveChatRequest(chatId: chat.id, folder: folder, worktree: worktree),
    );
    return true;
  }
}

/// Why [e], a start whose agent didn't start, failed in plain words: the
/// AgentStartError it carries (API 144); null from an older daemon, whose
/// whole message is shown instead.
String? _startWhy(connect.ConnectException e) {
  final name = AgentStartError().info_.qualifiedMessageName;
  for (final d in e.details) {
    if (d.type == name || d.type.endsWith('/$name')) {
      try {
        final why = AgentStartError.fromBuffer(d.value).why;
        if (why.isNotEmpty) return why;
      } on Object {
        return null; // not one this app reads
      }
    }
  }
  return null;
}
