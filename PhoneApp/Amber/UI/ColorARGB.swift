import SwiftUI

extension Color {
  init(argb: Int32) {
    let bits = UInt32(bitPattern: argb)
    self.init(
      .sRGB, red: Double((bits >> 16) & 255) / 255,
      green: Double((bits >> 8) & 255) / 255, blue: Double(bits & 255) / 255, opacity: 1)
  }
}
