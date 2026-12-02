import SwiftUI

private enum SavedTagsRoute: Hashable {
  case add
  case detail(UUID)
}

struct SavedTagsView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    Group {
      if model.tagHistory.loadFailed {
        SavedTagHistoryError()
      } else if model.tagHistory.records.isEmpty {
        ContentUnavailableView {
          Label(model.t("还没有标签", "No Tags Yet"), systemImage: "tag")
        } description: {
          Text(model.t("连接标签后，它会出现在这里。", "Connect a tag to see it here."))
        } actions: {
          NavigationLink(value: SavedTagsRoute.add) {
            Label(model.t("添加标签", "Add Tag"), systemImage: "plus")
              .foregroundStyle(Color.efOnAccent)
          }
          .buttonStyle(.borderedProminent)
          .accessibilityIdentifier("saved-tags-connect")
        }
      } else {
        List(model.tagHistory.records) { record in
          NavigationLink(value: SavedTagsRoute.detail(record.id)) {
            SavedTagSummary(record: record)
          }
          .accessibilityIdentifier("saved-tag-row")
          .listRowBackground(Color.efPaper)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color.efBackground)
    .foregroundStyle(Color.efText)
    .tint(Color.efAccent)
    .navigationTitle(model.t("我的标签", "My Tags"))
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        NavigationLink(value: SavedTagsRoute.add) {
          Image(systemName: "plus")
        }
        .accessibilityLabel(model.t("添加标签", "Add Tag"))
        .accessibilityIdentifier("saved-tags-add")
      }
    }
    .navigationDestination(for: SavedTagsRoute.self) { route in
      switch route {
      case .add: FindDeviceView(tab: .tags)
      case .detail(let id): SavedTagDetailView(id: id)
      }
    }
  }
}

private struct SavedTagSummary: View {
  @Environment(AppModel.self) private var model
  @Environment(\.locale) private var locale
  let record: SavedTag

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 12) {
      Image(systemName: "tag.fill")
        .font(.body)
        .padding(10)
        .background(Color.efTint, in: Circle())
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 4) {
        Text(verbatim: record.name)
          .font(.headline)
        if model.ranging.connectedID == record.id {
          Text(model.t("当前已连接", "Currently connected"))
            .font(.subheadline.weight(.medium))
        }
        let date = record.lastConnected.formatted(
          Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale))
        Text(model.t("上次连接：\(date)", "Last connected: \(date)"))
          .font(.subheadline)
          .foregroundStyle(Color.efSubtext)
      }
      .fixedSize(horizontal: false, vertical: true)
    }
    .foregroundStyle(Color.efText)
    .padding(.vertical, 4)
    .accessibilityElement(children: .combine)
  }
}

private struct SavedTagDetailView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @Environment(\.locale) private var locale
  @Environment(\.dynamicTypeSize) private var typeSize
  @Environment(\.scenePhase) private var scenePhase
  @State private var owner = UUID()
  @State private var confirmingForget = false
  @State private var editingName = false
  @State private var draft = ""
  @FocusState private var nameFocused: Bool
  let id: UUID

  var body: some View {
    Group {
      if model.tagHistory.loadFailed {
        SavedTagHistoryError()
      } else if let record = model.tagHistory.records.first(where: { $0.id == id }) {
        ScrollView {
          VStack(alignment: .leading, spacing: 16) {
            header(record)
            actions(record)
            panel(model.t("通知", "Notifications"), symbol: "bell") {
              TagLinkAlertSettings(id: id)
            }
            panel(model.t("UWB 固件升级", "UWB Firmware Update"), symbol: "arrow.down.to.line") {
              Text(model.t("当前 SDK 不支持在 App 内使用本地 .bin 文件升级此标签。",
                           "The current SDK doesn’t support updating this tag in the app from a local .bin file."))
                .font(.subheadline).foregroundStyle(Color.efSubtext)
                .accessibilityIdentifier("tag-firmware-support")
            }
            VStack(spacing: 0) {
              Button { draft = record.name; editingName = true } label: {
                Text(model.t("重命名", "Rename")).frame(maxWidth: .infinity, minHeight: 48)
              }
              .accessibilityIdentifier("tag-rename")
              Divider()
              Button(role: .destructive) { confirmingForget = true } label: {
                Text(model.t("移除标签", "Remove Tag")).foregroundStyle(.red)
                  .frame(maxWidth: .infinity, minHeight: 48)
              }
              .accessibilityIdentifier("saved-tag-forget")
            }
            .font(.body.weight(.medium)).buttonStyle(PressFeedbackStyle())
            .background(Color.efPaper, in: RoundedRectangle(cornerRadius: 16))
          }
          .padding(.horizontal, 20).padding(.vertical, 12)
        }
        .sheet(isPresented: $editingName) {
          NavigationStack {
            Form {
              Section {
                TextField(model.t("名称", "Name"), text: $draft)
                  .focused($nameFocused).accessibilityIdentifier("tag-name-field")
              } footer: {
                Text(model.t("此名称仅保存在本机。", "This name is saved only on this phone."))
              }
            }
            .scrollContentBackground(.hidden).background(Color.efBackground)
            .navigationTitle(model.t("重命名标签", "Rename Tag")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
              ToolbarItem(placement: .cancellationAction) {
                Button(model.t("取消", "Cancel")) { editingName = false }
                  .accessibilityIdentifier("tag-name-cancel")
              }
              ToolbarItem(placement: .confirmationAction) {
                Button(model.t("保存", "Save")) {
                  if model.tagHistory.rename(id, to: draft) { editingName = false }
                }
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("tag-name-save")
              }
            }
            .onAppear { nameFocused = true }
          }
          .presentationDetents([.medium, .large]).tint(Color.efAccent)
        }
        .alert(model.t("移除“\(record.name)”？", "Remove “\(record.name)”?"), isPresented: $confirmingForget) {
          Button(model.t("取消", "Cancel"), role: .cancel) {}
          Button(model.t("移除", "Remove"), role: .destructive) {
            if model.forgetTag(id) { dismiss() }
          }
        } message: {
          Text(model.t("仅删除本机保存的标签记录、别名和提醒设置，不会解绑或重置标签。",
                       "Deletes this phone’s record, alias and alert preference. It does not unpair or reset the tag."))
        }
      } else {
        ContentUnavailableView { Label(model.t("标签已移除", "Tag Removed"), systemImage: "tag") }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color.efBackground).foregroundStyle(Color.efText)
    .navigationTitle(model.t("标签详情", "Tag Details")).navigationBarTitleDisplayMode(.inline)
    .onDisappear { model.ranging.close(owner: owner) }
    .onChange(of: scenePhase) { _, phase in if phase != .active { model.ranging.close(owner: owner) } }
  }

  private func date(_ value: Date) -> String {
    value.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale))
  }

  private func header(_ tag: SavedTag) -> some View {
    let live = model.ranging.connectedID == tag.id
    return VStack(alignment: .leading, spacing: 7) {
      Text(verbatim: tag.name).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
      Label(live ? model.t("当前已连接", "Currently connected") : model.t("当前未连接", "Not connected"),
            systemImage: live ? "link" : "link.badge.plus")
        .font(.subheadline.weight(.semibold))
      VStack(alignment: .leading, spacing: 3) {
        if !live { Text(model.t("上次连接：\(date(tag.lastConnected))", "Last connected: \(date(tag.lastConnected))")) }
        if live, let level = model.ranging.batteryLevel {
          Text(model.t("电量：\(level)%", "Battery: \(level)%"))
        } else if let battery = tag.battery {
          Text(model.t("上次电量：\(battery.level)% · \(date(battery.measuredAt))",
                       "Last battery: \(battery.level)% · \(date(battery.measuredAt))"))
        } else { Text(model.t("电量未知", "Battery unknown")) }
      }
      .font(.subheadline).foregroundStyle(Color.efSubtext)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func actions(_ record: SavedTag) -> some View {
    let state = model.ranging.detailSound(owner: owner, id: id)
    let sound: (title: String, symbol: String, note: String?)
    switch state {
    case .idle: sound = (model.t("播放声音", "Play Sound"), "speaker.wave.2.fill", nil)
    case .waiting: sound = (model.t("取消", "Cancel"), "xmark", model.t("正在附近查找此标签…", "Looking nearby for this tag…"))
    case .connecting: sound = (model.t("取消", "Cancel"), "xmark", model.t("已找到标签，正在准备声音连接…", "Tag found. Preparing the sound connection…"))
    case .playSent: sound = (model.t("停止声音", "Stop Sound"), "stop.fill", model.t("已向此标签发送播放指令。", "Play command sent to this tag."))
    case .stopSent: sound = (model.t("播放声音", "Play Sound"), "speaker.wave.2.fill", model.t("已向此标签发送停止指令。", "Stop command sent to this tag."))
    case .error(let zh, let en): sound = (model.t("重试播放", "Retry Sound"), "arrow.clockwise", model.t(zh, en))
    }
    let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
    return VStack(alignment: .leading, spacing: 8) {
      layout {
        Button { model.ranging.toggleDetailSound(owner: owner, id: id) } label: {
          tile(sound.title, symbol: sound.symbol)
        }
        .accessibilityIdentifier("tag-detail-sound")
        NavigationLink { FindDeviceView(target: record, tab: .tags) } label: {
          tile(model.t("精准查找", "Precision Finding"), symbol: "location.north.fill")
        }
        .accessibilityIdentifier("saved-tag-find")
      }
      .buttonStyle(PressFeedbackStyle())
      if let note = sound.note { Text(note).font(.subheadline).accessibilityIdentifier("tag-sound-status") }
    }
  }

  private func tile(_ title: String, symbol: String) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Image(systemName: symbol).font(.headline).frame(width: 36, height: 36)
        .background(Color.efAccent, in: Circle()).foregroundStyle(Color.efOnAccent)
        .accessibilityHidden(true)
      Text(title).font(.headline).fixedSize(horizontal: false, vertical: true)
    }
    .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .background(Color.efPaper, in: RoundedRectangle(cornerRadius: 16))
    .contentShape(Rectangle())
  }

  private func panel<Content: View>(_ title: String, symbol: String, @ViewBuilder content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Label(title, systemImage: symbol).font(.headline).accessibilityAddTraits(.isHeader)
      Divider()
      content()
    }
    .padding(16).frame(maxWidth: .infinity, alignment: .leading)
    .background(Color.efPaper, in: RoundedRectangle(cornerRadius: 16))
  }
}

private struct SavedTagHistoryError: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    ContentUnavailableView {
      Label(model.t("无法读取标签清单", "Couldn’t Load Tags"), systemImage: "exclamationmark.circle")
    } description: {
      Text(model.t("暂时无法显示已保存的标签。", "Saved tags can’t be displayed right now."))
    }
  }
}
