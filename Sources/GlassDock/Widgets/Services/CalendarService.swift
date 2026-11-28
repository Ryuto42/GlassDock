import AppKit
import EventKit
import SwiftUI

// MARK: - Calendar / Reminders

@Observable
final class CalendarService {
    struct Event: Identifiable, Equatable {
        let id: String
        let title: String
        let start: Date
        let end: Date
        let allDay: Bool
        let color: NSColor
        let location: String?
    }

    struct Reminder: Identifiable, Equatable {
        let id: String
        let title: String
        let due: Date?
        // 日付だけで時刻のないリマインダー
        let dueAllDay: Bool
        let color: NSColor
    }

    private(set) var events: [Event] = []
    private(set) var monthEvents: [Event] = []
    private(set) var reminders: [Reminder] = []
    // reminders は先頭 40 件だけ持つので、件数はこちらを使う
    private(set) var reminderCount = 0
    // カレンダーの詳細表示で選んでいる日と表示中の月（大きさを測るコピーとも共有する）
    var selectedDay = Calendar.current.startOfDay(for: Date())
    var shownMonth = Date()
    private(set) var eventAccess = true
    private(set) var reminderAccess = true

    @ObservationIgnored private let store = EKEventStore()
    @ObservationIgnored private var observer: NSObjectProtocol?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var wantsEvents = false
    @ObservationIgnored private var wantsReminders = false

    func setActive(events: Bool, reminders: Bool) {
        wantsEvents = events
        wantsReminders = reminders
        timer?.invalidate()
        timer = nil
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        guard events || reminders else { return }
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        let t = Timer(timeInterval: 300, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.reload() } }
        t.tolerance = 30
        RunLoop.main.add(t, forMode: .common)
        timer = t
        Task {
            if events { eventAccess = (try? await store.requestFullAccessToEvents()) ?? false }
            if reminders { reminderAccess = (try? await store.requestFullAccessToReminders()) ?? false }
            reload()
        }
    }

    func reload() {
        if wantsEvents, eventAccess {
            let start = Calendar.current.startOfDay(for: Date())
            let end = Calendar.current.date(byAdding: .day, value: 14, to: start)!
            let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
            events = store.events(matching: predicate)
                .sorted { $0.startDate < $1.startDate }
                .prefix(60)
                .map {
                    Event(id: $0.eventIdentifier ?? UUID().uuidString, title: $0.title ?? loc("（タイトルなし）"),
                          start: $0.startDate, end: $0.endDate, allDay: $0.isAllDay,
                          color: $0.calendar.color ?? .systemBlue, location: $0.location)
                }
        }
        if wantsReminders, reminderAccess {
            let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
            store.fetchReminders(matching: predicate) { [weak self] items in
                let all = items ?? []
                // dueDateComponents は calendar が入っていないことが多く、.date だと nil になるため Calendar で日付にする
                let list = all.map { r -> Reminder in
                    let comps = r.dueDateComponents
                    return Reminder(id: r.calendarItemIdentifier, title: r.title ?? "", due: comps.flatMap { Calendar.current.date(from: $0) },
                                    dueAllDay: comps.map { $0.hour == nil } ?? false, color: r.calendar.color ?? .systemOrange)
                }
                // 期限の近いものが切り捨てられないよう、並べ替えてから上限を掛ける
                let sorted = Array(list.sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }.prefix(40))
                Task { @MainActor in
                    self?.reminders = sorted
                    self?.reminderCount = all.count
                }
            }
        }
    }

    func complete(_ reminder: Reminder) {
        guard let item = store.calendarItem(withIdentifier: reminder.id) as? EKReminder else { return }
        item.isCompleted = true
        try? store.save(item, commit: true)
        reminders.removeAll { $0.id == reminder.id }
        reminderCount = max(0, reminderCount - 1)
    }

    func resetSelection() {
        selectedDay = Calendar.current.startOfDay(for: Date())
        shownMonth = Date()
        monthEvents = []
    }

    // 表示中の月の予定を読み込む（通常は今日から2週間分しか持っていないため）
    func loadMonth(_ month: Date) {
        guard eventAccess else { return }
        let cal = Calendar.current
        guard let start = cal.date(from: cal.dateComponents([.year, .month], from: month)),
              let end = cal.date(byAdding: .month, value: 1, to: start) else { return }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        monthEvents = store.events(matching: predicate)
            .sorted { $0.startDate < $1.startDate }
            .map {
                Event(id: $0.eventIdentifier ?? UUID().uuidString, title: $0.title ?? loc("（タイトルなし）"),
                      start: $0.startDate, end: $0.endDate, allDay: $0.isAllDay,
                      color: $0.calendar.color ?? .systemBlue, location: $0.location)
            }
    }

    var markedDays: Set<Date> {
        Set((events + monthEvents).map { Calendar.current.startOfDay(for: $0.start) })
    }

    var nextEvent: Event? {
        let now = Date()
        return events.first { !$0.allDay && $0.end > now } ?? events.first { $0.end > now }
    }

    func events(on day: Date) -> [Event] {
        let cal = Calendar.current
        let start = cal.startOfDay(for: day)
        let end = cal.date(byAdding: .day, value: 1, to: start)!
        var seen = Set<String>()
        return (events + monthEvents)
            .filter { $0.start < end && $0.end > start }
            .filter { seen.insert($0.id + "\($0.start.timeIntervalSince1970)").inserted }
            .sorted { ($0.allDay ? 0 : 1, $0.start) < ($1.allDay ? 0 : 1, $1.start) }
    }
}
