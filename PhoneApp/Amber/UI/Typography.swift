import SwiftUI

struct ExplicitBadge: View {
  var body: some View {
    Image(systemName: "e.square.fill").font(.system(size: 13))
      .foregroundStyle(.secondary)
      .fixedSize()
      .accessibilityLabel("Explicit")
  }
}

enum LyricTypography {
  static func font(size: CGFloat) -> UIFont {
    .systemFont(ofSize: size, weight: size == 16 ? .semibold : .bold)
  }
  static func tracking(size: CGFloat) -> CGFloat { size == 16 ? -0.2 : 0 }
}

extension Font {

  static func amber(size: CGFloat, weight: Font.Weight = .regular) -> Font {
    .system(size: size, weight: weight == .black ? .heavy : weight)
  }
}
