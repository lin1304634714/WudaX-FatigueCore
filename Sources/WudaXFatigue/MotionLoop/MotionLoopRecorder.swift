import Foundation

// MARK: - 记录

/// 每次行程、每条腿一个按行追加的 JSONL 文件，原始字段原样保留（协议第 7 节）。
/// 位置：Application Support/MotionLoop/trip-<trip_id>-<L|R>.jsonl
final class MotionLoopRecorder {
    private var handle: FileHandle?
    let url: URL

    static var directory: URL {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                  appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("MotionLoop", isDirectory: true)
    }

    init(tripID: UInt32, side: SummitStrideLegSide, directory: URL = MotionLoopRecorder.directory) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        url = directory.appendingPathComponent("trip-\(tripID)-\(side.nameSuffix).jsonl")
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        handle = try? FileHandle(forWritingTo: url)
        _ = try? handle?.seekToEnd()
    }

    func write(feature f: MotionLoopFeature, phoneMs: Double?, receivedMs: Double) {
        append([
            "kind": "feature", "received_ms": receivedMs, "phone_ms": phoneMs.map { $0 as Any } ?? NSNull(),
            "flags": f.flags.rawValue, "seq": f.seq, "boot_id": f.bootID, "t_end_ms": f.tEndMs,
            "window_s": f.windowSeconds, "coverage_pct": f.coveragePercent,
            "m_rms_ext": f.extensionRMS, "m_p95_ext": f.extensionP95, "m_peak_ext": f.extensionPeak,
            "p_brake": f.brakePower, "p_conc": f.concentricPower, "omega_rms": f.omegaRMS,
            "e_brake_total": f.brakeEnergyTotal, "e_conc_total": f.concentricEnergyTotal,
            "i_ext_total": f.extensionImpulseTotal, "last_event_seq": f.lastEventSeq, "alpha_pct": f.alphaPercent
        ])
    }

    func write(event e: MotionLoopEvent, phoneMs: Double?, receivedMs: Double) {
        append([
            "kind": "event", "received_ms": receivedMs, "phone_ms": phoneMs.map { $0 as Any } ?? NSNull(),
            "flags": e.flags.rawValue, "event_seq": e.seq, "boot_id": e.bootID, "t_start_ms": e.tStartMs,
            "duration_ms": e.durationMs, "peak_ext": e.peakExtension, "e_brake": e.brakeEnergy,
            "e_conc": e.concentricEnergy, "knee_max": e.kneeMax, "knee_min": e.kneeMin,
            "omega_at_peak": e.omegaAtPeak
        ])
    }

    func write(mark type: MotionLoopMarkType, value: UInt8, phoneMs: Double) {
        append(["kind": "mark", "mark_type": type.rawValue, "value": value, "phone_ms": phoneMs])
    }

    func close() {
        try? handle?.close()
        handle = nil
    }

    private func append(_ object: [String: Any]) {
        guard let handle,
              JSONSerialization.isValidJSONObject(object),
              var data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else { return }
        data.append(0x0A)
        try? handle.write(contentsOf: data)
    }
}
