import Foundation

// 下台阶大冲击判定：只用外骨骼实时发来的两个量——小腿轴向冲击（已去重力）和膝角。
// 规则和阈值与 X5 端演示版一致，在楼梯实测数据上调过（见 README「下台阶大冲击闭环」）。

/// 判定参数。
struct DescentImpactConfig: Equatable {
    /// 轴向冲击达到该值开始一个候选，m/s²。
    var candidateMs2 = 15.0
    /// 候选开始后找峰值的时长，ms。
    var peakSearchMs = 60.0
    /// 取峰值前多久的膝角作“落地前膝角”，ms。
    var preMs = 150.0
    /// 峰值后找最大屈膝的时长，ms。
    var afterMs = 400.0
    /// 力矩峰值窗口在冲击峰值之前的部分，ms。
    var torquePreMs = 300.0
    /// 落地前膝角上限（落地前腿是直的，排除上台阶），度。
    var kneePreMaxDeg = 15.0
    /// 落地后最大屈膝下限（落地后屈膝缓冲，排除平地步行），度。
    var kneeAfterMinDeg = 19.0
    /// 大冲击：轴向冲击峰值下限，m/s²。
    var highMs2 = 45.0
    /// 大冲击：落地后最大屈膝下限，度。
    var highKneeDeg = 35.0
    /// 两次落地的最短间隔，ms。
    var minIntervalMs = 1000.0
    /// 大冲击后保持提示的时长，ms。
    var alertHoldMs = 3000.0
    /// 相邻样本间隔超过该值（断线、回放跳转）时清空状态，ms。
    var maxGapMs = 200.0
}

/// 一个实时样本（外骨骼约 50 Hz 发一次）。
struct DescentImpactSample: Equatable {
    /// 外骨骼时钟，ms。
    var tMs: Double
    /// 膝角，度，屈膝为正。
    var kneeDeg: Double
    /// 小腿轴向冲击（加速度去掉重力后沿小腿轴的分量），m/s²。取上一个样本以来绝对值最大的那个。
    var axialMs2: Double
    /// 伸膝力矩，N·m。回放数据不带，实时连接时有。
    var tauNm: Double? = nil
}

/// 一次下台阶落地。
struct DescentLanding: Identifiable, Equatable {
    /// 序号，从 1 开始。
    let seq: Int
    /// 冲击峰值时刻，ms。
    let tPeakMs: Double
    /// 轴向冲击峰值，m/s²。
    let axialPeak: Double
    /// 落地前膝角，度。
    let kneePreDeg: Double
    /// 落地后 400 ms 内的最大屈膝，度。
    let kneeMaxDeg: Double
    /// 落地前后伸膝力矩的最大值，N·m；没有力矩数据时为 nil。
    let tauPeakNm: Double?
    /// 是否大冲击。
    let isHigh: Bool

    var id: Int { seq }
}

/// 下台阶落地检测和大冲击判定。按时间顺序逐个喂样本。
struct DescentImpactDetector {
    let config: DescentImpactConfig

    private enum Phase {
        case idle
        case searching(startMs: Double)
        case pending
    }

    private var phase = Phase.idle
    private var history: [DescentImpactSample] = []
    private var peakMs = 0.0
    private var peakValue = 0.0
    private var lastEventMs = -Double.greatestFiniteMagnitude
    private var lastSampleMs: Double?
    private var alertUntilMs = -Double.greatestFiniteMagnitude
    private(set) var landingCount = 0

    init(config: DescentImpactConfig = DescentImpactConfig()) {
        self.config = config
    }

    /// 喂一个样本；如果这个样本让一次落地判定完成，返回这次落地。
    mutating func push(_ sample: DescentImpactSample) -> DescentLanding? {
        if let last = lastSampleMs, sample.tMs < last || sample.tMs - last > config.maxGapMs {
            phase = .idle
            history.removeAll()
            lastEventMs = -Double.greatestFiniteMagnitude
        }
        lastSampleMs = sample.tMs
        history.append(sample)
        let keepFrom = sample.tMs - 2 * (config.preMs + config.afterMs + config.torquePreMs)
        if let drop = history.firstIndex(where: { $0.tMs >= keepFrom }), drop > 0 {
            history.removeFirst(drop)
        }

        switch phase {
        case .searching(let startMs):
            if sample.tMs - startMs <= config.peakSearchMs {
                if sample.axialMs2 > peakValue {
                    peakValue = sample.axialMs2
                    peakMs = sample.tMs
                }
            } else {
                phase = .pending
            }
        case .idle:
            if sample.axialMs2 >= config.candidateMs2 && sample.tMs - lastEventMs >= config.minIntervalMs {
                phase = .searching(startMs: sample.tMs)
                peakMs = sample.tMs
                peakValue = sample.axialMs2
            }
        case .pending:
            break
        }

        guard case .pending = phase, sample.tMs >= peakMs + config.afterMs else { return nil }
        phase = .idle
        return finalize(now: sample.tMs)
    }

    /// 在 `tMs` 时刻是否正在提示“冲击过大”。
    func isAlerting(at tMs: Double) -> Bool {
        tMs <= alertUntilMs
    }

    private mutating func finalize(now: Double) -> DescentLanding? {
        let preTarget = peakMs - config.preMs
        guard let pre = history.min(by: { abs($0.tMs - preTarget) < abs($1.tMs - preTarget) }),
              abs(pre.tMs - preTarget) <= 50 else { return nil }
        let after = history.filter { $0.tMs > peakMs && $0.tMs <= peakMs + config.afterMs }
        guard after.count >= 10, let kneeMax = after.map(\.kneeDeg).max() else { return nil }
        guard pre.kneeDeg <= config.kneePreMaxDeg, kneeMax >= config.kneeAfterMinDeg else { return nil }

        let tauPeak = history
            .filter { $0.tMs >= peakMs - config.torquePreMs && $0.tMs <= peakMs + config.afterMs }
            .compactMap(\.tauNm)
            .max()
        let isHigh = peakValue >= config.highMs2 && kneeMax >= config.highKneeDeg
        landingCount += 1
        lastEventMs = peakMs
        if isHigh { alertUntilMs = now + config.alertHoldMs }
        return DescentLanding(seq: landingCount, tPeakMs: peakMs, axialPeak: peakValue, kneePreDeg: pre.kneeDeg,
                              kneeMaxDeg: kneeMax, tauPeakNm: tauPeak, isHigh: isHigh)
    }
}

/// 调整前后对比：以最后一次大冲击为界，之前（含）算“调整前”，之后算“调整后”。
struct DescentComparison: Equatable {
    struct Group: Equatable {
        let count: Int
        let medianAxial: Double
        let medianKneeMax: Double
        let medianTauPeak: Double?
    }

    let before: Group
    let after: Group

    /// 还没有大冲击，或大冲击之后还没有落地时为 nil。
    init?(landings: [DescentLanding]) {
        guard let lastHigh = landings.lastIndex(where: \.isHigh), lastHigh + 1 < landings.count else { return nil }
        before = Self.group(Array(landings[...lastHigh]))
        after = Self.group(Array(landings[(lastHigh + 1)...]))
    }

    /// 冲击峰值下降的比例（0.6 表示下降 60%）。
    var axialReduction: Double {
        before.medianAxial > 0 ? 1 - after.medianAxial / before.medianAxial : 0
    }

    private static func group(_ items: [DescentLanding]) -> Group {
        let taus = items.compactMap(\.tauPeakNm)
        return Group(count: items.count, medianAxial: median(items.map(\.axialPeak)),
                     medianKneeMax: median(items.map(\.kneeMaxDeg)), medianTauPeak: taus.isEmpty ? nil : median(taus))
    }

    static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let s = values.sorted()
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }
}
