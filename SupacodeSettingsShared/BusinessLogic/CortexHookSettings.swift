import Foundation

nonisolated enum CortexHookSettings {
  /// Canonical hook map for Cortex Code. One composite command per (event,
  /// matcher) slot keeps the prune-and-replace cycle idempotent.
  static func hooksByEvent() throws -> [String: [JSONValue]] {
    try AgentHookPayloadSupport.extractHookGroups(
      from: CortexHooksPayload(),
      invalidConfiguration: CortexHookSettingsError.invalidConfiguration
    )
  }
}

nonisolated enum CortexHookSettingsError: Error {
  case invalidConfiguration
}

// MARK: - Hook payload.

// Cortex Code loads `~/.snowflake/cortex/hooks.json` with Claude-compatible
// event names. Its tool names are snake_case, so the awaiting-input matcher
// differs from Claude's.
private nonisolated struct CortexHooksPayload: Encodable {
  static let awaitingInputToolMatcher = "ask_user_question|exit_plan_mode"
  private static let timeout = AgentHookSettingsCommand.timeoutSeconds

  private static let busy = AgentHookSettingsCommand.compositeCommand(
    events: [.busy], forwardStdinAsNotification: false, agent: .cortex)
  private static let idle = AgentHookSettingsCommand.compositeCommand(
    events: [.idle], forwardStdinAsNotification: false, agent: .cortex)
  private static let awaitingInputAndNotify = AgentHookSettingsCommand.compositeCommand(
    events: [.awaitingInput], forwardStdinAsNotification: true, agent: .cortex)
  private static let awaitingInput = AgentHookSettingsCommand.compositeCommand(
    events: [.awaitingInput], forwardStdinAsNotification: false, agent: .cortex)
  private static let idleAndNotify = AgentHookSettingsCommand.compositeCommand(
    events: [.idle], forwardStdinAsNotification: true, agent: .cortex)
  private static let sessionStart = AgentHookSettingsCommand.compositeCommand(
    events: [.sessionStart], forwardStdinAsNotification: false, agent: .cortex)
  private static let sessionEndAndIdle = AgentHookSettingsCommand.compositeCommand(
    events: [.sessionEnd, .idle], forwardStdinAsNotification: false, agent: .cortex)

  let hooks: [String: [AgentHookGroup]] = [
    "SessionStart": [
      .init(hooks: [.init(command: Self.sessionStart, timeout: Self.timeout)])
    ],
    "UserPromptSubmit": [
      .init(hooks: [.init(command: Self.busy, timeout: Self.timeout)])
    ],
    "PreToolUse": [
      .init(matcher: "*", hooks: [.init(command: Self.busy, timeout: Self.timeout)]),
      // Array-order: matched-by-name fires AFTER matcher-"*", so awaiting wins.
      .init(
        matcher: Self.awaitingInputToolMatcher,
        hooks: [.init(command: Self.awaitingInput, timeout: Self.timeout)]
      ),
    ],
    "PostToolUse": [
      .init(matcher: "*", hooks: [.init(command: Self.idle, timeout: Self.timeout)])
    ],
    "Notification": [
      .init(hooks: [.init(command: Self.awaitingInputAndNotify, timeout: Self.timeout)])
    ],
    "Stop": [
      .init(hooks: [.init(command: Self.idleAndNotify, timeout: Self.timeout)])
    ],
    "SessionEnd": [
      .init(hooks: [.init(command: Self.sessionEndAndIdle, timeout: Self.timeout)])
    ],
  ]
}
