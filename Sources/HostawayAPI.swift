import Foundation

typealias JSON = [String: Any]

extension Dictionary where Key == String, Value == Any {
    /// Renvoie la première valeur texte trouvée parmi plusieurs noms de champ possibles.
    func str(_ keys: String...) -> String? {
        for k in keys {
            if let s = self[k] as? String, !s.isEmpty { return s }
            if let n = self[k] as? NSNumber { return n.stringValue }
        }
        return nil
    }
    func num(_ keys: String...) -> Double? {
        for k in keys {
            if let n = self[k] as? NSNumber { return n.doubleValue }
            if let s = self[k] as? String, let d = Double(s) { return d }
        }
        return nil
    }
    func obj(_ key: String) -> JSON? { self[key] as? JSON }
}

enum HostawayError: LocalizedError {
    case missingCredentials
    case http(Int, String)
    case badResponse

    var errorDescription: String? {
        switch self {
        case .missingCredentials:
            return "Renseignez votre identifiant de compte et votre clé API Hostaway dans les Réglages (⌘ ,)."
        case .http(let code, let msg):
            if code == 401 || code == 403 {
                return "Hostaway refuse la connexion (code \(code)). Vérifiez l'identifiant de compte et la clé API dans les Réglages."
            }
            return "Erreur Hostaway (code \(code)) : \(msg)"
        case .badResponse:
            return "Réponse inattendue de Hostaway."
        }
    }
}

/// Client minimal de l'API publique Hostaway (https://api.hostaway.com/v1).
actor HostawayClient {
    static let shared = HostawayClient()
    private let base = URL(string: "https://api.hostaway.com/v1")!

    static let accountKey = "hostaway.accountId"
    static let apiKeyKey = "hostaway.apiKey"
    static let tokenKey = "hostaway.token"

    // MARK: Jeton d'accès

    private func fetchToken() async throws -> String {
        guard let accountId = Keychain.get(Self.accountKey), !accountId.isEmpty,
              let apiKey = Keychain.get(Self.apiKeyKey), !apiKey.isEmpty else {
            throw HostawayError.missingCredentials
        }
        var req = URLRequest(url: base.appendingPathComponent("accessTokens"))
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue("no-cache", forHTTPHeaderField: "Cache-control")
        var form = URLComponents()
        form.queryItems = [
            URLQueryItem(name: "grant_type", value: "client_credentials"),
            URLQueryItem(name: "client_id", value: accountId),
            URLQueryItem(name: "client_secret", value: apiKey),
            URLQueryItem(name: "scope", value: "general"),
        ]
        req.httpBody = form.percentEncodedQuery?.data(using: .utf8)

        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? JSON,
              let token = json["access_token"] as? String else {
            throw HostawayError.http(code, String(data: data, encoding: .utf8) ?? "")
        }
        Keychain.set(token, for: Self.tokenKey)
        return token
    }

    private func token(forceRefresh: Bool) async throws -> String {
        if !forceRefresh, let t = Keychain.get(Self.tokenKey), !t.isEmpty { return t }
        return try await fetchToken()
    }

    /// Oublie le jeton (après un changement de clé).
    func resetToken() {
        Keychain.set("", for: Self.tokenKey)
    }

    // MARK: Requêtes

    func get(_ path: String, _ params: [String: String] = [:]) async throws -> [JSON] {
        do {
            return try await get(path, params, token: try await token(forceRefresh: false))
        } catch HostawayError.http(let code, _) where code == 401 || code == 403 {
            // Jeton expiré ou révoqué : on en redemande un une fois.
            return try await get(path, params, token: try await token(forceRefresh: true))
        }
    }

    private func get(_ path: String, _ params: [String: String], token: String) async throws -> [JSON] {
        var comps = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !params.isEmpty {
            comps.queryItems = params.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        var req = URLRequest(url: comps.url!)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("no-cache", forHTTPHeaderField: "Cache-control")
        req.timeoutInterval = 30

        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            throw HostawayError.http(code, String(data: data, encoding: .utf8)?.prefix(200).description ?? "")
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? JSON else {
            throw HostawayError.badResponse
        }
        if let list = json["result"] as? [JSON] { return list }
        if let one = json["result"] as? JSON { return [one] }
        return []
    }
}

// MARK: Modèles affichés

struct Reservation: Identifiable {
    let id: String
    let guestName: String
    let listingName: String
    let channel: String
    let arrival: Date?
    let departure: Date?
    let guests: Int
    let total: Double?
    let currency: String
    let status: String
    let listingId: String
    let guestPicture: URL?

    init(_ j: JSON) {
        id = j.str("id", "hostawayReservationId") ?? UUID().uuidString
        listingId = j.str("listingMapId", "listingId") ?? ""
        guestPicture = URL(string: j.str("guestPicture") ?? "")
        guestName = j.str("guestName") ?? [j.str("guestFirstName"), j.str("guestLastName")].compactMap { $0 }.joined(separator: " ")
        listingName = j.str("listingName", "listingNickname") ?? "Logement"
        channel = Reservation.channelLabel(j.str("channelName") ?? j.str("source") ?? "")
        arrival = DateParse.day(j.str("arrivalDate"))
        departure = DateParse.day(j.str("departureDate"))
        guests = Int(j.num("numberOfGuests", "adults") ?? 0)
        total = j.num("totalPrice")
        currency = j.str("currency") ?? "EUR"
        status = j.str("status") ?? ""
    }

    /// Les annulations, demandes et réservations refusées ne sont pas affichées.
    var isActive: Bool {
        let s = status.lowercased()
        return !(s.contains("cancel") || s.contains("declin") || s.contains("expir") || s.contains("inquiry") || s.contains("pending"))
    }

    var nights: Int {
        guard let a = arrival, let d = departure else { return 0 }
        return Calendar.current.dateComponents([.day], from: a, to: d).day ?? 0
    }

    static func channelLabel(_ raw: String) -> String {
        let r = raw.lowercased()
        if r.contains("airbnb") { return "Airbnb" }
        if r.contains("booking") { return "Booking" }
        if r.contains("vrbo") || r.contains("homeaway") || r.contains("abritel") { return "Abritel" }
        if r.contains("homeexchange") { return "HomeExchange" }
        if r.contains("direct") || r.isEmpty { return "Direct" }
        return raw.capitalized
    }
}

struct Conversation: Identifiable {
    let id: String
    let guestName: String
    let listingName: String
    let lastDate: Date?
    let reservationId: String?
    let listingId: String
    let guestPicture: URL?

    init(_ j: JSON) {
        id = j.str("id") ?? UUID().uuidString
        let res = j.obj("Reservation") ?? j.obj("reservation")
        listingId = j.str("listingMapId") ?? res?.str("listingMapId") ?? ""
        guestPicture = URL(string: j.str("recipientPicture", "guestPicture") ?? res?.str("guestPicture") ?? "")
        guestName = j.str("recipientName", "guestName")
            ?? res?.str("guestName")
            ?? [res?.str("guestFirstName"), res?.str("guestLastName")].compactMap { $0 }.joined(separator: " ")
        listingName = res?.str("listingName") ?? j.str("listingName") ?? ""
        lastDate = DateParse.dateTime(j.str("messageReceivedOn", "messageSentOn", "updatedOn", "insertedOn"))
        reservationId = j.str("reservationId")
    }
}

struct Listing: Identifiable {
    let id: String
    let name: String
    let city: String
    let photo: URL?

    init(_ j: JSON) {
        id = j.str("id") ?? UUID().uuidString
        name = j.str("internalListingName", "name", "externalListingName") ?? "Logement"
        city = j.str("city") ?? ""
        let images = (j["listingImages"] as? [JSON] ?? [])
            .sorted { ($0.num("sortOrder") ?? 0) < ($1.num("sortOrder") ?? 0) }
        let raw = images.first?.str("url") ?? j.str("thumbnailUrl", "picture") ?? ""
        photo = URL(string: raw)
    }
}

struct Message: Identifiable {
    let id: String
    let body: String
    let incoming: Bool
    let date: Date?

    init(_ j: JSON) {
        id = j.str("id") ?? UUID().uuidString
        body = j.str("body") ?? ""
        incoming = (j["isIncoming"] as? NSNumber)?.boolValue ?? false
        date = DateParse.dateTime(j.str("date", "insertedOn", "sentOn", "updatedOn"))
    }
}

enum DateParse {
    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = format
        return f
    }
    private static let dayF = formatter("yyyy-MM-dd")
    private static let dtF = formatter("yyyy-MM-dd HH:mm:ss")

    static func day(_ s: String?) -> Date? {
        guard let s else { return nil }
        return dayF.date(from: String(s.prefix(10)))
    }
    static func dateTime(_ s: String?) -> Date? {
        guard let s else { return nil }
        return dtF.date(from: String(s.prefix(19))) ?? day(s)
    }
    static func apiDay(_ d: Date) -> String { dayF.string(from: d) }
}
