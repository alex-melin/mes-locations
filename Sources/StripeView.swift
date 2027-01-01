import SwiftUI

/// Saisie de la clé API Stripe (rangée dans le Trousseau).
struct StripeKeyForm: View {
    var onSaved: () -> Void = {}
    @State private var key = Keychain.get(StripeClient.keyAccount) ?? ""
    @State private var saved = false

    private var trimmed: String { key.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var looksValid: Bool {
        ["rk_live_", "rk_test_", "sk_live_", "sk_test_"].contains { trimmed.hasPrefix($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Connexion à Stripe", systemImage: "creditcard.fill").font(.headline)
            Text("Dans Stripe : Développeurs › Clés API › Créer une clé restreinte. Donnez-lui un nom (« Mes Locations »), choisissez « Lecture » pour Solde, Virements (Payouts) et Paiements (Charges), laissez le reste sur « Aucun », puis copiez la clé (elle commence par rk_live_). L'app ne peut rien modifier dans Stripe avec cette clé.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Link("Ouvrir la page des clés API Stripe", destination: URL(string: "https://dashboard.stripe.com/apikeys")!)
                .font(.callout)
            SecureField("Clé restreinte (rk_live_…)", text: $key)
                .textFieldStyle(.roundedBorder)
            if !trimmed.isEmpty && !looksValid {
                Label("Cette clé ne ressemble pas à une clé Stripe (rk_live_… ou sk_live_…).", systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange)
            }
            if trimmed.hasPrefix("sk_") {
                Label("Une clé restreinte (rk_) est plus sûre qu'une clé secrète complète.", systemImage: "lock.shield")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Button("Enregistrer") {
                    Keychain.set(trimmed, for: StripeClient.keyAccount)
                    saved = true
                    onSaved()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!looksValid)
                if StripeClient.hasKey {
                    Button("Retirer la clé") {
                        Keychain.set("", for: StripeClient.keyAccount)
                        key = ""
                        saved = false
                        onSaved()
                    }
                }
                if saved { Label("Enregistré", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
            }
        }
        .frame(maxWidth: 560, alignment: .leading)
    }
}

/// Page « Stripe » : solde, virements et derniers paiements.
struct StripeView: View {
    static let selectionId = "stripe-paiements"
    @EnvironmentObject var store: AppStore
    @ObservedObject var model: StripeModel
    private let timer = Timer.publish(every: 600, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                hero

                if !model.hasKey {
                    StripeKeyForm { Task { await model.refresh() } }
                        .padding(20)
                        .background(CardBackground())
                } else {
                    if let error = model.error {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Color.orange.opacity(0.15)))
                    }

                    HStack(spacing: 14) {
                        MoneyTile(title: "Disponible", amounts: model.available, icon: "eurosign.circle.fill", colors: [.green, .mint])
                        MoneyTile(title: "En attente", amounts: model.pending, icon: "hourglass", colors: [.orange, .yellow])
                        MoneyTile(title: "Encaissé ce mois-ci (\(model.monthCount) paiement\(model.monthCount > 1 ? "s" : ""))",
                                  amounts: model.monthTotal, icon: "chart.bar.fill", colors: [.purple, .pink])
                        nextPayoutTile
                    }

                    HStack(alignment: .top, spacing: 16) {
                        Card(title: "Derniers paiements", icon: "creditcard.fill", tint: .purple) {
                            if model.charges.isEmpty {
                                EmptyState(icon: "tray", text: "Aucun paiement")
                            } else {
                                ForEach(model.charges) { StripeChargeRow(charge: $0) }
                            }
                        }
                        .frame(minWidth: 380)
                        Card(title: "Virements vers la banque", icon: "building.columns.fill", tint: .blue) {
                            if model.payouts.isEmpty {
                                EmptyState(icon: "tray", text: "Aucun virement")
                            } else {
                                ForEach(model.payouts) { StripePayoutRow(payout: $0) }
                            }
                        }
                    }
                }
            }
            .padding(24)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .task { await model.refresh() }
        .onReceive(timer) { _ in Task { await model.refresh() } }
    }

    private var nextPayoutTile: some View {
        let p = model.nextPayout
        return MoneyTile(title: p?.arrival.map { "Prochain virement · \($0.formatted(.dateTime.day().month(.abbreviated)))" }
                                ?? "Prochain virement",
                         amounts: p.map { [StripeAmount(amount: $0.amount, currency: $0.currency)] } ?? [],
                         icon: "arrow.down.to.line.circle.fill", colors: [.blue, .cyan],
                         placeholder: "Aucun prévu")
    }

    private var hero: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Stripe").font(.system(size: 34, weight: .bold, design: .rounded))
                Text("Paiements reçus et virements vers votre banque.").font(.title3)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 8) {
                HStack(spacing: 8) {
                    Button { store.open(siteId: "stripe") } label: {
                        Label("Tableau de bord Stripe", systemImage: "safari")
                            .padding(.horizontal, 14).padding(.vertical, 7)
                            .background(Capsule().fill(Color.white.opacity(0.25)))
                    }
                    .buttonStyle(.plain)
                    if model.hasKey {
                        Button {
                            Task { await model.refresh() }
                        } label: {
                            HStack(spacing: 6) {
                                if model.loading { ProgressView().controlSize(.small) }
                                else { Image(systemName: "arrow.clockwise") }
                                Text("Actualiser")
                            }
                            .padding(.horizontal, 14).padding(.vertical, 7)
                            .background(Capsule().fill(Color.white.opacity(0.25)))
                        }
                        .buttonStyle(.plain)
                        .disabled(model.loading)
                    }
                }
                if let last = model.lastUpdate {
                    Text("Mis à jour à \(last.formatted(date: .omitted, time: .shortened))")
                        .font(.caption).opacity(0.85)
                }
            }
        }
        .foregroundStyle(.white)
        .padding(24)
        .background(
            ZStack(alignment: .bottomTrailing) {
                LinearGradient(colors: [Color(red: 0.39, green: 0.36, blue: 1.0), Color(red: 0.55, green: 0.3, blue: 0.95)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "creditcard.fill")
                    .font(.system(size: 120))
                    .foregroundStyle(Color.white.opacity(0.12))
                    .offset(x: -20, y: 20)
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }
}

/// Tuile avec un ou plusieurs montants (une ligne par devise).
struct MoneyTile: View {
    let title: String
    let amounts: [StripeAmount]
    let icon: String
    let colors: [Color]
    var placeholder: String = StripeAmount.format(0, "eur")

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 42, height: 42)
                .background(Circle().fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)))
            VStack(alignment: .leading, spacing: 0) {
                if amounts.isEmpty {
                    Text(placeholder).font(.system(size: 22, weight: .bold, design: .rounded))
                } else {
                    ForEach(amounts) { a in
                        Text(a.formatted).font(.system(size: 22, weight: .bold, design: .rounded))
                            .lineLimit(1).minimumScaleFactor(0.6)
                    }
                }
                Text(title).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(CardBackground())
    }
}

struct StatusPill: View {
    let text: String
    let color: Color
    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.15)))
    }
}

struct StripeChargeRow: View {
    let charge: StripeCharge
    var body: some View {
        let s = charge.statusLabel
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(charge.customer.isEmpty ? charge.label : charge.customer)
                    .font(.callout.weight(.medium)).lineLimit(1)
                Text(charge.customer.isEmpty
                     ? charge.created.formatted(date: .abbreviated, time: .shortened)
                     : "\(charge.label) · \(charge.created.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 6)
            StatusPill(text: s.0, color: s.1)
            Text(charge.formatted).font(.callout.weight(.semibold)).monospacedDigit()
        }
        .padding(.vertical, 3)
    }
}

struct StripePayoutRow: View {
    let payout: StripePayout
    var body: some View {
        let s = payout.statusLabel
        HStack(spacing: 10) {
            Image(systemName: "arrow.down.to.line").foregroundStyle(.secondary)
            Text(payout.arrival?.formatted(date: .abbreviated, time: .omitted) ?? "—")
                .font(.callout)
            Spacer(minLength: 6)
            StatusPill(text: s.0, color: s.1)
            Text(payout.formatted).font(.callout.weight(.semibold)).monospacedDigit()
        }
        .padding(.vertical, 3)
    }
}
