import SwiftUI
import UniformTypeIdentifiers

struct SettingsBackupFile: FileDocument {
  static var readableContentTypes: [UTType] { [.json] }
  var data: Data
  init(data: Data) { self.data = data }
  init(configuration: ReadConfiguration) throws {
    data = configuration.file.regularFileContents ?? Data()
  }
  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
    FileWrapper(regularFileWithContents: data)
  }
}

private struct SettingsBackupEnvelope: Codable {
  var app = "amber"
  var version = 1
  var settings: Settings
}

enum SettingsBackup {
  static func suggestedName() -> String {
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd"
    return "amber-settings-\(formatter.string(from: Date()))"
  }

  @MainActor static func export(_ settings: Settings) -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return (try? encoder.encode(SettingsBackupEnvelope(settings: settings))) ?? Data()
  }

  static func restore(_ data: Data) -> Settings? {
    if let envelope = try? JSONDecoder().decode(SettingsBackupEnvelope.self, from: data),
      envelope.app == "amber"
    {
      return envelope.settings
    }
    return nil
  }
}

struct SettingsBackupSection: View {
  @Environment(AppModel.self) private var app
  @State private var exporting = false
  @State private var importing = false
  @State private var message: LocalizedStringKey?

  var body: some View {
    Section {
      Button("Export Settings") { exporting = true }
      Button("Import Settings") { importing = true }
      if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
    } footer: {
      Text("Settings as one JSON file")
    }
    .fileExporter(
      isPresented: $exporting, document: SettingsBackupFile(data: SettingsBackup.export(app.settings)),
      contentType: .json, defaultFilename: SettingsBackup.suggestedName()
    ) { result in
      if case .failure = result { message = "The file could not be saved." } else { message = "Settings exported." }
    }
    .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
      guard case .success(let url) = result else { return }
      let scoped = url.startAccessingSecurityScopedResource()
      defer { if scoped { url.stopAccessingSecurityScopedResource() } }
      guard let data = try? Data(contentsOf: url), let restored = SettingsBackup.restore(data) else {
        message = "That file is not an Amber settings backup."
        return
      }
      app.settings = restored
      app.save()
      message = "Settings restored."
    }
  }
}
