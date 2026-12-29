import SwiftUI
import WebKit
import Combine

@main
struct MesLocationsApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = AppStore()

    var body: some Scene {
        WindowGroup("Mes Locations") {
            MainView()
                .environmentObject(store)
                .frame(minWidth: 1100, minHeight: 700)
                .task { await Updater.shared.checkAtLaunch() }
        }
        .commands {
            CommandGroup(after: .sidebar) {
                Button("Recharger la page") { store.reloadCurrent() }
                    .keyboardShortcut("r", modifiers: .command)
            }
            CommandGroup(after: .appInfo) {
                Button("Rechercher les mises à jour…") {
                    Task { await Updater.shared.check(userInitiated: true) }
                }
            }
        }

        Settings {
            SettingsView()
                .environmentObject(store)
        }
    }
}

/// État global de l'application : onglet sélectionné, sites, vues web, données Hostaway.
@MainActor
final class AppStore: ObservableObject {
    @Published var selection: String = "accueil" {
        didSet { webViews.markViewed(selection) }
    }
    @Published var sites: [Site] = Site.load()
    let webViews = WebViewStore()
    let dashboard = DashboardModel()
    let stripe = StripeModel()
    private var bag: Set<AnyCancellable> = []

    init() {
        // Les pastilles de non-lus et les données Hostaway redessinent la barre latérale.
        webViews.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &bag)
        dashboard.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &bag)
        stripe.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &bag)

        webViews.shouldKeepConnected = { [weak self] id in
            self?.sites.contains { $0.id == id && $0.enabled && $0.keepConnected } ?? false
        }

        // Les sites de location sont ouverts dès le lancement ; ceux de la Comptabilité
        // au premier clic, puis gardés ouverts.
        for site in sites where site.enabled && site.zone == .location {
            _ = webViews.webView(for: site)
        }
    }

    var currentSite: Site? { sites.first { $0.id == selection } }
    func sites(in zone: Zone) -> [Site] { sites.filter { $0.enabled && $0.zone == zone } }

    func unread(_ site: Site) -> Int { webViews.unread[site.id] ?? 0 }
    var comptaUnread: Int {
        sites.filter { $0.zone.isCompta }.reduce(0) { $0 + unread($1) }
    }

    func open(siteId: String) {
        if let site = sites.first(where: { $0.id == siteId }) {
            _ = webViews.webView(for: site)
        }
        selection = siteId
    }

    func saveSites() {
        Site.save(sites)
    }

    func addSite(name: String, url: String, zone: Zone = .location, category: String = "") {
        sites.append(Site.custom(name: name, url: url, zone: zone, category: category))
        saveSites()
    }

    func removeSite(_ site: Site) {
        sites.removeAll { $0.id == site.id }
        if selection == site.id { selection = "accueil" }
        saveSites()
    }

    func reloadCurrent() {
        webViews.existing(selection)?.reload()
    }
}

struct MainView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        NavigationSplitView {
            Sidebar()
                .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 300)
        } detail: {
            ZStack {
                DashboardView(model: store.dashboard)
                    .opacity(store.selection == "accueil" ? 1 : 0)
                    .allowsHitTesting(store.selection == "accueil")
                ComptaView()
                    .opacity(store.selection == "compta" ? 1 : 0)
                    .allowsHitTesting(store.selection == "compta")
                MaisonView()
                    .opacity(store.selection == "maison" ? 1 : 0)
                    .allowsHitTesting(store.selection == "maison")
                StripeView(model: store.stripe)
                    .opacity(store.selection == StripeView.selectionId ? 1 : 0)
                    .allowsHitTesting(store.selection == StripeView.selectionId)

                let site = store.currentSite
                VStack(spacing: 0) {
                    if let site {
                        WebToolbar(site: site,
                                   webView: store.webViews.existing(site.id),
                                   onBack: site.zone.isCompta ? { store.selection = "compta" } : nil)
                        Divider()
                    }
                    WebHost(store: store.webViews, currentId: site?.id)
                }
                .opacity(site != nil ? 1 : 0)
                .allowsHitTesting(site != nil)
            }
        }
    }
}

// MARK: Barre latérale en cartes

struct Sidebar: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                SidebarCard(title: "Accueil", selected: store.selection == "accueil", badge: 0) {
                    GradientIcon(symbol: "house.fill", colors: [.orange, .pink])
                } action: { store.selection = "accueil" }

                SidebarHeader(title: "Locations")
                ForEach(store.sites(in: .location)) { site in
                    SidebarCard(title: site.name, selected: store.selection == site.id, badge: store.unread(site)) {
                        SiteIcon(site: site, size: 28)
                    } action: { store.open(siteId: site.id) }
                }

                SidebarHeader(title: "Maison")
                SidebarCard(title: "Somfy & TaHoma", selected: store.selection == "maison", badge: 0) {
                    GradientIcon(symbol: "lock.shield.fill", colors: [.yellow, .orange])
                } action: { store.selection = "maison" }

                SidebarHeader(title: "Gestion")
                SidebarCard(title: "Comptabilité",
                            selected: store.selection == "compta" || (store.currentSite?.zone.isCompta ?? false),
                            badge: store.comptaUnread) {
                    GradientIcon(symbol: "eurosign.circle.fill", colors: [.green, .teal])
                } action: { store.selection = "compta" }

                SidebarCard(title: "Paiements Stripe", selected: store.selection == StripeView.selectionId, badge: 0) {
                    GradientIcon(symbol: "creditcard.fill",
                                 colors: [Color(red: 0.39, green: 0.36, blue: 1.0), .purple])
                } action: { store.selection = StripeView.selectionId }
            }
            .padding(10)
        }
        .safeAreaInset(edge: .bottom) {
            HStack {
                SettingsButton()
                Spacer()
                Text("v\(Updater.currentVersion)").font(.caption2).foregroundStyle(.secondary)
            }
            .padding(10)
        }
    }
}

struct SidebarHeader: View {
    let title: String
    var body: some View {
        Text(title.uppercased())
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.top, 12).padding(.leading, 6)
    }
}

struct GradientIcon: View {
    let symbol: String
    let colors: [Color]
    var size: CGFloat = 28
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.48, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.25)
                .fill(LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)))
    }
}

/// Bouton-carte : icône + nom + pastille rouge de non-lus.
struct SidebarCard<Icon: View>: View {
    let title: String
    let selected: Bool
    let badge: Int
    @ViewBuilder let icon: Icon
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                icon
                Text(title)
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if badge > 0 {
                    Text(badge > 99 ? "99+" : "\(badge)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Color.red))
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(selected ? Color.accentColor.opacity(0.18)
                                   : (hovering ? Color.gray.opacity(0.12) : Color(nsColor: .controlBackgroundColor)))
            )
            .overlay(RoundedRectangle(cornerRadius: 10)
                .stroke(selected ? Color.accentColor.opacity(0.6) : Color.black.opacity(0.05)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

struct SettingsButton: View {
    var body: some View {
        if #available(macOS 14.0, *) {
            SettingsLink { Image(systemName: "gearshape.fill") }
                .buttonStyle(.borderless)
                .help("Réglages")
        } else {
            Button {
                NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
            } label: { Image(systemName: "gearshape.fill") }
                .buttonStyle(.borderless)
                .help("Réglages")
        }
    }
}
