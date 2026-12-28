import SwiftUI

enum Ink {
    static let panel = Color(red: 0.065, green: 0.139, blue: 0.143)
    static let panelTop = Color(red: 0.088, green: 0.186, blue: 0.187)
    static let signal = Color(red: 0.442, green: 0.906, blue: 0.747)
    static let contrast = Color(red: 1, green: 0.772, blue: 0.45)
    static let muted = Color(red: 0.681, green: 0.784, blue: 0.78)
    static let accent = Color(red: 0.1, green: 0.57, blue: 0.47)
    static func accent(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? signal : Color(red: 0.02, green: 0.39, blue: 0.33)
    }
}

struct InstrumentPanel: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var solid
    func body(content: Content) -> some View {
        content
            .foregroundStyle(.white)
            .background {
                RoundedRectangle(cornerRadius: 19, style: .continuous)
                    .fill(LinearGradient(colors: [solid ? Ink.panel : Ink.panelTop, Ink.panel],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(RoundedRectangle(cornerRadius: 19, style: .continuous)
                        .stroke(.white.opacity(0.09), lineWidth: 1))
            }
    }
}

/// The x coordinate is elapsed time, never the array index. Hover uses unreduced samples.
struct TrendGraph: View {
    let trend: Trend
    var mini = false
    var accent = Ink.signal
    @State private var hover: CGFloat?
    @Environment(\.accessibilityDifferentiateWithoutColor) private var moreContrast

    private var rangeY: Double { max(trend.yHigh - trend.yLow, 0.001) }
    private var duration: Double { max(1, trend.end - trend.start) }

    var body: some View {
        GeometryReader { box in
            let width = max(1, box.size.width - (mini ? 12 : 54))
            let height = max(1, box.size.height - (mini ? 15 : 37))
            let inset: CGFloat = 6
            let point = hover.flatMap { x in
                trend.nearest(to: trend.start + (x - inset) / width * duration)
            }
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in
                    context.translateBy(x: inset, y: 9)
                    drawGrid(in: &context, width: width, height: height)
                    drawCurve(in: &context, width: width, height: height)
                    if let point, !mini {
                        let position = position(point, width: width, height: height)
                        var crosshair = Path()
                        crosshair.move(to: CGPoint(x: position.x, y: 0))
                        crosshair.addLine(to: CGPoint(x: position.x, y: height))
                        context.stroke(crosshair, with: .color(.white.opacity(0.60)), style: StrokeStyle(lineWidth: 1, dash: [3,3]))
                        dot(position, radius: 4.4, context: &context)
                    }
                }
                if let point, !mini {
                    let pos = position(point, width: width, height: height)
                    HStack(spacing: 9) {
                        Text(Display.time(Date(timeIntervalSince1970: point.time)))
                        Text(Display.quantity(point.value, unit: trend.metric.unit, digits: trend.metric.digits))
                            .fontWeight(.semibold)
                    }
                    .font(.system(size: 12)).monospacedDigit()
                    .foregroundStyle(Ink.panel)
                    .padding(.horizontal, 11).padding(.vertical, 7)
                    .background(.white, in: RoundedRectangle(cornerRadius: 7))
                    .fixedSize()
                    .position(x: max(82, min(width - 65, pos.x + inset)), y: pos.y > 45 ? pos.y - 19 : pos.y + 38)
                    .allowsHitTesting(false)
                }
                if trend.count == 0 {
                    Text(mini ? "暂无读数" : "这段时间没有\(trend.metric.rawValue)读数")
                        .foregroundStyle(Ink.muted).font(.callout)
                        .padding(8).background(Ink.panel, in: RoundedRectangle(cornerRadius: 6))
                        .frame(width: width, height: height)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let location):
                    if !mini { hover = location.x }
                case .ended: hover = nil
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(trend.metric.rawValue)趋势")
        .accessibilityValue("\(trend.count) 个样本，均值 \(Display.quantity(trend.mean, unit: trend.metric.unit))，峰值 \(Display.quantity(trend.high, unit: trend.metric.unit))")
    }

    private func position(_ point: Trend.Point, width: CGFloat, height: CGFloat) -> CGPoint {
        CGPoint(x: (point.time - trend.start) / duration * width,
                y: (trend.yHigh - point.value) / rangeY * height)
    }

    private func drawGrid(in ctx: inout GraphicsContext, width: CGFloat, height: CGFloat) {
        let horizontal = mini ? 2 : (height < 118 ? 2 : 3)
        for index in 0...horizontal {
            let fraction = Double(index) / Double(horizontal)
            let y = height * fraction
            var line = Path()
            line.move(to: CGPoint(x: 0, y: y))
            line.addLine(to: CGPoint(x: width, y: y))
            ctx.stroke(line, with: .color(.white.opacity(moreContrast ? 0.30 : 0.16)),
                       style: StrokeStyle(lineWidth: 0.8, dash: index == horizontal ? [] : [3, 4]))
            if !mini && trend.count > 0 {
                let val = trend.yHigh - fraction * rangeY
                let label = Display.number(val, digits: max(trend.metric.digits, 1))
                ctx.draw(axis(label), at: CGPoint(x: width + 46, y: y), anchor: .trailing)
            }
        }
        guard !mini else { return }
        let ticks = width > 660 ? 6 : 4
        for index in 0...ticks {
            let fraction = Double(index) / Double(ticks)
            let time = Date(timeIntervalSince1970: trend.start + fraction * duration)
            let label = Display.time(time, seconds: duration < 3600)
            let anchor: UnitPoint = index == 0 ? .leading : index == ticks ? .trailing : .center
            ctx.draw(axis(label), at: CGPoint(x: fraction * width, y: height + 19), anchor: anchor)
        }
    }

    private func axis(_ string: String) -> Text {
        Text(string).font(.system(size: 11, weight: .regular, design: .monospaced)).foregroundColor(Ink.muted)
    }

    private func drawCurve(in ctx: inout GraphicsContext, width: CGFloat, height: CGFloat) {
        var line = Path()
        var start = CGPoint.zero
        var last = CGPoint.zero
        var length = 0
        for item in trend.points {
            let point = position(item, width: width, height: height)
            if item.startsLine || length == 0 {
                finish(line, count: length, start: start, end: last, height: height, ctx: &ctx)
                line = Path()
                start = point
                line.move(to: point)
                length = 1
            } else {
                line.addLine(to: point)
                length += 1
            }
            last = point
        }
        finish(line, count: length, start: start, end: last, height: height, ctx: &ctx)
        if length > 0 {
            let radius: CGFloat = mini ? 2 : 3.7
            ctx.fill(Path(ellipseIn: CGRect(x: last.x - 6, y: last.y - 6, width: 12, height: 12)), with: .color(accent.opacity(0.18)))
            dot(last, radius: radius, context: &ctx)
        }
    }

    private func finish(_ line: Path, count: Int, start: CGPoint, end: CGPoint, height: CGFloat,
                        ctx: inout GraphicsContext) {
        guard count > 0 else { return }
        if count == 1 {
            let rect = CGRect(x: end.x - 1.65, y: end.y - 1.65, width: 3.3, height: 3.3)
            ctx.fill(Path(ellipseIn: rect), with: .color(accent))
            return
        }
        var area = line
        area.addLine(to: CGPoint(x: end.x, y: height))
        area.addLine(to: CGPoint(x: start.x, y: height))
        area.closeSubpath()
        let gradient = Gradient(colors: [accent.opacity(0.28), accent.opacity(0.018)])
        ctx.fill(area, with: .linearGradient(gradient, startPoint: .zero, endPoint: CGPoint(x: 0, y: height)))
        ctx.stroke(line, with: .color(accent), style: StrokeStyle(lineWidth: mini ? 1.5 : 2, lineCap: .round, lineJoin: .round))
    }

    private func dot(_ position: CGPoint, radius: CGFloat, context: inout GraphicsContext) {
        let dot = Path(ellipseIn: CGRect(x: position.x - radius, y: position.y - radius, width: 2 * radius, height: 2 * radius))
        context.fill(dot, with: .color(accent))
        context.stroke(dot, with: .color(.white), lineWidth: 1.2)
    }
}

struct PlotStats: View {
    let trend: Trend
    var body: some View {
        HStack(spacing: 22) {
            stat("均值", trend.mean)
            stat("峰值", trend.high)
            stat("最低", trend.low)
            Spacer()
            Text("\(trend.count.formatted()) 个样本").foregroundStyle(Ink.muted)
        }
        .lineLimit(1).minimumScaleFactor(0.8)
        .font(.system(size: 12, weight: .medium)).monospacedDigit()
    }

    private func stat(_ label: String, _ value: Double?) -> some View {
        HStack(spacing: 6) {
            Text(label).foregroundStyle(Ink.muted)
            Text(Display.quantity(value, unit: trend.metric.unit, digits: trend.metric.digits))
        }
    }
}
