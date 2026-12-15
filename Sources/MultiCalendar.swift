import SwiftUI

/// Une nuit du calendrier Hostaway d'un logement.
struct CalendarDay {
    let date: Date?
    let price: Double?
    let available: Bool

    init(_ j: JSON) {
        date = DateParse.day(j.str("date"))
        price = j.num("price")
        let status = (j.str("status") ?? "").lowercased()
        if let a = j.num("isAvailable") {
            available = a != 0
        } else {
            available = status.isEmpty || status == "available"
        }
    }
}

extension Reservation {
    var channelColor: Color {
        switch channel {
        case "Airbnb": return Color(red: 1.0, green: 0.22, blue: 0.36)
        case "Booking": return Color(red: 0.0, green: 0.21, blue: 0.5)
        case "Abritel": return Color(red: 0.07, green: 0.45, blue: 0.75)
        case "HomeExchange": return Color(red: 0.0, green: 0.65, blue: 0.6)
        default: return Color(red: 0.95, green: 0.55, blue: 0.1)
        }
    }
}

/// Vue « Multi » : une ligne par logement, une colonne par nuit.
struct MultiCalendarView: View {
    @ObservedObject var model: DashboardModel

    private let cellW: CGFloat = 64
    private let rowH: CGFloat = 54
    private let nameW: CGFloat = 190

    private var days: [Date] {
        (0..<model.calendarDays).compactMap {
            Calendar.current.date(byAdding: .day, value: $0, to: model.calendarStart)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionTitle(title: "Calendrier", icon: "calendar.day.timeline.left")
                if model.calendarLoading { ProgressView().controlSize(.small) }
                Spacer()
                Picker("", selection: Binding(get: { model.calendarDays },
                                              set: { model.calendarDays = $0; Task { await model.loadCalendar() } })) {
                    Text("7 jours").tag(7)
                    Text("14 jours").tag(14)
                    Text("30 jours").tag(30)
                }
                .pickerStyle(.segmented)
                .frame(width: 240)
                .labelsHidden()
                Button { model.shiftCalendar(by: -7) } label: { Image(systemName: "chevron.left") }
                Button("Aujourd'hui") { model.resetCalendar() }
                Button { model.shiftCalendar(by: 7) } label: { Image(systemName: "chevron.right") }
            }

            HStack(alignment: .top, spacing: 0) {
                // Colonne des logements
                VStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(width: nameW, height: 40)
                    ForEach(model.listings) { listing in
                        HStack(spacing: 8) {
                            ListingPhoto(url: listing.photo, width: 46, height: 36, corner: 6)
                            Text(listing.name).font(.callout.weight(.medium)).lineLimit(2)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 8)
                        .frame(width: nameW, height: rowH)
                        Divider()
                    }
                }

                ScrollView(.horizontal, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 0) {
                        dayHeader
                        ForEach(model.listings) { listing in
                            row(for: listing)
                            Divider()
                        }
                    }
                }
            }
            .padding(12)
            .background(CardBackground())

            HStack(spacing: 14) {
                legend(color: Color(red: 1.0, green: 0.22, blue: 0.36), "Airbnb")
                legend(color: Color(red: 0.0, green: 0.21, blue: 0.5), "Booking")
                legend(color: Color(red: 0.07, green: 0.45, blue: 0.75), "Abritel")
                legend(color: Color(red: 0.0, green: 0.65, blue: 0.6), "HomeExchange")
                legend(color: Color(red: 0.95, green: 0.55, blue: 0.1), "Direct / autre")
                HStack(spacing: 4) {
                    Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.secondary)
                    Text("Bloqué").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func legend(color: Color, _ text: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 12, height: 8)
            Text(text).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var dayHeader: some View {
        HStack(spacing: 0) {
            ForEach(days, id: \.self) { day in
                let isToday = Calendar.current.isDateInToday(day)
                VStack(spacing: 1) {
                    Text(day.formatted(.dateTime.weekday(.abbreviated)).capitalized)
                        .font(.caption2).foregroundStyle(.secondary)
                    Text(day.formatted(.dateTime.day()))
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(isToday ? Color.white : Color.primary)
                        .frame(width: 26, height: 22)
                        .background(Circle().fill(isToday ? Color.red : Color.clear))
                }
                .frame(width: cellW, height: 40)
            }
        }
    }

    private func isWeekend(_ d: Date) -> Bool { Calendar.current.isDateInWeekend(d) }

    private func covered(_ day: Date, by stays: [Reservation]) -> Bool {
        stays.contains { r in
            guard let a = r.arrival, let d = r.departure else { return false }
            return day >= a && day < d
        }
    }

    @ViewBuilder
    private func row(for listing: Listing) -> some View {
        let stays = model.stays.filter { $0.listingId == listing.id }
        let nights = model.calendar[listing.id] ?? []
        let cal = Calendar.current

        ZStack(alignment: .topLeading) {
            // Cases : prix ou blocage
            HStack(spacing: 0) {
                ForEach(days, id: \.self) { day in
                    let info = nights.first { night in
                        guard let nd = night.date else { return false }
                        return cal.isDate(nd, inSameDayAs: day)
                    }
                    let busy = covered(day, by: stays)
                    ZStack {
                        Rectangle().fill(isWeekend(day) ? Color.gray.opacity(0.06) : Color.clear)
                        if !busy, let info {
                            if info.available {
                                if let p = info.price {
                                    Text("\(Int(p)) €").font(.caption2).foregroundStyle(.secondary)
                                }
                            } else {
                                Rectangle().fill(Color.gray.opacity(0.18))
                                Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .frame(width: cellW, height: rowH)
                    .overlay(Rectangle().frame(width: 0.5).foregroundStyle(Color.gray.opacity(0.2)), alignment: .trailing)
                }
            }

            // Séjours
            ForEach(stays) { r in
                if let bar = barFrame(r) {
                    HStack(spacing: 5) {
                        Avatar(name: r.displayName, url: r.guestPicture, size: 22)
                        Text(r.displayName).font(.caption.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 4)
                    .frame(width: bar.width, height: rowH - 18)
                    .background(RoundedRectangle(cornerRadius: 9).fill(r.channelColor))
                    .offset(x: bar.x, y: 9)
                    .help("\(r.displayName) · \(r.channel) · \(r.nights) nuit(s)")
                }
            }
        }
        .frame(width: cellW * CGFloat(days.count), height: rowH, alignment: .topLeading)
        .clipped()
    }

    /// Position de la barre d'un séjour : de midi le jour d'arrivée à midi le jour de départ.
    private func barFrame(_ r: Reservation) -> (x: CGFloat, width: CGFloat)? {
        guard let a = r.arrival, let d = r.departure else { return nil }
        let cal = Calendar.current
        let startIdx = CGFloat(cal.dateComponents([.day], from: model.calendarStart, to: a).day ?? 0)
        let endIdx = CGFloat(cal.dateComponents([.day], from: model.calendarStart, to: d).day ?? 0)
        let total = CGFloat(days.count)
        let x0 = max(-0.5, startIdx) * cellW + cellW / 2
        let x1 = min(total + 0.5, endIdx) * cellW + cellW / 2
        guard x1 > 0, x0 < total * cellW else { return nil }
        return (x0 + 2, max(20, x1 - x0 - 4))
    }
}
