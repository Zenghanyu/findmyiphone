import CoreBluetooth
import FindMyTagKit

/// A command-only session. Sound doesn't require UWB ranging, a measurement or camera access.
/// Create a fresh transport on each established link; never look up a session by address to send.
@MainActor
final class DetailSoundLink {
  let peripheral: CBPeripheral
  private let sdk: FindMyTagSDK
  private let session: RangingSession
  let transport: CoreBluetoothTransport

  init(_ peripheral: CBPeripheral) {
    self.peripheral = peripheral
    let transport = CoreBluetoothTransport(peripheral: peripheral)
    self.transport = transport
    let sdk = FindMyTagSDK(config: .init(enableARFusion: false, enableCameraAssistance: false,
                                         enableChipAuthentication: false))
    self.sdk = sdk
    session = sdk.createSession(transport: transport)
  }

  func send(play: Bool, to id: UUID) throws {
    guard id == peripheral.identifier, id == transport.bluetoothPeerIdentifier,
          peripheral.delegate === transport, peripheral.state == .connected,
          transport.isGattReady, peripheral.canSendWriteWithoutResponse else { throw CBError(.notConnected) }
    // The SDK returns/throws synchronously. There is no sound capability bit, playback ACK,
    // duration or stopped event in this FindMyTagKit interface. Only report the command result.
    if play { try session.playSound() } else { try session.stopSound() }
  }

  func close() {
    transport.onGattReady = nil
    session.close()
    sdk.release()
  }
}
