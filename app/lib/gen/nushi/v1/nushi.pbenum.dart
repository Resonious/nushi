// This is a generated file - do not edit.
//
// Generated from nushi/v1/nushi.proto.

// @dart = 3.3

// ignore_for_file: annotate_overrides, camel_case_types, comment_references
// ignore_for_file: constant_identifier_names
// ignore_for_file: curly_braces_in_flow_control_structures
// ignore_for_file: deprecated_member_use_from_same_package, library_prefixes
// ignore_for_file: non_constant_identifier_names, prefer_relative_imports

import 'dart:core' as $core;

import 'package:protobuf/protobuf.dart' as $pb;

/// Where the switch on one of your servers reaches (API 157).
class McpUserSwitch extends $pb.ProtobufEnum {
  /// No switch on yours.
  static const McpUserSwitch MCP_USER_SWITCH_UNSPECIFIED =
      McpUserSwitch._(0, _omitEnumNames ? '' : 'MCP_USER_SWITCH_UNSPECIFIED');

  /// For the folder's project only (Claude's /mcp): "in this project".
  static const McpUserSwitch MCP_USER_SWITCH_PROJECT =
      McpUserSwitch._(1, _omitEnumNames ? '' : 'MCP_USER_SWITCH_PROJECT');

  /// On or off everywhere, in your own file (PiG's "enabled" in its
  /// mcp.json).
  static const McpUserSwitch MCP_USER_SWITCH_EVERYWHERE =
      McpUserSwitch._(2, _omitEnumNames ? '' : 'MCP_USER_SWITCH_EVERYWHERE');

  static const $core.List<McpUserSwitch> values = <McpUserSwitch>[
    MCP_USER_SWITCH_UNSPECIFIED,
    MCP_USER_SWITCH_PROJECT,
    MCP_USER_SWITCH_EVERYWHERE,
  ];

  static final $core.List<McpUserSwitch?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 2);
  static McpUserSwitch? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const McpUserSwitch._(super.value, super.name);
}

class ItemKind extends $pb.ProtobufEnum {
  static const ItemKind ITEM_KIND_UNSPECIFIED =
      ItemKind._(0, _omitEnumNames ? '' : 'ITEM_KIND_UNSPECIFIED');
  static const ItemKind ITEM_KIND_USER_MESSAGE =
      ItemKind._(1, _omitEnumNames ? '' : 'ITEM_KIND_USER_MESSAGE');
  static const ItemKind ITEM_KIND_AGENT_MESSAGE =
      ItemKind._(2, _omitEnumNames ? '' : 'ITEM_KIND_AGENT_MESSAGE');
  static const ItemKind ITEM_KIND_TOOL_CALL =
      ItemKind._(3, _omitEnumNames ? '' : 'ITEM_KIND_TOOL_CALL');

  /// The agent asks to run a tool call. Status is "pending" until it is
  /// answered ("answered") or the agent stops waiting ("cancelled").
  static const ItemKind ITEM_KIND_PERMISSION =
      ItemKind._(4, _omitEnumNames ? '' : 'ITEM_KIND_PERMISSION');

  /// A form the agent asks the user to fill in (Claude's AskUserQuestion);
  /// text is its message. Status is "pending" until it is "answered",
  /// "declined" or "cancelled".
  static const ItemKind ITEM_KIND_QUESTION =
      ItemKind._(5, _omitEnumNames ? '' : 'ITEM_KIND_QUESTION');

  /// The agent's thinking, streamed like a message.
  static const ItemKind ITEM_KIND_THOUGHT =
      ItemKind._(6, _omitEnumNames ? '' : 'ITEM_KIND_THOUGHT');

  /// The agent's plan as a checklist (plan), replaced as it changes.
  static const ItemKind ITEM_KIND_PLAN =
      ItemKind._(7, _omitEnumNames ? '' : 'ITEM_KIND_PLAN');

  /// How a turn ended when it didn't end normally, or an error, or a mark
  /// the daemon puts in the transcript; status says which (an app shows
  /// one it doesn't know as a plain notice with its text), and text says
  /// it in words:
  /// - A turn's end: "cancelled", "refusal", "max_tokens",
  ///   "max_turn_requests", "turn_failed" (the agent answered the prompt
  ///   with an error; while last in the transcript the app offers
  ///   Continue, which sends "Continue.", when the turn got somewhere,
  ///   else Try again, which sends the last user message again) or "error"
  ///   (anything else that went wrong).
  /// - A reopen that failed has one notice, which goes once the chat runs
  ///   again: "not_ready" (its agent isn't installed, or is too old:
  ///   Settings › Agents), "folder_gone" (MoveChat), "session_gone" (its agent no
  ///   longer has the session, and the chat is kept only for its
  ///   worktree's or scratch folder's work: DeleteChat), or "reopen_failed"
  ///   (ReopenChat tries again; with options, the ways its agent signs in,
  ///   AgentSignIn). "sign_in" is what 0.52's betas gave a reopen refused
  ///   for want of a sign-in, and a kept transcript may still hold one.
  /// - Where the daemon's copy of the transcript and the agent's replay
  ///   meet (ADR 0047): "compacted" (the agent compacted the conversation
  ///   here; text is its summary) or "history_differs" (the agent's
  ///   history differs from the copy from here).
  /// - "taken_back": the user's message is back in the box to edit, though
  ///   the agent still has it in its history (RewindChat).
  /// - "own_turn" marks where the agent starts working on its own, outside
  ///   a turn of the user's (after a background task ended).
  /// - "agent_notice" and "agent_warning": a notice of the agent's own,
  ///   which it sent as a message (text is its words).
  /// - "branch_renamed" says Nushi named the chat's branch after it,
  ///   between turns (the agent isn't told); "branch_switched" that the
  ///   chat's folder was switched to another branch (SwitchBranch).
  /// - "command" says what a command the daemon ran in the agent's place
  ///   did (SendPromptResponse.ran_command).
  /// - "tasks_unfinished" names, as a chat reopens, the background tasks
  ///   its agent's last stop cut short (still running, or ended and not
  ///   yet answered); it shows once.
  static const ItemKind ITEM_KIND_NOTICE =
      ItemKind._(8, _omitEnumNames ? '' : 'ITEM_KIND_NOTICE');

  static const $core.List<ItemKind> values = <ItemKind>[
    ITEM_KIND_UNSPECIFIED,
    ITEM_KIND_USER_MESSAGE,
    ITEM_KIND_AGENT_MESSAGE,
    ITEM_KIND_TOOL_CALL,
    ITEM_KIND_PERMISSION,
    ITEM_KIND_QUESTION,
    ITEM_KIND_THOUGHT,
    ITEM_KIND_PLAN,
    ITEM_KIND_NOTICE,
  ];

  static final $core.List<ItemKind?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 8);
  static ItemKind? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const ItemKind._(super.value, super.name);
}

class FieldType extends $pb.ProtobufEnum {
  static const FieldType FIELD_TYPE_UNSPECIFIED =
      FieldType._(0, _omitEnumNames ? '' : 'FIELD_TYPE_UNSPECIFIED');
  static const FieldType FIELD_TYPE_TEXT =
      FieldType._(1, _omitEnumNames ? '' : 'FIELD_TYPE_TEXT');

  /// One of the options.
  static const FieldType FIELD_TYPE_CHOICE =
      FieldType._(2, _omitEnumNames ? '' : 'FIELD_TYPE_CHOICE');

  /// Any of the options.
  static const FieldType FIELD_TYPE_CHOICES =
      FieldType._(3, _omitEnumNames ? '' : 'FIELD_TYPE_CHOICES');
  static const FieldType FIELD_TYPE_NUMBER =
      FieldType._(4, _omitEnumNames ? '' : 'FIELD_TYPE_NUMBER');
  static const FieldType FIELD_TYPE_INTEGER =
      FieldType._(5, _omitEnumNames ? '' : 'FIELD_TYPE_INTEGER');
  static const FieldType FIELD_TYPE_BOOLEAN =
      FieldType._(6, _omitEnumNames ? '' : 'FIELD_TYPE_BOOLEAN');

  static const $core.List<FieldType> values = <FieldType>[
    FIELD_TYPE_UNSPECIFIED,
    FIELD_TYPE_TEXT,
    FIELD_TYPE_CHOICE,
    FIELD_TYPE_CHOICES,
    FIELD_TYPE_NUMBER,
    FIELD_TYPE_INTEGER,
    FIELD_TYPE_BOOLEAN,
  ];

  static final $core.List<FieldType?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 6);
  static FieldType? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const FieldType._(super.value, super.name);
}

/// How a turn ended, as the daemon judged it (ChatStatus.ended).
class TurnEnd extends $pb.ProtobufEnum {
  /// The status isn't a turn's end.
  static const TurnEnd TURN_END_UNSPECIFIED =
      TurnEnd._(0, _omitEnumNames ? '' : 'TURN_END_UNSPECIFIED');

  /// The agent ended the turn (refusals and limits included).
  static const TurnEnd TURN_END_DONE =
      TurnEnd._(1, _omitEnumNames ? '' : 'TURN_END_DONE');

  /// An error ended it, or the agent quit or crashed mid-turn.
  static const TurnEnd TURN_END_FAILED =
      TurnEnd._(2, _omitEnumNames ? '' : 'TURN_END_FAILED');

  /// The user stopped it, or Nushi stopped the agent (sleep, archive,
  /// move, delete, the daemon closing).
  static const TurnEnd TURN_END_STOPPED =
      TurnEnd._(3, _omitEnumNames ? '' : 'TURN_END_STOPPED');

  static const $core.List<TurnEnd> values = <TurnEnd>[
    TURN_END_UNSPECIFIED,
    TURN_END_DONE,
    TURN_END_FAILED,
    TURN_END_STOPPED,
  ];

  static final $core.List<TurnEnd?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 3);
  static TurnEnd? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const TurnEnd._(super.value, super.name);
}

/// A dev server's state.
class DevServerState extends $pb.ProtobufEnum {
  static const DevServerState DEV_SERVER_STATE_UNSPECIFIED =
      DevServerState._(0, _omitEnumNames ? '' : 'DEV_SERVER_STATE_UNSPECIFIED');
  static const DevServerState DEV_SERVER_STATE_STOPPED =
      DevServerState._(1, _omitEnumNames ? '' : 'DEV_SERVER_STATE_STOPPED');
  static const DevServerState DEV_SERVER_STATE_STARTING =
      DevServerState._(2, _omitEnumNames ? '' : 'DEV_SERVER_STATE_STARTING');
  static const DevServerState DEV_SERVER_STATE_RUNNING =
      DevServerState._(3, _omitEnumNames ? '' : 'DEV_SERVER_STATE_RUNNING');

  /// It runs, but hasn't answered on its port within 180 s.
  static const DevServerState DEV_SERVER_STATE_NOT_ANSWERING = DevServerState._(
      4, _omitEnumNames ? '' : 'DEV_SERVER_STATE_NOT_ANSWERING');

  /// Its last run failed: error says why.
  static const DevServerState DEV_SERVER_STATE_FAILED =
      DevServerState._(5, _omitEnumNames ? '' : 'DEV_SERVER_STATE_FAILED');

  static const $core.List<DevServerState> values = <DevServerState>[
    DEV_SERVER_STATE_UNSPECIFIED,
    DEV_SERVER_STATE_STOPPED,
    DEV_SERVER_STATE_STARTING,
    DEV_SERVER_STATE_RUNNING,
    DEV_SERVER_STATE_NOT_ANSWERING,
    DEV_SERVER_STATE_FAILED,
  ];

  static final $core.List<DevServerState?> _byValue =
      $pb.ProtobufEnum.$_initByValueList(values, 5);
  static DevServerState? valueOf($core.int value) =>
      value < 0 || value >= _byValue.length ? null : _byValue[value];

  const DevServerState._(super.value, super.name);
}

const $core.bool _omitEnumNames =
    $core.bool.fromEnvironment('protobuf.omit_enum_names');
