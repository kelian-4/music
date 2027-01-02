import CoreLocation
import UIKit

@MainActor
final class BackgroundKeepAlive: NSObject, CLLocationManagerDelegate {
  static let key = "backgroundKeepAlive"
  private static var enabled: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
  private var manager: CLLocationManager?
  private var running = false
  private var asked = false

  func update(needed: Bool) {
    guard needed, Self.enabled else {
      stop()
      if needed { report("setting is off") }
      if !Self.enabled { asked = false }
      return
    }
    guard !running, UIApplication.shared.applicationState == .active else { return }
    let manager = self.manager ?? makeManager()
    switch manager.authorizationStatus {
    case .notDetermined:
      if !asked {
        asked = true
        manager.requestWhenInUseAuthorization()
      }
    case .authorizedWhenInUse, .authorizedAlways:
      manager.allowsBackgroundLocationUpdates = true
      manager.startUpdatingLocation()
      running = true
      report("running")
    default:
      report("location denied")
    }
  }

  private var reported = ""

  private func report(_ text: String) {
    guard text != reported else { return }
    reported = text
    CrashDiagnostics.shared.note("live activity keep alive: " + text)
  }

  private func makeManager() -> CLLocationManager {
    let manager = CLLocationManager()
    manager.delegate = self
    manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    manager.showsBackgroundLocationIndicator = true
    manager.distanceFilter = kCLDistanceFilterNone
    manager.pausesLocationUpdatesAutomatically = false
    manager.activityType = .other
    self.manager = manager
    return manager
  }

  private func stop() {
    guard running else { return }
    running = false
    report("stopped")
    manager?.stopUpdatingLocation()
    manager?.allowsBackgroundLocationUpdates = false
  }

  nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {}

  nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {}
}
