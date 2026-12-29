import AppIntents
import SwiftUI
import WidgetKit

private let shared = UserDefaults(suiteName: "group.com.maxkendall.cadence")!
private let calendar = Calendar(identifier: .gregorian)
private func key(_ date: Date) -> String {
    let parts = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
}

struct Habit: Decodable, Identifiable {
    let id, name, start: String
    let days: [Int]
    let log: Set<String>
    let color: Int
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
        let date = key(Date())
        if let index = dates.firstIndex(of: date) { dates.remove(at: index) }
        else { dates.append(date) }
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
    var weekday: Int { (calendar.component(.weekday, from: date) + 5) % 7 + 1 }
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: Date(), journal: nil) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: Date(), journal: Journal.load()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let now = Date()
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))!
        completion(Timeline(entries: [Entry(date: now, journal: Journal.load())], policy: .after(tomorrow)))
    }
}

struct HabitView: View {
    let entry: Entry
    let grid: Bool
    var today: String { key(entry.date) }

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
                        let day = calendar.date(byAdding: .day, value: i - 118 - entry.weekday, to: entry.date)!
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

struct CadenceWidget: Widget {
    let grid: Bool
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: grid ? "CadenceGrid" : "CadenceToday", provider: Provider()) { entry in
            HabitView(entry: entry, grid: grid)
        }
        .configurationDisplayName(grid ? "Habit grid" : "Today")
        .description(grid ? "Check in on the habit selected in Cadence." : "Track your first three habits and daily total.")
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

struct ChecklistView: View {
    let entry: Entry

    @ViewBuilder func list(_ journal: Journal) -> some View {
        let rows = journal.selected
        let today = key(entry.date)
        let pages = max(1, (rows.count + 5) / 6)
        let page = min(max(0, entry.page), pages - 1)
        HStack {
            Text("Checklist").font(.headline)
            Spacer()
            Text("\(rows.filter { $0.log.contains(today) }.count) / \(rows.count)")
                .font(.subheadline.bold()).foregroundStyle(Color(red: 0.74, green: 0.62, blue: 1))
        }
        if rows.isEmpty { Text("Choose habits in Cadence").font(.subheadline) }
        ForEach(Array(rows.dropFirst(6 * page).prefix(6))) { habit in
            let checked = habit.log.contains(today)
            Button(intent: ToggleHabit(habit.id)) {
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 3).fill(journal.tint(habit)).frame(width: 9, height: 9)
                    Text(habit.name).font(.subheadline.weight(.medium)).lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: checked ? "checkmark.square.fill" : "square")
                        .font(.title2).foregroundStyle(journal.tint(habit))
                }
                .frame(maxHeight: 42)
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
        VStack(alignment: .leading, spacing: 4) {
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
        .description("Check off your habits in the order you choose in Cadence.")
        .supportedFamilies([.systemLarge])
    }
}

@main
struct CadenceWidgets: WidgetBundle {
    var body: some Widget {
        ChecklistWidget()
        CadenceWidget(grid: false)
        CadenceWidget(grid: true)
    }
}
