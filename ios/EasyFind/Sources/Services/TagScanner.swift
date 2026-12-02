import CoreBluetooth

/// 一次扫描到的 Tag 快照。
/// A snapshot of one discovered tag.
struct ScannedTag {
    /// `peripheral.identifier.uuidString.lowercased()`，与 SDK/上层统一的小写地址。
    let address: String
    /// 广播名（广告包 LocalName 优先，回退到 peripheral.name）。
    let name: String
    let rssi: Int
    /// 真实 BLE 外设；模拟器 Mock 模式下为 `nil`。
    let peripheral: CBPeripheral?
    let lastSeenAt: Date
}

/// 精简 BLE 扫描器：发现 EasyFind UWB 标签并按需连接。
///
/// 从 UWBSeek Runner 的 `TagMonitorService` 提取扫描/连接核心，去掉后台监控、
/// 离开提醒、Find My 同步等 EasyFind 单页版不再需要的逻辑。
///
/// Minimal BLE scanner: discovers EasyFind UWB tags and connects on demand.
final class TagScanner: NSObject, CBCentralManagerDelegate {

    static let shared = TagScanner()

    // MARK: - 服务 UUID（与 UWBSeek 一致）
    /// 主 NI accessory 服务。
    static let niServiceUUID = CBUUID(string: "00002761-08C2-11E1-9073-0E8AC72E1001")
    /// 备选 NI accessory 服务（Android NI accessory server）。
    static let altServiceUUID = CBUUID(string: "48FE3E40-0817-4BB2-8633-3073689C2DBA")
    /// Beacon 板服务。
    static let beaconServiceUUID = CBUUID(string: "00002760-08C2-11E1-9073-0E8AC72E1001")

    private static let knownUUIDs: [CBUUID] = [
        niServiceUUID, altServiceUUID, beaconServiceUUID
    ]

    private(set) var centralManager: CBCentralManager!
    private var discovered: [String: ScannedTag] = [:]
    private struct Request {
        let peripheral: CBPeripheral
        let completion: (Result<CBPeripheral, Error>) -> Void
    }
    private enum Link {
        case connecting(Request)
        case connected(CBPeripheral)
        // CoreBluetooth reports a peripheral, not an attempt ID. Drain the old
        // cancellation before issuing a new user request for the same UUID.
        case cancelling(CBPeripheral, next: Request?)
    }
    private var links: [UUID: Link] = [:]

    /// 蓝牙状态变化（主线程回调）。
    var onBluetoothStateChanged: ((CBManagerState) -> Void)?
    /// 发现已知服务 UUID 的标签。
    var onDiscovered: ((ScannedTag) -> Void)?
    /// 已连接外设断开。
    var onDisconnected: ((CBPeripheral) -> Void)?

    private override init() {
        super.init()
        centralManager = CBCentralManager(delegate: self, queue: nil)
    }

    var isScanning: Bool { centralManager.isScanning }
    var bluetoothState: CBManagerState { centralManager.state }

    // MARK: - 扫描

    /// 开始发现模式扫描：不过滤服务（允许发现所有广告），回调中按已知 UUID 过滤。
    /// 与 UWBSeek `setDiscoveryMode(true)` 行为一致。
    func startDiscoveryScan() {
        guard centralManager.state == .poweredOn else { return }
        centralManager.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
        )
    }

    /// 停止扫描。
    func stopScan() {
        guard centralManager.isScanning else { return }
        centralManager.stopScan()
    }

    // MARK: - 连接

    func connect(_ peripheral: CBPeripheral, completion: @escaping (Result<CBPeripheral, Error>) -> Void) {
        let request = Request(peripheral: peripheral, completion: completion)
        if case .cancelling(let old, _) = links[peripheral.identifier] {
            links[peripheral.identifier] = .cancelling(old, next: request)
            return
        }
        links[peripheral.identifier] = .connecting(request)
        centralManager.connect(peripheral, options: nil)
    }

    func disconnect(_ peripheral: CBPeripheral) {
        let id = peripheral.identifier
        guard let link = links[id] else { return }
        if case .cancelling(let old, _) = link {
            links[id] = .cancelling(old, next: nil)
        } else if centralManager.state == .poweredOn {
            links[id] = .cancelling(peripheral, next: nil)
            centralManager.cancelPeripheralConnection(peripheral)
        } else {
            links.removeValue(forKey: id)
        }
    }

    // MARK: - CBCentralManagerDelegate

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central.state != .poweredOn else {
            onBluetoothStateChanged?(central.state)
            return
        }
        let interrupted = links.values
        links.removeAll()
        onBluetoothStateChanged?(central.state)
        for link in interrupted {
            switch link {
            case .connecting(let request), .cancelling(_, .some(let request)):
                request.completion(.failure(CBError(.notConnected)))
            default: break
            }
        }
    }

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let serviceUUIDs = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let hasKnownService = !serviceUUIDs.isEmpty
            && serviceUUIDs.contains(where: { Self.knownUUIDs.contains($0) })
        guard hasKnownService else { return }

        let address = peripheral.identifier.uuidString.lowercased()
        let advName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let name = advName ?? peripheral.name ?? "EasyFind Tag"
        let tag = ScannedTag(
            address: address,
            name: name,
            rssi: RSSI.intValue,
            peripheral: peripheral,
            lastSeenAt: Date()
        )
        discovered[address] = tag
        onDiscovered?(tag)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        let id = peripheral.identifier
        if case .cancelling(let old, _) = links[id], old === peripheral {
            central.cancelPeripheralConnection(peripheral)
            return
        }
        guard case .connecting(let request) = links[id], request.peripheral === peripheral else { return }
        links[id] = .connected(peripheral)
        request.completion(.success(peripheral))
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        finishLink(peripheral, error: error)
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        finishLink(peripheral, error: error)
    }

    private func finishLink(_ peripheral: CBPeripheral, error: Error?) {
        let id = peripheral.identifier
        switch links[id] {
        case .cancelling(let old, let next) where old === peripheral:
            links.removeValue(forKey: id)
            if let next { connect(next.peripheral, completion: next.completion) }
        case .connecting(let request) where request.peripheral === peripheral:
            links.removeValue(forKey: id)
            request.completion(.failure(error ?? CBError(.notConnected)))
        case .connected(let active) where active === peripheral:
            links.removeValue(forKey: id)
            onDisconnected?(peripheral)
        default: break
        }
    }
}
