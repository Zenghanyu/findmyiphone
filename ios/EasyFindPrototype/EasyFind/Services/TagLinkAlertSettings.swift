import SwiftUI
import UIKit

/// Rows for the selected tag's Notifications section. Reading settings never prompts.
struct TagLinkAlertSettings: View {
  let id: UUID
  @Environment(AppModel.self) private var model
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.openURL) private var openURL
  @State private var permission: TagLinkPermission?
  @State private var requesting = false

  var body: some View {
    if let record = model.tagHistory.records.first(where: { $0.id == id }) {
      Toggle(model.t("离开提醒", "Link loss alerts"), isOn: Binding(
        get: { record.linkAlertEnabled }, set: setEnabled))
        .toggleStyle(MonochromeToggleStyle())
        .disabled(requesting)
        .accessibilityIdentifier("saved-tag-link-alert")
        .task(id: scenePhase) {
          guard scenePhase == .active else { return }
          let current = await model.tagLinkAlerts.permission()
          if !Task.isCancelled { permission = current }
        }

      Text(model.t(
        "仅在前台查找或发声期间提醒已连接标签的意外断连。电量不足或信号弱也会断连，不代表标签已离开。",
        "Alerts only during a foreground Find or Play Sound session. A dropped link can mean low power or weak signal, not necessarily separation."))
        .font(.footnote).foregroundStyle(Color.efSubtext)
        .fixedSize(horizontal: false, vertical: true)

      if let permission {
        Text(permissionMessage(permission))
          .font(.footnote).foregroundStyle(Color.efSubtext)
          .accessibilityIdentifier("saved-tag-notification-permission")
        if permission == .notDetermined {
          if record.linkAlertEnabled {
            Button(model.t("允许系统通知", "Allow notifications"), action: requestPermission)
              .disabled(requesting)
          }
        } else if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
          Button(model.t("系统通知设置", "Notification settings")) { openURL(url) }
            .accessibilityIdentifier("saved-tag-notification-settings")
        }
      }
    }
  }

  private func setEnabled(_ enabled: Bool) {
    guard model.tagHistory.setLinkAlert(id: id, enabled: enabled) else { return }
    if enabled { requestPermission() } else { model.tagLinkAlerts.clear(id: id) }
  }

  private func requestPermission() {
    guard !requesting else { return }
    requesting = true
    Task { @MainActor in
      defer { requesting = false }
      do {
        permission = try await model.tagLinkAlerts.requestPermission()
      } catch {
        permission = await model.tagLinkAlerts.permission()
        model.errorMessage = model.t(
          "无法请求通知权限。请检查系统通知设置。", "Couldn’t request notification permission. Check notification settings.")
      }
    }
  }

  private func permissionMessage(_ value: TagLinkPermission) -> String {
    switch value {
    case .notDetermined: model.t("尚未请求系统通知权限。", "Notification permission hasn’t been requested.")
    case .denied, .unavailable: model.t(
      "系统通知已关闭，无法发送提醒。", "System notifications are off. Alerts can’t be delivered.")
    case .quiet: model.t(
      "系统允许通知，但可能不会显示横幅。", "Notifications are allowed, but banners may not appear.")
    case .enabled: model.t("系统已允许通知。", "System notifications are allowed.")
    }
  }
}
