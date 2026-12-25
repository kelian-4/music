import SwiftUI
import UIKit
import UniformTypeIdentifiers

private struct LibraryArchiveDocument: FileDocument {
  static var readableContentTypes: [UTType] { [.json] }
  var data: Data
  init(data: Data) { self.data = data }
  init(configuration: ReadConfiguration) throws {
    guard let data = configuration.file.regularFileContents else { throw LibraryTransferError.invalidFile }
    self.data = data
  }
  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
    FileWrapper(regularFileWithContents: data)
  }
}

private struct LibraryArchivePicker: UIViewControllerRepresentable {
  let presented: Bool
  let complete: (URL?) -> Void

  func makeUIViewController(context: Context) -> UIViewController { UIViewController() }

  func updateUIViewController(_ anchor: UIViewController, context: Context) {
    context.coordinator.complete = complete
    if presented { context.coordinator.present(from: anchor) }
  }

  func makeCoordinator() -> Coordinator { Coordinator(complete: complete) }

  final class Coordinator: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
    var complete: (URL?) -> Void
    private var picker: UIDocumentPickerViewController?

    init(complete: @escaping (URL?) -> Void) { self.complete = complete }

    func present(from anchor: UIViewController) {
      guard picker == nil, anchor.viewIfLoaded?.window != nil else { return }

      let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.data], asCopy: true)
      picker.delegate = self
      picker.presentationController?.delegate = self
      self.picker = picker
      anchor.present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
      finish(controller, url: urls.first)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
      finish(controller, url: nil)
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
      guard let picker, presentationController.presentedViewController === picker else { return }
      finish(picker, url: nil)
    }

    private func finish(_ controller: UIDocumentPickerViewController, url: URL?) {
      guard picker === controller else { return }
      let finished = { [weak self] in
        guard let self, self.picker === controller else { return }
        self.picker = nil
        self.complete(url)
      }
      if controller.isBeingDismissed, let transition = controller.transitionCoordinator {
        transition.animate(alongsideTransition: nil) { _ in finished() }
      } else if controller.presentingViewController != nil {
        controller.dismiss(animated: true, completion: finished)
      } else {
        finished()
      }
    }
  }
}

struct LibraryTransferSettingsView: View {
  @Environment(AppModel.self) private var app
  @State private var document: LibraryArchiveDocument?
  @State private var exporting = false
  @State private var importing = false
  @State private var preparing = false
  @State private var progress = 0
  @State private var total = 0
  @State private var importTask: Task<Void, Never>?
  @State private var preparationID = UUID()
  @State private var plan: LibraryImportPlan?
  @State private var importData: Data?
  @State private var error: String?

  var body: some View {
    Form {
      Section {
        Button {
          do {
            document = LibraryArchiveDocument(data: try app.exportLibrary().encoded())
            exporting = true
          } catch { self.error = error.localizedDescription }
        } label: { Label("Export library", systemImage: "square.and.arrow.up") }
          .accessibilityIdentifier("library-export")
          .disabled(preparing)
      } footer: {
        Text("Saves the library stored on this device: songs, albums, playlists, favorites and pins. Audio files, custom images and account credentials are not included.")
      }
      Section {
        Button { importing = true } label: {
          Label("Import library", systemImage: "square.and.arrow.down")
        }.accessibilityIdentifier("library-import")
          .disabled(preparing || app.libraryImport.active)
      } footer: {
        Text("Choose a Amber JSON export or a compatible library file. Review it before importing. Existing items are kept and duplicates are merged. Nothing is changed in your music accounts.")
      }
      if preparing {
        Section {
          VStack(alignment: .leading, spacing: 8) {
            Text("Matching songs…")
            if total > 0 {
              ProgressView(value: Double(progress), total: Double(total))
              Text("\(progress) / \(total)").font(.caption).foregroundStyle(.secondary)
            } else { ProgressView() }
          }
          Button("Cancel", role: .cancel) { cancelPreparation() }
        }
      }
      if app.libraryImport.status != .idle {
        Section {
          if app.libraryImport.active {
            HStack {
              Text("Importing library")
              Spacer()
              Text("\(app.libraryImport.percentage) %").monospacedDigit()
            }
            ProgressView(value: app.libraryImport.fraction)
              .accessibilityIdentifier(app.libraryImport.systemProgressAvailable
                ? "library-import-progress-system" : "library-import-progress")
            Button("Cancel", role: .cancel) { app.libraryImport.cancel() }
          } else if app.libraryImport.status == .finished {
            Label("Library imported", systemImage: "checkmark.circle")
              .accessibilityIdentifier("library-import-complete")
            if !app.libraryImport.unresolved.isEmpty {
              DisclosureGroup("\(app.libraryImport.unresolved.count) songs need review") {
                ForEach(app.libraryImport.unresolved) { item in
                  VStack(alignment: .leading, spacing: 2) {
                    Text(item.track.title)
                    Text(item.track.artist).font(.footnote).foregroundStyle(.secondary)
                  }
                }
              }
            }
          } else if app.libraryImport.status == .cancelled {
            Text("Import cancelled")
          } else if let error = app.libraryImport.error {
            Text(error).foregroundStyle(.secondary)
          }
        } footer: {
          if app.libraryImport.active { Text("You can leave this page while your library is imported.") }
        }
      }
    }
    .navigationTitle("Import / Export").navigationBarTitleDisplayMode(.inline)
    .tint(app.accentColor)
    .fileExporter(isPresented: $exporting, document: document, contentType: .json,
      defaultFilename: "Amber-Library-" + Date.now.formatted(.iso8601.year().month().day().dateSeparator(.dash))) { result in
      if case .failure(let error) = result, !Self.isCancellation(error) { self.error = error.localizedDescription }
    }
    .background {
      LibraryArchivePicker(presented: importing) { url in
        importing = false
        if let url { prepare(url) }
      }.frame(width: 0, height: 0)
    }
    .sheet(item: $plan) { plan in
      LibraryImportReview(plan: plan) {
        do {
          guard let importData else { throw LibraryTransferError.invalidFile }
          try app.libraryImport.start(data: importData, app: app)
          self.plan = nil
          self.importData = nil
        } catch { self.error = error.localizedDescription }
      }.environment(app)
    }
    .alert("Library transfer failed", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
      Button("OK", role: .cancel) { error = nil }
    } message: { Text(error ?? "") }
    .onDisappear { cancelPreparation() }
    #if DEBUG
    .onAppear {
      if app.libraryImport.status == .idle, plan == nil,
        let argument = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--ui-test-library-transfer-file=") }) {
        prepare(URL(fileURLWithPath: String(argument.dropFirst("--ui-test-library-transfer-file=".count))))
      }
    }
    #endif
  }

  private func prepare(_ url: URL) {
    cancelPreparation()
    importData = nil
    preparing = true
    let generation = preparationID
    progress = 0
    total = 0
    importTask = Task { @MainActor in
      defer { if generation == preparationID { preparing = false } }
      do {
        let data = try await Task.detached {
          let access = url.startAccessingSecurityScopedResource()
          defer { if access { url.stopAccessingSecurityScopedResource() } }
          let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
          guard size <= LibraryTransferArchive.maximumBytes else { throw LibraryTransferError.tooLarge }
          return try Data(contentsOf: url)
        }.value
        try Task.checkCancellation()
        let archive = try await Task.detached { try LibraryTransferArchive.decode(data) }.value
        let plan = LibraryImportPlan(archive: archive, matches: [])
        try Task.checkCancellation()
        guard generation == preparationID else { return }
        self.importData = data
        self.plan = plan
      } catch is CancellationError {} catch {
        if generation == preparationID { self.error = error.localizedDescription }
      }
    }
  }

  private func cancelPreparation() {
    preparationID = UUID()
    importTask?.cancel()
    importTask = nil
    preparing = false
  }
  private static func isCancellation(_ error: Error) -> Bool {
    let error = error as NSError
    return error.domain == NSCocoaErrorDomain && error.code == NSUserCancelledError
  }
}

private struct LibraryImportReview: View {
  @Environment(AppModel.self) private var app
  @Environment(\.dismiss) private var dismiss
  let plan: LibraryImportPlan
  let confirm: () -> Void
  var body: some View {
    NavigationStack {
      List {
        Section {
          LabeledContent("Songs", value: "\((plan.archive.library?.songs.count ?? 0) + (plan.archive.catalogueTracks?.filter { $0.inLibrary != false }.count ?? 0))")
          LabeledContent("Albums", value: "\((plan.archive.library?.albums.count ?? 0) + (plan.archive.catalogueAlbums?.count ?? 0))")
          LabeledContent("Playlists", value: "\((plan.archive.playlists?.count ?? 0) + (plan.archive.cataloguePlaylists?.count ?? 0))")
        } footer: {
          Text("Import adds to your library. It never replaces existing items or modifies your music accounts.")
        }
        if let excluded = plan.archive.omittedLocalTracks, excluded > 0 {
          Section { Text("Local audio files are not included. Import those files separately on this device.") }
        }
        if !plan.unmatched.isEmpty {
          Section {
            ForEach(plan.unmatched) { match in
              VStack(alignment: .leading, spacing: 4) {
                Text(match.track.title)
                Text(match.track.artist).foregroundStyle(.secondary)
                Text(match.requestFailed ? "Search unavailable - not imported" : "No exact match - not imported")
                  .font(.caption).foregroundStyle(.secondary)
              }
            }
          } header: { Text("Unmatched songs") }
          footer: { Text("These songs stay in your export file. Try importing it again later without duplicating the songs already added.") }
        }
      }
      .navigationTitle("Review import").navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Import", action: confirm).fontWeight(.semibold)
            .accessibilityIdentifier("library-import-confirm")
        }
      }
    }.tint(app.accentColor)
  }
}
