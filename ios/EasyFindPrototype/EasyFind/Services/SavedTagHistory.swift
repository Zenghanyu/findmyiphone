import EasyFindCore
import Foundation
import Observation

struct SavedTag: Codable, Identifiable, Equatable {
  struct Battery: Codable, Equatable {
    let level: Int
    let measuredAt: Date
  }

  let id: UUID  // CoreBluetooth peripheral identifier, not an advertised name.
  let advertisedName: String
  var alias: String?
  fileprivate var linkAlert: Bool?
  var name: String { alias ?? advertisedName }
  var linkAlertEnabled: Bool { linkAlert == true }

  // Keep the existing file format: pre-alias records store the BLE name as “name”.
  private enum CodingKeys: String, CodingKey {
    case id, advertisedName = "name", alias, linkAlert, lastConnected, battery
  }
  let lastConnected: Date
  var battery: Battery?
}

@MainActor @Observable
final class SavedTagHistory {
  private let store: JSONFileStore<[SavedTag]>
  private(set) var records: [SavedTag] = []
  private(set) var loadFailed = false
  @ObservationIgnored var onWriteFailure: (() -> Void)?
  @ObservationIgnored var onUnexpectedDisconnect: ((UUID) -> Void)?
  @ObservationIgnored var onConfirmedConnection: ((UUID) -> Void)?

  init(url: URL) {
    store = JSONFileStore(url: url)
    do {
      let loaded = try store.load() ?? []
      // Treat malformed history like an unreadable file; never replace it with defaults.
      guard Set(loaded.map(\.id)).count == loaded.count,
        loaded.allSatisfy({ $0.battery.map { (0...100).contains($0.level) } ?? true })
      else { loadFailed = true; return }
      records = loaded.sorted { $0.lastConnected > $1.lastConnected }
    } catch { loadFailed = true }
  }

  func recordConnection(id: UUID, name: String, at date: Date = .now) {
    onConfirmedConnection?(id)
    guard !loadFailed else { return }
    var next = records
    let old = next.firstIndex { $0.id == id }.map { next.remove(at: $0) }
    let displayName = name.trimmingCharacters(in: .whitespacesAndNewlines)
    let record = SavedTag(id: id, advertisedName: displayName.isEmpty ? (old?.advertisedName ?? "EasyFind Tag") : displayName,
                          alias: old?.alias, linkAlert: old?.linkAlert, lastConnected: date, battery: old?.battery)
    next.insert(record, at: next.firstIndex { $0.lastConnected <= date } ?? next.endIndex)
    _ = commit(next)
  }

  func recordBattery(id: UUID, level: Int, at date: Date = .now) {
    guard !loadFailed, (0...100).contains(level), let index = records.firstIndex(where: { $0.id == id }) else { return }
    var next = records
    next[index].battery = .init(level: level, measuredAt: date)
    _ = commit(next)
  }

  @discardableResult
  func rename(_ id: UUID, to input: String) -> Bool {
    let name = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty else { return false }
    return update(id) { $0.alias = name }
  }

  @discardableResult
  func setLinkAlert(id: UUID, enabled: Bool) -> Bool {
    update(id) { $0.linkAlert = enabled }
  }

  private func update(_ id: UUID, _ edit: (inout SavedTag) -> Void) -> Bool {
    guard !loadFailed, let index = records.firstIndex(where: { $0.id == id }) else { return false }
    var next = records
    edit(&next[index])
    return commit(next)
  }

  func forget(_ id: UUID) -> Bool {
    guard !loadFailed, let index = records.firstIndex(where: { $0.id == id }) else { return false }
    var next = records
    next.remove(at: index)
    return commit(next)
  }

  private func commit(_ next: [SavedTag]) -> Bool {
    do {
      try store.save(next)
      records = next
      return true
    } catch {
      onWriteFailure?()
      return false
    }
  }
}

/// The SDK's state, start completion and battery reply can arrive independently.
/// Scope all three to one explicit selection. A scan alone has no selected ID.
struct TagAttempt {
  let token = UUID()
  let selectedID: UUID?
  private(set) var connectedID: UUID?
  private(set) var batteryLevel: Int?
  private var batteryRequested = false
  private var batteryPending = false

  init(selectedID: UUID? = nil) { self.selectedID = selectedID }

  mutating func confirm(token: UUID, id: UUID) -> Bool {
    guard self.token == token, selectedID == id, connectedID == nil else { return false }
    connectedID = id
    return true
  }

  mutating func beginBatteryRequest(whileRanging: Bool) -> Bool {
    guard whileRanging, connectedID != nil, !batteryRequested else { return false }
    batteryRequested = true
    batteryPending = true
    return true
  }

  mutating func invalidateLiveBattery() {
    batteryLevel = nil
    batteryPending = false
  }

  mutating func acceptBattery(_ level: Int?, token: UUID, id: UUID) -> Int? {
    guard self.token == token, connectedID == id, batteryPending else { return nil }
    batteryPending = false
    guard let level, (0...100).contains(level) else { return nil }
    batteryLevel = level
    return level
  }
}
