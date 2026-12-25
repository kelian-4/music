import UIKit

@MainActor
final class PerformanceTuner: NSObject {
  static let shared = PerformanceTuner()
  static let rates = [60, 90, 120]
  private var link: CADisplayLink?

  func applyStored() {
    let defaults = UserDefaults.standard
    link?.invalidate()
    link = nil
    guard defaults.bool(forKey: "high_performance_mode") else { return }
    let stored = defaults.integer(forKey: "performance_refresh_rate")
    let rate = Float(stored == 0 ? 120 : min(max(stored, 30), 120))
    let created = CADisplayLink(target: self, selector: #selector(tick))
    created.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: rate, preferred: rate)
    created.add(to: .main, forMode: .common)
    link = created
  }

  @objc private func tick() {}
}
