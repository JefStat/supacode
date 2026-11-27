import Foundation
import Testing

@testable import SupacodeSettingsShared

struct CortexSettingsInstallerTests {
  private let fileManager = FileManager.default

  private func makeTempHomeURL() -> URL {
    URL(fileURLWithPath: NSTemporaryDirectory())
      .appendingPathComponent("supacode-cortex-installer-\(UUID().uuidString)", isDirectory: true)
  }

  private func settingsURL(homeURL: URL) -> URL {
    homeURL.appending(path: ".snowflake/cortex/hooks.json", directoryHint: .notDirectory)
  }

  private func loadHooksObject(at url: URL) throws -> [String: JSONValue] {
    let data = try Data(contentsOf: url)
    let root = try #require(try JSONDecoder().decode(JSONValue.self, from: data).objectValue)
    return try #require(root["hooks"]?.objectValue)
  }

  @Test func installStateIsNotInstalledWhenFileMissing() throws {
    let homeURL = makeTempHomeURL()
    defer { try? fileManager.removeItem(at: homeURL) }

    let installer = CortexSettingsInstaller(homeDirectoryURL: homeURL, fileManager: fileManager)
    #expect(try installer.installState() == .notInstalled)
  }

  @Test func installWritesHooksJSONInConfigDirectory() throws {
    let homeURL = makeTempHomeURL()
    defer { try? fileManager.removeItem(at: homeURL) }

    let installer = CortexSettingsInstaller(homeDirectoryURL: homeURL, fileManager: fileManager)
    try installer.installAllHooks()

    #expect(installer.settingsURL == settingsURL(homeURL: homeURL))
    let hooks = try loadHooksObject(at: settingsURL(homeURL: homeURL))
    #expect(
      Set(hooks.keys)
        == ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "Notification", "Stop", "SessionEnd"])
    #expect(try installer.installState() == .installed)
  }

  @Test func reinstallIsIdempotent() throws {
    let homeURL = makeTempHomeURL()
    defer { try? fileManager.removeItem(at: homeURL) }

    let installer = CortexSettingsInstaller(homeDirectoryURL: homeURL, fileManager: fileManager)
    try installer.installAllHooks()
    let first = try Data(contentsOf: settingsURL(homeURL: homeURL))
    try installer.installAllHooks()
    let second = try Data(contentsOf: settingsURL(homeURL: homeURL))

    #expect(try loadHooksObject(at: settingsURL(homeURL: homeURL)).count == 7)
    #expect(
      try JSONDecoder().decode(JSONValue.self, from: first) == JSONDecoder().decode(JSONValue.self, from: second))
  }

  @Test func installAndUninstallPreserveUserHooks() throws {
    let homeURL = makeTempHomeURL()
    defer { try? fileManager.removeItem(at: homeURL) }

    let url = settingsURL(homeURL: homeURL)
    try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let userHooks = """
      {"hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"/usr/local/bin/check.sh","timeout":30}]}]}}
      """
    try Data(userHooks.utf8).write(to: url)

    let installer = CortexSettingsInstaller(homeDirectoryURL: homeURL, fileManager: fileManager)
    try installer.installAllHooks()
    #expect(try installer.installState() == .installed)
    let installed = String(decoding: try Data(contentsOf: url), as: UTF8.self)
    #expect(installed.contains("check.sh"))

    try installer.uninstallAllHooks()
    #expect(try installer.installState() == .notInstalled)
    let remaining = String(decoding: try Data(contentsOf: url), as: UTF8.self)
    #expect(remaining.contains("check.sh"))
  }

  @Test func installThrowsOnInvalidJSON() throws {
    let homeURL = makeTempHomeURL()
    defer { try? fileManager.removeItem(at: homeURL) }

    let url = settingsURL(homeURL: homeURL)
    try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("{not json".utf8).write(to: url)

    let installer = CortexSettingsInstaller(homeDirectoryURL: homeURL, fileManager: fileManager)
    #expect(throws: (any Error).self) { try installer.installAllHooks() }
  }

  @Test func hookMapRoutesAwaitingInputThroughCortexToolNames() throws {
    let groups = try CortexHookSettings.hooksByEvent()
    let preToolUse = try #require(groups["PreToolUse"])
    let matchers = preToolUse.compactMap { $0.objectValue?["matcher"]?.stringValue }
    #expect(matchers == ["ask_user_question|exit_plan_mode"])
  }

  @Test func noHookFiresOnEveryToolCall() throws {
    let groups = try CortexHookSettings.hooksByEvent()
    for event in ["PreToolUse", "PostToolUse"] {
      let matchers = try #require(groups[event]).map { $0.objectValue?["matcher"]?.stringValue }
      #expect(matchers == ["ask_user_question|exit_plan_mode"], "\(event) must not match every tool")
    }
  }

  @Test func userPromptSubmitRegistersResumedSessions() throws {
    let groups = try CortexHookSettings.hooksByEvent()
    let hook = try #require(groups["UserPromptSubmit"]?.first?.objectValue?["hooks"]?.arrayValue?.first)
    let command = try #require(hook.objectValue?["command"]?.stringValue)
    #expect(command.contains("event=session_start"))
    #expect(command.contains("event=busy"))
  }
}
