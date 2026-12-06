import Charts
import SwiftUI

/// 下台阶冲击闭环页面：提示条、每次落地的冲击、调整前后对比、实时曲线。
/// 只读快照，操作通过回调交给调用方（与本仓库其他界面一致）。
struct DescentImpactView: View {
    let snapshot: DescentImpactSnapshot
    var onReplay: () -> Void = {}
    var onConnect: (URL) -> Void = { _ in }
    var onStop: () -> Void = {}
    @State private var address = "ws://10.42.0.1:8765"

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("下台阶冲击")
                    .font(WDFont.heading(17))
                    .foregroundStyle(WDColor.ricePaper)
                Spacer()
                Text(snapshot.source.label)
                    .font(WDFont.caption(10))
                    .foregroundStyle(WDColor.mist)
            }
            alertBanner
            landingsCard
            if let comparison = snapshot.comparison {
                comparisonCard(comparison)
            }
            liveCard
            controls
        }
    }

    // MARK: - 提示条

    private var alertBanner: some View {
        let color = snapshot.alertActive ? WDColor.cinnabar : WDColor.bamboo
        return HStack(spacing: 12) {
            Image(systemName: snapshot.alertActive ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 26))
            VStack(alignment: .leading, spacing: 2) {
                Text(snapshot.alertActive ? "冲击过大" : "正常")
                    .font(WDFont.title(26))
                Text("落地 \(snapshot.landings.count) 次 · 大冲击 \(snapshot.highCount) 次")
                    .font(WDFont.caption(12))
                    .opacity(0.85)
            }
            Spacer()
        }
        .foregroundStyle(WDColor.onDark)
        .padding(18)
        .background(RoundedRectangle(cornerRadius: 18).fill(color))
        .animation(.easeInOut(duration: 0.2), value: snapshot.alertActive)
    }

    // MARK: - 每次落地

    private var landingsCard: some View {
        InkCard {
            VStack(alignment: .leading, spacing: 8) {
                Text("每次落地的冲击峰值（m/s²）")
                    .font(WDFont.body(14).weight(.semibold))
                    .foregroundStyle(WDColor.ricePaper)
                if snapshot.landings.isEmpty {
                    Text("还没有检测到下台阶落地")
                        .font(WDFont.caption(12))
                        .foregroundStyle(WDColor.mist)
                        .frame(height: 160)
                } else {
                    landingsChart
                    if snapshot.comparison != nil {
                        Text("竖线右侧：最后一次大冲击之后的落地（调整后）")
                            .font(WDFont.caption(10))
                            .foregroundStyle(WDColor.mist)
                    }
                }
            }
        }
    }

    private var landingsChart: some View {
        let lastHigh = snapshot.landings.last(where: \.isHigh)?.seq
        return Chart {
            RuleMark(y: .value("阈值", snapshot.highMs2))
                .foregroundStyle(WDColor.mist)
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                .annotation(position: .top, alignment: .leading) {
                    Text("大冲击阈值 \(Int(snapshot.highMs2))")
                        .font(WDFont.caption(9))
                        .foregroundStyle(WDColor.mist)
                }
            if let lastHigh, lastHigh < snapshot.landings.count {
                RuleMark(x: .value("调整", Double(lastHigh) + 0.5))
                    .foregroundStyle(WDColor.mist)
                    .lineStyle(StrokeStyle(lineWidth: 1))
            }
            ForEach(snapshot.landings) { landing in
                PointMark(x: .value("第几次", Double(landing.seq)), y: .value("冲击峰值", landing.axialPeak))
                    .foregroundStyle(by: .value("类型", landing.isHigh ? "大冲击" : "正常"))
                    .symbolSize(70)
            }
        }
        .chartForegroundStyleScale(["大冲击": WDColor.cinnabar, "正常": WDColor.bamboo])
        .chartYScale(domain: 0...max(90, (snapshot.landings.map(\.axialPeak).max() ?? 0) + 5))
        .chartXAxisLabel("第几次落地")
        .chartLegend(position: .bottom, alignment: .leading)
        .frame(height: 180)
    }

    // MARK: - 调整前后

    private func comparisonCard(_ c: DescentComparison) -> some View {
        InkCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("调整前后（中位数）")
                        .font(WDFont.body(14).weight(.semibold))
                        .foregroundStyle(WDColor.ricePaper)
                    Spacer()
                    Text("冲击下降 \(Int((c.axialReduction * 100).rounded()))%")
                        .font(WDFont.mono(13).weight(.semibold))
                        .foregroundStyle(c.axialReduction > 0 ? WDColor.bamboo : WDColor.mist)
                }
                comparisonRow("冲击峰值", unit: "m/s²", before: c.before.medianAxial, after: c.after.medianAxial)
                comparisonRow("落地后最大屈膝", unit: "°", before: c.before.medianKneeMax, after: c.after.medianKneeMax)
                if let before = c.before.medianTauPeak, let after = c.after.medianTauPeak {
                    comparisonRow("伸膝力矩峰值", unit: "N·m", before: before, after: after)
                }
                Text("调整前 \(c.before.count) 次（到最后一次大冲击为止）· 调整后 \(c.after.count) 次")
                    .font(WDFont.caption(10))
                    .foregroundStyle(WDColor.mist)
            }
        }
    }

    private func comparisonRow(_ title: String, unit: String, before: Double, after: Double) -> some View {
        let scale = max(before, after, 1)
        return VStack(alignment: .leading, spacing: 4) {
            Text("\(title)（\(unit)）")
                .font(WDFont.caption(11))
                .foregroundStyle(WDColor.mist)
            bar(label: "调整前", value: before, fraction: before / scale, color: WDColor.cinnabar)
            bar(label: "调整后", value: after, fraction: after / scale, color: WDColor.bamboo)
        }
    }

    private func bar(label: String, value: Double, fraction: Double, color: Color) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(WDFont.caption(10))
                .foregroundStyle(WDColor.mist)
                .frame(width: 40, alignment: .leading)
            GeometryReader { geo in
                RoundedRectangle(cornerRadius: 4)
                    .fill(color)
                    .frame(width: max(4, geo.size.width * fraction))
            }
            .frame(height: 10)
            Text(String(format: "%.1f", value))
                .font(WDFont.mono(12))
                .foregroundStyle(WDColor.ricePaper)
                .frame(width: 44, alignment: .trailing)
        }
    }

    // MARK: - 实时曲线

    private var liveCard: some View {
        InkCard {
            VStack(alignment: .leading, spacing: 8) {
                Text("实时（最近 10 秒）")
                    .font(WDFont.body(14).weight(.semibold))
                    .foregroundStyle(WDColor.ricePaper)
                liveChart(title: "小腿轴向冲击（m/s²）", color: WDColor.amber, value: \.axialMs2,
                          threshold: snapshot.highMs2)
                liveChart(title: "膝角（°，屈膝为正）", color: WDColor.ink, value: \.kneeDeg,
                          threshold: snapshot.highKneeDeg)
            }
        }
    }

    private func liveChart(title: String, color: Color, value: KeyPath<DescentImpactSample, Double>,
                           threshold: Double) -> some View {
        let end = snapshot.live.last?.tMs ?? 0
        return VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(WDFont.caption(10))
                .foregroundStyle(WDColor.mist)
            Chart {
                RuleMark(y: .value("阈值", threshold))
                    .foregroundStyle(WDColor.mist)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                ForEach(Array(snapshot.live.enumerated()), id: \.offset) { _, sample in
                    LineMark(x: .value("秒", (sample.tMs - end) / 1000), y: .value(title, sample[keyPath: value]))
                        .foregroundStyle(color)
                        .lineStyle(StrokeStyle(lineWidth: 1.5))
                }
            }
            .chartXScale(domain: -DescentImpactSnapshot.liveWindowMs / 1000...0)
            .frame(height: 90)
        }
    }

    // MARK: - 操作

    private var controls: some View {
        VStack(spacing: 10) {
            if let notice = snapshot.notice {
                Text(notice)
                    .font(WDFont.caption(11))
                    .foregroundStyle(WDColor.mist)
            }
            if snapshot.source == .idle {
                PillButton(title: "回放楼梯实测数据", action: onReplay)
                HStack(spacing: 8) {
                    TextField("ws://地址:8765", text: $address)
                        .font(WDFont.mono(13))
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()
                    Button("连接外骨骼") {
                        if let url = URL(string: address) { onConnect(url) }
                    }
                    .font(WDFont.body(14).weight(.medium))
                    .foregroundStyle(WDColor.ink)
                }
            } else {
                GhostButton(title: "停止", action: onStop)
            }
        }
    }
}

/// 自带会话的页面，App 里直接放这个即可。
struct DescentImpactScreen: View {
    @StateObject private var session = DescentImpactSession()

    var body: some View {
        ScrollView {
            DescentImpactView(
                snapshot: session.snapshot,
                onReplay: { session.startReplay() },
                onConnect: { session.startLive(url: $0) },
                onStop: { session.stop() })
            .padding()
        }
        .background(WDColor.inkPine)
        .onDisappear { session.stop() }
    }
}

struct DescentImpactView_Previews: PreviewProvider {
    /// 回放到一级下台阶 11 次之后：能看到调整前后的对比。
    static var previews: some View { page(upToMs: 323_000) }

    /// 回放到第 3 次两级下台阶刚落地：正在提示“冲击过大”。
    static var alerting: some View { page(upToMs: 54_000) }

    private static func page(upToMs: Double) -> some View {
        let samples = (try? DescentDemoData.bundledSamples()) ?? []
        let snapshot = DescentImpactSnapshot.replayed(samples.filter { $0.tMs <= upToMs })
        return ScrollView {
            DescentImpactView(snapshot: snapshot)
                .padding()
        }
        .background(WDColor.inkPine)
    }
}
