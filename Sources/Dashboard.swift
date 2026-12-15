import SwiftUI
import Combine

@MainActor
final class DashboardModel: ObservableObject {
    @Published var arrivals: [Reservation] = []
    @Published var departures: [Reservation] = []
    @Published var current: [Reservation] = []
    @Published var upcoming: [Reservation] = []
    @Published var conversations: [Conversation] = []
    @Published var listings: [Listing] = []
    @Published var loading = false
    @Published var error: String?
    @Published var lastUpdate: Date?
    @Published var hasCredentials = Keychain.get(HostawayClient.apiKeyKey) != nil
    // Calendrier multi-logements
    @Published var calendarDays = 14
    @Published var calendarStart = Calendar.current.startOfDay(for: Date())
    @Published var calendar: [String: [CalendarDay]] = [:]
    @Published var stays: [Reservation] = []
    @Published var calendarLoading = false

    func listing(_ id: String) -> Listing? { listings.first { $0.id == id } }

    func refresh() async {
        hasCredentials = Keychain.get(HostawayClient.apiKeyKey) != nil
        guard hasCredentials else { return }
        loading = true
        error = nil
        defer { loading = false }

        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let t = DateParse.apiDay(today)
        let tomorrow = DateParse.apiDay(cal.date(byAdding: .day, value: 1, to: today)!)
        let in14 = DateParse.apiDay(cal.date(byAdding: .day, value: 14, to: today)!)
        let api = HostawayClient.shared

        do {
            async let l = api.get("listings", ["limit": "100"])
            async let a = api.get("reservations", ["arrivalStartDate": t, "arrivalEndDate": t, "limit": "100"])
            async let d = api.get("reservations", ["departureStartDate": t, "departureEndDate": t, "limit": "100"])
            async let c = api.get("reservations", ["arrivalEndDate": t, "departureStartDate": tomorrow, "limit": "100"])
            async let u = api.get("reservations", ["arrivalStartDate": tomorrow, "arrivalEndDate": in14,
                                                   "sortOrder": "arrivalDate", "limit": "100"])
            async let m = api.get("conversations", ["limit": "15", "includeResources": "1"])

            listings = try await l.map(Listing.init)
            arrivals = try await a.map(Reservation.init).filter(\.isActive)
            departures = try await d.map(Reservation.init).filter(\.isActive)
            current = try await c.map(Reservation.init).filter(\.isActive)
            upcoming = try await u.map(Reservation.init).filter(\.isActive)
                .sorted { ($0.arrival ?? .distantFuture) < ($1.arrival ?? .distantFuture) }
            conversations = try await m.map(Conversation.init)
                .sorted { ($0.lastDate ?? .distantPast) > ($1.lastDate ?? .distantPast) }
            lastUpdate = Date()
        } catch {
            self.error = error.localizedDescription
        }
        await loadCalendar()
    }

    /// Charge prix, blocages et séjours de chaque logement sur la période affichée.
    func loadCalendar() async {
        guard hasCredentials, !listings.isEmpty else { return }
        calendarLoading = true
        defer { calendarLoading = false }
        let cal = Calendar.current
        let start = calendarStart
        let end = cal.date(byAdding: .day, value: calendarDays, to: start)!
        let s = DateParse.apiDay(start), e = DateParse.apiDay(end)
        let api = HostawayClient.shared
        do {
            async let r = api.get("reservations", ["departureStartDate": s, "arrivalEndDate": e, "limit": "200"])
            var result: [String: [CalendarDay]] = [:]
            try await withThrowingTaskGroup(of: (String, [CalendarDay]).self) { group in
                for listing in listings {
                    let id = listing.id
                    group.addTask {
                        let days = try await api.get("listings/\(id)/calendar", ["startDate": s, "endDate": e])
                        return (id, days.map(CalendarDay.init))
                    }
                }
                for try await (id, days) in group { result[id] = days }
            }
            calendar = result
            stays = try await r.map(Reservation.init).filter(\.isActive)
        } catch {
            self.error = error.localizedDescription
        }
    }

    func shiftCalendar(by days: Int) {
        calendarStart = Calendar.current.date(byAdding: .day, value: days, to: calendarStart)!
        Task { await loadCalendar() }
    }

    func resetCalendar() {
        calendarStart = Calendar.current.startOfDay(for: Date())
        Task { await loadCalendar() }
    }

    /// État du jour pour un logement.
    func status(of listing: Listing) -> (label: String, color: Color, detail: String) {
        let arriving = arrivals.first { $0.listingId == listing.id }
        let leaving = departures.first { $0.listingId == listing.id }
        if let arriving, leaving != nil {
            return ("Départ + arrivée", .purple, "Arrive : \(arriving.displayName)")
        }
        if let arriving {
            return ("Arrivée aujourd'hui", .green, arriving.displayName)
        }
        if let leaving {
            return ("Départ aujourd'hui", .orange, leaving.displayName)
        }
        if let stay = current.first(where: { $0.listingId == listing.id }) {
            let until = stay.departure.map { " jusqu'au \($0.formatted(.dateTime.day().month()))" } ?? ""
            return ("Occupé", .blue, stay.displayName + until)
        }
        if let next = upcoming.first(where: { $0.listingId == listing.id }), let date = next.arrival {
            return ("Libre", .gray, "Prochaine arrivée : \(date.formatted(.dateTime.weekday(.abbreviated).day().month()))")
        }
        return ("Libre", .gray, "Rien de prévu sous 14 jours")
    }
}

extension Reservation {
    var displayName: String { guestName.isEmpty ? "Voyageur" : guestName }
}

// MARK: Écran d'accueil

struct DashboardView: View {
    @EnvironmentObject var store: AppStore
    @ObservedObject var model: DashboardModel
    @State private var openConversation: Conversation?
    private let timer = Timer.publish(every: 600, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                hero

                if !model.hasCredentials {
                    CredentialsForm { Task { await model.refresh() } }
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
                        StatTile(title: "Arrivées aujourd'hui", value: model.arrivals.count, icon: "figure.walk.arrival", colors: [.green, .mint])
                        StatTile(title: "Départs aujourd'hui", value: model.departures.count, icon: "figure.walk.departure", colors: [.orange, .yellow])
                        StatTile(title: "Séjours en cours", value: model.current.count, icon: "bed.double.fill", colors: [.blue, .cyan])
                        StatTile(title: "Arrivées sous 14 jours", value: model.upcoming.count, icon: "calendar", colors: [.purple, .pink])
                    }

                    if !model.listings.isEmpty {
                        SectionTitle(title: "Mes logements", icon: "house.and.flag.fill")
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 14) {
                                ForEach(model.listings) { listing in
                                    ListingCard(listing: listing, status: model.status(of: listing))
                                }
                            }
                            .padding(.bottom, 6)
                        }
                    }

                    if !model.listings.isEmpty {
                        MultiCalendarView(model: model)
                    }

                    HStack(alignment: .top, spacing: 16) {
                        Card(title: "Arrivées du jour", icon: "figure.walk.arrival", tint: .green) {
                            ReservationList(items: model.arrivals, model: model, empty: "Aucune arrivée aujourd'hui", emptyIcon: "sun.max")
                        }
                        Card(title: "Départs du jour", icon: "figure.walk.departure", tint: .orange) {
                            ReservationList(items: model.departures, model: model, empty: "Aucun départ aujourd'hui", emptyIcon: "cup.and.saucer")
                        }
                    }

                    HStack(alignment: .top, spacing: 16) {
                        Card(title: "Prochaines arrivées", icon: "calendar", tint: .purple) {
                            ReservationList(items: model.upcoming, model: model, empty: "Aucune arrivée sous 14 jours",
                                            emptyIcon: "calendar.badge.clock", showDate: true)
                        }
                        Card(title: "Messages récents", icon: "bubble.left.and.bubble.right.fill", tint: .blue) {
                            if model.conversations.isEmpty {
                                EmptyState(icon: "tray", text: "Aucun message")
                            } else {
                                ForEach(model.conversations) { conv in
                                    Button { openConversation = conv } label: {
                                        ConversationRow(conv: conv, listing: model.listing(conv.listingId))
                                    }
                                    .buttonStyle(.plain)
                                }
                                Button { store.open(siteId: "hostaway") } label: {
                                    Label("Répondre dans Hostaway", systemImage: "arrowshape.turn.up.left.fill")
                                }
                                .padding(.top, 4)
                            }
                        }
                    }
                }

                quickLinks
            }
            .padding(24)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .task { await model.refresh() }
        .onReceive(timer) { _ in Task { await model.refresh() } }
        .sheet(item: $openConversation) { conv in
            ConversationSheet(conversation: conv) {
                openConversation = nil
                store.open(siteId: "hostaway")
            }
        }
    }

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        return h >= 18 ? "Bonsoir" : "Bonjour"
    }

    private var summary: String {
        guard model.hasCredentials else { return "Connectez Hostaway pour voir votre journée." }
        let a = model.arrivals.count, d = model.departures.count
        if a == 0 && d == 0 { return "Journée calme : aucune arrivée ni départ aujourd'hui." }
        let parts = [a > 0 ? "\(a) arrivée\(a > 1 ? "s" : "")" : nil,
                     d > 0 ? "\(d) départ\(d > 1 ? "s" : "")" : nil].compactMap { $0 }
        return parts.joined(separator: " et ") + " aujourd'hui."
    }

    private var hero: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 6) {
                Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide)).capitalized)
                    .font(.subheadline.weight(.medium)).opacity(0.85)
                Text(greeting).font(.system(size: 34, weight: .bold, design: .rounded))
                Text(summary).font(.title3)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 8) {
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
                LinearGradient(colors: [Color(red: 1.0, green: 0.45, blue: 0.35), Color(red: 0.85, green: 0.25, blue: 0.5)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: "house.lodge.fill")
                    .font(.system(size: 120))
                    .foregroundStyle(Color.white.opacity(0.12))
                    .offset(x: -20, y: 20)
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private var quickLinks: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Accès rapide", icon: "square.grid.2x2.fill")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 12)], spacing: 12) {
                ForEach(store.sites(in: .location)) { site in
                    Button { store.open(siteId: site.id) } label: {
                        VStack(spacing: 8) {
                            SiteIcon(site: site, size: 40)
                            Text(site.name).font(.callout.weight(.medium)).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(CardBackground())
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(HoverButtonStyle())
                }
            }
        }
    }
}

// MARK: Composants

struct CardBackground: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 14)
            .fill(Color(nsColor: .controlBackgroundColor))
            .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
    }
}

struct HoverButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        HoverScale(label: configuration.label, pressed: configuration.isPressed)
    }
}

/// Grossit légèrement au survol de la souris.
struct HoverScale<Content: View>: View {
    let label: Content
    let pressed: Bool
    @State private var hovering = false

    var body: some View {
        label
            .scaleEffect(pressed ? 0.97 : (hovering ? 1.03 : 1))
            .animation(.easeOut(duration: 0.15), value: hovering)
            .onHover { hovering = $0 }
    }
}

struct SectionTitle: View {
    let title: String
    let icon: String
    var body: some View {
        Label(title, systemImage: icon).font(.title3.bold())
    }
}

struct EmptyState: View {
    let icon: String
    let text: String
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.title2).foregroundStyle(.secondary)
            Text(text).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.vertical, 16)
    }
}

struct StatTile: View {
    let title: String
    let value: Int
    let icon: String
    let colors: [Color]

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 42, height: 42)
                .background(Circle().fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)))
            VStack(alignment: .leading, spacing: 0) {
                Text("\(value)").font(.system(size: 28, weight: .bold, design: .rounded))
                Text(title).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(CardBackground())
    }
}

struct Card<Content: View>: View {
    let title: String
    let icon: String
    let tint: Color
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label {
                Text(title).font(.headline)
            } icon: {
                Image(systemName: icon).foregroundStyle(tint)
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(16)
        .background(CardBackground())
    }
}

/// Photo d'un logement, avec une illustration de secours.
struct ListingPhoto: View {
    let url: URL?
    var width: CGFloat
    var height: CGFloat
    var corner: CGFloat = 10

    var body: some View {
        AsyncImage(url: url) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                ZStack {
                    LinearGradient(colors: [Color.orange.opacity(0.35), Color.pink.opacity(0.35)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "house.fill").font(.system(size: min(width, height) * 0.35))
                        .foregroundStyle(Color.white.opacity(0.9))
                }
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: corner))
    }
}

/// Photo du voyageur, ou ses initiales dans un cercle coloré.
struct Avatar: View {
    let name: String
    let url: URL?
    var size: CGFloat = 34

    private var initials: String {
        let parts = name.split(separator: " ").prefix(2)
        let s = parts.compactMap { $0.first.map { String($0) } }.joined().uppercased()
        return s.isEmpty ? "?" : s
    }
    private var color: Color {
        let palette: [Color] = [.pink, .orange, .teal, .indigo, .purple, .green, .blue, .red]
        let sum = name.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return palette[sum % palette.count]
    }

    var body: some View {
        AsyncImage(url: url) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else {
                Text(initials)
                    .font(.system(size: size * 0.38, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: size, height: size)
                    .background(color)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(Color(nsColor: .controlBackgroundColor), lineWidth: 2))
    }
}

struct ListingCard: View {
    let listing: Listing
    let status: (label: String, color: Color, detail: String)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                ListingPhoto(url: listing.photo, width: 230, height: 140, corner: 0)
                Text(status.label)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Capsule().fill(status.color))
                    .padding(8)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(listing.name).font(.headline).lineLimit(1)
                if !listing.city.isEmpty {
                    Label(listing.city, systemImage: "mappin.and.ellipse")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text(status.detail).font(.caption).lineLimit(1)
            }
            .padding(10)
        }
        .frame(width: 230)
        .background(CardBackground())
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

struct ReservationList: View {
    let items: [Reservation]
    let model: DashboardModel
    let empty: String
    let emptyIcon: String
    var showDate = false

    var body: some View {
        if items.isEmpty {
            EmptyState(icon: emptyIcon, text: empty)
        } else {
            VStack(spacing: 10) {
                ForEach(items) { r in
                    ReservationRow(reservation: r, listing: model.listing(r.listingId), showDate: showDate)
                }
            }
        }
    }
}

struct ReservationRow: View {
    let reservation: Reservation
    let listing: Listing?
    let showDate: Bool

    var body: some View {
        HStack(spacing: 12) {
            if showDate, let a = reservation.arrival {
                VStack(spacing: 0) {
                    Text(a.formatted(.dateTime.month(.abbreviated)).uppercased())
                        .font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 2)
                        .background(Color.red)
                    Text(a.formatted(.dateTime.day()))
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .frame(maxHeight: .infinity)
                }
                .frame(width: 42, height: 46)
                .background(Color(nsColor: .textBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.gray.opacity(0.3)))
            }
            ZStack(alignment: .bottomTrailing) {
                ListingPhoto(url: listing?.photo, width: 56, height: 46, corner: 8)
                Avatar(name: reservation.displayName, url: reservation.guestPicture, size: 24)
                    .offset(x: 6, y: 6)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(reservation.displayName).fontWeight(.semibold)
                Text(listing?.name ?? reservation.listingName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                HStack(spacing: 8) {
                    if reservation.nights > 0 {
                        Label("\(reservation.nights) nuit\(reservation.nights > 1 ? "s" : "")", systemImage: "moon.fill")
                    }
                    if reservation.guests > 0 {
                        Label("\(reservation.guests)", systemImage: "person.2.fill")
                    }
                }
                .font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            ChannelBadge(channel: reservation.channel)
        }
        .padding(.leading, showDate ? 0 : 2)
    }
}

struct ChannelBadge: View {
    let channel: String

    private var site: Site? {
        let id: String
        switch channel {
        case "Airbnb": id = "airbnb"
        case "Booking": id = "booking"
        case "Abritel": id = "abritel"
        case "HomeExchange": id = "homeexchange"
        default: return nil
        }
        return Site.defaults.first { $0.id == id }
    }

    var body: some View {
        HStack(spacing: 4) {
            if let site {
                SiteIcon(site: site, size: 14)
            } else {
                Image(systemName: "person.crop.circle.badge.checkmark").font(.caption2)
            }
            Text(channel).font(.caption2.weight(.semibold))
        }
        .padding(.horizontal, 7).padding(.vertical, 3)
        .background(Capsule().fill((site?.color ?? .gray).opacity(0.13)))
        .foregroundStyle(site?.color ?? .gray)
    }
}

struct ConversationRow: View {
    let conv: Conversation
    let listing: Listing?
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            Avatar(name: conv.guestName.isEmpty ? "Voyageur" : conv.guestName, url: conv.guestPicture)
            VStack(alignment: .leading, spacing: 2) {
                Text(conv.guestName.isEmpty ? "Voyageur" : conv.guestName).fontWeight(.semibold)
                let place = listing?.name ?? conv.listingName
                if !place.isEmpty {
                    Text(place).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
            if let d = conv.lastDate {
                Text(d.formatted(.relative(presentation: .named))).font(.caption).foregroundStyle(.secondary)
            }
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(hovering ? Color.gray.opacity(0.12) : .clear))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}

struct ConversationSheet: View {
    let conversation: Conversation
    let openHostaway: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var messages: [Message] = []
    @State private var error: String?
    @State private var loading = true

    private var name: String { conversation.guestName.isEmpty ? "Voyageur" : conversation.guestName }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Avatar(name: name, url: conversation.guestPicture, size: 40)
                VStack(alignment: .leading) {
                    Text(name).font(.title2.bold())
                    if !conversation.listingName.isEmpty {
                        Text(conversation.listingName).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button("Fermer") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding()
            Divider()
            ScrollView {
                VStack(spacing: 10) {
                    if loading { ProgressView().padding() }
                    if let error { Text(error).foregroundStyle(.orange) }
                    ForEach(messages) { msg in
                        HStack(alignment: .bottom, spacing: 8) {
                            if msg.incoming {
                                Avatar(name: name, url: conversation.guestPicture, size: 24)
                            } else {
                                Spacer(minLength: 60)
                            }
                            VStack(alignment: msg.incoming ? .leading : .trailing, spacing: 4) {
                                Text(msg.body)
                                    .textSelection(.enabled)
                                    .padding(10)
                                    .foregroundStyle(msg.incoming ? Color.primary : Color.white)
                                    .background(RoundedRectangle(cornerRadius: 14)
                                        .fill(msg.incoming ? Color.gray.opacity(0.15) : Color.accentColor))
                                if let d = msg.date {
                                    Text(d.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            if msg.incoming { Spacer(minLength: 60) }
                        }
                    }
                }
                .padding()
            }
            Divider()
            HStack {
                Spacer()
                Button(action: openHostaway) {
                    Label("Répondre dans Hostaway", systemImage: "arrowshape.turn.up.left.fill")
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 580, height: 620)
        .task {
            do {
                let raw = try await HostawayClient.shared.get("conversations/\(conversation.id)/messages",
                                                              ["limit": "50", "sortOrder": "desc"])
                messages = raw.map(Message.init)
                    .filter { !$0.body.isEmpty }
                    .sorted { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }
            } catch {
                self.error = error.localizedDescription
            }
            loading = false
        }
    }
}
