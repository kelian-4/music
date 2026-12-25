import CoreLocation
import UIKit

@MainActor
final class BackgroundKeepAlive: NSObject, CLLocationManagerDelegate {
  static let key = "backgroundKeepAlive"
  private var manager: CLLocationManager?
  private var running = false
  private var asked = false

  func update(needed: Bool) {
    guard needed, UserDefaults.standard.bool(forKey: Self.key) else {
      stop()
      if !UserDefaults.standard.bool(forKey: Self.key) { asked = false }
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
    default:
      break
    }
  }

  private func makeManager() -> CLLocationManager {
    let manager = CLLocationManager()
    manager.delegate = self
    manager.desiredAccuracy = kCLLocationAccuracyThreeKilometers
    manager.distanceFilter = kCLDistanceFilterNone
    manager.pausesLocationUpdatesAutomatically = false
    manager.activityType = .other
    self.manager = manager
    return manager
  }

  private func stop() {
    guard running else { return }
    running = false
    manager?.stopUpdatingLocation()
    manager?.allowsBackgroundLocationUpdates = false
  }

  nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {}

  nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {}
}
