import Photos
import UserNotifications

/// Erinnert morgens an Tage, an denen es in früheren Jahren Fotos gab. Alles lokal geplant.
enum Reminders {
    static func allow() async -> Bool { (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false }

    /// Zählt je Kalendertag, wie viele Bilder es aus früheren Jahren gibt.
    static func plan(_ dates: [Date], now: Date = .now, days: Int = 21) -> [(day: Date, count: Int, years: Int)] {
        let c = Calendar.current, thisYear = c.component(.year, from: now)
        var by: [Int: (Int, Int)] = [:]
        for d in dates {
            let p = c.dateComponents([.year, .month, .day], from: d)
            guard p.year! < thisYear else { continue }
            let k = p.month! * 100 + p.day!, old = by[k] ?? (0, 9999)
            by[k] = (old.0 + 1, min(old.1, p.year!))
        }
        return (1...days).compactMap { n in
            guard let day = c.date(byAdding: .day, value: n, to: c.startOfDay(for: now)) else { return nil }
            let p = c.dateComponents([.year, .month, .day], from: day)
            guard let hit = by[p.month! * 100 + p.day!], hit.0 >= 3 else { return nil }
            return (day, hit.0, p.year! - hit.1)
        }
    }

    static func schedule(_ on: Bool, allows: @MainActor (PHAsset) -> Bool = { AppModel.shared.allows($0) }) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: (1...31).map { "tag-\($0)" })
        guard on else { return }
        let all = await PhotoLibrary.everything()
        let dates = await MainActor.run { all.filter(allows).compactMap(\.creationDate) }
        for p in plan(dates) {
            let content = UNMutableNotificationContent()
            content.title = "An diesem Tag"
            content.body = "\(p.count) Bilder aus früheren Jahren warten auf dich, die ältesten von vor \(p.years == 1 ? "einem Jahr" : "\(p.years) Jahren")."
            content.sound = .default
            var when = Calendar.current.dateComponents([.year, .month, .day], from: p.day); when.hour = 9; when.minute = 30
            try? await center.add(UNNotificationRequest(identifier: "tag-\(when.day!)", content: content, trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
        }
    }
}
