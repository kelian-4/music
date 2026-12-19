import SwiftUI
import UIKit

struct NativeSearchScope: UIViewRepresentable {
  @Binding var selection: Bool
  func makeUIView(context: Context) -> UISegmentedControl {
    let control = UISegmentedControl(items: [String(localized: "Catalogue"), String(localized: "Library")])
    control.accessibilityIdentifier = "searchScope"
    control.backgroundColor = .secondarySystemBackground
    control.selectedSegmentTintColor = .systemBackground
    for state: UIControl.State in [.normal, .selected] {
      control.setTitleTextAttributes([.font: UIFont.systemFont(ofSize: 15), .foregroundColor: UIColor.label], for: state)
    }
    control.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
    return control
  }
  func updateUIView(_ control: UISegmentedControl, context: Context) {
    context.coordinator.parent = self
    let index = selection ? 1 : 0
    if control.selectedSegmentIndex != index { control.selectedSegmentIndex = index }
  }
  func makeCoordinator() -> Coordinator { Coordinator(self) }
  final class Coordinator: NSObject {
    var parent: NativeSearchScope
    init(_ parent: NativeSearchScope) { self.parent = parent }
    @objc func changed(_ control: UISegmentedControl) { parent.selection = control.selectedSegmentIndex == 1 }
  }
}


struct NativeSearchBar: UIViewRepresentable {
  #if DEBUG
    @MainActor static weak var auditSearchBar: UISearchBar?
  #endif
  @Binding var text: String
  @Binding var focus: Bool
  var placeholder: String
  var accessibilityLabel: String? = nil
  var onSubmit: () -> Void = {}

  func makeUIView(context: Context) -> UISearchBar {
    let bar = AttachedSearchBar()
    #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("--ui-test-hardware-search-stress") {
        Self.auditSearchBar = bar
      }
    #endif
    bar.delegate = context.coordinator
    bar.searchBarStyle = .minimal
    bar.autocapitalizationType = .none
    bar.autocorrectionType = .no
    bar.returnKeyType = .search
    bar.enablesReturnKeyAutomatically = true
    bar.setContentHuggingPriority(.defaultLow, for: .horizontal)
    bar.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    bar.onAttach = { [weak coordinator = context.coordinator, weak bar] in
      guard let bar else { return }
      coordinator?.synchronizeFocus(bar)
    }
    return bar
  }
  func updateUIView(_ bar: UISearchBar, context: Context) {
    context.coordinator.parent = self

    context.coordinator.synchronizeText(bar)
    bar.placeholder = placeholder
    bar.searchTextField.accessibilityLabel = accessibilityLabel ?? placeholder
    bar.searchTextField.accessibilityIdentifier = "nativeSearchField"
    context.coordinator.synchronizeFocus(bar)
  }
  func sizeThatFits(_ proposal: ProposedViewSize, uiView: UISearchBar, context: Context) -> CGSize?
  {

    let width = proposal.width.flatMap { $0.isFinite ? max(0, $0) : nil } ?? 320
    let size = uiView.sizeThatFits(CGSize(width: max(1, width), height: 64))
    return CGSize(width: width, height: size.height)
  }
  static func dismantleUIView(_ bar: UISearchBar, coordinator: Coordinator) {
    coordinator.cancelFocusUpdate()
    bar.delegate = nil
    (bar as? AttachedSearchBar)?.onAttach = nil
    bar.resignFirstResponder()
  }
  func makeCoordinator() -> Coordinator { Coordinator(self) }

  final class Coordinator: NSObject, UISearchBarDelegate {
    var parent: NativeSearchBar
    private var focusUpdate: Task<Void, Never>?
    private var synchronizedText: String?
    init(_ parent: NativeSearchBar) { self.parent = parent }

    func synchronizeText(_ bar: UISearchBar) {
      let field = bar.searchTextField
      let text = parent.text
      guard field.markedTextRange == nil,
        text != synchronizedText || !field.isFirstResponder else { return }
      synchronizedText = text
      if field.text != text { bar.text = text }
    }

    func synchronizeFocus(_ bar: UISearchBar) {
      let wanted = parent.focus
      focusUpdate?.cancel()
      focusUpdate = nil
      guard wanted != bar.searchTextField.isFirstResponder else { return }
      trace("synchronize", bar)
      focusUpdate = Task { @MainActor [weak self, weak bar] in
        await Task.yield()
        guard let self, let bar, !Task.isCancelled else { return }
        trace("apply-focus", bar)
        if parent.focus {
          guard bar.window != nil else { return }
          bar.becomeFirstResponder()
        } else {
          bar.resignFirstResponder()
        }
      }
    }
    func cancelFocusUpdate() {
      focusUpdate?.cancel()
      focusUpdate = nil
    }
    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
      synchronizeInput(searchText)
    }
    func searchBarTextDidBeginEditing(_ searchBar: UISearchBar) {
      trace("begin-editing", searchBar)
      if !parent.focus { parent.focus = true }
    }
    func searchBarTextDidEndEditing(_ searchBar: UISearchBar) {
      trace("end-editing", searchBar)
      if parent.focus { parent.focus = false }
    }
    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
      trace("submit", searchBar)
      synchronizeInput(searchBar.searchTextField.text ?? "")
      parent.focus = false
      searchBar.resignFirstResponder()
      parent.onSubmit()
    }
    private func synchronizeInput(_ text: String) {
      synchronizedText = text
      if parent.text != text { parent.text = text }
    }
    private func trace(_ event: String, _ bar: UISearchBar) {
      #if DEBUG
      guard ProcessInfo.processInfo.arguments.contains("--ui-test-search-input-log") else { return }
      var value = "\(Date().timeIntervalSince1970) \(ObjectIdentifier(bar)) \(event) wanted=\(parent.focus) responder=\(bar.searchTextField.isFirstResponder) attached=\(bar.window != nil)\n"
      if event == "end-editing" { value += Thread.callStackSymbols.prefix(35).joined(separator: "\n") + "\n" }
      let url = FileManager.default.temporaryDirectory.appendingPathComponent("native-search-focus-audit.log")
      if !FileManager.default.fileExists(atPath: url.path) { try? Data(value.utf8).write(to: url); return }
      guard let file = try? FileHandle(forWritingTo: url) else { return }
      defer { try? file.close() }
      _ = try? file.seekToEnd()
      try? file.write(contentsOf: Data(value.utf8))
      #endif
    }
  }
}

private final class AttachedSearchBar: UISearchBar {
  var onAttach: (() -> Void)?
  override func didMoveToWindow() {
    super.didMoveToWindow()
    if window != nil { onAttach?() }
  }
}
