import Foundation
import UIKit

public struct SGBadge: Codable, Equatable {
    public let id: Int64
    public let text: String
    public let color: String?

    public init(id: Int64, text: String, color: String?) {
        self.id = id
        self.text = text
        self.color = color
    }

    public var colorValue: UIColor {
        let value = (self.color ?? "#34C759").trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        var raw: UInt64 = 0
        guard Scanner(string: value).scanHexInt64(&raw) else {
            return UIColor(red: 52.0 / 255.0, green: 199.0 / 255.0, blue: 89.0 / 255.0, alpha: 1.0)
        }
        if value.count == 8 {
            return UIColor(
                red: CGFloat((raw >> 16) & 0xFF) / 255.0,
                green: CGFloat((raw >> 8) & 0xFF) / 255.0,
                blue: CGFloat(raw & 0xFF) / 255.0,
                alpha: CGFloat((raw >> 24) & 0xFF) / 255.0
            )
        }
        return UIColor(
            red: CGFloat((raw >> 16) & 0xFF) / 255.0,
            green: CGFloat((raw >> 8) & 0xFF) / 255.0,
            blue: CGFloat(raw & 0xFF) / 255.0,
            alpha: 1.0
        )
    }

    public var foregroundColor: UIColor {
        var red: CGFloat = 0.0
        var green: CGFloat = 0.0
        var blue: CGFloat = 0.0
        var alpha: CGFloat = 0.0
        guard self.colorValue.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else {
            return .white
        }
        let luminance = 0.299 * red + 0.587 * green + 0.114 * blue
        return luminance > 0.62 ? .black : .white
    }
}

private struct SGBadgePayload: Codable {
    let badges: [SGBadge]
}

/// A small shared badge registry. The public list is fetched from the repository
/// (`branding/badges.json`), so every tearsgram client sees the same entries.
/// Local entries are an override for testing and are visible only on this device.
public final class SGCustomBadges {
    public static let shared = SGCustomBadges()
    public static let changed = Notification.Name("tearsgram.CustomBadgesChanged")

    private static let localKey = "sg.mod.customBadges.local"
    private static let remoteKey = "sg.mod.customBadges.remote"
    private static let syncKey = "sg.mod.customBadges.lastSync"
    private static let remoteURL = "https://raw.githubusercontent.com/kaiselfish/tearsgram/master/branding/badges.json"
    private static let syncInterval: TimeInterval = 10.0 * 60.0

    private static let lock = NSLock()
    private static var isSyncing = false

    private init() {
    }

    public var localBadges: [SGBadge] {
        guard let data = UserDefaults.standard.data(forKey: Self.localKey),
              let payload = try? JSONDecoder().decode(SGBadgePayload.self, from: data) else {
            return []
        }
        return payload.badges
    }

    public var remoteBadges: [SGBadge] {
        guard let data = UserDefaults.standard.data(forKey: Self.remoteKey),
              let payload = try? JSONDecoder().decode(SGBadgePayload.self, from: data) else {
            return []
        }
        return payload.badges
    }

    public var allBadges: [SGBadge] {
        var result: [Int64: SGBadge] = [:]
        for badge in self.remoteBadges {
            result[badge.id] = badge
        }
        for badge in self.localBadges {
            result[badge.id] = badge
        }
        return result.values.sorted { lhs, rhs in
            if lhs.text != rhs.text {
                return lhs.text < rhs.text
            }
            return lhs.id < rhs.id
        }
    }

    public func badge(for id: Int64) -> SGBadge? {
        if let local = self.localBadges.first(where: { $0.id == id }) {
            return local
        }
        return self.remoteBadges.first(where: { $0.id == id })
    }

    public func isLocal(id: Int64) -> Bool {
        return self.localBadges.contains(where: { $0.id == id })
    }

    public func setLocal(_ badge: SGBadge) {
        var badges = self.localBadges.filter { $0.id != badge.id }
        badges.append(badge)
        self.saveLocal(badges)
    }

    public func removeLocal(id: Int64) {
        self.saveLocal(self.localBadges.filter { $0.id != id })
    }

    public func exportJSON() -> String {
        let payload = SGBadgePayload(badges: self.allBadges)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(payload), let text = String(data: data, encoding: .utf8) else {
            return "{\n  \"badges\": []\n}"
        }
        return text
    }

    public func syncIfNeeded(force: Bool = false, completion: ((Bool) -> Void)? = nil) {
        let now = Date().timeIntervalSince1970
        if !force {
            let lastSync = UserDefaults.standard.double(forKey: Self.syncKey)
            if lastSync > 0.0 && now - lastSync < Self.syncInterval {
                completion?(true)
                return
            }
        }

        Self.lock.lock()
        if Self.isSyncing {
            Self.lock.unlock()
            completion?(false)
            return
        }
        Self.isSyncing = true
        Self.lock.unlock()

        guard let url = URL(string: Self.remoteURL) else {
            Self.finishSync(success: false, data: nil, completion: completion)
            return
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15.0)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        URLSession.shared.dataTask(with: request) { data, response, error in
            guard error == nil,
                  let httpResponse = response as? HTTPURLResponse,
                  (200 ... 299).contains(httpResponse.statusCode),
                  let data,
                  let payload = try? JSONDecoder().decode(SGBadgePayload.self, from: data) else {
                Self.finishSync(success: false, data: nil, completion: completion)
                return
            }
            let encoded = (try? JSONEncoder().encode(payload)) ?? data
            Self.finishSync(success: true, data: encoded, completion: completion)
        }.resume()
    }

    private static func finishSync(success: Bool, data: Data?, completion: ((Bool) -> Void)?) {
        Self.lock.lock()
        Self.isSyncing = false
        Self.lock.unlock()

        if success, let data {
            UserDefaults.standard.set(data, forKey: Self.remoteKey)
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: Self.syncKey)
            NotificationCenter.default.post(name: Self.changed, object: nil)
        }
        completion?(success)
    }

    private func saveLocal(_ badges: [SGBadge]) {
        let payload = SGBadgePayload(badges: badges)
        if let data = try? JSONEncoder().encode(payload) {
            UserDefaults.standard.set(data, forKey: Self.localKey)
        }
        NotificationCenter.default.post(name: Self.changed, object: nil)
    }
}
