import SwiftUI
import AppKit

/// Zones de l'application.
enum Zone: String, Codable, CaseIterable {
    case location          // sites de location (barre latérale)
    case maison            // Somfy, TaHoma
    case comptaKerity      // Comptabilité : Kérity-Ki
    case comptaMana        // Comptabilité : Villa Mana (Guadeloupe)
    case comptaCommun      // Comptabilité : commun

    var isCompta: Bool { self == .comptaKerity || self == .comptaMana || self == .comptaCommun }

    var title: String {
        switch self {
        case .location: return "Locations"
        case .maison: return "Maison"
        case .comptaKerity: return "Kérity-Ki"
        case .comptaMana: return "Villa Mana · Guadeloupe"
        case .comptaCommun: return "Commun"
        }
    }
}

/// Un site web affiché dans un onglet de l'application.
struct Site: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var icon: String            // symbole SF Symbols utilisé si le logo ne charge pas
    var url: String
    var enabled: Bool = true
    var keepConnected: Bool = true   // maintenir une activité pour éviter les déconnexions
    var zone: Zone = .location
    var category: String = ""   // pour la Comptabilité : Banque, Énergie…

    init(id: String, name: String, icon: String, url: String, zone: Zone = .location, category: String = "") {
        self.id = id; self.name = name; self.icon = icon; self.url = url
        self.zone = zone; self.category = category
    }

    // Lecture tolérante des réglages enregistrés par les versions précédentes.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        icon = (try? c.decode(String.self, forKey: .icon)) ?? "globe"
        url = try c.decode(String.self, forKey: .url)
        enabled = (try? c.decode(Bool.self, forKey: .enabled)) ?? true
        keepConnected = (try? c.decode(Bool.self, forKey: .keepConnected)) ?? true
        zone = (try? c.decode(Zone.self, forKey: .zone)) ?? .location
        category = (try? c.decode(String.self, forKey: .category)) ?? ""
    }

    static let defaults: [Site] = [
        // Locations
        Site(id: "hostaway",     name: "Hostaway",           icon: "building.2.fill",       url: "https://dashboard.hostaway.com/"),
        Site(id: "airbnb",       name: "Airbnb",             icon: "a.circle.fill",         url: "https://www.airbnb.fr/hosting"),
        Site(id: "booking",      name: "Booking",            icon: "b.circle.fill",         url: "https://admin.booking.com/"),
        Site(id: "abritel",      name: "Abritel",            icon: "house.fill",            url: "https://www.abritel.fr/"),
        Site(id: "homeexchange", name: "HomeExchange",       icon: "arrow.left.arrow.right", url: "https://www.homeexchange.fr/"),
        Site(id: "pricelabs",    name: "PriceLabs",          icon: "chart.line.uptrend.xyaxis", url: "https://app.pricelabs.co/"),
        Site(id: "whatsapp",     name: "WhatsApp Business",  icon: "message.fill",          url: "https://web.whatsapp.com/"),
        Site(id: "emergent",     name: "Emergent",           icon: "sparkles",              url: "https://app.emergent.sh/"),
        Site(id: "meta",         name: "Facebook & Instagram", icon: "camera.fill",         url: "https://business.facebook.com/latest/home"),

        // Comptabilité : Kérity-Ki
        Site(id: "edf",          name: "EDF",                icon: "bolt.fill",   url: "https://particulier.edf.fr/fr/accueil/espace-client.html", zone: .comptaKerity, category: "Énergie & eau"),
        Site(id: "saur",         name: "Saur",               icon: "drop.fill",   url: "https://www.saurclient.fr/", zone: .comptaKerity, category: "Énergie & eau"),
        Site(id: "freebox",      name: "Freebox",            icon: "wifi",        url: "https://subscribe.free.fr/login/", zone: .comptaKerity, category: "Internet & téléphone"),

        // Comptabilité : Villa Mana (Guadeloupe)
        Site(id: "edfgp",        name: "EDF Guadeloupe",     icon: "bolt.fill",   url: "https://guadeloupe.edf.fr/", zone: .comptaMana, category: "Énergie & eau"),
        Site(id: "smgeag",       name: "SMGEAG",             icon: "drop.fill",   url: "https://www.smgeag.fr/", zone: .comptaMana, category: "Énergie & eau"),
        Site(id: "orangecaraibe", name: "Orange Caraïbe",    icon: "antenna.radiowaves.left.and.right", url: "https://www.orangecaraibe.com/", zone: .comptaMana, category: "Internet & téléphone"),
        Site(id: "canalplus",    name: "Canal+ Internet",    icon: "tv.fill",     url: "https://www.canalplus-caraibes.com/", zone: .comptaMana, category: "Internet & téléphone"),
        Site(id: "starlink",     name: "Starlink",           icon: "globe.europe.africa.fill", url: "https://www.starlink.com/account", zone: .comptaMana, category: "Internet & téléphone"),

        // Comptabilité : commun
        Site(id: "bpsud",        name: "Banque Populaire du Sud", icon: "eurosign.bank.building", url: "https://www.banquepopulaire.fr/sud/", zone: .comptaCommun, category: "Banque & paiements"),
        Site(id: "stripe",       name: "Stripe",             icon: "creditcard.fill", url: "https://dashboard.stripe.com/", zone: .comptaCommun, category: "Banque & paiements"),
        Site(id: "impots",       name: "Impôts",             icon: "building.columns.fill", url: "https://www.impots.gouv.fr/accueil", zone: .comptaCommun, category: "Administrations"),
        Site(id: "urssaf",       name: "URSSAF",             icon: "building.columns.fill", url: "https://www.urssaf.fr/", zone: .comptaCommun, category: "Administrations"),
        Site(id: "cesu",         name: "CESU",               icon: "person.badge.clock.fill", url: "https://www.cesu.urssaf.fr/", zone: .comptaCommun, category: "Administrations"),
        Site(id: "maif",         name: "MAIF",               icon: "shield.fill", url: "https://www.maif.fr/", zone: .comptaCommun, category: "Assurance"),
        Site(id: "freemobile",   name: "Free Mobile",        icon: "iphone",      url: "https://mobile.free.fr/account/", zone: .comptaCommun, category: "Internet & téléphone"),
        Site(id: "aircaraibes",  name: "Air Caraïbes",       icon: "airplane",    url: "https://www.aircaraibes.com/", zone: .comptaCommun, category: "Abonnements & services"),
        Site(id: "gmail",        name: "Gmail",              icon: "envelope.fill", url: "https://mail.google.com/", zone: .comptaCommun, category: "Abonnements & services"),
    ]

    /// Domaine utilisé pour trouver le logo officiel.
    var logoDomain: String {
        switch id {
        case "hostaway": return "hostaway.com"
        case "booking": return "booking.com"
        case "pricelabs": return "pricelabs.co"
        case "whatsapp": return "whatsapp.com"
        case "emergent": return "emergent.sh"
        case "meta": return "facebook.com"
        case "edf": return "edf.fr"
        case "edfgp": return "edf.fr"
        case "freebox": return "free.fr"
        case "freemobile": return "free.fr"
        case "bpsud": return "banquepopulaire.fr"
        case "stripe": return "stripe.com"
        case "impots": return "impots.gouv.fr"
        case "cesu": return "urssaf.fr"
        case "gmail": return "gmail.com"
        case "starlink": return "starlink.com"
        default:
            var h = host
            if h.hasPrefix("www.") { h.removeFirst(4) }
            return h
        }
    }

    /// Couleur de la marque, pour les pastilles et les badges.
    var color: Color {
        switch id {
        case "hostaway":     return Color(red: 0.13, green: 0.35, blue: 0.85)
        case "airbnb":       return Color(red: 1.0, green: 0.22, blue: 0.36)
        case "booking":      return Color(red: 0.0, green: 0.21, blue: 0.5)
        case "abritel":      return Color(red: 0.07, green: 0.45, blue: 0.75)
        case "homeexchange": return Color(red: 0.0, green: 0.65, blue: 0.6)
        case "pricelabs":    return Color(red: 0.36, green: 0.27, blue: 0.85)
        case "whatsapp":     return Color(red: 0.15, green: 0.75, blue: 0.4)
        case "emergent":     return Color(red: 0.1, green: 0.1, blue: 0.12)
        case "meta":         return Color(red: 0.0, green: 0.4, blue: 0.95)
        case "edf", "edfgp": return Color(red: 0.0, green: 0.3, blue: 0.65)
        case "bpsud":        return Color(red: 0.0, green: 0.25, blue: 0.55)
        case "stripe":       return Color(red: 0.39, green: 0.36, blue: 1.0)
        default:             return .gray
        }
    }

    var host: String { URL(string: url)?.host ?? "" }

    static func custom(name: String, url: String, zone: Zone = .location, category: String = "") -> Site {
        var address = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if !address.lowercased().hasPrefix("http") { address = "https://" + address }
        return Site(id: "custom-" + UUID().uuidString, name: name, icon: "globe", url: address, zone: zone, category: category)
    }

    var isCustom: Bool { id.hasPrefix("custom-") }

    private static let key = "sites.v1"

    static func load() -> [Site] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let saved = try? JSONDecoder().decode([Site].self, from: data) else {
            return defaults
        }
        var result: [Site] = saved.map { s in
            // Les sites par défaut gardent la zone et la catégorie de la version actuelle.
            guard let d = defaults.first(where: { $0.id == s.id }) else { return s }
            var s = s
            s.zone = d.zone
            s.category = d.category
            if s.name == "Booking (extranet)" { s.name = d.name }
            return s
        }
        for d in defaults where !saved.contains(where: { $0.id == d.id }) {
            result.append(d)
        }
        return result
    }

    static func save(_ sites: [Site]) {
        if let data = try? JSONEncoder().encode(sites) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

// MARK: Logos

/// Télécharge une fois le logo officiel de chaque site, puis le garde sur le disque :
/// l'affichage est immédiat aux lancements suivants.
@MainActor
final class LogoCache: ObservableObject {
    static let shared = LogoCache()
    @Published private(set) var images: [String: NSImage] = [:]
    private var pending: Set<String> = []
    private var diskCache: [String: NSImage] = [:]

    private let folder: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("Mes Locations/Logos", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    func image(for domain: String) -> NSImage? {
        if let img = images[domain] ?? diskCache[domain] { return img }
        let file = folder.appendingPathComponent(domain + ".png")
        if let img = NSImage(contentsOf: file) {
            diskCache[domain] = img
            return img
        }
        load(domain)
        return nil
    }

    private func load(_ domain: String) {
        guard !domain.isEmpty, !pending.contains(domain) else { return }
        pending.insert(domain)
        let candidates = [
            "https://www.\(domain)/apple-touch-icon.png",
            "https://\(domain)/apple-touch-icon.png",
            "https://www.google.com/s2/favicons?sz=128&domain_url=https://\(domain)",
            "https://icons.duckduckgo.com/ip3/\(domain).ico",
        ].compactMap(URL.init(string:))
        let file = folder.appendingPathComponent(domain + ".png")

        Task.detached {
            for url in candidates {
                guard let result = try? await URLSession.shared.data(from: url),
                      (result.1 as? HTTPURLResponse)?.statusCode == 200,
                      case let data = result.0,
                      let img = NSImage(data: data),
                      img.size.width >= 32 || url.host?.contains("google") == true else { continue }
                if let tiff = img.tiffRepresentation,
                   let rep = NSBitmapImageRep(data: tiff),
                   let png = rep.representation(using: .png, properties: [:]) {
                    try? png.write(to: file)
                }
                await MainActor.run { LogoCache.shared.images[domain] = NSImage(data: data) }
                return
            }
        }
    }
}

/// Pastille arrondie avec le logo du site (ou un symbole coloré en secours).
struct SiteIcon: View {
    let site: Site
    var size: CGFloat = 22
    @ObservedObject private var logos = LogoCache.shared

    var body: some View {
        Group {
            if let img = logos.image(for: site.logoDomain) {
                Image(nsImage: img)
                    .resizable().interpolation(.high).scaledToFit()
                    .padding(size * 0.1)
                    .frame(width: size, height: size)
                    .background(Color.white)
            } else {
                Image(systemName: site.icon)
                    .font(.system(size: size * 0.5, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: size, height: size)
                    .background(site.color)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: size * 0.25))
        .overlay(RoundedRectangle(cornerRadius: size * 0.25).stroke(Color.black.opacity(0.08)))
    }
}
