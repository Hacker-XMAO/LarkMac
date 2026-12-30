import SwiftUI

struct TaskPanel: View {
    @Bindable var tasks: TaskListModel
    let authorizationError: String?
    let authorize: () -> Void

    var body: some View {
        if tasks.needsAccess {
            VStack(spacing: 12) {
                Image(systemName: "checklist").font(.title).foregroundStyle(Color.accentColor)
                Text("我负责的").font(.headline)
                Text(authorizationError ?? "授权后即可查看、新建和完成飞书任务。")
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .frame(width: 240).fixedSize(horizontal: false, vertical: true)
                Button("授权飞书任务", action: authorize).buttonStyle(.borderedProminent)
            }.padding(.vertical, 32)
        } else {
            VStack(spacing: 12) {
                HStack(spacing: 7) {
                    Text("我负责的").font(.system(size: 17, weight: .semibold))
                    if tasks.updated != nil {
                        Text("\(tasks.pending.count)\(tasks.morePending == nil ? "" : "+")")
                            .foregroundStyle(.secondary).monospacedDigit()
                    }
                    Spacer()
                    if tasks.busy {
                        ProgressView().controlSize(.small)
                    } else {
                        Button(action: tasks.refresh) {
                            Image(systemName: "arrow.clockwise").frame(width: 20, height: 21)
                        }.buttonStyle(.borderless).help("刷新任务").keyboardShortcut("r")
                    }
                }.padding(.horizontal, 18)

                HStack(spacing: 8) {
                    Image(systemName: "plus").foregroundStyle(.secondary)
                    TextField("新建任务", text: $tasks.draft)
                        .textFieldStyle(.plain).onSubmit(tasks.create)
                        .disabled(tasks.writing)
                    Button(action: tasks.create) {
                        Image(systemName: "arrow.up.circle.fill").font(.system(size: 19))
                            .foregroundStyle(tasks.canCreate ? Color.accentColor : Color.secondary.opacity(0.45))
                    }
                    .buttonStyle(.plain).disabled(!tasks.canCreate).help("创建任务（回车）")
                    .accessibilityLabel("创建任务")
                }
                .padding(.horizontal, 10).frame(height: 34)
                .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 8))
                .padding(.horizontal, 15)
                if let error = tasks.error {
                    Text(error).foregroundStyle(.secondary).font(.callout)
                        .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 18)
                }
                ScrollView {
                    LazyVStack(spacing: 1) {
                        if tasks.pending.isEmpty && tasks.error == nil {
                            Text(tasks.updated == nil ? "正在读取任务…" : "没有未完成的任务")
                                .foregroundStyle(.secondary).frame(height: 76)
                        }
                        rows(tasks.pending, completed: false)
                        Divider().padding(.vertical, 7).padding(.horizontal, 6)
                        Button(action: tasks.toggleFinished) {
                            HStack(spacing: 7) {
                                Image(systemName: tasks.showsFinished ? "chevron.down" : "chevron.right")
                                    .font(.caption.bold()).frame(width: 11)
                                Text("已完成").fontWeight(.medium)
                                Spacer()
                            }
                            .foregroundStyle(.secondary)
                            .frame(height: 25).contentShape(Rectangle())
                        }.buttonStyle(.plain).padding(.horizontal, 8)
                        if tasks.showsFinished {
                            if tasks.finished.isEmpty && !tasks.busy && tasks.error == nil {
                                Text("暂无已完成任务").font(.callout).foregroundStyle(.secondary).padding(12)
                            }
                            rows(tasks.finished, completed: true)
                        }
                    }
                    .padding(.horizontal, 10).disabled(tasks.busy)
                }.scrollBounceBehavior(.basedOnSize).frame(height: 255)
            }.padding(.top, 17).padding(.bottom, 12)
        }
    }

    @ViewBuilder
    private func rows(_ items: [FeishuTask], completed: Bool) -> some View {
        ForEach(items) { item in
            HStack(spacing: 8) {
                Button { tasks.toggle(item) } label: {
                    Image(systemName: item.completed ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 16))
                        .foregroundStyle(item.completed ? Color.accentColor : Color.secondary)
                        .frame(width: 23, height: 26).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(item.completed ? "取消完成" : "标记完成")
                .accessibilityLabel((item.completed ? "取消完成 " : "标记完成 ") + item.summary)
                Text(item.summary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    .strikethrough(item.completed).foregroundStyle(item.completed ? .secondary : .primary)
                    .help(item.summary)
                Spacer(minLength: 0)
                if let due = item.dueAt, !item.completed {
                    Text(due, format: .dateTime.month().day().locale(Locale(identifier: "zh_CN")))
                        .font(.caption).fixedSize()
                        .foregroundStyle(due < Calendar.local.startOfDay(for: .now)
                                         ? Color.red : Color.secondary)
                        .help("截止日期")
                }
            }.frame(minHeight: 34).padding(.horizontal, 6).padding(.vertical, 1)
        }
        if (completed ? tasks.moreFinished : tasks.morePending) != nil {
            Button("加载更多") { tasks.more(completed: completed) }
                .buttonStyle(.link).padding(.vertical, 6)
        }
    }
}
