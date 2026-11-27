import Foundation

/// Top-level installer for Cortex Code hooks. Merges into the shared
/// `~/.snowflake/cortex/hooks.json` with the Claude-style prune-and-replace
/// installer, so user-authored hooks in that file survive.
nonisolated struct CortexSettingsInstaller {
  static let hookFileName = "hooks.json"

  let configDirectoryURL: URL
  let fileManager: FileManager

  init(
    homeDirectoryURL: URL = FileManager.default.homeDirectoryForCurrentUser,
    configDirectoryURL: URL? = nil,
    fileManager: FileManager = .default
  ) {
    self.configDirectoryURL =
      configDirectoryURL
      ?? homeDirectoryURL.appending(path: SkillAgent.cortex.configDirectoryName, directoryHint: .isDirectory)
    self.fileManager = fileManager
  }

  func installState() throws -> ComponentInstallState {
    let groups: [String: [JSONValue]]
    do {
      groups = try CortexHookSettings.hooksByEvent()
    } catch {
      Self.reportInvalidHookConfiguration(error)
      return .notInstalled
    }
    return try fileInstaller.installState(settingsURL: settingsURL, hookGroupsByEvent: groups)
  }

  func installAllHooks() throws {
    try fileInstaller.install(
      settingsURL: settingsURL,
      hookGroupsByEvent: try CortexHookSettings.hooksByEvent()
    )
  }

  func uninstallAllHooks() throws {
    try fileInstaller.uninstall(
      settingsURL: settingsURL,
      hookGroupsByEvent: try CortexHookSettings.hooksByEvent()
    )
  }

  private static func reportInvalidHookConfiguration(_ error: Error) {
    #if DEBUG
      assertionFailure("Cortex Code hook configuration is invalid: \(error)")
    #endif
  }

  var settingsURL: URL {
    configDirectoryURL.appending(path: Self.hookFileName, directoryHint: .notDirectory)
  }

  private var fileInstaller: AgentHookSettingsFileInstaller {
    AgentHookSettingsFileInstaller(
      fileManager: fileManager,
      errors: .init(
        invalidEventHooks: { CortexSettingsInstallerError.invalidEventHooks($0) },
        invalidHooksObject: { CortexSettingsInstallerError.invalidHooksObject },
        invalidJSON: { CortexSettingsInstallerError.invalidJSON($0) },
        invalidRootObject: { CortexSettingsInstallerError.invalidRootObject }
      )
    )
  }
}

nonisolated enum CortexSettingsInstallerError: Error, Equatable, LocalizedError {
  case invalidEventHooks(String)
  case invalidHooksObject
  case invalidJSON(String)
  case invalidRootObject

  var errorDescription: String? {
    switch self {
    case .invalidEventHooks(let event):
      "Cortex Code hooks use an unsupported shape for \(event)."
    case .invalidHooksObject:
      "Cortex Code hooks use an unsupported shape."
    case .invalidJSON(let detail):
      "Cortex Code hooks must be valid JSON before Supacode can install hooks (\(detail))."
    case .invalidRootObject:
      "Cortex Code hooks must be a JSON object before Supacode can install hooks."
    }
  }
}
