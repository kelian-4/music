import SwiftUI
import UIKit

private struct AppIconChoice: Identifiable {
  let id: String
  let title: String
  var asset: String? { id == "Default" ? nil : "Icon" + id }

  static let all: [AppIconChoice] = [
    .init(id: "Default", title: "Automatic"),
    .init(id: "Red", title: "Red"),
    .init(id: "Dark", title: "Dark"),
    .init(id: "Clear", title: "Clear Glass"),
    .init(id: "ClearDark", title: "Clear Glass Dark"),
    .init(id: "Mono", title: "Monochrome"),
    .init(id: "NeonCyan", title: "Neon Cyan"),
    .init(id: "NeonSilver", title: "Neon Silver"),
    .init(id: "NeonViolet", title: "Neon Violet"),
  ]
}

struct AppIconPicker: View {
  @State private var current = UIApplication.shared.alternateIconName
  @State private var failure: String?

  var body: some View {
    Section {
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 12)], spacing: 14) {
        ForEach(AppIconChoice.all) { choice in
          Button { select(choice) } label: {
            VStack(spacing: 6) {
              Image("IconPreview" + choice.id)
                .resizable()
                .frame(width: 60, height: 60)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay {
                  RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.accentColor, lineWidth: current == choice.asset ? 3 : 0)
                }
              Text(LocalizedStringKey(choice.title))
                .font(.caption2)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
          }
          .buttonStyle(.plain)
          .accessibilityAddTraits(current == choice.asset ? .isSelected : [])
        }
      }
      .padding(.vertical, 6)
    } header: {
      Text("App Icon")
    } footer: {
      if let failure { Text(verbatim: failure) }
    }
  }

  private func select(_ choice: AppIconChoice) {
    guard current != choice.asset else { return }
    Task { @MainActor in
      do {
        try await UIApplication.shared.setAlternateIconName(choice.asset)
        current = choice.asset
        failure = nil
      } catch {
        failure = error.localizedDescription
      }
    }
  }
}
