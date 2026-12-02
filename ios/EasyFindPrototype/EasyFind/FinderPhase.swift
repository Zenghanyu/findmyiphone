import CoreBluetooth
import FindMyTagKit

/// A waiting phase is evidence of an active operation, never evidence of a bearing.
enum FinderPhase: Equatable {
  case idle, scanning, choosing, connecting, acquiring, recovering
  case reading(distance: Float, azimuth: Float?)
  case notFound, timedOut, bluetoothOff, bluetoothDenied, bluetoothUnavailable
  case unsupported, uwbDisabled, paused, disconnected, connectionFailed, failed

  var isWaiting: Bool {
    switch self {
    case .scanning, .connecting, .acquiring, .recovering: true
    default: false
    }
  }

  static func bluetooth(_ state: CBManagerState) -> Self {
    switch state {
    case .unauthorized: .bluetoothDenied
    case .poweredOff: .bluetoothOff
    default: .bluetoothUnavailable
    }
  }

  func receiving(_ state: SessionState) -> Self {
    switch state {
    case .idle: .idle
    case .connecting, .oobExchange: .connecting
    case .ranging: if case .reading = self { self } else { .acquiring }
    case .recovering: .recovering
    case .suspended: .paused
    case .transportLost: .disconnected
    case .error(.failedToStartIncompatibleDevices): .unsupported
    case .error(.failedToStartUwbDisabled): .uwbDisabled
    case .error: .failed
    @unknown default: .failed
    }
  }

  static func measurement(distance: Float, azimuth: Float?) -> Self {
    guard distance.isFinite, distance > 0.01 else { return .acquiring }
    return .reading(distance: distance, azimuth: azimuth.flatMap { $0.isFinite ? $0 : nil })
  }
}
