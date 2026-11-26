import CoreLocation
import Foundation
import UserNotifications

enum PerkNotifications {
    enum Failure: LocalizedError {
        case denied, unavailable
        var errorDescription: String? {
            switch self {
            case .denied: "Notifications are off. You can allow them in Settings."
            case .unavailable: "This reminder is unavailable on this device."
            }
        }
    }

    private static func permission() async throws {
        guard try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) else {
            throw Failure.denied
        }
    }

    static func cancel(_ id: String) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
    }

    static func deadline(_ date: Date, daysBefore: Int, id: String, title: String, body: String) async throws {
        let calendar = Calendar.current
        guard let day = calendar.date(byAdding: .day, value: -daysBefore, to: date),
              let delivery = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day),
              delivery > .now else { throw Failure.unavailable }
        try await permission()
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let when = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: delivery)
        let trigger = UNCalendarNotificationTrigger(dateMatching: when, repeats: false)
        try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    static func arrival(_ reminder: ArrivalReminder, at coordinate: CLLocationCoordinate2D, card: String) async throws {
        #if os(iOS)
        guard CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else { throw Failure.unavailable }
        try await permission()
        let content = UNMutableNotificationContent()
        content.title = "Near \(reminder.name)"
        content.body = "\(card) was the rewards pick when you set this reminder. Open Perkfolio to check current rewards and offers."
        content.sound = .default
        let region = CLCircularRegion(center: coordinate, radius: 120, identifier: reminder.id.uuidString)
        region.notifyOnEntry = true
        region.notifyOnExit = false
        let trigger = UNLocationNotificationTrigger(region: region, repeats: true)
        try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: reminder.id.uuidString,
                                                                                content: content, trigger: trigger))
        #else
        throw Failure.unavailable
        #endif
    }
}
