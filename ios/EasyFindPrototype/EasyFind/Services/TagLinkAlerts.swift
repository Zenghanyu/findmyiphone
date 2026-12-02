import CoreBluetooth
import UIKit
import UserNotifications

/// OS permission is independent of the user's saved preference for each tag.
enum TagLinkPermission {
  case notDetermined, denied, enabled, quiet, unavailable

  init(_ settings: UNNotificationSettings) {
    switch settings.authorizationStatus {
    case .notDetermined: self = .notDetermined
    case .denied: self = .denied
    case .provisional: self = .quiet
    case .authorized, .ephemeral:
      if settings.alertSetting == .enabled {
        self = .enabled
      } else if settings.notificationCenterSetting == .enabled || settings.soundSetting == .enabled {
        self = .quiet
      } else {
        self = .unavailable
      }
    @unknown default: self = .unavailable
    }
  }

  var permitsDelivery: Bool { self == .enabled || self == .quiet }
}

@MainActor
extension SavedTagHistory {
  /// Only called from the session owner's identity-confirmed, unexpected BLE loss path.
  func notifyDisconnect(id: UUID) {
    guard !loadFailed, records.contains(where: { $0.id == id && $0.linkAlertEnabled }) else { return }
    onUnexpectedDisconnect?(id)
  }
}

@MainActor
final class TagLinkAlerts {
  private let center = UNUserNotificationCenter.current()
  private var pending: [UUID: (token: UUID, task: Task<Void, Never>)] = [:]

  private func identifier(_ id: UUID) -> String { "easyfind.tag-link-loss." + id.uuidString }

  func permission() async -> TagLinkPermission {
    TagLinkPermission(await center.notificationSettings())
  }

  /// Called only from a user gesture, never from startup, reconnection, or delivery.
  func requestPermission() async throws -> TagLinkPermission {
    if await permission() == .notDetermined {
      _ = try await center.requestAuthorization(options: [.alert, .sound])
    }
    return await permission()
  }

  func clear(id: UUID) {
    pending[id]?.task.cancel()
    removeNotification(id: id)
  }

  private func removeNotification(id: UUID) {
    let identifiers = [identifier(id)]
    center.removePendingNotificationRequests(withIdentifiers: identifiers)
    center.removeDeliveredNotifications(withIdentifiers: identifiers)
  }

  private var canReportLinkLoss: Bool {
    UIApplication.shared.applicationState == .active && CBManager.authorization == .allowedAlways
      && TagScanner.shared.bluetoothState == .poweredOn
  }

  func deliver(id: UUID, model: AppModel) {
    guard canReportLinkLoss else { return }
    let previous = pending[id]?.task
    previous?.cancel()
    let token = UUID()
    let task = Task { [weak model] in
      // Do not let cleanup from an in-flight add remove a newer loss for the same tag.
      await previous?.value
      defer { if pending[id]?.token == token { pending[id] = nil } }
      guard !Task.isCancelled, await permission().permitsDelivery, !Task.isCancelled,
        canReportLinkLoss, let model, model.ranging.connectedID != id,
        let record = model.tagHistory.records.first(where: { $0.id == id }), record.linkAlertEnabled
      else { return }

      let content = UNMutableNotificationContent()
      content.title = model.t("蓝牙连接已断开", "Bluetooth connection lost")
      content.body = model.t(
        "与“\(record.name)”的连接意外断开。请检查标签电量和蓝牙信号。",
        "The connection to “\(record.name)” ended unexpectedly. Check the tag’s power and Bluetooth signal.")
      content.sound = .default
      let request = UNNotificationRequest(identifier: identifier(id), content: content, trigger: nil)
      do {
        try await center.add(request)
        if Task.isCancelled { removeNotification(id: id) }
      } catch {
        guard !Task.isCancelled, canReportLinkLoss else { return }
        model.errorMessage = model.t("无法发送断连提醒。", "Couldn’t deliver the link alert.")
      }
    }
    pending[id] = (token, task)
  }
}
