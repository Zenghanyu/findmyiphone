import Foundation
import NearbyInteraction
import Observation

@MainActor @Observable
final class DeviceController {
  private(set) var name = "未连接设备"
  private(set) var status = "等待蓝牙连接"
  private(set) var ready = false
  private(set) var saving = false
  private(set) var delay: Int?
  private(set) var phoneEnabled = true
  private(set) var phoneAuthorized = false
  private(set) var alerting = false
  private(set) var error: String?
  private let remote: SelfieStickService
  private var pendingSave: (Int, CheckedContinuation<Void, Error>)?

  init(remote: SelfieStickService = .shared) {
    self.remote = remote
    remote.onChange = { [weak self] in self?.refresh() }
    refresh()
  }

  private func refresh() {
    name = remote.device?.name ?? "未连接按键配件"
    ready = remote.phase == .ready
    saving = remote.isSaving
    delay = remote.configuration.map { Int($0.delay) }
    phoneEnabled = remote.phoneFindSoundEnabled
    phoneAuthorized = remote.phoneFindAuthorized
    alerting = remote.isPhoneFindAlerting || remote.isPhoneFindScheduling
    error = remote.messageIsError ? remote.message : remote.phoneFindError
    status = ready ? "按键功能已就绪" : remote.message ?? "请先在系统蓝牙中连接按键配件"
    if let (expected, continuation) = pendingSave, !saving {
      pendingSave = nil
      if ready, delay == expected, !remote.messageIsError {
        continuation.resume()
      } else {
        continuation.resume(throwing: DeviceError.unavailable(error ?? "设备未确认保存，请重新读取。"))
      }
    }
  }

  func retry() { remote.retry() }
  func authorizePhone() { remote.requestPhoneFindAuthorization() }
  func setPhoneEnabled(_ enabled: Bool) { remote.savePhoneFindSound(enabled: enabled) }
  func stopPhone() { remote.stopPhoneFind() }
  func saveDelay(_ value: Int) async throws {
    guard ready, !saving, pendingSave == nil, let config = remote.configuration,
      config.supportsOfflineShutter, (0...Int(config.maximumDelay)).contains(value),
      remote.countdownRemaining == nil
    else {
      throw DeviceError.unavailable("设备未就绪或正在拍照，请稍后再试。")
    }
    try await withCheckedThrowingContinuation { continuation in
      pendingSave = (value, continuation)
      remote.save(delay: value)
    }
  }
}

enum DeviceError: LocalizedError {
  case unavailable(String)
  var errorDescription: String? {
    if case .unavailable(let message) = self { return message }
    return nil
  }
}

import CoreBluetooth
import UIKit

@MainActor @Observable
final class RangingController {
  private(set) var tags: [ScannedTag] = []
  private(set) var phase: FinderPhase = .idle
  private(set) var status: (zh: String, en: String)?
  private(set) var sounding = false
  var connectedID: UUID? { attempt.connectedID }
  var batteryLevel: Int? { attempt.batteryLevel }
  private let history: SavedTagHistory
  private var scanner: TagScanner { .shared }
  private var service: TagRangingService { .shared }
  private var attempt = TagAttempt()
  private var owner: UUID?
  private var targetID: UUID?
  private var acceptsMeasurements = false
  private var waitDeadline: Task<Void, Never>?
  private var detailIntent: DetailSoundIntent?
  private var soundPeripheral: CBPeripheral?
  private var commandLink: DetailSoundLink?
  private var confirmedLink: ConfirmedTagLink?
  private var soundDeadline: Task<Void, Never>?

  init(history: SavedTagHistory) { self.history = history }

  // Both entry points lease the same callbacks. A disappearing old view cannot
  // stop its replacement, nor may a duplicate appearance start a second attempt.
  func open(owner: UUID, targetID: UUID?) {
    guard self.owner != owner || self.targetID != targetID || detailIntent != nil else { return }
    releaseOwner()
    self.owner = owner
    self.targetID = targetID
    scan(owner: owner)
  }

  func scan(owner: UUID) {
    guard self.owner == owner, detailIntent == nil else { return }
    reset()
    let token = attempt.token
    scanner.onDiscovered = { [weak self] tag in
      guard let self, self.attempt.token == token, self.scanner.bluetoothState == .poweredOn,
        let id = tag.peripheral?.identifier, UUID(uuidString: tag.address) == id else { return }
      if let target = self.targetID {
        // The detail's Find action already selected exactly this peripheral.
        if target == id { self.connect(tag, id: id) }
      } else if let index = self.tags.firstIndex(where: { $0.address == tag.address }) {
        self.tags[index] = tag
      } else {
        self.tags.append(tag)
        self.present(.choosing)
      }
    }
    scanner.onBluetoothStateChanged = { [weak self] state in
      guard let self, self.attempt.token == token else { return }
      // Keep the delegate installed so a user enabling Bluetooth can retry in place.
      if state == .poweredOn {
        self.present(self.tags.isEmpty ? .scanning : .choosing)
        self.scanner.startDiscoveryScan()
      } else {
        self.tags.removeAll()
        self.present(.bluetooth(state))
      }
    }
    scanner.onBluetoothStateChanged?(scanner.bluetoothState)
  }

  func select(_ tag: ScannedTag, owner: UUID) {
    guard self.owner == owner, attempt.selectedID == nil, targetID == nil,
      let id = tag.peripheral?.identifier, UUID(uuidString: tag.address) == id,
      tags.contains(where: { $0.peripheral?.identifier == id }) else { return }
    connect(tag, id: id)
  }

  private func connect(_ tag: ScannedTag, id: UUID) {
    guard UIApplication.shared.applicationState == .active else { return }
    reset()
    guard scanner.bluetoothState == .poweredOn else {
      present(.bluetooth(scanner.bluetoothState))
      return
    }
    guard NISession.deviceCapabilities.supportsPreciseDistanceMeasurement else {
      present(.unsupported)
      return
    }
    attempt = TagAttempt(selectedID: id)
    let token = attempt.token
    let address = id.uuidString.lowercased()
    present(.connecting)
    scanner.onBluetoothStateChanged = { [weak self] state in
      guard let self, self.attempt.token == token, state != .poweredOn else { return }
      self.finish(.bluetooth(state))
    }
    scanner.onDisconnected = { [weak self] peripheral in
      guard let self, self.attempt.token == token, peripheral === tag.peripheral,
            peripheral.identifier == id else { return }
      self.reportLinkLossIfConfirmed(peripheral)
      self.finish(.disconnected)
    }
    service.onSessionState = { [weak self] source, state in
      guard let self, self.attempt.token == token, source == address else { return }
      let next = self.phase.receiving(state)
      switch next {
      case .failed, .unsupported, .uwbDisabled, .disconnected: self.finish(next)
      default:
        self.present(next)
        self.acceptsMeasurements = state == .ranging
        if self.acceptsMeasurements { self.requestBatteryIfReady() }
        else { self.attempt.invalidateLiveBattery() }
      }
    }
    service.onMeasurement = { [weak self] source, frame in
      guard let self, self.attempt.token == token, source == address, self.acceptsMeasurements else { return }
      self.present(.measurement(distance: frame.distance, azimuth: frame.azimuth))
    }
    service.startRanging(address: address, peripheral: tag.peripheral) { [weak self] session in
      guard let self, self.attempt.token == token else { return }
      guard session != nil, let peripheral = tag.peripheral, peripheral.identifier == id,
        peripheral.state == .connected, self.radioAvailable,
        UIApplication.shared.applicationState == .active else {
        self.finish(.connectionFailed)
        return
      }
      guard self.attempt.confirm(token: token, id: id) else { return }
      self.confirmedLink = ConfirmedTagLink(peripheral)
      self.history.recordConnection(id: id, name: tag.name)
      self.requestBatteryIfReady()
    }
  }

  private func requestBatteryIfReady() {
    guard let id = connectedID, attempt.beginBatteryRequest(whileRanging: acceptsMeasurements) else { return }
    let token = attempt.token
    service.readBattery(address: id.uuidString.lowercased()) { [weak self] level in
      guard let self, UIApplication.shared.applicationState == .active,
        let value = self.attempt.acceptBattery(level, token: token, id: id) else { return }
      self.history.recordBattery(id: id, level: value)
    }
  }

  func toggleSound(owner: UUID) {
    guard self.owner == owner, detailIntent == nil, let address = connectedID?.uuidString.lowercased() else { return }
    if sounding {
      service.stopSound(address: address)
      sounding = false
    } else {
      let token = attempt.token
      service.playSound(address: address) { [weak self] ok in
        guard let self, self.attempt.token == token else { return }
        self.sounding = ok
        if !ok { self.status = ("发送发声指令失败", "Couldn’t play a sound.") }
      }
    }
  }

  private func present(_ next: FinderPhase) {
    guard phase != next else { return }
    phase = next
    waitDeadline?.cancel()
    waitDeadline = nil
    guard next.isWaiting else { return }
    let token = attempt.token
    // End an unresponsive operation; never advance to another active phase on a clock.
    waitDeadline = Task { [weak self] in
      do { try await Task.sleep(for: .seconds(next == .scanning ? 12 : 30)) } catch { return }
      guard let self, self.attempt.token == token, self.phase == next else { return }
      self.finish(next == .scanning ? .notFound : .timedOut)
    }
  }

  private func finish(_ reason: FinderPhase) {
    reset()
    present(reason)
  }

  func close(owner: UUID) {
    if self.owner == owner { releaseOwner() }
  }

  func releaseOwner(for id: UUID) {
    if targetID == id || attempt.selectedID == id { releaseOwner() }
  }

  private var radioAvailable: Bool {
    scanner.bluetoothState == .poweredOn && CBManager.authorization == .allowedAlways
  }

  private func reportLinkLossIfConfirmed(_ peripheral: CBPeripheral) {
    guard owner != nil, connectedID == peripheral.identifier, let confirmedLink,
          confirmedLink.peripheral === peripheral, confirmedLink.reportingUnexpectedLoss else { return }
    history.notifyDisconnect(id: peripheral.identifier)
  }

  func releaseOwner() {
    guard owner != nil else { return }
    owner = nil
    targetID = nil
    reset()
  }

  private func reset() {
    let old = attempt.selectedID
    attempt = TagAttempt()
    confirmedLink = nil // disarm before any explicit close, including a same-ID retry
    let detail = detailIntent
    detailIntent = nil
    soundDeadline?.cancel()
    soundDeadline = nil
    present(.idle)
    scanner.onDiscovered = nil
    scanner.onBluetoothStateChanged = nil
    scanner.onDisconnected = nil
    service.onMeasurement = nil
    service.onSessionState = nil
    scanner.stopScan()
    sounding = false
    acceptsMeasurements = false
    tags.removeAll()
    status = nil
    if let detail {
      if detail.state == .playSent { try? commandLink?.send(play: false, to: detail.id) }
      commandLink?.close()
      commandLink = nil
      if let soundPeripheral { scanner.disconnect(soundPeripheral) }
      soundPeripheral = nil
    } else if let address = old?.uuidString.lowercased() {
      service.stopSound(address: address)
      service.disconnect(address: address)
    }
  }
}

extension RangingController {
  func detailSound(owner: UUID, id: UUID) -> DetailSoundState {
    detailIntent?.state(owner: owner, id: id) ?? .idle
  }

  func toggleDetailSound(owner: UUID, id: UUID) {
    guard UIApplication.shared.applicationState == .active,
          history.records.contains(where: { $0.id == id }),
          self.owner == nil || (self.owner == owner && targetID == id && detailIntent != nil) else { return }
    switch detailSound(owner: owner, id: id) {
    case .waiting, .connecting:
      close(owner: owner)
    case .playSent:
      let link = commandLink, available = radioAvailable
      detailIntent?.stop(peer: id) {
        guard available, let link else { throw CBError(.notConnected) }
        try link.send(play: false, to: id)
      }
      finishDetail()
    case .idle, .error, .stopSent:
      startDetailSound(owner: owner, id: id)
    }
  }

  private func startDetailSound(owner: UUID, id: UUID) {
    releaseOwner()
    self.owner = owner
    targetID = id
    attempt = TagAttempt(selectedID: id)
    let token = attempt.token
    detailIntent = DetailSoundIntent(owner: owner, id: id)
    setSoundDeadline(token: token)
    scanner.onDiscovered = { [weak self] tag in
      guard let self, self.attempt.token == token, self.radioAvailable,
            UIApplication.shared.applicationState == .active, let peripheral = tag.peripheral,
            self.detailIntent?.found(address: tag.address, peer: peripheral.identifier) == true else { return }
      self.scanner.stopScan()
      self.soundPeripheral = peripheral
      self.setSoundDeadline(token: token)
      self.connectForSound(peripheral, id: id, name: tag.name, token: token)
    }
    scanner.onBluetoothStateChanged = { [weak self] state in
      guard let self, self.attempt.token == token else { return }
      if state == .unknown { return } // central is initializing; deadline still applies
      if state == .poweredOn, self.radioAvailable {
        if self.detailIntent?.state == .waiting, UIApplication.shared.applicationState == .active {
          self.scanner.startDiscoveryScan()
        }
      } else {
        self.failDetail("蓝牙不可用，请检查系统设置。", "Bluetooth is unavailable. Check Settings.")
      }
    }
    scanner.onBluetoothStateChanged?(scanner.bluetoothState)
  }

  private func connectForSound(_ peripheral: CBPeripheral, id: UUID, name: String, token: UUID) {
    scanner.onDisconnected = { [weak self] peer in
      guard let self, self.attempt.token == token, peer === peripheral, peer.identifier == id else { return }
      self.reportLinkLossIfConfirmed(peer)
      self.failDetail("标签连接已断开。", "Tag disconnected.")
    }
    scanner.connect(peripheral) { [weak self] result in
      guard let self, self.attempt.token == token, self.detailIntent?.state == .connecting else { return }
      guard case .success(let peer) = result, peer === peripheral, peer.identifier == id,
            peer.state == .connected, self.radioAvailable, UIApplication.shared.applicationState == .active,
            self.attempt.confirm(token: token, id: peer.identifier) else {
        self.failDetail("无法连接到此标签，请重试。", "Couldn’t connect to this tag. Try again.")
        return
      }
      self.confirmedLink = ConfirmedTagLink(peer)
      self.history.recordConnection(id: id, name: name)
      let link = DetailSoundLink(peer)
      self.commandLink = link
      link.transport.onGattReady = { [weak self, weak link] in
        guard let self, let link, self.attempt.token == token, self.commandLink === link,
              self.connectedID == id, link.peripheral === peripheral,
              self.detailIntent?.state == .connecting else { return }
        guard self.radioAvailable, UIApplication.shared.applicationState == .active else {
          self.failDetail("连接不可用，未发送播放指令。", "Connection unavailable. Play command not sent.")
          return
        }
        self.detailIntent?.play(peer: link.peripheral.identifier, ready: link.transport.isGattReady) {
          try link.send(play: true, to: id)
        }
        if self.detailIntent?.state == .playSent {
          self.soundDeadline?.cancel()
          self.soundDeadline = nil
        } else if case .error = self.detailIntent?.state { self.finishDetail() }
      }
    }
  }

  private func setSoundDeadline(token: UUID) {
    soundDeadline?.cancel()
    soundDeadline = Task { [weak self] in
      do { try await Task.sleep(for: .seconds(12)) } catch { return }
      guard let self, self.attempt.token == token else { return }
      if self.detailIntent?.state == .waiting {
        self.failDetail("附近未发现此标签。请靠近后重试。", "This tag wasn’t found nearby. Move closer and try again.")
      } else if self.detailIntent?.state == .connecting {
        self.failDetail("标签连接尚未就绪，未发送播放指令。", "Tag connection wasn’t ready. Play command not sent.")
      }
    }
  }

  private func failDetail(_ zh: String, _ en: String) {
    detailIntent?.fail(zh, en)
    finishDetail()
  }

  /// Keep just the scoped terminal UI result; invalidate callbacks before releasing hardware.
  private func finishDetail() {
    let result = detailIntent
    reset()
    detailIntent = result
  }
}
