import Cocoa
import Contacts

// ===========================================================================
// BirthdayWatch
//
// "🎂 Today: Maya" in the morning greeting. Contacts access is asked once;
// the address book is read off the main thread at launch and again when the
// day changes (or the Mac wakes on a new day). Only first names or nicknames
// leave this file; the log gets a count.
// ===========================================================================

struct BirthdayPerson {
    let name: String
    let month: Int
    let day: Int
}

enum BirthdayMatch {
    /// Whose birthday is `date`, in address-book order, each name once.
    /// A 29 February birthday is celebrated on the 28th when the year has no 29th.
    static func names(_ people: [BirthdayPerson], on date: Date, calendar: Calendar = .current) -> [String] {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        guard let y = c.year, let m = c.month, let d = c.day else { return [] }
        let leap = (y % 4 == 0 && y % 100 != 0) || y % 400 == 0
        var seen = Set<String>()
        return people.filter { p in
            (p.month == m && p.day == d) || (!leap && m == 2 && d == 28 && p.month == 2 && p.day == 29)
        }.map(\.name).filter { seen.insert($0).inserted }
    }

    /// What she calls them: the nickname if there is one, else the first name.
    static func callName(given: String, nickname: String) -> String {
        let n = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        return n.isEmpty ? given.trimmingCharacters(in: .whitespacesAndNewlines) : n
    }
}

final class BirthdayWatch {

    /// Today's birthdays (empty most days).
    private(set) var today: [String] = []
    /// Called on the main thread after the first read, then whenever the list changes.
    var onToday: (([String]) -> Void)?

    /// --fake-birthday NAME: it is NAME's birthday today; Contacts are never touched.
    private let fake: String?
    private let queue = DispatchQueue(label: "ca.loulou.birthdays", qos: .utility)
    /// Kept (and used on `queue` only): a store released straight after requestAccess may never call back.
    private var store: CNContactStore?
    private var delivered = false
    private var readDay: Date?           // the day `today` was worked out for
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    init(fake: String? = nil) { self.fake = fake }

    func start() {
        if let f = fake { Log.write("birthdays: fake"); deliver([f]); return }
        observers.append((NotificationCenter.default, NotificationCenter.default.addObserver(
            forName: .NSCalendarDayChanged, object: nil, queue: .main) { [weak self] _ in self?.reload() }))
        // Asleep over midnight: the day-change notice may not come, so check the date on wake (no re-read otherwise).
        let ws = NSWorkspace.shared.notificationCenter
        observers.append((ws, ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self, self.readDay != Calendar.current.startOfDay(for: Date()) else { return }
            self.reload()
        }))
        reload()
    }

    func stop() {
        for (center, o) in observers { center.removeObserver(o) }
        observers = []
    }

    func reload() {
        guard fake == nil else { return }
        queue.async { [weak self] in
            guard let self else { return }
            let s = self.store ?? CNContactStore()
            self.store = s
            switch CNContactStore.authorizationStatus(for: .contacts) {
            case .notDetermined:
                s.requestAccess(for: .contacts) { [weak self] granted, _ in
                    DispatchQueue.main.async { Log.write("birthdays: contacts access \(granted ? "granted" : "refused")") }
                    if granted { self?.queue.async { self?.read() } }
                }
            case .denied, .restricted:
                DispatchQueue.main.async { Log.write("birthdays: no contacts access") }
            default:
                self.read()
            }
        }
    }

    /// On `queue`.
    private func read() {
        var people: [BirthdayPerson] = []
        let keys = [CNContactGivenNameKey, CNContactNicknameKey, CNContactBirthdayKey] as [CNKeyDescriptor]
        do {
            try (store ?? CNContactStore()).enumerateContacts(with: CNContactFetchRequest(keysToFetch: keys)) { c, _ in
                guard let m = c.birthday?.month, let d = c.birthday?.day else { return }
                let name = BirthdayMatch.callName(given: c.givenName, nickname: c.nickname)
                if !name.isEmpty { people.append(BirthdayPerson(name: name, month: m, day: d)) }
            }
        } catch {
            let code = (error as NSError).code
            DispatchQueue.main.async { Log.write("birthdays: contacts read failed (\(code))") }
            return
        }
        let day = Date()
        // Contacts stores birthdays as Gregorian month/day, whatever calendar the Mac is set to.
        let names = BirthdayMatch.names(people, on: day, calendar: Calendar(identifier: .gregorian))
        DispatchQueue.main.async { [weak self] in
            self?.readDay = Calendar.current.startOfDay(for: day)
            self?.deliver(names)
        }
    }

    private func deliver(_ names: [String]) {
        guard !delivered || names != today else { return }
        delivered = true
        today = names
        Log.write("birthdays: \(names.count) today")
        onToday?(names)
    }
}
