import SwiftUI

struct TaskPanel: View {
    @Bindable var tasks: TaskListModel
    let authorizationError: String?
    let authorize: () -> Void

    var body: some View {
        if tasks.accessRequired == .login || tasks.accessRequired == .read {
            let login = tasks.accessRequired == .login
            VStack(spacing: 12) {
                Image(systemName: "checklist").font(.title).foregroundStyle(Color.accentColor)
                Text("我负责的").font(.headline)
                Text(authorizationError ?? (login ? "飞书登录已失效，请重新登录。" : "授权后即可查看、新建和完成飞书任务。"))
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .frame(width: 240).fixedSize(horizontal: false, vertical: true)
                Button(login ? "重新登录飞书" : "授权飞书任务", action: authorize)
                    .buttonStyle(.borderedProminent).disabled(tasks.writing)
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
                }.padding(.horizontal, 18)

                HStack(spacing: 8) {
                    Image(systemName: "plus").foregroundStyle(.secondary)
                    TextField("新建任务", text: $tasks.draft)
                        .textFieldStyle(.plain).onSubmit(tasks.create)
                        .disabled(tasks.creating)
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
                if tasks.accessRequired == .write {
                    HStack {
                        Text("新建或修改任务需要写入权限。").foregroundStyle(.secondary)
                        Button("授权", action: authorize).buttonStyle(.link).disabled(tasks.writing)
                    }.font(.callout)
                } else if let error = tasks.error {
                    Text(error).foregroundStyle(.secondary).font(.callout)
                        .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 18)
                }
                ScrollView {
                    VStack(spacing: 1) {
                        if tasks.pending.isEmpty && tasks.updated != nil && tasks.error == nil {
                            Text("没有未完成的任务")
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
                            if tasks.finished.isEmpty && tasks.updated != nil && tasks.error == nil {
                                Text("暂无已完成任务").font(.callout).foregroundStyle(.secondary).padding(12)
                            }
                            rows(tasks.finished, completed: true)
                        }
                    }
                    .padding(.horizontal, 10)
                }.scrollBounceBehavior(.basedOnSize).frame(height: 255)
            }.padding(.top, 17).padding(.bottom, 12)
        }
    }

    @ViewBuilder
    private func rows(_ items: [FeishuTask], completed: Bool) -> some View {
        ForEach(items, id: \.rowID) { item in
            HStack(spacing: 8) {
                Button { tasks.toggle(item) } label: {
                    Image(systemName: completed ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 16))
                        .foregroundStyle(completed ? Color.accentColor : Color.secondary)
                        .frame(width: 23, height: 26).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(completed ? "取消完成" : "标记完成")
                .accessibilityLabel((completed ? "取消完成 " : "标记完成 ") + item.summary)
                Text(item.summary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    .strikethrough(completed).foregroundStyle(completed ? .secondary : .primary)
                    .help(item.summary)
                Spacer(minLength: 0)
                if let due = item.dueAt, !completed {
                    Text(due, format: .dateTime.month().day().locale(Locale(identifier: "zh_CN")))
                        .font(.caption).fixedSize()
                        .foregroundStyle(due < Calendar.local.startOfDay(for: .now)
                                         ? Color.red : Color.secondary)
                        .help("截止日期")
                }
            }.frame(minHeight: 34).padding(.horizontal, 6).padding(.vertical, 1)
        }
        if !completed && tasks.morePending != nil {
            Button("加载更多", action: tasks.loadMore)
                .buttonStyle(.link).padding(.vertical, 6)
        }
    }
}
