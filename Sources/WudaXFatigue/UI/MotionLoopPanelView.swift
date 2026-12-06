import SwiftUI

// 从 App 的 DeviceTabView.swift（MotionLoopSection）抽出。
// 原版直接观察蓝牙服务；这里改为传入每条腿的快照，地形标注通过回调交回调用方。

/// 一条腿在某一时刻的 MotionLoop 显示数据。
struct MotionLoopLegSnapshot: Identifiable {
    struct TimedEvent {
        let event: MotionLoopEvent
        /// 手机时间（毫秒，Unix 纪元）。
        let phoneMs: Double
    }

    let side: SummitStrideLegSide
    var isConnected: Bool
    var isSupported: Bool
    var isSynced: Bool
    var latestFeature: MotionLoopFeature?
    var recentEvents: [TimedEvent] = []
    /// 本次行程累计制动能量（J）；不在行程中时为 nil，面板改显示本次开机累计。
    var tripBrakeEnergy: Double?
    var notice: String?

    var id: UInt8 { side.rawValue }

    /// 腿行右侧的状态文字，与 App 一致。
    var statusText: String {
        guard isConnected || isSupported else { return "未连接" }
        guard isSupported else { return "这条腿暂未提供指标" }
        guard let f = latestFeature else { return isSynced ? "等待数据" : "正在对时" }
        guard f.isValid else { return f.flags.contains(.sensorFault) ? "传感器异常，数据不足" : "数据不足" }
        return f.flags.contains(.moving) ? "运动中" : "静止"
    }
}

/// MotionLoop 实时区块：左右腿负荷条、最近 60 秒事件打点、累计制动能量、地形标注。
/// 只做可视化和记录，不给建议（《MotionLoop BLE 协议 v1》P1）。
struct MotionLoopPanelView: View {
    let legs: [MotionLoopLegSnapshot]
    var isRecordingTrip: Bool = false
    var now: Double = Date().timeIntervalSince1970 * 1000
    var onMarkTerrain: (MotionLoopTerrain) -> Void = { _ in }
    @State private var lastTerrain: MotionLoopTerrain?

    static let rmsScale = 25.0     // N·m，负荷条满格
    static let brakeScale = 10.0   // W
    static let dotWindowMs = 60_000.0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("运动负荷")
                    .font(WDFont.heading(17))
                    .foregroundStyle(WDColor.ricePaper)
                Spacer()
                Text(!isRecordingTrip ? "近 20 秒窗口 · 只看趋势" : "行程记录中")
                    .font(WDFont.caption(10))
                    .foregroundStyle(WDColor.mist)
            }
            InkCard {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(legs) { leg in
                        legRow(leg)
                    }
                    Divider().overlay(WDColor.mist.opacity(0.12))
                    eventStrip
                    energyRow
                    terrainRow
                    ForEach(legs.compactMap { leg in leg.notice.map { (leg.side, $0) } }, id: \.0) { side, notice in
                        Label("\(side.displayName)：\(notice)", systemImage: "info.circle")
                            .font(WDFont.caption(11))
                            .foregroundStyle(WDColor.mist)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func legRow(_ leg: MotionLoopLegSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(leg.side.displayName)
                    .font(WDFont.body(14).weight(.semibold))
                    .foregroundStyle(WDColor.ricePaper)
                Spacer()
                Text(leg.statusText)
                    .font(WDFont.caption(11))
                    .foregroundStyle(WDColor.mist)
            }
            if leg.isSupported, let f = leg.latestFeature, f.isValid {
                bar(title: "伸膝 RMS", value: f.extensionRMS, scale: Self.rmsScale, unit: "N·m", saturated: f.saturated)
                bar(title: "制动功率", value: f.brakePower, scale: Self.brakeScale, unit: "W", saturated: f.saturated)
            }
        }
        .accessibilityElement(children: .combine)
    }


    private func bar(title: String, value: Double, scale: Double, unit: String, saturated: Bool) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(WDFont.caption(11))
                .foregroundStyle(WDColor.mist)
                .frame(width: 58, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4).fill(WDColor.mossSurface)
                    RoundedRectangle(cornerRadius: 4)
                        .fill(WDColor.ink)
                        .frame(width: geo.size.width * CGFloat(min(1, max(0, value / scale))))
                        .animation(.easeOut(duration: 0.3), value: value)
                }
            }
            .frame(height: 8)
            Text("\(saturated ? "≥" : "")\(String(format: "%.1f", value)) \(unit)")
                .font(WDFont.mono(12))
                .foregroundStyle(WDColor.ricePaper)
                .frame(width: 78, alignment: .trailing)
        }
    }

    /// 最近 60 秒的高负荷事件：横轴时间，纵轴伸膝力矩峰值；实心 = 离心为主（下楼、下坡），空心 = 向心为主（上楼）。
    private var eventStrip: some View {
        let supportedLegs = legs.filter(\.isSupported)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("高负荷事件 · 最近 60 秒")
                    .font(WDFont.caption(11))
                    .foregroundStyle(WDColor.mist)
                Spacer()
                Label("离心", systemImage: "circle.fill").font(WDFont.caption(10)).foregroundStyle(WDColor.ink)
                Label("向心", systemImage: "circle").font(WDFont.caption(10)).foregroundStyle(WDColor.bamboo)
            }
            ForEach(supportedLegs) { leg in
                let events = leg.recentEvents.filter { $0.phoneMs >= now - Self.dotWindowMs }
                HStack(spacing: 8) {
                    Text(leg.side.displayName)
                        .font(WDFont.caption(10))
                        .foregroundStyle(WDColor.mist)
                        .frame(width: 28, alignment: .leading)
                    Canvas { context, size in
                        var base = Path()
                        base.move(to: CGPoint(x: 0, y: size.height - 0.5))
                        base.addLine(to: CGPoint(x: size.width, y: size.height - 0.5))
                        context.stroke(base, with: .color(WDColor.line), lineWidth: 1)
                        for item in events {
                            let x = CGFloat((item.phoneMs - (now - Self.dotWindowMs)) / Self.dotWindowMs) * size.width
                            let y = size.height - CGFloat(min(1, item.event.peakExtension / 90)) * (size.height - 6) - 3
                            let rect = CGRect(x: x - 3.5, y: y - 3.5, width: 7, height: 7)
                            if item.event.isEccentric {
                                context.fill(Path(ellipseIn: rect), with: .color(WDColor.ink))
                            } else {
                                context.stroke(Path(ellipseIn: rect), with: .color(WDColor.bamboo), lineWidth: 1.5)
                            }
                        }
                    }
                    .frame(height: 40)
                    Text("\(events.count) 次")
                        .font(WDFont.mono(11))
                        .foregroundStyle(WDColor.ricePaper)
                        .frame(width: 40, alignment: .trailing)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(leg.side.displayName)最近 60 秒高负荷事件 \(events.count) 次")
            }
        }
    }

    private var energyRow: some View {
        let inTrip = isRecordingTrip
        let parts: [String] = legs.compactMap { leg in
            guard leg.isSupported else { return nil }
            let value = inTrip ? leg.tripBrakeEnergy : leg.latestFeature?.brakeEnergyTotal
            guard let value else { return nil }
            return "\(leg.side.displayName) \(String(format: "%.0f", value)) J"
        }
        return HStack {
            Text(inTrip ? "本次行程累计制动能量" : "本次开机累计制动能量")
                .font(WDFont.caption(11))
                .foregroundStyle(WDColor.mist)
            Spacer()
            Text(parts.isEmpty ? "—" : parts.joined(separator: " · "))
                .font(WDFont.mono(13))
                .foregroundStyle(WDColor.ricePaper)
        }
    }

    /// 地形标注写进 X5 原始记录和本机 JSONL，供行程后分段汇总。
    private var terrainRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(lastTerrain.map { "地形已标注：\($0.displayName)" } ?? "地形标注（可选）")
                .font(WDFont.caption(11))
                .foregroundStyle(WDColor.mist)
            HStack(spacing: 6) {
                ForEach(MotionLoopTerrain.allCases.filter { $0 != .other }) { terrain in
                    Button {
                        onMarkTerrain(terrain)
                        lastTerrain = terrain
                        Haptics.tap()
                    } label: {
                        Text(terrain.displayName)
                            .font(WDFont.body(13).weight(lastTerrain == terrain ? .semibold : .regular))
                            .foregroundStyle(lastTerrain == terrain ? WDColor.onDark : WDColor.ink)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .background(
                                RoundedRectangle(cornerRadius: 10)
                                    .fill(lastTerrain == terrain ? WDColor.ink : WDColor.mossSurface)
                            )
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(lastTerrain == terrain ? .isSelected : [])
                }
            }
        }
    }
}

struct MotionLoopPanelView_Previews: PreviewProvider {
    static var previews: some View {
        let now = Date().timeIntervalSince1970 * 1000
        let feature = MotionLoopFeature(
            flags: [.valid, .moving], seq: 120, bootID: 1, tEndMs: 120_000, windowSeconds: 20,
            coveragePercent: 100, extensionRMS: 14.2, extensionP95: 31, extensionPeak: 48,
            brakePower: 6.3, concentricPower: 2.1, omegaRMS: 1.4, brakeEnergyTotal: 812,
            concentricEnergyTotal: 340, extensionImpulseTotal: 2100, lastEventSeq: 37,
            alphaPercent: 100, saturated: false)
        let events: [MotionLoopLegSnapshot.TimedEvent] = (0..<8).map { sampleEvent($0, now: now) }
        return ScrollView {
            MotionLoopPanelView(
                legs: [
                    MotionLoopLegSnapshot(side: .left, isConnected: true, isSupported: true, isSynced: true,
                                          latestFeature: feature, recentEvents: events, tripBrakeEnergy: 812),
                    MotionLoopLegSnapshot(side: .right, isConnected: true, isSupported: false, isSynced: false)
                ],
                isRecordingTrip: true,
                now: now)
            .padding()
        }
        .background(WDColor.inkPine)
    }

    private static func sampleEvent(_ i: Int, now: Double) -> MotionLoopLegSnapshot.TimedEvent {
        let flags: MotionLoopEventFlags = i % 3 == 0 ? [] : [.eccentric]
        let event = MotionLoopEvent(
            flags: flags, seq: UInt16(30 + i), bootID: 1,
            tStartMs: 0, durationMs: 600, peakExtension: 35 + Double(i * 5),
            brakeEnergy: 4, concentricEnergy: 1, kneeMax: 60, kneeMin: 5, omegaAtPeak: 2)
        let ageSeconds = Double(55 - i * 7)
        return MotionLoopLegSnapshot.TimedEvent(event: event, phoneMs: now - ageSeconds * 1000)
    }
}
