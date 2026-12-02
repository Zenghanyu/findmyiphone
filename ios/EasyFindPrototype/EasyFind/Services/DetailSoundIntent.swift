import Foundation

enum DetailSoundState: Equatable {
  case idle, waiting, connecting, playSent, stopSent
  case error(zh: String, en: String)
}

/// One explicit button press. A new attempt gets a new instance, including for the same UUID.
struct DetailSoundIntent {
  let owner: UUID
  let id: UUID
  private(set) var state: DetailSoundState = .waiting

  func state(owner: UUID, id: UUID) -> DetailSoundState {
    self.owner == owner && self.id == id ? state : .idle
  }

  mutating func found(address: String, peer: UUID) -> Bool {
    guard state == .waiting, peer == id, UUID(uuidString: address) == id else { return false }
    state = .connecting
    return true
  }

  mutating func play(peer: UUID, ready: Bool, send: () throws -> Void) {
    guard state == .connecting, peer == id, ready else { return }
    do { try send(); state = .playSent }
    catch { state = .error(zh: "未能发送播放指令，请重试。", en: "Couldn’t send the play command. Try again.") }
  }

  mutating func stop(peer: UUID, send: () throws -> Void) {
    guard state == .playSent, peer == id else { return }
    do { try send(); state = .stopSent }
    catch { state = .error(zh: "未能确认停止指令。", en: "Couldn’t confirm the stop command.") }
  }

  mutating func fail(_ zh: String, _ en: String) { state = .error(zh: zh, en: en) }
  mutating func cancel() { state = .idle }
}

/// Only a real, non-reconnecting CoreBluetooth disconnect in this confirmed link's lifetime.
/// SDK transportLost, failed connect, nil/cancelled error and BT/permission changes are not evidence.
struct ConfirmedLossWindow {
  let established: TimeInterval

  func allows(timestamp: TimeInterval, now: TimeInterval, knownLinkError: Bool, reconnecting: Bool,
              disconnected: Bool, poweredOn: Bool, authorized: Bool, foreground: Bool) -> Bool {
    timestamp >= established && timestamp <= now && knownLinkError && !reconnecting
      && disconnected && poweredOn && authorized && foreground
  }
}
