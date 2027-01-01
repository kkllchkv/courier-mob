import CoreLocation
import Observation

/// Where the courier is. Works only while an open order is on the screen, nothing is saved or sent.
@MainActor
@Observable
final class LocationModel: NSObject {
    enum State: Equatable {
        case notAsked, denied, searching, failed
        case found(Position)
    }

    struct Position: Equatable, Sendable {
        let latitude: Double
        let longitude: Double
        /// False when the courier has turned Precise Location off.
        let isPrecise: Bool
    }

    private(set) var state = State.notAsked

    private let manager = CLLocationManager()
    /// Screens that need the position. Two for a moment when one order replaces another.
    private var watchers = 0

    override init() {
        super.init()
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        manager.distanceFilter = 10
        manager.delegate = self
        refresh()
    }

    func requestAccess() { manager.requestWhenInUseAuthorization() }

    /// Follows the position until the task is cancelled.
    func watch() async {
        watchers += 1
        refresh()
        while !Task.isCancelled { try? await Task.sleep(for: .seconds(3600)) }
        watchers -= 1
        refresh()
    }

    private func refresh() {
        switch manager.authorizationStatus {
        case .notDetermined:
            state = .notAsked
        case .authorizedWhenInUse, .authorizedAlways:
            if watchers > 0 {
                if case .found = state {} else { state = .searching }
                manager.startUpdatingLocation()
            } else {
                // An old position must not be shown for the next order.
                state = .searching
                manager.stopUpdatingLocation()
            }
        default:
            state = .denied
            manager.stopUpdatingLocation()
        }
    }

    private func moved(to coordinate: CLLocationCoordinate2D) {
        guard watchers > 0 else { return }
        state = .found(Position(
            latitude: coordinate.latitude, longitude: coordinate.longitude,
            isPrecise: manager.accuracyAuthorization == .fullAccuracy
        ))
    }

    private func failed() {
        // The system keeps trying, and a known position is better than an error.
        if state == .searching { state = .failed }
    }
}

/// The system calls these on the main thread, where the manager was created.
extension LocationModel: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated { refresh() }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last, last.horizontalAccuracy >= 0 else { return }
        let coordinate = last.coordinate
        MainActor.assumeIsolated { moved(to: coordinate) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        MainActor.assumeIsolated { failed() }
    }
}
