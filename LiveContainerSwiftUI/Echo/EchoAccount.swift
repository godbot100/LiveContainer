//
//  EchoAccount.swift
//  Echo Launcher
//
//  The same sign-in and server calls the PC launcher makes: Discord sign-in through the Echo
//  backend (verifier and challenge, then /launcher/oauth/exchange), and every later call carrying
//  "Authorization: bearer eg1~<token>". The token is kept in the keychain.
//

import SwiftUI
import AuthenticationServices
import CryptoKit
import Security

enum EchoAPI {
    static let defaultBackend = "https://api.echofn.org"
    static let manifestPath = "/launcher/ios/manifest"

    /// The backend is the server the manifest address points at, so there is one server setting.
    static func backend(forManifest address: String) -> String {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parts = URLComponents(string: trimmed), parts.scheme?.lowercased() == "https", let host = parts.host, !host.isEmpty else {
            return defaultBackend
        }
        if let port = parts.port {
            return "https://\(host):\(port)"
        }
        return "https://\(host)"
    }

    static var backend: String {
        backend(forManifest: UserDefaults.standard.string(forKey: EchoStore.manifestKey) ?? "")
    }

    static var userAgent: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
        return "EchoLauncher/\(version) (iOS; +https://echofn.org)"
    }

    static func request(_ url: URL, method: String = "GET", token: String? = nil, json: [String: Any]? = nil) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        if let token {
            request.setValue("bearer eg1~\(token)", forHTTPHeaderField: "Authorization")
        }
        if let json {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: json)
        }
        return request
    }

    /// Sends a request and returns the HTTP status with the decoded JSON body (nil when the body is not JSON).
    static func send(_ path: String, method: String = "GET", token: String? = nil, json: [String: Any]? = nil) async throws -> (status: Int, body: Any?, text: String) {
        guard let url = URL(string: backend + path) else { throw EchoError.message("The server address is not valid") }
        let (data, response) = try await URLSession.shared.data(for: request(url, method: method, token: token, json: json))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let body = try? JSONSerialization.jsonObject(with: data)
        let text = String(data: data.prefix(200), encoding: .utf8) ?? ""
        return (status, body, text)
    }
}

enum EchoKeychain {
    private static let service = "com.godbot100.echolauncher.session"
    private static let account = "launcher-token"

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    static func read() -> String? {
        var lookup = query
        lookup[kSecReturnData as String] = true
        lookup[kSecMatchLimit as String] = kSecMatchLimitOne
        var found: CFTypeRef?
        guard SecItemCopyMatching(lookup as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func write(_ token: String?) {
        SecItemDelete(query as CFDictionary)
        guard let token, let data = token.data(using: .utf8) else { return }
        var item = query
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }
}

struct EchoNewsItem: Identifiable {
    var id: String
    var title: String
    var body: String
    var image: URL?
    var pinned: Bool
    var date: String
}

struct EchoServerRow: Identifiable {
    var id: String
    var playlist: String
    var region: String
    var status: String
    var players: Int
    var bots: Int
    var alive: Int?
    var image: URL?
    var startedAt: Date?
    var idle: Bool
}

struct EchoFriend: Identifiable {
    var id: String
    var name: String
    var status: String
    var skin: URL?
    var online: Bool { status != "offline" }
}

struct EchoLockerSection: Identifiable {
    var id: String
    var label: String
    var items: [EchoShopItem]
}

struct EchoStat: Identifiable {
    var id: String
    var label: String
    var value: String
}

/// One stats period of a profile ("Season 3", "All time"): the backend's raw counters, keyed `br_<stat>_pc_m0_<mode code>`.
struct EchoStatPeriod: Identifiable {
    var id: String
    var label: String
    var counters: [String: Double]
}

/// The mode filter of the stats page, the same four as the PC launcher (renderer/tab-profile.js PROFILE_MODES).
struct EchoStatMode {
    var label: String
    var codes: [String]

    static let all = [
        EchoStatMode(label: "All", codes: ["p2", "p10", "p9"]),
        EchoStatMode(label: "Solo", codes: ["p2"]),
        EchoStatMode(label: "Duos", codes: ["p10"]),
        EchoStatMode(label: "Squads", codes: ["p9"]),
    ]
}

struct EchoProfile {
    var accountId: String
    var username: String
    var skin: URL?
    var accountLevel: Int?
    var level: Int?
    var tier: Int?
    var friendCount: Int
    var relationship: String
    var periods: [EchoStatPeriod]
    var currentPeriod: Int
    var locker: [EchoLockerSection]

    static func number(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        return formatter.string(from: NSNumber(value: value)) ?? String(Int(value))
    }

    private static func sum(_ counters: [String: Double], _ stat: String, _ codes: [String]) -> Double {
        codes.reduce(0) { $0 + (counters["br_\(stat)_pc_m0_\($1)"] ?? 0) }
    }

    /// Matches of a period across every mode, for the summary row.
    static func matches(_ counters: [String: Double]) -> Double {
        sum(counters, "matchesplayed", EchoStatMode.all[0].codes)
    }

    /// The six tiles of one mode, worked out as the PC launcher does (_profileModeCells).
    static func tiles(_ counters: [String: Double], mode: EchoStatMode) -> [EchoStat] {
        let matches = sum(counters, "matchesplayed", mode.codes)
        let wins = sum(counters, "placetop1", mode.codes)
        let kills = sum(counters, "kills", mode.codes)
        let minutes = sum(counters, "minutesplayed", mode.codes)
        let deaths = max(matches - wins, 0)
        return [
            EchoStat(id: "wins", label: "Wins", value: number(wins)),
            EchoStat(id: "winrate", label: "Win %", value: matches > 0 ? String(format: "%.1f%%", wins / matches * 100) : "0%"),
            EchoStat(id: "kills", label: "Kills", value: number(kills)),
            EchoStat(id: "kd", label: "K/D", value: deaths > 0 ? String(format: "%.2f", kills / deaths) : number(kills)),
            EchoStat(id: "matches", label: "Matches", value: number(matches)),
            EchoStat(id: "time", label: "Time played", value: number((minutes / 60).rounded()) + "h"),
        ]
    }
}

/// Something the Echo store sells for real money: a supporter pack, a starter pack or a V-Bucks offer.
/// Payment happens in the browser, on the server's own purchase page.
struct EchoStorePack: Identifiable {
    var id: String
    var offerId: String
    var title: String
    var detail: String
    var image: URL?
    var priceCents: Int
    var currency: String
    var monthly: Bool
    var canBeOwned: Bool
    var repeatable: Bool
    var detailOwned: String
    var colorA: String
    var colorB: String

    var price: String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currency.uppercased()
        formatter.locale = Locale(identifier: "en_GB")
        let text = formatter.string(from: NSNumber(value: Double(priceCents) / 100)) ?? "\(Double(priceCents) / 100) \(currency.uppercased())"
        return monthly ? text + "/mo" : text
    }

    /// What the pack gives, one line each. The server sends them joined with "+".
    func perks(owned: Bool) -> [String] {
        let parts = (owned && !detailOwned.isEmpty ? detailOwned : detail).split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return parts.isEmpty ? ["See the payment page for details"] : parts
    }
}

struct EchoShopItem: Identifiable {
    var id: String
    var name: String
    var rarity: String
    var price: Int?
    var icon: URL?
}

@MainActor
private final class EchoSignInAnchor: NSObject, ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.flatMap { $0.windows }.first { $0.isKeyWindow } ?? ASPresentationAnchor()
    }
}

@MainActor
final class EchoAccount: ObservableObject {
    private static let usernameKey = "EchoAccountUsername"
    private static let avatarKey = "EchoAccountAvatar"
    private static let accountIdKey = "EchoAccountId"

    @Published private(set) var signedIn = false
    @Published private(set) var username = UserDefaults.standard.string(forKey: EchoAccount.usernameKey) ?? ""
    @Published private(set) var avatar = UserDefaults.standard.string(forKey: EchoAccount.avatarKey) ?? ""
    @Published private(set) var accountId = UserDefaults.standard.string(forKey: EchoAccount.accountIdKey) ?? ""
    @Published private(set) var busy = false
    @Published var status = ""
    @Published private(set) var banNotice = ""

    @Published private(set) var vbucks: Int?
    @Published private(set) var gameEmail = ""
    @Published private(set) var gamePassword = ""
    @Published private(set) var news: [EchoNewsItem] = []
    @Published private(set) var servers: [EchoServerRow] = []
    @Published private(set) var playersInMatch = 0
    @Published private(set) var playersInQueue = 0
    @Published private(set) var shopFeatured: [EchoShopItem] = []
    @Published private(set) var storePacks: [EchoStorePack] = []
    @Published private(set) var storeStarter: [EchoStorePack] = []
    @Published private(set) var storeVbucks: [EchoStorePack] = []
    @Published private(set) var storeOwned: Set<String> = []
    @Published private(set) var storeCheckout = false
    @Published private(set) var shopDaily: [EchoShopItem] = []
    @Published private(set) var friends: [EchoFriend] = []
    @Published private(set) var ownProfile: EchoProfile?

    private var token: String?
    private var webSession: ASWebAuthenticationSession?
    private let anchor = EchoSignInAnchor()

    init() {
        token = EchoKeychain.read()
        signedIn = token != nil
    }

    // MARK: sign-in

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func newVerifier() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            throw EchoError.message("could not generate a sign-in verifier")
        }
        return base64URL(Data(bytes))
    }

    func signIn() async {
        guard !busy else { return }
        busy = true
        status = "Opening Discord sign-in…"
        banNotice = ""
        defer { busy = false }
        do {
            let verifier = try EchoAccount.newVerifier()
            let challenge = EchoAccount.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
            guard let loginURL = URL(string: "\(EchoAPI.backend)/launcher/oauth/login?challenge=\(challenge)") else { throw EchoError.message("The server address is not valid") }
            let callback = try await openSignIn(loginURL)
            let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let code = items.first { $0.name == "code" }?.value ?? ""
            let state = items.first { $0.name == "state" }?.value ?? ""
            guard !code.isEmpty, !state.isEmpty else { throw EchoError.message("the sign-in page returned no code") }

            status = "Signing in…"
            let reply = try await EchoAPI.send("/launcher/oauth/exchange", method: "POST", json: ["code": code, "state": state, "verifier": verifier])
            let fields = reply.body as? [String: Any] ?? [:]
            if (fields["error"] as? String) == "banned" {
                banNotice = EchoAccount.banText(fields)
                status = ""
                return
            }
            guard reply.status == 200, let newToken = fields["token"] as? String, !newToken.isEmpty else {
                throw EchoError.message(EchoAccount.failureText(reply.status, fields, reply.text))
            }
            token = newToken
            EchoKeychain.write(newToken)
            remember(username: fields["username"] as? String ?? "", avatar: fields["avatar"] as? String ?? "", accountId: fields["accountId"] as? String ?? "")
            signedIn = true
            status = ""
            await refreshAll()
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            status = ""
        } catch {
            status = "Sign-in failed: \(error.localizedDescription)"
        }
    }

    private func openSignIn(_ url: URL) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: "echo") { callback, error in
                if let callback {
                    continuation.resume(returning: callback)
                } else {
                    continuation.resume(throwing: error ?? EchoError.message("the sign-in page closed"))
                }
            }
            session.presentationContextProvider = anchor
            session.prefersEphemeralWebBrowserSession = false
            webSession = session
            if !session.start() {
                continuation.resume(throwing: EchoError.message("the sign-in page could not open"))
            }
        }
    }

    func signOut() {
        token = nil
        EchoKeychain.write(nil)
        signedIn = false
        remember(username: "", avatar: "", accountId: "")
        vbucks = nil
        gameEmail = ""
        gamePassword = ""
        news = []
        servers = []
        shopFeatured = []
        storePacks = []
        storeStarter = []
        storeVbucks = []
        storeOwned = []
        storeCheckout = false
        shopDaily = []
        friends = []
        ownProfile = nil
    }

    private func remember(username: String, avatar: String, accountId: String) {
        self.username = username
        self.avatar = avatar
        self.accountId = accountId
        UserDefaults.standard.set(username, forKey: EchoAccount.usernameKey)
        UserDefaults.standard.set(avatar, forKey: EchoAccount.avatarKey)
        UserDefaults.standard.set(accountId, forKey: EchoAccount.accountIdKey)
    }

    private static func banText(_ fields: [String: Any]) -> String {
        let reason = fields["banReason"] as? String ?? ""
        let until = fields["expiresAt"] as? String ?? ""
        var text = "This account is banned"
        if !reason.isEmpty { text += ": \(reason)" }
        if !until.isEmpty { text += " (until \(until.prefix(10)))" }
        return text + "."
    }

    private static func failureText(_ status: Int, _ fields: [String: Any], _ text: String) -> String {
        if let message = fields["message"] as? String, !message.isEmpty { return message }
        if let message = fields["errorMessage"] as? String, !message.isEmpty { return message }
        if status == 403 { return "the server refused this launcher (HTTP 403)" }
        if text.hasPrefix("<") || text.isEmpty { return "HTTP \(status)" }
        return "HTTP \(status): \(text)"
    }

    // MARK: server data

    /// One signed-in GET. A 401 means the session ended, so the launcher signs out like the PC one does.
    private func get(_ path: String) async -> Any? {
        guard let token else { return nil }
        do {
            let reply = try await EchoAPI.send(path, token: token)
            if reply.status == 401 {
                signOut()
                status = "Your session ended. Sign in again."
                return nil
            }
            let fields = reply.body as? [String: Any] ?? [:]
            if reply.status == 403, (fields["error"] as? String) == "banned" || fields["banReason"] != nil {
                banNotice = EchoAccount.banText(fields)
                return nil
            }
            guard reply.status == 200 else {
                status = "\(path): \(EchoAccount.failureText(reply.status, fields, reply.text))"
                return nil
            }
            return reply.body
        } catch {
            status = "\(path): \(error.localizedDescription)"
            return nil
        }
    }

    func refreshAll() async {
        guard signedIn else { return }
        status = ""
        await refreshProfile()
        await refreshNews()
        await refreshServers()
        await refreshShop()
        await refreshStore()
        await refreshFriends()
        if !accountId.isEmpty {
            ownProfile = await profile(of: accountId)
        }
    }

    func refreshFriends() async {
        guard let rows = await get("/launcher/friends") as? [[String: Any]] else { return }
        friends = rows.compactMap { row in
            guard let id = EchoAccount.text(row["accountId"]) else { return nil }
            return EchoFriend(
                id: id,
                name: row["username"] as? String ?? id,
                status: row["status"] as? String ?? "offline",
                skin: EchoAccount.url(row["skinUrl"]))
        }
        .sorted { ($0.online ? 0 : 1, $0.name.lowercased()) < ($1.online ? 0 : 1, $1.name.lowercased()) }
    }

    func profile(of accountId: String) async -> EchoProfile? {
        guard accountId.range(of: "^[A-Za-z0-9_-]{1,64}$", options: .regularExpression) != nil,
              let fields = await get("/launcher/players/\(accountId)/profile") as? [String: Any] else { return nil }
        let levels = fields["levels"] as? [String: Any] ?? [:]
        let sections = fields["locker"] as? [[String: Any]] ?? []
        let periods = EchoAccount.statPeriods(fields)
        return EchoProfile(
            accountId: accountId,
            username: fields["username"] as? String ?? "",
            skin: EchoAccount.url(fields["skinUrl"]),
            accountLevel: EchoAccount.int(levels["accountLevel"]),
            level: EchoAccount.int(levels["level"]),
            tier: EchoAccount.int(levels["tier"]),
            friendCount: EchoAccount.int(fields["friendCount"]) ?? 0,
            relationship: fields["relationship"] as? String ?? "",
            periods: periods.list,
            currentPeriod: periods.current,
            locker: sections.enumerated().map { index, section in
                let label = section["label"] as? String ?? "Items"
                return EchoLockerSection(id: "\(index)-\(label)", label: label,
                                         items: EchoAccount.shopItems(section["items"] as? [[String: Any]] ?? [], prefix: "locker-\(index)"))
            })
    }

    /// The numbers of one stats object, by key.
    private static func counters(_ fields: Any?) -> [String: Double]? {
        guard let fields = fields as? [String: Any] else { return nil }
        var found: [String: Double] = [:]
        for (key, value) in fields {
            if let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() { found[key] = number.doubleValue }
        }
        return found
    }

    /// The profile's stats periods in the PC launcher's order: each listed season, then "All time". A profile that
    /// only carries the single `stats` object gets that as its one period. `current` is the season the backend names.
    private static func statPeriods(_ fields: [String: Any]) -> (list: [EchoStatPeriod], current: Int) {
        var list: [EchoStatPeriod] = []
        if let periods = fields["periods"] as? [String: Any] {
            for season in fields["seasons"] as? [Any] ?? [] {
                let id = (season as? String) ?? (season as? NSNumber)?.stringValue ?? ""
                if !id.isEmpty, let found = counters(periods[id]) { list.append(EchoStatPeriod(id: id, label: "Season \(id)", counters: found)) }
            }
            if let found = counters(periods["all"]) { list.append(EchoStatPeriod(id: "all", label: "All time", counters: found)) }
        }
        if list.isEmpty, let found = counters(fields["stats"]) { list.append(EchoStatPeriod(id: "stats", label: "", counters: found)) }
        let season = (fields["season"] as? String) ?? (fields["season"] as? NSNumber)?.stringValue ?? ""
        return (list, list.firstIndex { $0.id == season } ?? 0)
    }

    func refreshProfile() async {
        if let fields = await get("/launcher/vbucks") as? [String: Any] {
            vbucks = EchoAccount.int(fields["vbucks"])
        }
        if let fields = await get("/launcher/account/credentials") as? [String: Any] {
            gameEmail = fields["email"] as? String ?? ""
            gamePassword = fields["password"] as? String ?? ""
        }
    }

    func refreshNews() async {
        guard let rows = await get("/launcher/news") as? [[String: Any]] else { return }
        news = rows.enumerated().map { index, row in
            let title = row["title"] as? String ?? ""
            return EchoNewsItem(
                id: EchoAccount.text(row["id"] ?? row["_id"]) ?? "\(index)|\(title)",
                title: title,
                body: row["body"] as? String ?? "",
                image: EchoAccount.url(row["image"]),
                pinned: row["pinned"] as? Bool ?? false,
                date: String((row["date"] as? String ?? "").prefix(10)))
        }
    }

    func refreshServers() async {
        guard let fields = await get("/launcher/servers") as? [String: Any] else { return }
        let rows = fields["servers"] as? [[String: Any]] ?? []
        servers = rows.enumerated().map { index, row in
            EchoServerRow(
                id: EchoAccount.text(row["sessionId"]) ?? "\(index)",
                playlist: row["playlistName"] as? String ?? row["playlistId"] as? String ?? "Server",
                region: row["region"] as? String ?? "",
                status: row["status"] as? String ?? "",
                players: EchoAccount.int(row["playerCount"]) ?? 0,
                bots: EchoAccount.int(row["botCount"]) ?? 0,
                alive: EchoAccount.int(row["aliveCount"]),
                image: EchoAccount.url(row["playlistImage"]),
                startedAt: (row["startedAt"] as? String).flatMap { ISO8601DateFormatter.echo.date(from: $0) },
                idle: row["idle"] as? Bool ?? false)
        }
        let summary = fields["summary"] as? [String: Any] ?? [:]
        playersInMatch = EchoAccount.int(summary["playersInMatch"]) ?? 0
        playersInQueue = EchoAccount.int(summary["playersInQueue"]) ?? 0
    }

    func refreshShop() async {
        guard let fields = await get("/launcher/shop") as? [String: Any] else { return }
        let panels = fields["panels"] as? [[String: Any]] ?? []
        let featured = panels.flatMap { $0["items"] as? [[String: Any]] ?? [] }
        shopFeatured = EchoAccount.shopItems(featured, prefix: "featured")
        shopDaily = EchoAccount.shopItems(fields["daily"] as? [[String: Any]] ?? [], prefix: "daily")
    }

    /// The Echo store, as the PC launcher shows it: supporter packs, starter packs and V-Bucks offers.
    func refreshStore() async {
        if let fields = await get("/launcher/store/owned") as? [String: Any], let owned = fields["owned"] as? [String] {
            storeOwned = Set(owned.map { $0.uppercased() })
        }
        guard let fields = await get("/launcher/store/packs") as? [String: Any] else { return }
        let sorted = (fields["packs"] as? [[String: Any]] ?? []).sorted { (EchoAccount.int($0["sortPriority"]) ?? 0) < (EchoAccount.int($1["sortPriority"]) ?? 0) }
        storePacks = EchoAccount.storePacks(sorted, prefix: "pack")
        storeStarter = EchoAccount.storePacks(fields["starter"] as? [[String: Any]] ?? [], prefix: "starter")
        storeVbucks = EchoAccount.storePacks(fields["vbucks"] as? [[String: Any]] ?? [], prefix: "vbucks")
        storeCheckout = fields["checkout"] as? Bool ?? false
    }

    private static func storePacks(_ rows: [[String: Any]], prefix: String) -> [EchoStorePack] {
        rows.compactMap { row in
            guard let offerId = row["offerId"] as? String, !offerId.isEmpty, let cents = int(row["priceCents"]), cents > 0 else { return nil }
            let vbucks = int(row["vbucks"]) ?? 0
            let isVbucks = prefix == "vbucks"
            if isVbucks && vbucks <= 0 { return nil }
            let monthly = (row["billing"] as? String) == "monthly"
            let repeatable = row["repeatable"] as? Bool ?? false
            let title = isVbucks ? "\(EchoProfile.number(Double(vbucks))) V-Bucks" : (row["title"] as? String ?? "Pack")
            return EchoStorePack(
                id: "\(prefix)-\(offerId)",
                offerId: offerId,
                title: title,
                detail: row["contents"] as? String ?? "",
                image: url(row["image"]),
                priceCents: cents,
                currency: row["currency"] as? String ?? "usd",
                monthly: monthly,
                canBeOwned: !isVbucks && !monthly && !repeatable,
                repeatable: repeatable || isVbucks,
                detailOwned: row["contentsOwned"] as? String ?? "",
                colorA: row["colorA"] as? String ?? "",
                colorB: row["colorB"] as? String ?? "")
        }
    }

    func owns(_ pack: EchoStorePack) -> Bool {
        pack.canBeOwned && storeOwned.contains(pack.offerId.uppercased())
    }

    /// The server's purchase page for a pack, opened in the browser. The single-use ticket proves the account to
    /// that page; without one the page asks the buyer to sign in.
    func purchaseURL(for pack: EchoStorePack) async -> URL? {
        guard signedIn, !accountId.isEmpty, var parts = URLComponents(string: "\(EchoAPI.backend)/purchase") else { return nil }
        var items = [URLQueryItem(name: "accountId", value: accountId), URLQueryItem(name: "direct", value: "1"), URLQueryItem(name: "offers", value: pack.offerId)]
        if let token, let reply = try? await EchoAPI.send("/launcher/checkout/ticket", method: "POST", token: token, json: [:]),
           reply.status == 200, let fields = reply.body as? [String: Any], let ticket = fields["ticket"] as? String,
           ticket.count == 64, ticket.allSatisfy({ $0.isHexDigit }) {
            items.append(URLQueryItem(name: "ticket", value: ticket))
        }
        parts.queryItems = items
        guard let url = parts.url, url.scheme?.lowercased() == "https" else { return nil }
        return url
    }

    private static func shopItems(_ rows: [[String: Any]], prefix: String) -> [EchoShopItem] {
        rows.enumerated().map { index, row in
            EchoShopItem(
                id: "\(prefix)-\(index)",
                name: row["name"] as? String ?? "Item",
                rarity: row["rarity"] as? String ?? "",
                price: int(row["price"] ?? row["finalPrice"]),
                icon: url(row["icon"]))
        }
    }

    private static func int(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let text = value as? String { return Int(text) }
        return nil
    }

    private static func text(_ value: Any?) -> String? {
        if let text = value as? String, !text.isEmpty { return text }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    private static func url(_ value: Any?) -> URL? {
        guard let text = value as? String, text.lowercased().hasPrefix("https://") else { return nil }
        return URL(string: text)
    }
}

extension ISO8601DateFormatter {
    static let echo: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
}
