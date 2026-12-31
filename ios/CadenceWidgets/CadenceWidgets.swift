import AppIntents
import SwiftUI
import WidgetKit

private let shared = UserDefaults(suiteName: "group.com.maxkendall.cadence")!
private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .autoupdatingCurrent
    return calendar
}()

private func dayStart(_ minutes: Int?) -> Int {
    guard let minutes, (0..<1440).contains(minutes) else { return 240 }
    return minutes
}

private func habitDay(_ date: Date, startMinutes: Int?) -> Date {
    let parts = calendar.dateComponents([.hour, .minute], from: date)
    let midnight = calendar.startOfDay(for: date)
    if parts.hour! * 60 + parts.minute! < dayStart(startMinutes) {
        return calendar.date(byAdding: .day, value: -1, to: midnight)!
    }
    return midnight
}

private func key(_ date: Date) -> String {
    let parts = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
}

struct Habit: Decodable, Identifiable {
    let id, name, start: String
    let days: [Int]
    let log: Set<String>
    let color: Int
    let icon: Int?
}

struct ChecklistItem: Decodable {
    let id: String
    let included: Bool
}

struct Journal: Decodable {
    let checklist: [ChecklistItem]?
    var selected: [Habit] {
        guard let checklist else { return habits }
        let byID = Dictionary(uniqueKeysWithValues: habits.map { ($0.id, $0) })
        return checklist.compactMap { $0.included ? byID[$0.id] : nil }
    }
    let habits: [Habit]
    let palette: [Int]
    let featured: String?
    let dayStartMinutes: Int?
    static func load() -> Journal? {
        guard let data = shared.string(forKey: "journal")?.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(Journal.self, from: data)
    }
    func tint(_ h: Habit) -> Color {
        let c = palette[h.color]
        return Color(red: Double((c >> 16) & 255) / 255,
                     green: Double((c >> 8) & 255) / 255, blue: Double(c & 255) / 255)
    }
}

struct ToggleHabit: AppIntent {
    static var title: LocalizedStringResource = "Check in or undo"
    @Parameter(title: "Habit") var id: String
    init() {}
    init(_ id: String) { self.id = id }

    func perform() async throws -> some IntentResult {
        guard let data = shared.string(forKey: "journal")?.data(using: .utf8),
              var root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              var habits = root["habits"] as? [[String: Any]],
              let i = habits.firstIndex(where: { $0["id"] as? String == id }),
              var dates = habits[i]["log"] as? [String] else { return .result() }
        let date = key(habitDay(Date(), startMinutes: root["dayStartMinutes"] as? Int))
        if let index = dates.firstIndex(of: date) { dates.remove(at: index) }
        else {
            dates.append(date)
            if let start = habits[i]["start"] as? String, date < start {
                habits[i]["start"] = date
            }
        }
        habits[i]["log"] = dates
        root["habits"] = habits
        let output = try JSONSerialization.data(withJSONObject: root)
        shared.set(String(decoding: output, as: UTF8.self), forKey: "journal")
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

struct Entry: TimelineEntry {
    let date: Date
    let journal: Journal?
    let page = shared.integer(forKey: "checklistPage")
    var day: Date { habitDay(date, startMinutes: journal?.dayStartMinutes) }
    var weekday: Int { (calendar.component(.weekday, from: day) + 5) % 7 + 1 }
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: Date(), journal: nil) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: Date(), journal: Journal.load()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let now = Date()
        let journal = Journal.load()
        let minutes = dayStart(journal?.dayStartMinutes)
        let entries = [Entry(date: now, journal: journal)]
        if let next = calendar.nextDate(after: now, matching: DateComponents(
            hour: minutes / 60, minute: minutes % 60, second: 0
        ), matchingPolicy: .nextTime) {
            completion(Timeline(entries: entries + [Entry(date: next, journal: journal)], policy: .atEnd))
        } else {
            completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(3600))))
        }
    }
}

struct HabitView: View {
    let entry: Entry
    let grid: Bool
    var today: String { key(entry.day) }

    func row(_ h: Habit, _ journal: Journal) -> some View {
        Button(intent: ToggleHabit(h.id)) {
            HStack {
                Text(h.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                Spacer()
                Image(systemName: h.log.contains(today) ? "checkmark.circle.fill" : "plus.circle")
                    .font(.title3).foregroundStyle(journal.tint(h))
            }.contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    @ViewBuilder func content(_ journal: Journal) -> some View {
        if grid, let h = journal.habits.first(where: { $0.id == journal.featured }) {
            row(h, journal)
            GeometryReader { geo in
                let side = min(geo.size.width / 18, geo.size.height / 7)
                Canvas { context, _ in
                    for i in 0..<126 {
                        let day = calendar.date(byAdding: .day, value: i - 118 - entry.weekday, to: entry.day)!
                        let rect = CGRect(x: CGFloat(i / 7) * side, y: CGFloat(i % 7) * side,
                                          width: side * 0.8, height: side * 0.8)
                        let color = h.log.contains(key(day)) ? journal.tint(h) : Color.white.opacity(0.13)
                        context.fill(Path(roundedRect: rect, cornerRadius: side * 0.18), with: .color(color))
                    }
                }.frame(width: side * 18, height: side * 7)
                 .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            let due = journal.habits.filter {
                $0.log.contains(today) || ($0.start <= today && $0.days.contains(entry.weekday))
            }
            HStack {
                Text("Today").font(.headline)
                Spacer()
                Text("\(due.filter { $0.log.contains(today) }.count) / \(due.count)").foregroundStyle(.purple)
            }
            if due.isEmpty { Text("No habits due") }
            ForEach(Array(due.prefix(3))) { habit in row(habit, journal) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let journal = entry.journal, !journal.habits.isEmpty { content(journal) }
            else { Text("Open Cadence to start") }
        }
        .foregroundStyle(.white)
        .containerBackground(Color(red: 0.1, green: 0.1, blue: 0.13), for: .widget)
    }
}

struct CadenceTodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CadenceToday", provider: Provider()) { entry in
            HabitView(entry: entry, grid: false)
        }
        .configurationDisplayName("Today")
        .description("Track your first three habits and daily total.")
        .supportedFamilies([.systemMedium])
    }
}

struct CadenceGridWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CadenceGrid", provider: Provider()) { entry in
            HabitView(entry: entry, grid: true)
        }
        .configurationDisplayName("Habit grid")
        .description("Check in on the habit selected in Cadence.")
        .supportedFamilies([.systemMedium])
    }
}

struct ShowChecklistPage: AppIntent {
    static var title: LocalizedStringResource = "Show checklist page"
    @Parameter(title: "Page") var page: Int
    init() {}
    init(_ page: Int) { self.page = page }

    func perform() async throws -> some IntentResult {
        shared.set(page, forKey: "checklistPage")
        WidgetCenter.shared.reloadTimelines(ofKind: "CadenceChecklist")
        return .result()
    }
}

// Native equivalents of the habit picker icons in lib/style.dart.
private let symbols = [
    "shoeprints.fill", "book", "drop", "dumbbell", "camera.macro", "square.and.pencil",
    "leaf", "moon", "heart", "music.note", "bicycle", "carrot",
    "brain", "cup.and.saucer", "sun.max", "character.book.closed", "target", "timer",
    "leaf.circle", "flame", "bed.double", "pills", "dog", "paintbrush",
    "waveform.path.ecg", "wallet.pass", "laptopcomputer", "fork.knife", "chart.bar", "bird"
]

private struct DayStrip: View {
    let habit: Habit
    let date: Date
    let tint: Color

    var body: some View {
        Canvas { context, size in
            let count = max(1, Int((size.width + 2) / 11))
            let pitch = (size.width + 2) / CGFloat(count)
            let blank = Color(red: 0.22, green: 0.216, blue: 0.25)
            for index in 0..<count {
                let day = calendar.date(byAdding: .day, value: index - count, to: date)!
                let rect = CGRect(x: CGFloat(index) * pitch, y: 0, width: pitch - 2, height: 9)
                context.fill(Path(roundedRect: rect, cornerRadius: 2),
                             with: .color(habit.log.contains(key(day)) ? tint : blank))
            }
        }
        .frame(height: 9)
    }
}

struct ChecklistView: View {
    let entry: Entry

    @ViewBuilder func list(_ journal: Journal) -> some View {
        let rows = journal.selected
        let today = key(entry.day)
        let perPage = 8
        let pages = max(1, (rows.count + perPage - 1) / perPage)
        let page = min(max(0, entry.page), pages - 1)
        HStack {
            Text("Checklist").font(.headline)
            Spacer()
            Text("\(rows.filter { $0.log.contains(today) }.count) / \(rows.count)")
                .font(.subheadline.bold()).foregroundStyle(Color(red: 0.74, green: 0.62, blue: 1))
        }
        if rows.isEmpty { Text("Choose habits in Cadence").font(.subheadline) }
        ForEach(Array(rows.dropFirst(perPage * page).prefix(perPage))) { habit in
            let checked = habit.log.contains(today)
            Button(intent: ToggleHabit(habit.id)) {
                HStack(spacing: 9) {
                    let icon = habit.icon ?? 0
                    Image(systemName: symbols.indices.contains(icon) ? symbols[icon] : "circle")
                        .resizable().scaledToFit().frame(width: 18, height: 18)
                    DayStrip(habit: habit, date: entry.day, tint: journal.tint(habit))
                    Image(systemName: checked ? "checkmark.square.fill" : "square")
                        .resizable().scaledToFit().frame(width: 18, height: 18)
                }
                .foregroundStyle(journal.tint(habit))
                .frame(maxHeight: 28)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(checked ? "Undo \(habit.name)" : "Check in \(habit.name)")
            .buttonStyle(.plain)
        }
        if pages > 1 {
            HStack {
                Button(intent: ShowChecklistPage((page + pages - 1) % pages)) {
                    Image(systemName: "chevron.left").frame(width: 44, height: 30)
                }.accessibilityLabel("Previous page")
                Spacer()
                Text("\(page + 1) of \(pages)").font(.caption)
                Spacer()
                Button(intent: ShowChecklistPage((page + 1) % pages)) {
                    Image(systemName: "chevron.right").frame(width: 44, height: 30)
                }.accessibilityLabel("Next page")
            }.buttonStyle(.plain)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let journal = entry.journal, !journal.habits.isEmpty {
                list(journal)
            } else {
                Text("Open Cadence to start")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(.white)
        .containerBackground(Color(red: 0.1, green: 0.1, blue: 0.13), for: .widget)
    }
}

struct ChecklistWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CadenceChecklist", provider: Provider()) { entry in
            ChecklistView(entry: entry)
        }
        .configurationDisplayName("Habit checklist")
        .description("See recent check-ins and tick off today’s habits in your chosen order.")
        .supportedFamilies([.systemLarge])
    }
}

@main
struct CadenceWidgets: WidgetBundle {
    var body: some Widget {
        ChecklistWidget()
        CadenceTodayWidget()
        CadenceGridWidget()
    }
}
