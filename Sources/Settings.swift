import SwiftUI

/// Saisie de l'identifiant de compte et de la clé API Hostaway.
struct CredentialsForm: View {
    var onSaved: () -> Void = {}
    @State private var accountId = Keychain.get(HostawayClient.accountKey) ?? ""
    @State private var apiKey = Keychain.get(HostawayClient.apiKeyKey) ?? ""
    @State private var saved = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Connexion à Hostaway", systemImage: "key.fill").font(.headline)
            Text("Dans Hostaway : Settings › Hostaway API › Create. Choisissez « Hostaway Public API » comme partenaire, puis copiez l'Account ID et la clé secrète ici. Elles sont rangées dans le Trousseau de votre Mac.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField("Identifiant de compte (Account ID)", text: $accountId)
                .textFieldStyle(.roundedBorder)
            SecureField("Clé API secrète", text: $apiKey)
                .textFieldStyle(.roundedBorder)
            HStack {
                Button("Enregistrer") {
                    Keychain.set(accountId.trimmingCharacters(in: .whitespacesAndNewlines), for: HostawayClient.accountKey)
                    Keychain.set(apiKey.trimmingCharacters(in: .whitespacesAndNewlines), for: HostawayClient.apiKeyKey)
                    Task {
                        await HostawayClient.shared.resetToken()
                        saved = true
                        onSaved()
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(accountId.isEmpty || apiKey.isEmpty)
                if saved { Label("Enregistré", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
            }
        }
        .frame(maxWidth: 520, alignment: .leading)
    }
}

struct SettingsView: View {
    @EnvironmentObject var store: AppStore
    @State private var newName = ""
    @State private var newURL = ""

    var body: some View {
        TabView {
            CredentialsForm()
                .padding(20)
                .tabItem { Label("Hostaway", systemImage: "key.fill") }

            StripeKeyForm { Task { await store.stripe.refresh() } }
                .padding(20)
                .tabItem { Label("Stripe", systemImage: "creditcard.fill") }

            sitesTab
                .padding(20)
                .tabItem { Label("Sites", systemImage: "globe") }
        }
        .frame(width: 760, height: 560)
    }

    private var sitesTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Cochez les sites à afficher et changez leur page de départ si besoin. Les changements d'adresse s'appliquent au prochain lancement. « Rester connecté » maintient une activité sur le site tant que l'app est ouverte.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            ScrollView {
                VStack(spacing: 8) {
                    ForEach($store.sites) { $site in
                        HStack(spacing: 10) {
                            Toggle("", isOn: $site.enabled).labelsHidden()
                            SiteIcon(site: site, size: 20)
                            TextField("Nom", text: $site.name)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 160)
                            TextField("Adresse", text: $site.url).textFieldStyle(.roundedBorder)
                            Toggle("Rester connecté", isOn: $site.keepConnected)
                                .toggleStyle(.checkbox)
                                .fixedSize()
                                .help("Évite la déconnexion automatique après une période d'inactivité")
                            if site.isCustom {
                                Button {
                                    store.removeSite(site)
                                } label: { Image(systemName: "trash") }
                                    .buttonStyle(.borderless)
                                    .help("Retirer ce site")
                            }
                        }
                    }
                }
            }

            GroupBox("Ajouter un site") {
                HStack {
                    TextField("Nom (ex. Instagram Villa Mana)", text: $newName)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 220)
                    TextField("Adresse (ex. instagram.com/villamana)", text: $newURL)
                        .textFieldStyle(.roundedBorder)
                    Button("Ajouter") {
                        store.addSite(name: newName, url: newURL)
                        newName = ""
                        newURL = ""
                    }
                    .disabled(newName.isEmpty || newURL.isEmpty)
                }
                .padding(4)
            }

            HStack {
                Button("Enregistrer") { store.saveSites() }
                    .keyboardShortcut(.defaultAction)
                Button("Rétablir les sites par défaut") {
                    store.sites = Site.defaults
                    store.saveSites()
                }
            }
        }
    }
}
