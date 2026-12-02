import CoreBluetooth
import UIKit

/// Combined target only. TagScanner shares finishLink between didFailToConnect and
/// didDisconnect and discards the cause. Never infer an alert from onDisconnected alone.
@MainActor
final class ConfirmedTagLink {
  fileprivate static weak var current: ConfirmedTagLink?
  let peripheral: CBPeripheral
  fileprivate let window = ConfirmedLossWindow(established: CFAbsoluteTimeGetCurrent())
  fileprivate(set) var reportingUnexpectedLoss = false

  init(_ peripheral: CBPeripheral) {
    self.peripheral = peripheral
    Self.current = self
  }
}

extension TagScanner {
  @objc func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral,
                            timestamp: CFAbsoluteTime, isReconnecting: Bool, error: Error?) {
    // TagScanner creates its central with queue:nil. Forward *synchronously* so only its
    // .connected(active === peripheral) branch can observe the qualified event, never a later one.
    MainActor.assumeIsolated {
      let link = ConfirmedTagLink.current
      if let link, link.peripheral === peripheral, central === self.centralManager {
        // A delayed delegate event for an earlier connection of the same CBPeripheral.
        if timestamp.isFinite, timestamp > 0, timestamp < link.window.established { return }
        if peripheral.state == .connected { return }
        let cause = (error as? CBError)?.code
        link.reportingUnexpectedLoss = link.window.allows(
          timestamp: timestamp, now: CFAbsoluteTimeGetCurrent(),
          knownLinkError: cause == .connectionTimeout || cause == .peripheralDisconnected,
          reconnecting: isReconnecting, disconnected: peripheral.state == .disconnected,
          poweredOn: central.state == .poweredOn, authorized: CBManager.authorization == .allowedAlways,
          foreground: UIApplication.shared.applicationState == .active)
      }
      defer { link?.reportingUnexpectedLoss = false }
      self.centralManager(central, didDisconnectPeripheral: peripheral, error: error)
    }
  }
}
