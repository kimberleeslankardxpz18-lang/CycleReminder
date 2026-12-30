import SwiftUI

struct ContentView: View {
    @EnvironmentObject var store: ReminderStore
    @State private var showAddSheet = false

    private var currentKey: String { ReminderStore.currentCycleKey() }

    private var pendingTasks: [CycleTask] {
        store.tasks.filter { ($0.records[currentKey]?.status ?? .pending) == .pending }
    }

    private var completedTasks: [CycleTask] {
        store.tasks.filter { ($0.records[currentKey]?.status ?? .pending) != .pending }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if pendingTasks.isEmpty {
                        Text("本月事项已全部处理，下月1号自动重启。")
                            .foregroundStyle(.secondary)
                            .font(.subheadline)
                    } else {
                        ForEach(pendingTasks) { task in
                            TaskRow(task: task, cycleKey: currentKey) {
                                withAnimation {
                                    store.toggleComplete(taskID: task.id)
                                }
                            }
                        }
                        .onDelete { offsets in
                            store.deleteTask(at: offsets, in: pendingTasks)
                        }
                    }
                } header: {
                    Text("本月待办 (\(pendingTasks.count))")
                }

                if !completedTasks.isEmpty {
                    Section {
                        ForEach(completedTasks) { task in
                            TaskRow(task: task, cycleKey: currentKey) {
                                withAnimation {
                                    store.toggleComplete(taskID: task.id)
                                }
                            }
                        }
                        .onDelete { offsets in
                            store.deleteTask(at: offsets, in: completedTasks)
                        }
                    } header: {
                        Text("本月已静默 (\(completedTasks.count))")
                    } footer: {
                        Text("已完成的事项本月不再推送通知，将于下月 1 日自动恢复提醒。")
                    }
                }
            }
            .navigationTitle("月度循环")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAddSheet = true
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .font(.title3)
                    }
                }
            }
            .sheet(isPresented: $showAddSheet) {
                AddTaskSheet()
            }
        }
    }
}

struct TaskRow: View {
    let task: CycleTask
    let cycleKey: String
    let onToggle: () -> Void

    private var status: CycleStatus {
        task.records[cycleKey]?.status ?? .pending
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button(action: onToggle) {
                Image(systemName: status == .pending ? "circle" : "checkmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(status == .pending ? .blue : .green)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 4) {
                Text(task.title)
                    .font(.body)
                    .strikethrough(status != .pending)
                    .foregroundStyle(status == .pending ? .primary : .secondary)

                if !task.note.isEmpty {
                    Text(task.note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Text(status == .pending
                     ? String(format: "每日 %02d:%02d 提醒", task.remindHour, task.remindMinute)
                     : "本月已结束，下月1日重启")
                    .font(.caption2)
                    .foregroundStyle(status == .pending ? .orange : .secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

struct AddTaskSheet: View {
    @EnvironmentObject var store: ReminderStore
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var note = ""
    @State private var remindTime = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: Date()) ?? Date()

    var body: some View {
        NavigationStack {
            Form {
                Section("事项内容") {
                    TextField("例如：交物业费", text: $title)
                    TextField("备注（可选）", text: $note)
                }
                Section("提醒规则") {
                    DatePicker("每日提醒时间", selection: $remindTime, displayedComponents: .hourAndMinute)
                    Text("每月 1 号起每天按时提醒；当月标记完成后立即静默，直到下月 1 号。若月末仍未完成，系统默认标记当月完成并在下月照常重启。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("新建循环提醒")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("添加") {
                        store.addTask(title: title.trimmingCharacters(in: .whitespaces), note: note, remindTime: remindTime)
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

