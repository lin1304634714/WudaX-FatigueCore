import SwiftUI

// 从 App 的 TripDashboardView.swift 抽出。原版读写 TripSession，这里改为传入当前状态、通过回调提交。

// MARK: - 状态三问卡片

struct CheckinCardView: View {
    let trigger: CheckinTrigger
    /// 弹出时预填的当前状态。
    var status: TripStatus = TripStatus()
    /// 用户点「提交状态」：主观疲劳 0–10、剩余水量（L）、剩余补给比例 0–1。
    var onSubmit: (_ fatigue: Double, _ water: Double, _ supplyRatio: Double) -> Void

    @State private var water: Double = 1.5
    @State private var supplyRatio: Double = 1.0
    @State private var fatigue: Double = 0

    var body: some View {
        VStack {
            Spacer()
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 10) {
                    Circle().fill(WDColor.amber).frame(width: 9, height: 9)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(trigger.rawValue)
                            .font(WDFont.heading(18)).foregroundStyle(WDColor.ricePaper)
                        Text(trigger.explanation)
                            .font(WDFont.caption()).foregroundStyle(WDColor.mist)
                    }
                    Spacer()
                }

                Text("这是补充信息;心率、体能等会结合手表与外骨骼数据自动判断。")
                    .font(WDFont.caption(11)).foregroundStyle(WDColor.mist.opacity(0.85))

                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("剩余水量").font(WDFont.heading(16)).foregroundStyle(WDColor.ricePaper)
                        Spacer()
                        Text(String(format: "%.1f L", water))
                            .font(WDFont.mono(20))
                            .foregroundStyle(water < 1 ? WDColor.amber : WDColor.bamboo)
                            .contentTransition(.numericText())
                    }
                    HStack(spacing: 8) {
                        ForEach(0..<6) { i in
                            let v = Double(i) * 0.5
                            Button {
                                withAnimation(.spring(duration: 0.25)) { water = v }
                                Haptics.tap()
                            } label: {
                                Image(systemName: water >= v && v > 0 ? "drop.fill" : "drop")
                                    .font(.system(size: 22))
                                    .foregroundStyle(water >= v && v > 0 ? WDColor.bamboo : WDColor.mist.opacity(0.4))
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer()
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("剩余补给").font(WDFont.heading(16)).foregroundStyle(WDColor.ricePaper)
                        Spacer()
                        Text("\(Int(supplyRatio * 100))%")
                            .font(WDFont.mono(20))
                            .foregroundStyle(supplyRatio < 0.35 ? WDColor.amber : WDColor.bamboo)
                            .contentTransition(.numericText())
                    }
                    Slider(value: $supplyRatio, in: 0...1, step: 0.1)
                        .tint(supplyRatio < 0.35 ? WDColor.amber : WDColor.bamboo)
                    HStack {
                        Text("快吃完了").font(WDFont.caption()).foregroundStyle(WDColor.mist)
                        Spacer()
                        Text("还很充足").font(WDFont.caption()).foregroundStyle(WDColor.mist)
                    }
                }

                ScaleQuestion(title: "主观疲劳", lowLabel: "轻松", highLabel: "精疲力竭",
                              value: $fatigue, warnThreshold: 5)

                PillButton(title: "提交状态") {
                    onSubmit(fatigue, water, supplyRatio)
                }
            }
            .padding(24)
            .background(
                RoundedRectangle(cornerRadius: 28)
                    .fill(WDColor.deepMoss)
                    .shadow(color: WDColor.ink.opacity(0.18), radius: 30, y: 10)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 28)
                    .stroke(WDColor.amber.opacity(0.35), lineWidth: 1)
            )
            .padding(16)
        }
        .onAppear {
            water = min(status.remainingWaterL, 2.5)
            supplyRatio = status.remainingSupplyRatio
            fatigue = status.subjectiveFatigue
        }
    }
}

struct CheckinCardView_Previews: PreviewProvider {
    static var previews: some View {
        CheckinCardView(trigger: .beforeDescent) { _, _, _ in }
            .background(WDColor.inkPine)
    }
}
