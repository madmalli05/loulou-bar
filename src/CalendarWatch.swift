import Cocoa
import EventKit

// ===========================================================================
// CalendarWatch
//
// Her real calendar: what is next today ("10:00 Cardio lecture" in the
// greeting) and a heads-up 15 minutes before each class. Full access is asked
// once (the build signature is stable, so macOS remembers the answer).
//
// No polling: one timer, aimed at the next moment something changes (a
// heads-up or the next event starting), and only while events are left today.
// EventKit is re-read when the calendar changes, the day changes, or the Mac
// wakes. Titles may show on HER bar; the log gets counts and minutes only.
// ===========================================================================

struct CalEvent: Equatable {
    /// One occurrence: a repeating class is a new event every day, so its start is part of the key.
    let key: String
    let title: String
    let start: Date
    let allDay: Bool
}

/// The pure part (what is next, what is about to start, when to look again), so the harness can run a whole
/// day on a simulated clock. No EventKit, no clock of its own.
struct CalendarPlan {
    static let soonLead: TimeInterval = 15 * 60

    /// Today's timed events, by start time.
    private(set) var events: [CalEvent] = []
    /// Heads-ups already given. Survives reloads, so an edit elsewhere in the calendar never repeats one.
    private var warned: Set<String> = []

    mutating func load(_ all: [CalEvent], day: Date, calendar: Calendar = .current) {
        let from = calendar.startOfDay(for: day)
        let to = calendar.date(byAdding: .day, value: 1, to: from)!
        events = all.filter { !$0.allDay && $0.start >= from && $0.start < to }.sorted { $0.start < $1.start }
        let keys = Set(events.map(\.key))
        warned = warned.filter { keys.contains($0) }
    }

    /// Timed events that have not started yet.
    func upcoming(at now: Date) -> [CalEvent] { events.filter { $0.start > now } }

    func next(at now: Date) -> CalEvent? { upcoming(at: now).first }

    /// Events whose heads-up is due now (15 min or less to go), each returned once.
    /// Launching at 09:52 for a 10:00 class still warns: late beats never.
    mutating func dueSoon(at now: Date) -> [CalEvent] {
        let due = upcoming(at: now).filter { $0.start.timeIntervalSince(now) <= Self.soonLead && !warned.contains($0.key) }
        warned.formUnion(due.map(\.key))
        return due
    }

    /// The next moment anything changes (a heads-up falls due, or the next event starts and "next" moves on).
    /// nil once nothing is left today: then there is no timer at all.
    func nextWake(after now: Date) -> Date? {
        upcoming(at: now).flatMap { e -> [Date] in
            let warn = e.start.addingTimeInterval(-Self.soonLead)
            return warn > now && !warned.contains(e.key) ? [warn, e.start] : [e.start]
        }.min()
    }

    private static let clock: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; f.locale = Locale(identifier: "en_US_POSIX"); return f
    }()

    /// "10:00 Cardio lecture". Long titles are cut (at a word, when one ends late enough) so the greeting keeps its width.
    static func summary(_ e: CalEvent, maxTitle: Int = 28) -> String {
        var title = e.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if title.count > maxTitle {
            var cut = String(title.prefix(maxTitle - 1))
            if let space = cut.lastIndex(of: " "), cut.distance(from: cut.startIndex, to: space) >= maxTitle / 2 {
                cut = String(cut[..<space])
            }
            title = cut.trimmingCharacters(in: .whitespaces) + "…"
        }
        return title.isEmpty ? clock.string(from: e.start) : "\(clock.string(from: e.start)) \(title)"
    }
}

final class CalendarWatch {

    private(set) var plan = CalendarPlan()
    /// Called on the main thread when the next event changes (including to nil: nothing left today).
    var onNext: ((CalEvent?) -> Void)?
    /// Called on the main thread once per event, 15 minutes before it starts.
    var onSoon: ((CalEvent) -> Void)?

    var next: CalEvent? { plan.next(at: now()) }
    var todaySummary: String? { next.map { CalendarPlan.summary($0) } }
    var eventsLeft: Int { plan.upcoming(at: now()).count }

    /// --fake-event-in N: one made-up class N minutes after launch; EventKit is never touched.
    private let fakeIn: Double?
    private let now: () -> Date

    /// EventKit can block (the first access waits for her answer), so it lives on this queue.
    private let queue = DispatchQueue(label: "ca.loulou.calendar.ek", qos: .utility)
    private var store: EKEventStore?               // created and used on `queue` only
    private var timer: Timer?
    private var lastNextKey: String??              // nil until the first load
    private var lastCounts = ""
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    init(fakeEventIn minutes: Double? = nil, now: @escaping () -> Date = Date.init) {
        fakeIn = minutes
        self.now = now
    }

    func start() {
        if let m = fakeIn {
            let start = now().addingTimeInterval(m * 60)
            Log.write("calendar: fake event in \(Int(m)) min")
            apply([CalEvent(key: "fake", title: "Cardio lecture", start: start, allDay: false)])
            return
        }
        let ws = NSWorkspace.shared.notificationCenter
        observe(ws, NSWorkspace.didWakeNotification) { [weak self] _ in self?.reload() }
        observe(NotificationCenter.default, .NSCalendarDayChanged) { [weak self] _ in self?.reload() }
        observe(NotificationCenter.default, .EKEventStoreChanged) { [weak self] _ in self?.reload() }
        queue.async { [weak self] in self?.authorizeThenRead() }
    }

    func stop() {
        for (center, o) in observers { center.removeObserver(o) }
        observers = []
        timer?.invalidate(); timer = nil
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ body: @escaping (Notification) -> Void) {
        observers.append((center, center.addObserver(forName: name, object: nil, queue: .main, using: body)))
    }

    func reload() {
        guard fakeIn == nil else { return }
        queue.async { [weak self] in self?.read() }
    }

    /// On `queue`.
    private func authorizeThenRead() {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess:
            read()
        case .notDetermined:
            let s = EKEventStore()
            store = s
            s.requestFullAccessToEvents { [weak self] granted, _ in
                DispatchQueue.main.async { Log.write("calendar: access \(granted ? "granted" : "refused")") }
                guard granted else { return }
                self?.queue.async { self?.store?.reset(); self?.read() }
            }
        case let other:
            DispatchQueue.main.async { Log.write("calendar: no access (status \(other.rawValue))") }
        }
    }

    /// On `queue`: today's events, then the rest happens on main.
    private func read() {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return }
        let s = store ?? EKEventStore()
        store = s
        let cal = Calendar.current
        let from = cal.startOfDay(for: now())
        let to = cal.date(byAdding: .day, value: 1, to: from)!
        let found = s.events(matching: s.predicateForEvents(withStart: from, end: to, calendars: nil))
            .filter { e in
                e.status != .canceled && e.attendees?.first(where: \.isCurrentUser)?.participantStatus != .declined
            }
            .map { e in
                CalEvent(key: "\(e.calendarItemIdentifier)@\(Int(e.startDate.timeIntervalSince1970))",
                         title: e.title ?? "", start: e.startDate, allDay: e.isAllDay)
            }
        DispatchQueue.main.async { [weak self] in self?.apply(found) }
    }

    /// On main: take a fresh list of events and re-aim the timer.
    func apply(_ found: [CalEvent]) {
        plan.load(found, day: now())
        // EKEventStoreChanged can come in bursts while iCloud syncs: log the counts only when they change.
        let counts = "calendar: \(plan.events.count) timed today, \(eventsLeft) left"
        if counts != lastCounts { lastCounts = counts; Log.write(counts) }
        tick()
    }

    private func tick() {
        let t = now()
        for e in plan.dueSoon(at: t) {
            Log.write("calendar: heads-up, an event starts in \(Int((e.start.timeIntervalSince(t) / 60).rounded(.up))) min")
            onSoon?(e)
        }
        let n = plan.next(at: t)
        if lastNextKey == nil || lastNextKey! != n?.key {
            lastNextKey = .some(n?.key)
            Log.write(n.map { "calendar: next in \(Int(($0.start.timeIntervalSince(t) / 60).rounded(.up))) min" } ?? "calendar: nothing left today")
            onNext?(n)
        }
        timer?.invalidate(); timer = nil
        guard let wake = plan.nextWake(after: t) else { return }
        // A timer that falls due during sleep fires on wake, so a heads-up is late at worst, never lost.
        let tm = Timer(fire: wake.addingTimeInterval(0.5), interval: 0, repeats: false) { [weak self] _ in self?.tick() }
        tm.tolerance = 5
        RunLoop.main.add(tm, forMode: .common)
        timer = tm
    }
}
