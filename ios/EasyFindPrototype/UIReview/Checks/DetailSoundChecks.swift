import Foundation
import CoreFoundation

// Event sources/sinks for the host check only. The runner compiles the production
// TagScanner, disconnect delegate bridge, controller, command adapter and FinderPhase unchanged
// apart from platform imports and the ObjC selector annotation.
enum CBManagerState { case unknown, poweredOff, poweredOn, unauthorized }
enum CBManager {
  enum Authorization { case denied, allowedAlways }
  static var authorization: Authorization = .allowedAlways
}
struct CBError: Error {
  enum Code { case notConnected, operationCancelled, connectionTimeout, peripheralDisconnected }
  let code: Code
  init(_ code: Code) { self.code = code }
}
struct CBUUID: Equatable { let string: String }
let CBCentralManagerScanOptionAllowDuplicatesKey = "duplicates"
let CBAdvertisementDataServiceUUIDsKey = "services"
let CBAdvertisementDataLocalNameKey = "name"
protocol CBCentralManagerDelegate: AnyObject {}
final class CBCentralManager {
  var isScanning = false, connects = 0, cancellations = 0
  var state = CBManagerState.poweredOn
  init(delegate: CBCentralManagerDelegate, queue: DispatchQueue?) {}
  func scanForPeripherals(withServices: [CBUUID]?, options: [String: Any]?) { isScanning = true }
  func stopScan() { isScanning = false }
  func connect(_ peripheral: CBPeripheral, options: [String: Any]?) { connects += 1 }
  func cancelPeripheralConnection(_ peripheral: CBPeripheral) { cancellations += 1 }
}
final class CBPeripheral {
  enum State { case disconnected, connected }
  var state = State.disconnected
  var name: String? = "Fixture"
  var canSendWriteWithoutResponse = true
  weak var delegate: AnyObject?
  let identifier: UUID
  init(_ id: UUID) { identifier = id }
}
final class UIApplication {
  enum State { case active, background }
  static let shared = UIApplication()
  var applicationState = State.active
}
enum NISession {
  struct Capabilities { var supportsPreciseDistanceMeasurement = false }
  static var deviceCapabilities = Capabilities()
}
final class CoreBluetoothTransport {
  let peer: CBPeripheral
  var onGattReady: (() -> Void)?
  var isGattReady = false
  var bluetoothPeerIdentifier: UUID? { peer.identifier }
  init(peripheral: CBPeripheral) { peer = peripheral; peripheral.delegate = self }
}
final class RangingSession {
  let transport: CoreBluetoothTransport
  var closed = false, reject = false
  var commands: [Bool] = []
  init(_ transport: CoreBluetoothTransport) { self.transport = transport }
  func playSound() throws { try write(true) }
  func stopSound() throws { try write(false) }
  private func write(_ play: Bool) throws {
    precondition(!closed)
    if reject { throw CBError(.notConnected) }
    commands.append(play)
  }
  func close() { closed = true }
}
final class FindMyTagSDK {
  struct Config { let enableARFusion, enableCameraAssistance, enableChipAuthentication: Bool }
  static var sessions: [RangingSession] = []
  init(config: Config) {}
  func createSession(transport: CoreBluetoothTransport) -> RangingSession {
    let session = RangingSession(transport)
    Self.sessions.append(session)
    return session
  }
  func release() {}
}
enum SessionStopReason { case failedToStartIncompatibleDevices, failedToStartUwbDisabled, other }
enum SessionState: Equatable {
  case idle, connecting, oobExchange(String), ranging, recovering(SessionStopReason), suspended, transportLost, error(SessionStopReason)
}
final class TagRangingService {
  struct Measurement { let distance: Float; let azimuth: Float? }
  static let shared = TagRangingService()
  var onSessionState: ((String, SessionState) -> Void)?
  var onMeasurement: ((String, Measurement) -> Void)?
  var finderPeer: CBPeripheral?
  func startRanging(address: String, peripheral: CBPeripheral?, completion: @escaping (RangingSession?) -> Void) {
    guard let peripheral else { completion(nil); return }
    finderPeer = peripheral
    TagScanner.shared.connect(peripheral) { result in
      completion((try? result.get()).map { RangingSession(CoreBluetoothTransport(peripheral: $0)) })
    }
  }
  func disconnect(address: String) { if let finderPeer { TagScanner.shared.disconnect(finderPeer) }; finderPeer = nil }
  func readBattery(address: String, completion: (Int?) -> Void) { completion(nil) }
  func playSound(address: String, completion: (Bool) -> Void) { fatalError("unexpected finder command") }
  func stopSound(address: String) {}
}
final class SavedTagHistory {
  struct Saved { let id: UUID }
  var records: [Saved], connections: [UUID] = [], losses: [UUID] = []
  init(_ ids: [UUID]) { records = ids.map(Saved.init) }
  func recordConnection(id: UUID, name: String) { connections.append(id) }
  func recordBattery(id: UUID, level: Int) {}
  func notifyDisconnect(id: UUID) { losses.append(id) }
}

@main
struct DetailSoundChecks {
  @MainActor static func main() {
    let id = UUID(), other = UUID(), owner = UUID(), finder = UUID()
    let peer = CBPeripheral(id), wrong = CBPeripheral(other)
    let history = SavedTagHistory([id, other]), scanner = TagScanner.shared
    let c = RangingController(history: history), central = scanner.centralManager!
    @MainActor func state() -> DetailSoundState { c.detailSound(owner: owner, id: id) }
    @MainActor func tap() { c.toggleDetailSound(owner: owner, id: id) }
    func ad(_ p: CBPeripheral) {
      scanner.centralManager(central, didDiscover: p, advertisementData: [CBAdvertisementDataServiceUUIDsKey: [TagScanner.niServiceUUID]], rssi: -50)
    }
    @MainActor func establish() {
      peer.state = .connected
      scanner.centralManager(central, didConnect: peer)
      precondition(c.connectedID == id)
    }
    func loss(_ error: CBError.Code?, timestamp: CFAbsoluteTime = CFAbsoluteTimeGetCurrent(), reconnecting: Bool = false) {
      peer.state = .disconnected
      scanner.centralManager(central, didDisconnectPeripheral: peer, timestamp: timestamp, isReconnecting: reconnecting, error: error.map(CBError.init))
    }
    @MainActor func start() -> RangingSession {
      tap(); ad(peer); establish()
      precondition(state() == .connecting)
      return FindMyTagSDK.sessions.last!
    }
    func ready(_ session: RangingSession) {
      session.transport.isGattReady = true
      session.transport.onGattReady?()
    }
    @MainActor func expectError() { guard case .error = state() else { fatalError("Missing scoped error") } }

    // Wrong UUID, mismatched advertised address, scoped controls and old discovery after cancel.
    tap(); precondition(state() == .waiting && c.detailSound(owner: finder, id: id) == .idle)
    precondition(c.detailSound(owner: owner, id: other) == .idle)
    ad(wrong)
    scanner.onDiscovered?(.init(address: id.uuidString, name: "Wrong", rssi: -40, peripheral: wrong, lastSeenAt: .now))
    precondition(central.connects == 0)
    let oldAd = scanner.onDiscovered
    tap(); precondition(state() == .idle && !central.isScanning)
    oldAd?(.init(address: id.uuidString, name: "Old", rssi: -40, peripheral: peer, lastSeenAt: .now))
    precondition(central.connects == 0)

    // Cancel during connect; retry same CBPeripheral before the old cancellation drains.
    tap(); ad(peer); precondition(state() == .connecting)
    tap(); tap(); ad(peer)
    precondition(central.connects == 1 && history.connections.isEmpty)
    scanner.centralManager(central, didConnect: peer) // stale success while cancelling
    loss(nil); precondition(central.connects == 2 && FindMyTagSDK.sessions.isEmpty)
    establish(); let first = FindMyTagSDK.sessions.last!, staleReady = first.transport.onGattReady
    precondition(history.connections == [id] && first.commands.isEmpty)
    // No fake success from connect; no ranging capability requirement; duplicate GATT ready is harmless.
    first.transport.onGattReady?(); precondition(first.commands.isEmpty && state() == .connecting)
    ready(first); ready(first); precondition(first.commands == [true] && state() == .playSent)
    c.close(owner: finder); c.releaseOwner(for: other); c.toggleDetailSound(owner: finder, id: other)
    precondition(first.commands == [true] && state() == .playSent)
    tap(); precondition(first.commands == [true, false] && state() == .stopSent && first.closed)
    loss(.peripheralDisconnected); precondition(history.losses.isEmpty)

    // An old ready callback for the same UUID cannot send to its successor; SDK throws never show success.
    let rejected = start(); staleReady?(); precondition(rejected.commands.isEmpty)
    rejected.reject = true; ready(rejected); expectError(); precondition(rejected.commands.isEmpty && rejected.closed)
    loss(nil)
    let stopFailure = start(); ready(stopFailure); stopFailure.reject = true; tap(); expectError()
    precondition(stopFailure.commands == [true]); loss(nil)

    // Leave for the finder while a GATT callback is outstanding; late close cannot stop new owner.
    let abandoned = start(), abandonedReady = abandoned.transport.onGattReady
    NISession.deviceCapabilities.supportsPreciseDistanceMeasurement = true
    c.open(owner: finder, targetID: id); c.close(owner: owner); abandonedReady?()
    precondition(abandoned.closed && abandoned.commands.isEmpty && central.isScanning && state() == .idle)
    loss(.peripheralDisconnected); ad(peer); establish()
    TagRangingService.shared.onSessionState?(id.uuidString.lowercased(), .transportLost)
    precondition(history.losses.isEmpty && c.connectedID == nil)
    loss(nil); c.close(owner: finder)

    // Only a timestamped, qualified, active established link loss can alert.
    _ = start(); let live = FindMyTagSDK.sessions.last!, obsolete = scanner.onDisconnected
    scanner.centralManager(central, didDisconnectPeripheral: CBPeripheral(id), timestamp: CFAbsoluteTimeGetCurrent(), isReconnecting: false, error: CBError(.peripheralDisconnected))
    scanner.centralManager(central, didDisconnectPeripheral: peer, timestamp: 1, isReconnecting: false, error: CBError(.connectionTimeout))
    precondition(c.connectedID == id && !live.closed && history.losses.isEmpty)
    loss(.connectionTimeout); expectError(); precondition(history.losses == [id] && live.closed)
    loss(.connectionTimeout); obsolete?(peer); precondition(history.losses == [id])
    _ = start(); obsolete?(peer); precondition(c.connectedID == id)
    scanner.centralManager(central, didFailToConnect: peer, error: CBError(.connectionTimeout))
    expectError(); precondition(history.losses == [id])
    _ = start(); loss(.operationCancelled)
    _ = start(); loss(.peripheralDisconnected, reconnecting: true)
    _ = start(); central.state = .poweredOff; loss(.peripheralDisconnected); central.state = .poweredOn
    _ = start(); CBManager.authorization = .denied; loss(.peripheralDisconnected); CBManager.authorization = .allowedAlways
    _ = start(); UIApplication.shared.applicationState = .background; loss(.peripheralDisconnected); UIApplication.shared.applicationState = .active
    _ = start(); loss(nil)
    _ = start(); peer.state = .disconnected; scanner.centralManager(central, didDisconnectPeripheral: peer, error: CBError(.peripheralDisconnected))
    precondition(history.losses == [id]) // legacy ambiguous callback has no timestamp/event proof
    tap(); ad(peer); loss(.connectionTimeout); expectError(); precondition(history.losses == [id])

    // Explicitly release during play: best-effort stop only for the live same-tag command session.
    let exiting = start(); ready(exiting); c.releaseOwner(for: id); loss(.peripheralDisconnected)
    precondition(exiting.commands == [true, false] && state() == .idle && history.losses == [id])
    c.open(owner: finder, targetID: id); ad(peer); establish(); loss(.peripheralDisconnected)
    precondition(c.phase == .disconnected && history.losses == [id, id]); c.close(owner: finder)
    print("PASS: scoped scan/connect/play/stop, SDK errors, cancellation, stale same-tag callbacks, finder handoff and confirmed-only disconnects")
  }
}
