import SwiftUI
import AppKit

// MARK: Comptabilité

struct ComptaView: View {
    @EnvironmentObject var store: AppStore
    @State private var adding: Zone?

    private let zones: [Zone] = [.comptaKerity, .comptaMana, .comptaCommun]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Comptabilité").font(.system(size: 30, weight: .bold, design: .rounded))
                    Text("Vos accès fournisseurs, banque et administrations, classés par logement. Les connexions restent ouvertes.")
                        .foregroundStyle(.secondary)
                }
                ForEach(zones, id: \.self) { zone in
                    zoneSection(zone)
                }
            }
            .padding(24)
        }
        .sheet(item: $adding) { zone in
            AddSiteSheet(zone: zone)
        }
    }

    private func photos(for zone: Zone) -> [URL?] {
        let listings = store.dashboard.listings
        func match(_ words: [String]) -> Listing? {
            listings.first { l in
                let n = l.name.folding(options: .diacriticInsensitive, locale: .current).lowercased()
                return words.contains { n.contains($0) }
            }
        }
        switch zone {
        case .comptaKerity: return [match(["kerity"])?.photo]
        case .comptaMana: return [match(["mana"])?.photo]
        default: return [match(["kerity"])?.photo, match(["mana"])?.photo]
        }
    }

    @ViewBuilder
    private func zoneSection(_ zone: Zone) -> some View {
        let sites = store.sites(in: zone)
        let categories = Array(Set(sites.map { $0.category.isEmpty ? "Autres" : $0.category })).sorted()

        VStack(alignment: .leading, spacing: 16) {
            // En-tête avec la photo du logement
            ZStack(alignment: .bottomLeading) {
                HStack(spacing: 0) {
                    ForEach(Array(photos(for: zone).enumerated()), id: \.offset) { _, url in
                        ListingPhotoFill(url: url)
                    }
                }
                .frame(height: 150)
                .clipped()
                LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .top, endPoint: .bottom)
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(zone.title).font(.title.bold())
                        Text("\(sites.count) accès").font(.callout).opacity(0.85)
                    }
                    Spacer()
                    Button { adding = zone } label: {
                        Label("Ajouter un accès", systemImage: "plus.circle.fill")
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(Capsule().fill(Color.white.opacity(0.25)))
                    }
                    .buttonStyle(.plain)
                }
                .foregroundStyle(.white)
                .padding(18)
            }
            .frame(height: 150)
            .clipShape(RoundedRectangle(cornerRadius: 16))

            ForEach(categories, id: \.self) { category in
                VStack(alignment: .leading, spacing: 10) {
                    Text(category).font(.headline).foregroundStyle(.secondary)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 12)], spacing: 12) {
                        ForEach(sites.filter { ($0.category.isEmpty ? "Autres" : $0.category) == category }) { site in
                            ComptaCard(site: site, badge: store.unread(site)) { store.open(siteId: site.id) }
                        }
                    }
                }
            }
        }
    }
}

/// Photo d'un logement qui remplit tout l'espace disponible.
struct ListingPhotoFill: View {
    let url: URL?
    var body: some View {
        GeometryReader { geo in
            ListingPhoto(url: url, width: geo.size.width, height: geo.size.height, corner: 0)
        }
    }
}

struct ComptaCard: View {
    let site: Site
    let badge: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                SiteIcon(site: site, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(site.name).font(.callout.weight(.semibold)).lineLimit(1)
                    Text(site.logoDomain).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if badge > 0 {
                    Text("\(badge)").font(.caption2.bold()).foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(.red))
                }
            }
            .padding(12)
            .background(CardBackground())
            .contentShape(Rectangle())
        }
        .buttonStyle(HoverButtonStyle())
    }
}

extension Zone: Identifiable { var id: String { rawValue } }

struct AddSiteSheet: View {
    let zone: Zone
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var url = ""
    @State private var category = "Abonnements & services"

    private let categories = ["Banque & paiements", "Administrations", "Énergie & eau",
                              "Internet & téléphone", "Assurance", "Abonnements & services"]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Ajouter un accès · \(zone.title)").font(.title3.bold())
            TextField("Nom (ex. Orange)", text: $name).textFieldStyle(.roundedBorder)
            TextField("Adresse (ex. orange.fr)", text: $url).textFieldStyle(.roundedBorder)
            if zone.isCompta {
                Picker("Catégorie", selection: $category) {
                    ForEach(categories, id: \.self) { Text($0).tag($0) }
                }
            }
            HStack {
                Spacer()
                Button("Annuler") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Ajouter") {
                    store.addSite(name: name, url: url, zone: zone, category: zone.isCompta ? category : "")
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(name.isEmpty || url.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}

// MARK: Maison (Somfy Protect, TaHoma)

struct MaisonView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Maison connectée").font(.system(size: 30, weight: .bold, design: .rounded))
                    Text("Somfy ne propose ni site web ni accès ouvert pour Somfy Protect et TaHoma Switch : seules leurs apps officielles les pilotent. Sur un Mac à puce Apple, ces apps iPhone s'installent directement depuis l'App Store, et ce bouton les ouvre.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(alignment: .top, spacing: 16) {
                    NativeAppCard(name: "Somfy Protect", keywords: ["somfy protect"],
                                  symbol: "lock.shield.fill", colors: [.yellow, .orange],
                                  features: ["Armer / désarmer l'alarme", "Voir les caméras en direct", "Historique des événements"])
                    NativeAppCard(name: "TaHoma", keywords: ["tahoma"],
                                  symbol: "blinds.horizontal.closed", colors: [.blue, .cyan],
                                  features: ["Volets, portail, éclairage", "Scénarios", "Programmations"])
                }
            }
            .padding(24)
        }
    }
}

struct NativeAppCard: View {
    let name: String
    let keywords: [String]
    let symbol: String
    let colors: [Color]
    let features: [String]
    @State private var appURL: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                if let appURL {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: appURL.path))
                        .resizable().frame(width: 56, height: 56)
                } else {
                    GradientIcon(symbol: symbol, colors: colors, size: 56)
                }
                VStack(alignment: .leading) {
                    Text(name).font(.title2.bold())
                    Text(appURL == nil ? "App non installée sur ce Mac" : "Installée")
                        .font(.caption).foregroundStyle(appURL == nil ? Color.orange : Color.green)
                }
            }
            ForEach(features, id: \.self) { f in
                Label(f, systemImage: "checkmark.circle.fill").font(.callout)
            }
            if let appURL {
                Button {
                    NSWorkspace.shared.openApplication(at: appURL, configuration: .init())
                } label: {
                    Label("Ouvrir \(name)", systemImage: "arrow.up.forward.app.fill").frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .buttonStyle(.borderedProminent)
            } else {
                Text("Ouvrez l'App Store, cherchez « \(name) », choisissez l'onglet « Apps iPhone et iPad », puis installez. Revenez ensuite ici.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/App Store.app"))
                } label: {
                    Label("Ouvrir l'App Store", systemImage: "bag.fill").frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                Button("J'ai installé l'app") { appURL = findApp() }
                    .buttonStyle(.link)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CardBackground())
        .onAppear { appURL = findApp() }
    }

    private func findApp() -> URL? {
        let dirs = ["/Applications", NSHomeDirectory() + "/Applications"]
        for dir in dirs {
            let items = (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []
            for item in items where item.hasSuffix(".app") {
                let lower = item.lowercased()
                if keywords.contains(where: { lower.contains($0) }) {
                    return URL(fileURLWithPath: dir).appendingPathComponent(item)
                }
            }
        }
        return nil
    }
}
