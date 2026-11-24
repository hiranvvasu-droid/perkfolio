import CoreLocation
import MapKit
import SwiftUI

struct Restaurant: Identifiable, Equatable {
    let item: MKMapItem
    let meters: CLLocationDistance
    var id: String {
        "\(name)-\(item.placemark.coordinate.latitude)-\(item.placemark.coordinate.longitude)"
    }
    var name: String { item.name ?? "Restaurant" }
    var address: String {
        [item.placemark.thoroughfare, item.placemark.locality]
            .compactMap { $0 }.joined(separator: ", ")
    }
    var category: SpendCategory? {
        guard let country = item.placemark.isoCountryCode else { return nil }
        return country == "US" ? .dining : .diningAbroad
    }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id && lhs.meters == rhs.meters }
}

enum RestaurantMatch {
    static func isLikely(nearest: Double, next: Double?, accuracy: Double) -> Bool {
        guard (0...65).contains(accuracy), nearest <= min(70, max(30, accuracy + 15)) else { return false }
        return next.map { $0 - nearest >= max(20, accuracy) } ?? true
    }
}

@MainActor
final class NearbyRestaurants: NSObject, ObservableObject, @preconcurrency CLLocationManagerDelegate {
    @Published private(set) var restaurants: [Restaurant] = []
    @Published private(set) var match: Restaurant?
    @Published private(set) var isSearching = false
    @Published private(set) var message: String?

    private let manager = CLLocationManager()
    private var isActive = false
    private var request: MKLocalSearch?
    private var task: Task<Void, Never>?
    private var previousFix: CLLocation?
    private var latestFix: CLLocation?
    private var lastSearch = Date.distantPast

    override init() {
        super.init()
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        manager.distanceFilter = 25
        manager.delegate = self
    }

    func start() {
        guard !isActive else { return }
        isActive = true
        updateAuthorization()
    }

    func stop() {
        guard isActive else { return }
        isActive = false
        manager.stopUpdatingLocation()
        request?.cancel()
        task?.cancel()
        request = nil
        task = nil
        latestFix = nil
        previousFix = nil
        lastSearch = .distantPast
        restaurants = []
        match = nil
        isSearching = false
        message = nil
    }

    func refresh() {
        stop()
        start()
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if isActive { updateAuthorization() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard isActive, let fix = locations.last, fix.horizontalAccuracy >= 0,
              abs(fix.timestamp.timeIntervalSinceNow) < 60 else { return }
        if let previous = latestFix, previous.distance(from: fix) < 25,
           previous.horizontalAccuracy < fix.horizontalAccuracy,
           abs(previous.timestamp.timeIntervalSinceNow) < 20 { return }
        latestFix = fix
        if !restaurants.isEmpty { applyMatches(restaurants.map(\.item), at: fix) }
        let moved = previousFix.map { $0.distance(from: fix) >= 65 } ?? true
        let improved = previousFix.map { $0.horizontalAccuracy > 65 && fix.horizontalAccuracy <= 65 } ?? false
        guard task == nil, moved || improved || !isSearching,
              Date().timeIntervalSince(lastSearch) >= 15 else { return }
        search(near: fix)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard isActive else { return }
        if (error as? CLError)?.code == .locationUnknown && latestFix != nil { return }
        isSearching = false
        message = "Couldn’t get your location. Try again or choose a category."
    }

    private func updateAuthorization() {
        switch manager.authorizationStatus {
        case .notDetermined:
            isSearching = true
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            message = nil
            isSearching = restaurants.isEmpty
            manager.startUpdatingLocation()
        case .restricted, .denied:
            manager.stopUpdatingLocation()
            isSearching = false
            match = nil
            restaurants = []
            message = "Location access is off. You can enable it in Settings or choose a category."
        @unknown default:
            isSearching = false
            message = "Location is unavailable. Choose a category to compare cards."
        }
    }

    private func search(near fix: CLLocation) {
        lastSearch = Date()
        previousFix = fix
        isSearching = true
        message = nil
        let points = MKLocalPointsOfInterestRequest(center: fix.coordinate, radius: 650)
        points.pointOfInterestFilter = MKPointOfInterestFilter(including: [.restaurant, .cafe])
        let search = MKLocalSearch(request: points)
        request = search
        task = Task { [weak self] in
            do {
                let response = try await search.start()
                guard let self, !Task.isCancelled, self.isActive else { return }
                self.applyMatches(response.mapItems, at: self.latestFix ?? fix)
                if self.restaurants.isEmpty {
                    self.message = "No restaurants detected nearby. You can still choose a category."
                }
            } catch {
                guard let self, !Task.isCancelled, self.isActive else { return }
                self.message = "Apple Maps couldn’t refresh nearby restaurants. Try again or choose a category."
            }
            guard let self, !Task.isCancelled else { return }
            self.isSearching = false
            self.request = nil
            self.task = nil
        }
    }

    private func applyMatches(_ items: [MKMapItem], at fix: CLLocation) {
        var seen = Set<String>()
        restaurants = items.compactMap { item in
            guard let location = item.placemark.location else { return nil }
            return Restaurant(item: item, meters: location.distance(from: fix))
        }.sorted { $0.meters < $1.meters }
            .filter { seen.insert($0.id).inserted }
        let closest = restaurants.first
        let second = restaurants.dropFirst().first
        match = closest.flatMap { candidate in
            guard candidate.category != nil,
                  RestaurantMatch.isLikely(nearest: candidate.meters, next: second?.meters,
                                           accuracy: fix.horizontalAccuracy) else { return nil }
            return candidate
        }
    }
}
