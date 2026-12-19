import Foundation
import SwiftUI

enum StripeError: LocalizedError {
    case missingKey
    case http(Int, String)
    case badResponse

    var errorDescription: String? {
        switch self {
        case .missingKey:
            return "Ajoutez votre clé Stripe dans les Réglages (⌘ ,), onglet Stripe."
        case .http(let code, let msg):
            if code == 401 {
                return "Stripe refuse la clé (code 401). Vérifiez la clé dans les Réglages."
            }
            if code == 403 {
                return "La clé Stripe n'a pas le droit de lire ces données (code 403). Donnez-lui l'accès en lecture au solde, aux virements et aux paiements."
            }
            return "Erreur Stripe (code \(code)) : \(msg)"
        case .badResponse:
            return "Réponse inattendue de Stripe."
        }
    }
}

/// Client minimal de l'API Stripe (https://api.stripe.com/v1), en lecture seule.
actor StripeClient {
    static let shared = StripeClient()
    static let keyAccount = "stripe.apiKey"
    private let base = URL(string: "https://api.stripe.com/v1")!

    static var hasKey: Bool { !(Keychain.get(keyAccount) ?? "").isEmpty }

    /// Appel GET qui renvoie l'objet JSON complet.
    func object(_ path: String, _ params: [(String, String)] = []) async throws -> JSON {
        guard let key = Keychain.get(Self.keyAccount), !key.isEmpty else { throw StripeError.missingKey }
        var comps = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !params.isEmpty { comps.queryItems = params.map { URLQueryItem(name: $0.0, value: $0.1) } }
        var req = URLRequest(url: comps.url!)
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.timeoutInterval = 30

        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard let json = try? JSONSerialization.jsonObject(with: data) as? JSON else {
            throw StripeError.http(code, String(data: data, encoding: .utf8) ?? "")
        }
        guard code == 200 else {
            let msg = json.obj("error")?.str("message") ?? ""
            throw StripeError.http(code, msg)
        }
        return json
    }

    /// Liste paginée (`data` + `has_more`), jusqu'à `maxPages` pages de 100.
    func list(_ path: String, _ params: [(String, String)] = [], maxPages: Int = 1, pageSize: Int = 100) async throws -> [JSON] {
        var all: [JSON] = []
        var after: String?
        for _ in 0..<maxPages {
            var p = params + [("limit", String(pageSize))]
            if let after = after { p.append(("starting_after", after)) }
            let page = try await object(path, p)
            let items = page["data"] as? [JSON] ?? []
            all += items
            guard (page["has_more"] as? Bool) == true, let last = items.last?.str("id") else { break }
            after = last
        }
        return all
    }
}

// MARK: Modèles

struct StripeAmount: Identifiable {
    var id: String { currency }
    let amount: Int        // en centimes
    let currency: String   // « eur »

    var formatted: String { StripeAmount.format(amount, currency) }

    static func format(_ cents: Int, _ currency: String) -> String {
        let zeroDecimal: Set<String> = ["jpy", "krw", "xpf", "xof", "xaf", "clp", "vnd", "bif", "djf", "gnf",
                                        "kmf", "mga", "pyg", "rwf", "ugx", "vuv"]
        let value = zeroDecimal.contains(currency.lowercased()) ? Double(cents) : Double(cents) / 100
        return value.formatted(.currency(code: currency.uppercased()).locale(Locale(identifier: "fr_FR")))
    }

    static func list(_ raw: Any?) -> [StripeAmount] {
        (raw as? [JSON] ?? []).compactMap { j in
            guard let c = j.str("currency") else { return nil }
            return StripeAmount(amount: Int(j.num("amount") ?? 0), currency: c)
        }
    }
}

struct StripePayout: Identifiable {
    let id: String
    let amount: Int
    let currency: String
    let arrival: Date?
    let status: String

    init(_ j: JSON) {
        id = j.str("id") ?? UUID().uuidString
        amount = Int(j.num("amount") ?? 0)
        currency = j.str("currency") ?? "eur"
        arrival = j.num("arrival_date").map { Date(timeIntervalSince1970: $0) }
        status = j.str("status") ?? ""
    }

    var formatted: String { StripeAmount.format(amount, currency) }
    var isUpcoming: Bool { status == "pending" || status == "in_transit" }

    var statusLabel: (String, Color) {
        switch status {
        case "paid": return ("Versé", .green)
        case "pending": return ("Prévu", .orange)
        case "in_transit": return ("En cours", .blue)
        case "failed": return ("Échoué", .red)
        case "canceled": return ("Annulé", .gray)
        default: return (status, .gray)
        }
    }
}

struct StripeCharge: Identifiable {
    let id: String
    let amount: Int
    let refunded: Int
    let currency: String
    let created: Date
    let status: String
    let paid: Bool
    let customer: String
    let label: String

    init(_ j: JSON) {
        id = j.str("id") ?? UUID().uuidString
        amount = Int(j.num("amount") ?? 0)
        refunded = Int(j.num("amount_refunded") ?? 0)
        currency = j.str("currency") ?? "eur"
        created = Date(timeIntervalSince1970: j.num("created") ?? 0)
        status = j.str("status") ?? ""
        paid = (j["paid"] as? Bool) ?? false
        customer = j.obj("billing_details")?.str("name", "email") ?? j.str("receipt_email") ?? ""
        label = j.str("description", "statement_descriptor", "calculated_statement_descriptor") ?? "Paiement"
    }

    var succeeded: Bool { status == "succeeded" && paid }
    var formatted: String { StripeAmount.format(amount, currency) }

    var statusLabel: (String, Color) {
        if refunded >= amount && amount > 0 { return ("Remboursé", .gray) }
        if refunded > 0 { return ("Remb. partiel", .orange) }
        switch status {
        case "succeeded": return ("Réussi", .green)
        case "pending": return ("En attente", .orange)
        case "failed": return ("Échoué", .red)
        default: return (status, .gray)
        }
    }
}

// MARK: Données affichées

@MainActor
final class StripeModel: ObservableObject {
    @Published var available: [StripeAmount] = []
    @Published var pending: [StripeAmount] = []
    @Published var payouts: [StripePayout] = []
    @Published var charges: [StripeCharge] = []
    @Published var monthTotal: [StripeAmount] = []
    @Published var monthCount = 0
    @Published var loading = false
    @Published var error: String?
    @Published var lastUpdate: Date?
    @Published var hasKey = StripeClient.hasKey

    var nextPayout: StripePayout? {
        payouts.filter(\.isUpcoming).min { ($0.arrival ?? .distantFuture) < ($1.arrival ?? .distantFuture) }
    }

    func refresh() async {
        hasKey = StripeClient.hasKey
        guard hasKey else { return }
        loading = true
        error = nil
        defer { loading = false }

        let api = StripeClient.shared
        let monthStart = Calendar.current.dateInterval(of: .month, for: Date())?.start ?? Date()
        let since = String(Int(monthStart.timeIntervalSince1970))

        do {
            async let b = api.object("balance")
            async let p = api.list("payouts", pageSize: 10)
            async let c = api.list("charges", pageSize: 15)
            async let m = api.list("charges", [("created[gte]", since)], maxPages: 10)

            let balance = try await b
            available = StripeAmount.list(balance["available"])
            pending = StripeAmount.list(balance["pending"])
            payouts = try await p.map(StripePayout.init)
            charges = try await c.map(StripeCharge.init)

            // Total encaissé ce mois-ci (paiements réussis, remboursements déduits), par devise.
            let month = try await m.map(StripeCharge.init).filter(\.succeeded)
            monthCount = month.count
            var totals: [String: Int] = [:]
            for ch in month { totals[ch.currency, default: 0] += ch.amount - ch.refunded }
            monthTotal = totals.map { StripeAmount(amount: $0.value, currency: $0.key) }
                .sorted { $0.currency < $1.currency }
            lastUpdate = Date()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
