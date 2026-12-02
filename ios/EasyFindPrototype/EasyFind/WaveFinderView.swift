import SwiftUI

private struct FinderArrowhead: Shape {
  func path(in rect: CGRect) -> Path {
    let center = CGPoint(x: rect.midX, y: rect.midY)
    let radius = min(rect.width, rect.height) / 2
    var path = Path()
    path.move(to: CGPoint(x: center.x, y: center.y - radius))
    path.addLine(to: CGPoint(x: center.x + radius * 0.77, y: center.y + radius * 0.62))
    path.addLine(to: CGPoint(x: center.x, y: center.y + radius * 0.32))
    path.addLine(to: CGPoint(x: center.x - radius * 0.77, y: center.y + radius * 0.62))
    path.closeSubpath()
    return path
  }
}

struct WaveFinderView: View {
  let distance: Double?
  let azimuth: Double?  // SDK degrees, clockwise from screen up.

  @Environment(AppModel.self) private var model

  var body: some View {
    if let distance, distance.isFinite, distance > 0.01 {
      VStack(spacing: 12) {
        if let azimuth, azimuth.isFinite {
          FinderArrowhead()
            .fill(Color.efText)
            .aspectRatio(1, contentMode: .fit)
            .frame(height: 172)
            .rotationEffect(.degrees(azimuth))
            .accessibilityLabel(model.t(
              "方位角 \(azimuth.formatted(.number.precision(.fractionLength(0)))) 度",
              "Bearing \(azimuth.formatted(.number.precision(.fractionLength(0)))) degrees"))
        }
        Text("\(distance.formatted(.number.precision(.fractionLength(1)))) \(model.t("米", "m"))")
          .font(.largeTitle.weight(.semibold))
          .monospacedDigit()
        Text(azimuth?.isFinite == true
          ? model.t("跟随箭头方向前进", "Follow the arrow")
          : model.t("请缓慢移动手机以获取方向", "Move your phone slowly to find the direction"))
          .font(.subheadline)
          .foregroundStyle(Color.efSubtext)
      }
      .multilineTextAlignment(.center)
      .padding(24)
      .frame(maxWidth: .infinity)
      .foregroundStyle(Color.efText)
      .background(Color.efPaper, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
      .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.efLine.opacity(0.5)))
      .accessibilityElement(children: .combine)
      .transaction { $0.animation = nil }
    }
  }
}

#if DEBUG
#Preview("UWB 方向箭头 · 示例数据") {
  VStack {
    Text("UWB 方向箭头 · 示例数据")
    WaveFinderView(distance: 1.5, azimuth: 135)
  }
  .environment(AppModel())
}
#endif
