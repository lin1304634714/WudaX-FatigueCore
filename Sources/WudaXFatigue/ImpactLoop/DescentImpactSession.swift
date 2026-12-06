import Foundation

/// 下台阶冲击闭环的一次演示：接收样本 → 判定落地和大冲击 → 提示 → 统计调整前后。
/// 界面只读 `snapshot`；数据来自包内回放或 X5 的 Foxglove 实时话题。
@MainActor
final class DescentImpactSession: ObservableObject {
    enum Source: Equatable {
        case idle
        case replay(speed: Double)
        case live(URL)

        var label: String {
            switch self {
            case .idle: return "未开始"
            case .replay(let speed): return "回放楼梯实测 · \(Int(speed))×"
            case .live(let url): return "实时 · \(url.host ?? url.absoluteString)"
            }
        }
    }

    @Published private(set) var snapshot = DescentImpactSnapshot()

    private var detector: DescentImpactDetector
    private var playback: Task<Void, Never>?
    private var liveClient: FoxgloveLiveClient?

    init(config: DescentImpactConfig = DescentImpactConfig()) {
        detector = DescentImpactDetector(config: config)
        snapshot.highMs2 = config.highMs2
        snapshot.highKneeDeg = config.highKneeDeg
    }

    /// 处理一个样本。回放、实时连接和测试都走这里。
    func ingest(_ sample: DescentImpactSample) {
        let wasAlerting = snapshot.alertActive
        if let landing = detector.push(sample) {
            snapshot.landings.append(landing)
        }
        snapshot.alertActive = detector.isAlerting(at: sample.tMs)
        if snapshot.alertActive && !wasAlerting { Haptics.notify() }
        snapshot.live.append(sample)
        let keepFrom = sample.tMs - DescentImpactSnapshot.liveWindowMs
        if let first = snapshot.live.firstIndex(where: { $0.tMs >= keepFrom }), first > 0 {
            snapshot.live.removeFirst(first)
        }
    }

    /// 回放包内的楼梯实测数据。`speed` 为倍速。
    func startReplay(speed: Double = 4) {
        stop()
        reset()
        snapshot.source = .replay(speed: speed)
        playback = Task { [weak self] in
            guard let samples = try? DescentDemoData.bundledSamples(), let first = samples.first else {
                self?.snapshot.notice = "回放数据读取失败"
                return
            }
            let started = Date()
            var index = 0
            while index < samples.count, !Task.isCancelled {
                let elapsedMs = Date().timeIntervalSince(started) * 1000 * speed
                // 每 20 ms 一帧，把已经“到点”的样本一次处理完
                while index < samples.count, samples[index].tMs - first.tMs <= elapsedMs {
                    self?.ingest(samples[index])
                    index += 1
                }
                try? await Task.sleep(nanoseconds: 20_000_000)
            }
            guard !Task.isCancelled else { return }
            self?.snapshot.source = .idle
            self?.snapshot.notice = "回放结束"
        }
    }

    /// 连接 X5 的 Foxglove 服务，例如 `ws://10.42.0.1:8765`。
    func startLive(url: URL, side: SummitStrideLegSide = .right) {
        stop()
        reset()
        snapshot.source = .live(url)
        let client = FoxgloveLiveClient(url: url, side: side)
        liveClient = client
        playback = Task { [weak self] in
            do {
                try await client.run { sample in
                    Task { @MainActor in self?.ingest(sample) }
                }
            } catch {
                guard !Task.isCancelled else { return }
                self?.snapshot.notice = "连接断开：\(error.localizedDescription)"
            }
            guard !Task.isCancelled else { return }
            self?.snapshot.source = .idle
        }
    }

    func stop() {
        playback?.cancel()
        playback = nil
        liveClient?.stop()
        liveClient = nil
        snapshot.source = .idle
    }

    func reset() {
        detector = DescentImpactDetector(config: detector.config)
        snapshot = DescentImpactSnapshot(highMs2: snapshot.highMs2, highKneeDeg: snapshot.highKneeDeg)
    }
}

/// 界面显示用的数据。
struct DescentImpactSnapshot {
    var source: DescentImpactSession.Source = .idle
    var alertActive = false
    var landings: [DescentLanding] = []
    var live: [DescentImpactSample] = []
    var highMs2 = 45.0
    var highKneeDeg = 35.0
    var notice: String?

    /// 实时曲线保留的时长，ms。
    static let liveWindowMs = 10_000.0

    var comparison: DescentComparison? { DescentComparison(landings: landings) }
    var highCount: Int { landings.filter(\.isHigh).count }

    /// 一次性跑完一组样本得到的快照（预览、截图、测试用）。
    static func replayed(_ samples: [DescentImpactSample], config: DescentImpactConfig = DescentImpactConfig(),
                         source: DescentImpactSession.Source = .replay(speed: 4)) -> DescentImpactSnapshot {
        var detector = DescentImpactDetector(config: config)
        var snapshot = DescentImpactSnapshot(source: source, highMs2: config.highMs2, highKneeDeg: config.highKneeDeg)
        for sample in samples {
            if let landing = detector.push(sample) { snapshot.landings.append(landing) }
        }
        if let last = samples.last {
            snapshot.alertActive = detector.isAlerting(at: last.tMs)
            snapshot.live = samples.filter { $0.tMs >= last.tMs - DescentImpactSnapshot.liveWindowMs }
        }
        return snapshot
    }
}
