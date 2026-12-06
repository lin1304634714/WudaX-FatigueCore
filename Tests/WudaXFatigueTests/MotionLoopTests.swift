import XCTest
@testable import WudaXFatigue

/// 《MotionLoop BLE 协议 v1（App 修订版）》：编解码、对时、累计量、记录。
final class MotionLoopTests: XCTestCase {
    private func le16(_ v: UInt16) -> [UInt8] { [UInt8(v & 0xFF), UInt8(v >> 8)] }
    private func le32(_ v: UInt32) -> [UInt8] { (0..<4).map { UInt8((v >> (8 * UInt32($0))) & 0xFF) } }

    func testFeatureDecodesAllFields() throws {
        var b: [UInt8] = [1, 0b0000_0111]
        b += le16(42) + le16(0x5A01) + le32(123_456)
        b += [20, 98]
        b += le16(1850) + le16(3300) + le16(5200) + le16(683) + le16(431) + le16(1200)
        b += le32(372) + le32(150) + le32(999) + le16(17) + [25, 0]
        XCTAssertEqual(b.count, 40)

        let f = try MotionLoopProtocol.decodeFeature(Data(b))
        XCTAssertTrue(f.isValid)
        XCTAssertTrue(f.flags.contains(.moving))
        XCTAssertTrue(f.flags.contains(.assistOn))
        XCTAssertEqual(f.seq, 42)
        XCTAssertEqual(f.bootID, 0x5A01)
        XCTAssertEqual(f.tEndMs, 123_456)
        XCTAssertEqual(f.windowSeconds, 20)
        XCTAssertEqual(f.coveragePercent, 98)
        XCTAssertEqual(f.extensionRMS, 18.5, accuracy: 1e-9)
        XCTAssertEqual(f.extensionPeak, 52, accuracy: 1e-9)
        XCTAssertEqual(f.brakePower, 6.83, accuracy: 1e-9)
        XCTAssertEqual(f.omegaRMS, 1.2, accuracy: 1e-9)
        XCTAssertEqual(f.brakeEnergyTotal, 37.2, accuracy: 1e-9)
        XCTAssertEqual(f.lastEventSeq, 17)
        XCTAssertEqual(f.alphaPercent, 25)
        XCTAssertFalse(f.saturated)
    }

    func testFeatureSaturationAndLengthAndVersion() throws {
        var b = [UInt8](repeating: 0, count: 40)
        b[0] = 1
        b[18] = 0xFF; b[19] = 0xFF
        XCTAssertTrue(try MotionLoopProtocol.decodeFeature(Data(b)).saturated)
        XCTAssertThrowsError(try MotionLoopProtocol.decodeFeature(Data(b.prefix(39))))
        b[0] = 2
        XCTAssertThrowsError(try MotionLoopProtocol.decodeFeature(Data(b)))
    }

    func testEventDecodesSignedFieldsAndFlags() throws {
        var b: [UInt8] = [1, 0b0000_1011]
        b += le16(7) + le16(0x5A01) + le32(9_000) + le16(420)
        b += le16(7600) + le16(3200) + le16(450)
        b += le16(UInt16(bitPattern: 710)) + le16(UInt16(bitPattern: -25)) + le16(UInt16(bitPattern: -150))
        XCTAssertEqual(b.count, 24)

        let e = try MotionLoopProtocol.decodeEvent(Data(b))
        XCTAssertTrue(e.isEccentric)
        XCTAssertTrue(e.flags.contains(.replay))
        XCTAssertTrue(e.flags.contains(.replayEnd))
        XCTAssertEqual(e.key, MotionLoopEventKey(bootID: 0x5A01, seq: 7))
        XCTAssertEqual(e.durationMs, 420)
        XCTAssertEqual(e.peakExtension, 76, accuracy: 1e-9)
        XCTAssertEqual(e.brakeEnergy, 32, accuracy: 1e-9)
        XCTAssertEqual(e.kneeMax, 71, accuracy: 1e-9)
        XCTAssertEqual(e.kneeMin, -2.5, accuracy: 1e-9)
        XCTAssertEqual(e.omegaAtPeak, -1.5, accuracy: 1e-9)
    }

    func testControlRepliesForSyncAndReplay() throws {
        var sync: [UInt8] = [1, 1] + le16(9) + [1, 0] + le16(0x5A01) + le32(50_000) + le32(0)
        let s = try MotionLoopProtocol.decodeControlReply(Data(sync))
        XCTAssertEqual(s.op, .timeSync)
        XCTAssertEqual(s.result, .accepted)
        XCTAssertEqual(s.x5Ms, 50_000)
        XCTAssertNil(s.replay)

        let replay: [UInt8] = [1, 2] + le16(10) + [17, 0] + le16(0x5A01) + le16(5) + le16(40) + le16(3) + le16(0)
        let r = try MotionLoopProtocol.decodeControlReply(Data(replay))
        XCTAssertEqual(r.op, .eventReplay)
        XCTAssertEqual(r.result, .partial)
        XCTAssertEqual(r.replay, MotionLoopReplayInfo(firstSeq: 5, lastSeq: 40, lostCount: 3))
        XCTAssertNil(r.x5Ms)

        let empty: [UInt8] = [1, 2] + le16(11) + [1, 0] + le16(1) + [UInt8](repeating: 0, count: 8)
        XCTAssertEqual(try MotionLoopProtocol.decodeControlReply(Data(empty)).replay?.isEmpty, true)

        sync[4] = 18
        XCTAssertEqual(try MotionLoopProtocol.decodeControlReply(Data(sync)).result, .notController)
    }

    func testWriteEncodings() throws {
        XCTAssertEqual([UInt8](try MotionLoopProtocol.encodeTimeSync(requestID: 0x0102)), [1, 1, 0x02, 0x01])
        XCTAssertEqual([UInt8](try MotionLoopProtocol.encodeEventReplay(fromSeq: 300, requestID: 3)),
                       [1, 2, 3, 0, 0x2C, 0x01])
        let mark = [UInt8](try MotionLoopProtocol.encodeMark(.terrain, value: MotionLoopTerrain.stairsDown.rawValue,
                                                            tripID: 0x0A0B0C0D, phoneTimeMs: 0x0102_0304_0506,
                                                            requestID: 4))
        XCTAssertEqual(mark.count, 16)
        XCTAssertEqual(mark, [1, 3, 4, 0, 3, 5, 0x0D, 0x0C, 0x0B, 0x0A, 0x06, 0x05, 0x04, 0x03, 0x02, 0x01])
        XCTAssertThrowsError(try MotionLoopProtocol.encodeTimeSync(requestID: 0))
    }

    func testClockSyncUsesLowestRTTAndResetsOnReboot() {
        var clock = MotionLoopClockSync()
        // 真实偏移：x5 = phone − 1_000_000（手机时间 = X5 − δ，δ = −1_000_000）
        clock.add(t1Ms: 2_000_000, t2Ms: 2_000_200, x5Ms: 1_000_150, bootID: 1)   // RTT 200，误差 50
        clock.add(t1Ms: 2_001_000, t2Ms: 2_001_020, x5Ms: 1_001_010, bootID: 1)   // RTT 20，准确
        let phone = clock.phoneMs(fromX5: 1_001_010, nearPhoneMs: 2_001_010)!
        XCTAssertEqual(phone, 2_001_010, accuracy: 30)

        let rebooted = clock.add(t1Ms: 2_002_000, t2Ms: 2_002_010, x5Ms: 5, bootID: 2)
        XCTAssertTrue(rebooted)
        XCTAssertEqual(clock.samples.count, 1)
        XCTAssertEqual(clock.bootID, 2)
    }

    func testTotalsSumAcrossRebootsFromTripStart() {
        var totals = MotionLoopTotals()
        totals.start(currentBoot: 1, currentTotal: 100)   // 行程开始时这次开机已累计 100 J
        totals.record(bootID: 1, total: 130)
        XCTAssertEqual(totals.sum, 30, accuracy: 1e-9)
        totals.record(bootID: 2, total: 12)               // X5 重启，从 0 开始
        totals.record(bootID: 2, total: 20)
        XCTAssertEqual(totals.sum, 50, accuracy: 1e-9)
    }

    func testRecorderWritesOneJSONObjectPerLine() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ml-\(UUID().uuidString)")
        let recorder = MotionLoopRecorder(tripID: 7, side: .left, directory: dir)
        recorder.write(mark: .tripStart, value: 0, phoneMs: 1_000)
        recorder.write(event: MotionLoopEvent(flags: [.eccentric], seq: 1, bootID: 2, tStartMs: 3, durationMs: 4,
                                              peakExtension: 50, brakeEnergy: 20, concentricEnergy: 1,
                                              kneeMax: 70, kneeMin: 5, omegaAtPeak: 1.5),
                       phoneMs: nil, receivedMs: 2_000)
        recorder.close()

        let lines = try String(contentsOf: recorder.url, encoding: .utf8).split(separator: "\n")
        XCTAssertEqual(lines.count, 2)
        XCTAssertTrue(recorder.url.lastPathComponent == "trip-7-L.jsonl")
        let event = try JSONSerialization.jsonObject(with: Data(lines[1].utf8)) as? [String: Any]
        XCTAssertEqual(event?["kind"] as? String, "event")
        XCTAssertTrue(event?["phone_ms"] is NSNull)
        XCTAssertEqual(event?["event_seq"] as? Int, 1)
    }
}
