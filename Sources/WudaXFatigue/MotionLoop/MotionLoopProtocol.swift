import CoreBluetooth
import Foundation

// 《MotionLoop BLE 协议 v1（App 修订版）》：X5 指标 → App。只定义数据怎么传，不含阈值和建议。

enum MotionLoopProtocol {
    static let version: UInt8 = 1
    // TODO(网关): 三个 UUID 是 App 端占位值，网关分配后替换（协议 1.1 节）。
    static let featureUUID = CBUUID(string: "4D4C0001-7C3B-4E58-9A41-2B5D8C0F7E21")
    static let eventUUID = CBUUID(string: "4D4C0002-7C3B-4E58-9A41-2B5D8C0F7E22")
    static let controlUUID = CBUUID(string: "4D4C0003-7C3B-4E58-9A41-2B5D8C0F7E23")

    static let featureLength = 40
    static let eventLength = 24
    static let controlReplyLength = 16

    // MARK: 解码

    static func decodeFeature(_ data: Data) throws -> MotionLoopFeature {
        let b = try checked(data, length: featureLength)
        return MotionLoopFeature(
            flags: MotionLoopFeatureFlags(rawValue: b[1]),
            seq: u16(b, 2),
            bootID: u16(b, 4),
            tEndMs: u32(b, 6),
            windowSeconds: Int(b[10]),
            coveragePercent: Int(b[11]),
            extensionRMS: Double(u16(b, 12)) / 100,
            extensionP95: Double(u16(b, 14)) / 100,
            extensionPeak: Double(u16(b, 16)) / 100,
            brakePower: Double(u16(b, 18)) / 100,
            concentricPower: Double(u16(b, 20)) / 100,
            omegaRMS: Double(u16(b, 22)) / 1000,
            brakeEnergyTotal: Double(u32(b, 24)) / 10,
            concentricEnergyTotal: Double(u32(b, 28)) / 10,
            extensionImpulseTotal: Double(u32(b, 32)) / 10,
            lastEventSeq: u16(b, 36),
            alphaPercent: Int(b[38]),
            saturated: [12, 14, 16, 18, 20, 22].contains { u16(b, $0) == .max }
        )
    }

    static func decodeEvent(_ data: Data) throws -> MotionLoopEvent {
        let b = try checked(data, length: eventLength)
        return MotionLoopEvent(
            flags: MotionLoopEventFlags(rawValue: b[1]),
            seq: u16(b, 2),
            bootID: u16(b, 4),
            tStartMs: u32(b, 6),
            durationMs: Int(u16(b, 10)),
            peakExtension: Double(u16(b, 12)) / 100,
            brakeEnergy: Double(u16(b, 14)) / 100,
            concentricEnergy: Double(u16(b, 16)) / 100,
            kneeMax: Double(i16(b, 18)) / 10,
            kneeMin: Double(i16(b, 20)) / 10,
            omegaAtPeak: Double(i16(b, 22)) / 100
        )
    }

    static func decodeControlReply(_ data: Data) throws -> MotionLoopControlReply {
        let b = try checked(data, length: controlReplyLength)
        guard let op = MotionLoopOp(rawValue: b[1]) else {
            throw SummitStrideProtocolError.invalidLength(expected: controlReplyLength, actual: data.count)
        }
        let result = SummitStrideResultCode(rawValue: b[4]) ?? .internalError
        var replay: MotionLoopReplayInfo?
        if op == .eventReplay {
            replay = MotionLoopReplayInfo(firstSeq: u16(b, 8), lastSeq: u16(b, 10), lostCount: Int(u16(b, 12)))
        }
        return MotionLoopControlReply(
            op: op,
            requestID: u16(b, 2),
            result: result,
            bootID: u16(b, 6),
            x5Ms: op == .eventReplay ? nil : u32(b, 8),
            replay: replay
        )
    }

    // MARK: 编码

    static func encodeTimeSync(requestID: UInt16) throws -> Data {
        try header(.timeSync, requestID)
    }

    static func encodeEventReplay(fromSeq: UInt16, requestID: UInt16) throws -> Data {
        var d = try header(.eventReplay, requestID)
        d.append(contentsOf: le16(fromSeq))
        return d
    }

    static func encodeMark(_ type: MotionLoopMarkType, value: UInt8, tripID: UInt32,
                           phoneTimeMs: UInt64, requestID: UInt16) throws -> Data {
        var d = try header(.mark, requestID)
        d.append(type.rawValue)
        d.append(value)
        d.append(contentsOf: [UInt8(tripID & 0xFF), UInt8((tripID >> 8) & 0xFF),
                              UInt8((tripID >> 16) & 0xFF), UInt8((tripID >> 24) & 0xFF)])
        for shift in stride(from: 0, to: 48, by: 8) {
            d.append(UInt8((phoneTimeMs >> UInt64(shift)) & 0xFF))
        }
        return d
    }

    // MARK: 工具

    private static func header(_ op: MotionLoopOp, _ requestID: UInt16) throws -> Data {
        guard requestID != 0 else { throw SummitStrideProtocolError.reservedRequestID }
        var d = Data([version, op.rawValue])
        d.append(contentsOf: le16(requestID))
        return d
    }

    private static func checked(_ data: Data, length: Int) throws -> [UInt8] {
        guard data.count == length else {
            throw SummitStrideProtocolError.invalidLength(expected: length, actual: data.count)
        }
        let b = [UInt8](data)
        guard b[0] == version else { throw SummitStrideProtocolError.unsupportedVersion(b[0]) }
        return b
    }

    private static func le16(_ v: UInt16) -> [UInt8] { [UInt8(v & 0xFF), UInt8(v >> 8)] }
    private static func u16(_ b: [UInt8], _ o: Int) -> UInt16 { UInt16(b[o]) | (UInt16(b[o + 1]) << 8) }
    private static func i16(_ b: [UInt8], _ o: Int) -> Int16 { Int16(bitPattern: u16(b, o)) }
    private static func u32(_ b: [UInt8], _ o: Int) -> UInt32 {
        UInt32(b[o]) | (UInt32(b[o + 1]) << 8) | (UInt32(b[o + 2]) << 16) | (UInt32(b[o + 3]) << 24)
    }
}

enum MotionLoopOp: UInt8, Codable {
    case timeSync = 1
    case eventReplay = 2
    case mark = 3
}

enum MotionLoopMarkType: UInt8, Codable {
    case tripStart = 1
    case tripEnd = 2
    case terrain = 3
    case rpe = 4
    case custom = 5
}

/// MARK 地形值（协议 6.3）。
enum MotionLoopTerrain: UInt8, CaseIterable, Identifiable, Codable {
    case flat = 1, uphill = 2, downhill = 3, stairsUp = 4, stairsDown = 5, other = 6
    var id: UInt8 { rawValue }
    var displayName: String {
        switch self {
        case .flat: return "平路"
        case .uphill: return "上坡"
        case .downhill: return "下坡"
        case .stairsUp: return "上楼"
        case .stairsDown: return "下楼"
        case .other: return "其他"
        }
    }
}

struct MotionLoopFeatureFlags: OptionSet, Equatable {
    let rawValue: UInt8
    static let valid = Self(rawValue: 1 << 0)
    static let moving = Self(rawValue: 1 << 1)
    static let assistOn = Self(rawValue: 1 << 2)
    static let sensorFault = Self(rawValue: 1 << 3)
}

struct MotionLoopEventFlags: OptionSet, Equatable {
    let rawValue: UInt8
    static let eccentric = Self(rawValue: 1 << 0)
    static let replay = Self(rawValue: 1 << 1)
    static let assistOn = Self(rawValue: 1 << 2)
    static let replayEnd = Self(rawValue: 1 << 3)
}

struct MotionLoopFeature: Equatable {
    let flags: MotionLoopFeatureFlags
    let seq: UInt16
    let bootID: UInt16
    let tEndMs: UInt32
    let windowSeconds: Int
    let coveragePercent: Int
    /// N·m
    let extensionRMS: Double
    let extensionP95: Double
    let extensionPeak: Double
    /// W
    let brakePower: Double
    let concentricPower: Double
    /// rad/s
    let omegaRMS: Double
    /// J，本次开机累计
    let brakeEnergyTotal: Double
    let concentricEnergyTotal: Double
    /// N·m·s
    let extensionImpulseTotal: Double
    let lastEventSeq: UInt16
    let alphaPercent: Int
    /// 有 u16 计量字段饱和，显示时标“≥”。
    let saturated: Bool

    var isValid: Bool { flags.contains(.valid) }
}

struct MotionLoopEvent: Equatable {
    let flags: MotionLoopEventFlags
    let seq: UInt16
    let bootID: UInt16
    let tStartMs: UInt32
    let durationMs: Int
    /// N·m
    let peakExtension: Double
    /// J
    let brakeEnergy: Double
    let concentricEnergy: Double
    /// °，屈膝为正
    let kneeMax: Double
    let kneeMin: Double
    /// rad/s
    let omegaAtPeak: Double

    var isEccentric: Bool { flags.contains(.eccentric) }
    var key: MotionLoopEventKey { MotionLoopEventKey(bootID: bootID, seq: seq) }
}

struct MotionLoopEventKey: Hashable {
    let bootID: UInt16
    let seq: UInt16
}

struct MotionLoopReplayInfo: Equatable {
    let firstSeq: UInt16
    let lastSeq: UInt16
    let lostCount: Int
    /// first = last = 0：没有可补发的事件，这条通知本身就是结束。
    var isEmpty: Bool { firstSeq == 0 && lastSeq == 0 }
}

struct MotionLoopControlReply: Equatable {
    let op: MotionLoopOp
    let requestID: UInt16
    let result: SummitStrideResultCode
    let bootID: UInt16
    /// 对时、标注回包里的 X5 单调时钟；补发回包没有。
    let x5Ms: UInt32?
    let replay: MotionLoopReplayInfo?
}

// MARK: - 对时（协议第 5 节）

/// 每个 boot_id 一份样本；δ = x5_ms − (t1 + t2) / 2，手机时间 = X5 时间 − δ。
/// 取最近 10 分钟内 RTT 最小的若干样本，对 δ 随时间做线性拟合以修正漂移。
struct MotionLoopClockSync {
    struct Sample: Equatable {
        let phoneMidMs: Double
        let rttMs: Double
        let offsetMs: Double
    }

    private(set) var bootID: UInt16?
    private(set) var samples: [Sample] = []
    let window: Double = 10 * 60 * 1000
    let bestCount = 5

    /// 记录一次往返。boot_id 变化时丢弃旧样本，返回 true 表示需要重新做 5 次。
    @discardableResult
    mutating func add(t1Ms: Double, t2Ms: Double, x5Ms: UInt32, bootID: UInt16) -> Bool {
        var rebooted = false
        if self.bootID != bootID {
            rebooted = self.bootID != nil
            self.bootID = bootID
            samples.removeAll()
        }
        let mid = (t1Ms + t2Ms) / 2
        samples.append(Sample(phoneMidMs: mid, rttMs: max(0, t2Ms - t1Ms), offsetMs: Double(x5Ms) - mid))
        samples.removeAll { $0.phoneMidMs < mid - window }
        return rebooted
    }

    mutating func reset() {
        bootID = nil
        samples.removeAll()
    }

    var isSynced: Bool { !samples.isEmpty }

    /// 在某个手机时刻的 δ（毫秒）。
    func offset(atPhoneMs t: Double) -> Double? {
        let best = samples.sorted { $0.rttMs < $1.rttMs }.prefix(bestCount)
        guard let first = best.first else { return nil }
        guard best.count >= 3 else { return first.offsetMs }
        let n = Double(best.count)
        let mx = best.map(\.phoneMidMs).reduce(0, +) / n
        let my = best.map(\.offsetMs).reduce(0, +) / n
        let sxx = best.map { ($0.phoneMidMs - mx) * ($0.phoneMidMs - mx) }.reduce(0, +)
        guard sxx > 1 else { return first.offsetMs }
        let sxy = best.map { ($0.phoneMidMs - mx) * ($0.offsetMs - my) }.reduce(0, +)
        return my + (sxy / sxx) * (t - mx)
    }

    /// 把 X5 时间换算成手机时间（毫秒）。
    func phoneMs(fromX5 x5: UInt32, nearPhoneMs now: Double) -> Double? {
        guard let delta = offset(atPhoneMs: now) else { return nil }
        return Double(x5) - delta
    }
}

// MARK: - 累计量（跨重启分段相加，协议 3 节）

/// 行程内的累计制动能量：同一 boot 内取 末值 − 行程开始时的值；X5 重启后新 boot 从 0 算。
struct MotionLoopTotals: Equatable {
    private var baseline: [UInt16: Double] = [:]
    private var latest: [UInt16: Double] = [:]

    /// 行程开始：当前 boot 以当前累计量为起点。
    mutating func start(currentBoot: UInt16?, currentTotal: Double?) {
        baseline.removeAll()
        latest.removeAll()
        if let currentBoot, let currentTotal {
            baseline[currentBoot] = currentTotal
            latest[currentBoot] = currentTotal
        }
    }

    mutating func record(bootID: UInt16, total: Double) {
        if baseline[bootID] == nil { baseline[bootID] = latest.isEmpty ? total : 0 }
        latest[bootID] = max(latest[bootID] ?? 0, total)
    }

    var sum: Double {
        latest.reduce(0) { $0 + max(0, $1.value - (baseline[$1.key] ?? 0)) }
    }
}
