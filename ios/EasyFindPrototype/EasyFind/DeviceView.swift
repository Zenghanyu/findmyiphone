import SwiftUI

// Home and settings describe the same tag. Never fall back to another record while online.
private extension AppModel {
  var homeTag: SavedTag? {
    if let id = ranging.connectedID { return tagHistory.records.first { $0.id == id } }
    return tagHistory.records.first
  }

  var tagConnectionText: String {
    ranging.connectedID == nil ? t("标签未连接", "Tag disconnected") : t("标签已连接", "Tag connected")
  }

  func tagBatteryText(for tag: SavedTag?, locale: Locale) -> String {
    if ranging.connectedID != nil {
      if let level = ranging.batteryLevel { return t("电量 \(level)%", "Battery \(level)%") }
      return t("电量未知", "Battery unknown")
    }
    guard let last = tag?.battery else { return t("电量 —", "Battery —") }
    let when = last.measuredAt.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale))
    return t("上次电量：\(last.level)% · \(when)", "Last battery: \(last.level)% · \(when)")
  }
}

struct DeviceView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.locale) private var locale

  var body: some View {
    ScrollView {
      VStack(spacing: 12) {
        ScreenHeader(title: model.t("我的设备", "My Device"), subtitle: "")
        deviceCard
        HStack(spacing: 12) {
          NavigationLink(value: DeviceRoute.phone) {
            FeatureActionCard(title: model.t("找手机", "Find Phone"), systemImage: "iphone")
          }
          .accessibilityIdentifier("找手机入口")
          NavigationLink(value: DeviceRoute.camera) {
            FeatureActionCard(title: model.t("遥控拍照", "Camera"), systemImage: "camera")
          }
          .accessibilityIdentifier("遥控拍照入口")
        }
        .buttonStyle(PressFeedbackStyle())
        Button {
          model.selectedTab = .ink
        } label: {
          HStack(spacing: 14) {
            CurrentArtworkView(showText: false)
              .frame(width: 52, height: 52)
              .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
              Text(model.t("更换画面", "Change Image")).font(.subheadline.weight(.semibold))
              Text(model.t("相册、拍照或模板", "Photos, camera, or templates"))
                .font(.caption)
                .foregroundStyle(Color.efSubtext)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
              .font(.caption.weight(.semibold))
              .foregroundStyle(Color.efSubtext)
          }
          .padding(.horizontal, 14)
          .padding(.vertical, 12)
          .background(Color.efPaper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
          .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.efLine.opacity(0.5)))
          .foregroundStyle(Color.efText)
          .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .accessibilityIdentifier("更换画面入口")
        .buttonStyle(PressFeedbackStyle())
        Spacer(minLength: 0)
      }
      .padding(.horizontal, 20)
      .padding(.bottom, 12)
    }
    .background(Color.efBackground.ignoresSafeArea())
    .navigationTitle(model.deviceName)
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        NavigationLink(value: DeviceRoute.settings) {
          Image(systemName: "slider.horizontal.3")
        }
        .accessibilityLabel(model.t("设备设置", "Device Settings"))
        .accessibilityIdentifier("设备设置")
      }
    }
    .navigationDestination(for: DeviceRoute.self) { route in
      switch route {
      case .camera: CameraSettingsView()
      case .find(let id):
        if let id {
          if let target = model.tagHistory.records.first(where: { $0.id == id }) {
            FindDeviceView(target: target)
          } else {
            Text(model.t("此标签已不在记录中", "This tag is no longer saved"))
          }
        } else { FindDeviceView() }
      case .phone: PhoneLookupView()
      case .settings: DeviceSettingsView()
      }
    }
  }

  private var deviceCard: some View {
    let tag = model.homeTag
    return VStack(spacing: 12) {
      VStack(alignment: .leading, spacing: 4) {
        Label(model.tagConnectionText, systemImage: "dot.radiowaves.left.and.right")
          .font(.subheadline.weight(.medium))
        Text(model.tagBatteryText(for: tag, locale: locale))
          .font(.caption).foregroundStyle(Color.efSubtext)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      Image(systemName: "tag.fill")
        .font(.system(size: 54, weight: .medium))
        .frame(width: 136, height: 136)
        .background(Color.efTint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityHidden(true)
      HStack {
        VStack(alignment: .leading, spacing: 4) {
          Text(tag?.name ?? model.t("尚未保存标签", "No saved tag")).font(.headline)
          if let tag, model.ranging.connectedID == nil {
            let when = tag.lastConnected.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale))
            Text(model.t("上次连接：\(when)", "Last connected: \(when)"))
              .font(.caption).foregroundStyle(Color.efSubtext)
          }
        }
        Spacer()
        NavigationLink(value: DeviceRoute.find(model.ranging.connectedID ?? tag?.id)) {
          Image(systemName: "location")
            .font(.headline)
            .frame(width: 38, height: 38)
            .background(Color.efAccent, in: Circle())
            .foregroundStyle(Color.efOnAccent)
        }
        .buttonStyle(PressFeedbackStyle())
        .accessibilityLabel(tag.map { model.t("查找标签：\($0.name)", "Find tag: \($0.name)") }
          ?? model.t("选择要查找的标签", "Choose a tag to find"))
        .accessibilityIdentifier("查找设备")
      }
    }
    .padding(16)
    .background(Color.efPaper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.efLine.opacity(0.5)))
  }

}

struct CameraSettingsView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @State private var delaySeconds = 5

  var body: some View {
    ScrollView {
      VStack(spacing: 18) {
        ScreenHeader(title: model.t("遥控拍照", "Remote Camera"), subtitle: "")
        VStack(alignment: .leading, spacing: 20) {
          HStack {
            Text(model.t("拍照延时", "Timer")).font(.headline)
            Spacer()
            Text(model.t("\(delaySeconds) 秒", "\(delaySeconds) s")).foregroundStyle(Color.efAccent)
              .monospacedDigit()
          }
          HStack(spacing: 8) {
            ForEach([0, 3, 5, 10], id: \.self) { value in
              Button(value == 0 ? model.t("即拍", "Now") : model.t("\(value) 秒", "\(value) s")) {
                delaySeconds = value
              }
              .font(.subheadline.weight(.medium))
              .frame(maxWidth: .infinity, minHeight: 42)
              .background(
                delaySeconds == value ? Color.efAccent : Color.efBackground,
                in: RoundedRectangle(cornerRadius: 12)
              )
              .foregroundStyle(delaySeconds == value ? Color.efOnAccent : Color.efText)
              .buttonStyle(PressFeedbackStyle())
              .accessibilityAddTraits(delaySeconds == value ? .isSelected : [])
              .accessibilityIdentifier("延时\(value)秒")
            }
          }
        }
        .padding(20)
        .background(Color.efPaper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.efLine.opacity(0.5)))
        PrimaryButton(
          title: model.devices.saving ? model.t("正在保存…", "Saving…") : model.t("保存", "Save"),
          isDisabled: !model.devices.ready || model.devices.saving
        ) {
          Task {
            do {
              try await model.devices.saveDelay(delaySeconds)
              model.photoDelaySeconds = delaySeconds
              dismiss()
            } catch { model.errorMessage = error.localizedDescription }
          }
        }
        .accessibilityIdentifier("保存延时")
      }
      .padding(22)
    }
    .background(Color.efBackground.ignoresSafeArea())
    .navigationTitle(model.t("设备控制", "Device Controls"))
    .navigationBarTitleDisplayMode(.inline)
    .onAppear {
      let allowed = [0, 3, 5, 10]
      let current = model.devices.delay ?? model.photoDelaySeconds
      delaySeconds = allowed.min(by: { abs($0 - current) < abs($1 - current) }) ?? 5
    }
  }
}

struct FindDeviceView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.scenePhase) private var scenePhase
  @State private var owner = UUID()
  @State private var visible = false
  private let target: SavedTag?
  private let tab: AppTab

  init(target: SavedTag? = nil, tab: AppTab = .device) {
    self.target = target
    self.tab = tab
  }

  var body: some View {
    ScrollView {
      VStack(spacing: 20) {
        FinderStatusView(phase: model.ranging.phase,
                         active: visible && tab == model.selectedTab && scenePhase == .active,
                         targetHint: target != nil && model.ranging.connectedID == nil)
        if let status = model.ranging.status {
          Text(model.t(status.zh, status.en)).font(.subheadline).foregroundStyle(Color.efSubtext)
        }
        if let level = model.ranging.batteryLevel {
          Label(model.t("标签电量：\(level)%", "Tag battery: \(level)%"), systemImage: "battery.100percent")
            .font(.subheadline)
        }
        ForEach(model.ranging.tags, id: \.address) { tag in
          Button(tag.name) { model.ranging.select(tag, owner: owner) }.buttonStyle(.bordered)
        }
        PrimaryButton(
          title: model.ranging.sounding
            ? model.t("停止发声", "Stop sound") : model.t("设备发声", "Play sound"),
          systemImage: "speaker.wave.2", isDisabled: model.ranging.connectedID == nil
        ) { model.ranging.toggleSound(owner: owner) }
        Button(model.t("重新扫描", "Scan again")) { model.ranging.scan(owner: owner) }
      }.padding(22)
    }
    .background(Color.efBackground.ignoresSafeArea())
    .navigationTitle(target?.name ?? model.t("查找设备", "Find Device")).navigationBarTitleDisplayMode(.inline)
    .onAppear { visible = true; openIfVisible() }
    .onDisappear { visible = false; model.ranging.close(owner: owner) }
    .onChange(of: scenePhase) { _, phase in
      if phase == .background { model.ranging.close(owner: owner) }
      if phase == .active { openIfVisible() }
    }
    .onChange(of: model.selectedTab) { _, _ in openIfVisible() }
  }

  private func openIfVisible() {
    if visible, tab == model.selectedTab, scenePhase == .active {
      model.ranging.open(owner: owner, targetID: target?.id)
    }
  }
}

struct PhoneLookupView: View {
  @Environment(AppModel.self) private var model

  var body: some View {
    @Bindable var model = model
    ScrollView {
      VStack(spacing: 20) {
        ScreenHeader(title: model.t("反向找手机", "Find Phone"), subtitle: "")
        VStack(spacing: 12) {
          Image(systemName: "iphone.radiowaves.left.and.right").font(.largeTitle).foregroundStyle(
            Color.efAccent)
          ConnectedLabel()
        }
        .frame(width: 215, height: 215)
        .background(Color.efTint, in: Circle())
        Toggle(model.t("允许手机响铃", "Allow phone to ring"), isOn: $model.phoneLookupEnabled)
          .font(.headline)
          .toggleStyle(MonochromeToggleStyle())
          .accessibilityIdentifier("手机响铃开关")
          .padding(20)
          .background(Color.efPaper, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        if !model.devices.phoneAuthorized {
          PrimaryButton(title: model.t("允许系统响铃", "Allow system alarm")) {
            model.devices.authorizePhone()
          }
        }
        if model.devices.alerting {
          PrimaryButton(title: model.t("停止响铃", "Stop ringing")) { model.devices.stopPhone() }
        }
        Text(model.devices.error ?? model.devices.status).font(.caption).foregroundStyle(
          Color.efSubtext)
        Button(model.t("重新检测按键功能", "Check button controls")) { model.devices.retry() }
      }
      .padding(22)
    }
    .background(Color.efBackground.ignoresSafeArea())
    .navigationTitle(model.t("反向找手机", "Find Phone"))
    .navigationBarTitleDisplayMode(.inline)
  }
}

struct DeviceSettingsView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.locale) private var locale
  @State private var showFeedback = false
  @State private var showNameEditor = false
  @State private var draftName = ""
  @FocusState private var nameFieldFocused: Bool

  private var trimmedName: String {
    draftName.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  var body: some View {
    List {
      Section(model.t("标签", "Tag")) {
        let tag = model.homeTag
        LabeledContent(model.t("标签名称", "Tag name"), value: tag?.name ?? "—")
        LabeledContent(model.t("连接状态", "Connection"), value: model.tagConnectionText)
        Text(model.tagBatteryText(for: tag, locale: locale))
        LabeledContent(model.t("标签固件版本", "Tag firmware"), value: model.t("未知", "Unknown"))
      }
      Section {
        Button {
          draftName = model.deviceName
          showNameEditor = true
        } label: {
          LabeledContent(model.t("App 显示名称", "App display name"), value: model.deviceName)
        }
        .accessibilityIdentifier("设备名称")
        LabeledContent(
          model.t("软件版本", "App version"),
          value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—")
        ConnectedLabel()
      }
      .foregroundStyle(Color.efText)
      Section {
        NavigationLink(model.t("选择墨水屏", "Select ink display")) { InkBindingView() }
          .accessibilityIdentifier("选择墨水屏")
        NavigationLink(model.t("后端服务设置", "Backend settings")) { ServiceSettingsView() }
          .accessibilityIdentifier("后端服务设置")
        Button(model.t("重新检测按键功能", "Check button controls")) { model.devices.retry() }
      }
      Section(model.t("语言", "Language")) {
        Picker(
          model.t("语言", "Language"),
          selection: Binding(get: { model.language }, set: { model.language = $0 })
        ) {
          Text("中").tag(AppLanguage.chinese)
          Text("En").tag(AppLanguage.english)
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("语言切换")
      }
      Section(model.t("外观", "Appearance")) {
        Picker(
          model.t("主题", "Theme"),
          selection: Binding(get: { model.appearance }, set: { model.appearance = $0 })
        ) {
          ForEach(AppAppearance.allCases) { appearance in
            Text(model.t(appearance.title, appearance.englishTitle)).tag(appearance)
          }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("外观主题")
      }
      Section {
        Button {
          showFeedback = true
        } label: {
          Label(model.t("意见反馈", "Feedback"), systemImage: "text.bubble")
        }
        .foregroundStyle(Color.efText)
        .accessibilityIdentifier("意见反馈")
      }
    }
    .scrollContentBackground(.hidden)
    .background(Color.efBackground)
    .navigationTitle(model.t("设备设置", "Device Settings"))
    .navigationBarTitleDisplayMode(.inline)
    .sheet(isPresented: $showFeedback) {
      FeedbackView()
        .presentationDetents([.large])
    }
    .sheet(isPresented: $showNameEditor) {
      NavigationStack {
        VStack(spacing: 16) {
          TextField(model.t("App 显示名称", "App display name"), text: $draftName)
            .textFieldStyle(.roundedBorder)
            .focused($nameFieldFocused)
            .accessibilityIdentifier("设备名称输入框")
          Text(model.t("此名称仅用于 App，不会更改标签名称。", "This app name does not rename a tag."))
            .font(.footnote).foregroundStyle(Color.efSubtext)
          Spacer()
        }
        .padding(20)
        .background(Color.efBackground)
        .navigationTitle(model.t("修改 App 显示名称", "Edit App Display Name"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button(model.t("取消", "Cancel")) { showNameEditor = false }
          }
          ToolbarItem(placement: .confirmationAction) {
            Button(model.t("保存", "Save")) {
              guard !trimmedName.isEmpty, trimmedName.count <= 40 else { return }
              model.deviceName = trimmedName
              showNameEditor = false
            }
            .disabled(trimmedName.isEmpty || trimmedName.count > 40)
            .accessibilityIdentifier("保存设备名称")
          }
        }
        .onAppear { nameFieldFocused = true }
      }
      .presentationDetents([.medium])
    }
  }
}
