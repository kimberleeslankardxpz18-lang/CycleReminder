import Foundation
import UserNotifications

enum CycleStatus: String, Codable {
    case pending     // 本月未完成，持续提醒中
    case manualDone  // 本月已手动完成
    case autoDone    // 月末未完成，系统默认标记完成
}

struct CycleRecord: Identifiable, Codable {
    var id: String { cycleKey }
    let cycleKey: String       // 格式: "2026-12"
    var status: CycleStatus
    var finishedAt: Date?
}

struct CycleTask: Identifiable, Codable {
    var id: UUID = UUID()
    var title: String
    var note: String = ""
    var remindHour: Int = 9    // 默认每天早上 9:00 提醒
    var remindMinute: Int = 0
    var records: [String: CycleRecord] = [:] // key: "yyyy-MM"
}

@MainActor
final class ReminderStore: ObservableObject {
    @Published var tasks: [CycleTask] = [] {
        didSet { save() }
    }

    private let saveKey = "cycle_reminders_v1"
    private let calendar = Calendar.current

    init() {
        load()
        if tasks.isEmpty {
            let currentKey = Self.cycleKey(for: Date())
            tasks = [
                CycleTask(
                    title: "还信用卡",
                    note: "每月1号开始催办",
                    remindHour: 9,
                    remindMinute: 0,
                    records: [currentKey: CycleRecord(cycleKey: currentKey, status: .pending)]
                ),
                CycleTask(
                    title: "检查净水器滤芯",
                    note: "本月忘了月底自动收口",
                    remindHour: 20,
                    remindMinute: 0,
                    records: [currentKey: CycleRecord(cycleKey: currentKey, status: .pending)]
                )
            ]
        }
    }

    static func cycleKey(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM"
        return formatter.string(from: date)
    }

    static func currentCycleKey() -> String {
        cycleKey(for: Date())
    }

    private func lastDay(of cycleKey: String) -> Date? {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM"
        guard let firstDay = formatter.date(from: cycleKey),
              let range = calendar.range(of: .day, in: .month, for: firstDay),
              let endDay = calendar.date(byAdding: .day, value: range.count - 1, to: firstDay) else {
            return nil
        }
        return calendar.date(bySettingHour: 23, minute: 59, second: 59, of: endDay)
    }

    func refreshCyclesForCurrentDate(now: Date = Date()) {
        let currentKey = Self.cycleKey(for: now)

        for i in tasks.indices {
            for (key, record) in tasks[i].records where key < currentKey && record.status == .pending {
                tasks[i].records[key]?.status = .autoDone
                tasks[i].records[key]?.finishedAt = lastDay(of: key) ?? now
            }

            if tasks[i].records[currentKey] == nil {
                tasks[i].records[currentKey] = CycleRecord(cycleKey: currentKey, status: .pending)
            }

            scheduleNotifications(for: tasks[i], now: now)
        }
    }

    func toggleComplete(taskID: UUID) {
        guard let index = tasks.firstIndex(where: { $0.id == taskID }) else { return }
        let key = Self.currentCycleKey()
        let currentStatus = tasks[index].records[key]?.status ?? .pending

        if currentStatus == .pending {
            tasks[index].records[key] = CycleRecord(cycleKey: key, status: .manualDone, finishedAt: Date())
        } else {
            tasks[index].records[key] = CycleRecord(cycleKey: key, status: .pending, finishedAt: nil)
        }
        scheduleNotifications(for: tasks[index])
    }

    func addTask(title: String, note: String, remindTime: Date) {
        let comps = calendar.dateComponents([.hour, .minute], from: remindTime)
        let key = Self.currentCycleKey()
        let task = CycleTask(
            title: title,
            note: note,
            remindHour: comps.hour ?? 9,
            remindMinute: comps.minute ?? 0,
            records: [key: CycleRecord(cycleKey: key, status: .pending)]
        )
        tasks.append(task)
        scheduleNotifications(for: task)
    }

    func deleteTask(at offsets: IndexSet, in filtered: [CycleTask]) {
        for offset in offsets {
            let target = filtered[offset]
            cancelNotifications(for: target.id)
            tasks.removeAll { $0.id == target.id }
        }
    }

    func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    private func cancelNotifications(for taskID: UUID) {
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { requests in
            let ids = requests
                .map(\.identifier)
                .filter { $0.hasPrefix(taskID.uuidString) }
            center.removePendingNotificationRequests(withIdentifiers: ids)
        }
    }

    private func scheduleNotifications(for task: CycleTask, now: Date = Date()) {
        cancelNotifications(for: task.id)

        let center = UNUserNotificationCenter.current()
        let currentKey = Self.cycleKey(for: now)
        let status = task.records[currentKey]?.status ?? .pending

        if status == .pending {
            guard let range = calendar.range(of: .day, in: .month, for: now) else { return }
            let currentDay = calendar.component(.day, from: now)

            let endDay = min(range.count, currentDay + 6)
            for day in currentDay...endDay {
                var comps = calendar.dateComponents([.year, .month], from: now)
                comps.day = day
                comps.hour = task.remindHour
                comps.minute = task.remindMinute

                guard let triggerDate = calendar.date(from: comps), triggerDate > now else { continue }

                let content = UNMutableNotificationContent()
                content.title = task.title
                content.body = "本月第 \(day) 天提醒：完成后本月不再打扰。"
                content.sound = .default

                let id = "\(task.id.uuidString)-\(currentKey)-\(day)"
                let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
                center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
            }
        }

        if let nextMonth = calendar.date(byAdding: .month, value: 1, to: now) {
            var nextComps = calendar.dateComponents([.year, .month], from: nextMonth)
            nextComps.day = 1
            nextComps.hour = task.remindHour
            nextComps.minute = task.remindMinute

            let content = UNMutableNotificationContent()
            content.title = task.title
            content.body = "新月份开始，今日起重新开启提醒。"
            content.sound = .default

            let nextKey = Self.cycleKey(for: nextMonth)
            let id = "\(task.id.uuidString)-\(nextKey)-1"
            let trigger = UNCalendarNotificationTrigger(dateMatching: nextComps, repeats: false)
            center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(tasks) {
            UserDefaults.standard.set(data, forKey: saveKey)
        }
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: saveKey),
              let decoded = try? JSONDecoder().decode([CycleTask].self, from: data) else { return }
        tasks = decoded
    }
}
