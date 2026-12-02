import SwiftUI

struct FinderStatusView: View {
  let phase: FinderPhase
  let active: Bool
  let targetHint: Bool
  @Environment(AppModel.self) private var model
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    if case let .reading(distance, azimuth) = phase {
      WaveFinderView(distance: Double(distance), azimuth: azimuth.map(Double.init))
    } else {
      VStack(spacing: 16) {
        Text(title)
          .font(.title2.weight(.semibold))
          .accessibilityAddTraits(.isHeader)
        Group {
          if phase.isWaiting && active && !reduceMotion {
            TimelineView(.animation(minimumInterval: 1.0 / 24)) { clock in
              let cycle = clock.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3.8) / 3.8
              FinderHalo(breath: (1 - cos(cycle * 2 * .pi)) / 2, symbol: "tag.fill")
            }
          } else {
            FinderHalo(breath: 0.4, symbol: symbol)
          }
        }
        .frame(height: 182)
        .accessibilityHidden(true)
        if targetHint {
          Text(model.t("仅查找此标签；如果未发现，请靠近标签后重新扫描。",
                       "Only this tag is being searched for. If it’s not found, move closer and scan again."))
            .accessibilityIdentifier("saved-tag-target-hint")
        } else {
          Text(hint)
        }
      }
      .foregroundStyle(Color.efText)
      .font(.subheadline)
      .multilineTextAlignment(.center)
      .padding(.horizontal, 22)
      .padding(.vertical, 26)
      .frame(maxWidth: .infinity)
      .background(Color.efPaper, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
      .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.efLine.opacity(0.55)))
    }
  }

  private var title: String {
    switch phase {
    case .scanning: model.t("正在附近查找…", "Searching nearby…")
    case .connecting: model.t("正在连接标签…", "Connecting to tag…")
    case .acquiring: model.t("正在获取距离…", "Getting distance…")
    case .recovering: model.t("正在恢复测距…", "Restoring ranging…")
    case .choosing: model.t("选择要查找的标签", "Select a tag to find")
    case .notFound: model.t("附近未发现标签", "No tag found nearby")
    case .timedOut: model.t("标签未响应", "Tag didn’t respond")
    case .bluetoothOff: model.t("蓝牙已关闭", "Bluetooth is off")
    case .bluetoothDenied: model.t("未允许蓝牙访问", "Bluetooth access denied")
    case .bluetoothUnavailable: model.t("蓝牙暂不可用", "Bluetooth unavailable")
    case .unsupported: model.t("设备不支持精准测距", "Precision finding unavailable")
    case .uwbDisabled: model.t("超宽带测距不可用", "UWB is unavailable")
    case .paused: model.t("测距已暂停", "Ranging paused")
    case .disconnected: model.t("标签连接已断开", "Tag disconnected")
    case .connectionFailed: model.t("无法连接标签", "Couldn’t connect to tag")
    case .failed: model.t("测距失败", "Ranging failed")
    case .idle, .reading: model.t("测距未开始", "Ranging inactive")
    }
  }

  private var symbol: String {
    switch phase {
    case .choosing, .scanning, .acquiring, .connecting, .recovering: "tag.fill"
    case .notFound: "magnifyingglass"
    case .paused, .idle: "pause.fill"
    default: "exclamationmark.circle"
    }
  }

  private var hint: String {
    switch phase {
    case .scanning, .connecting, .acquiring, .recovering: model.t("请靠近标签，稍等片刻。", "Stay close to the tag for a moment.")
    case .choosing: model.t("轻点下方标签以开始测距。", "Tap a tag below to start ranging.")
    case .bluetoothDenied, .bluetoothOff, .bluetoothUnavailable, .uwbDisabled:
      model.t("请检查系统设置，再重新扫描。", "Check Settings, then scan again.")
    case .unsupported: model.t("请使用支持超宽带的手机和标签。", "Use a UWB-compatible phone and tag.")
    default: model.t("靠近标签后，可以重新扫描。", "Move closer to the tag, then scan again.")
    }
  }
}

private struct FinderHalo: View {
  let breath: Double  // 0...1, purely decorative; independent of RSSI or UWB.
  let symbol: String

  var body: some View {
    ZStack {
      Circle().fill(Color.efAccent.opacity(0.045 + 0.035 * breath))
        .overlay(Circle().strokeBorder(Color.efAccent.opacity(0.06 + 0.06 * breath)))
        .frame(width: 174, height: 174).scaleEffect(0.81 + 0.19 * breath)
      Circle().fill(Color.efAccent.opacity(0.045 + 0.045 * breath))
        .frame(width: 124, height: 124).scaleEffect(0.86 + 0.14 * breath)
      Circle().fill(Color.efAccent).frame(width: 72, height: 72)
      Image(systemName: symbol).font(.system(size: 26, weight: .medium)).foregroundStyle(Color.efOnAccent)
    }
  }
}
