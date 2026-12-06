import XCTest
@testable import WudaXFatigue

/// 下台阶大冲击闭环：判定规则、包内回放数据、Foxglove 实时消息解码。
final class DescentImpactTests: XCTestCase {
    private struct Landing {
        let tPeak: Double
        let axial: Double
        let kneePre: Double
        let kneeMax: Double
    }

    /// 50 Hz 合成数据：每次落地前 300 ms 膝角保持 kneePre，峰值时刻出现冲击，之后 200 ms 内屈膝到 kneeMax 再回来。
    private func samples(_ landings: [Landing], until end: Double) -> [DescentImpactSample] {
        stride(from: 0.0, through: end, by: 20).map { t in
            var knee = 5.0
            var axial = 0.0
            for l in landings {
                if t <= l.tPeak && t > l.tPeak - 300 { knee = l.kneePre }
                if t > l.tPeak && t <= l.tPeak + 600 {
                    let phase = min((t - l.tPeak) / 200, 1)
                    knee = l.kneePre + (l.kneeMax - l.kneePre) * (t <= l.tPeak + 200 ? phase : 1 - (t - l.tPeak - 200) / 400)
                }
                if t == l.tPeak { axial = l.axial }
                if t == l.tPeak - 20 { axial = l.axial * 0.5 }
            }
            return DescentImpactSample(tMs: t, kneeDeg: knee, axialMs2: axial, tauNm: 30 + axial * 0.5)
        }
    }

    private func run(_ input: [DescentImpactSample]) -> (landings: [DescentLanding], detector: DescentImpactDetector) {
        var detector = DescentImpactDetector()
        let landings = input.compactMap { detector.push($0) }
        return (landings, detector)
    }

    func testTwoStepDescentIsHighAndRaisesAlert() throws {
        let (landings, detector) = run(samples([Landing(tPeak: 2000, axial: 70, kneePre: 6, kneeMax: 45)], until: 8000))
        XCTAssertEqual(landings.count, 1)
        let l = try XCTUnwrap(landings.first)
        XCTAssertTrue(l.isHigh)
        XCTAssertEqual(l.axialPeak, 70)
        XCTAssertEqual(l.kneeMaxDeg, 45, accuracy: 0.5)
        XCTAssertEqual(l.tauPeakNm ?? 0, 65, accuracy: 1e-9)
        XCTAssertTrue(detector.isAlerting(at: 2400))
        XCTAssertTrue(detector.isAlerting(at: 5400))
        XCTAssertFalse(detector.isAlerting(at: 5500))
    }

    func testOneStepDescentIsNormal() {
        let (landings, detector) = run(samples([Landing(tPeak: 2000, axial: 25, kneePre: 6, kneeMax: 26)], until: 4000))
        XCTAssertEqual(landings.map(\.isHigh), [false])
        XCTAssertFalse(detector.isAlerting(at: 2400))
    }

    func testBigImpactWithLittleKneeBendIsNotHigh() {
        let (landings, _) = run(samples([Landing(tPeak: 2000, axial: 60, kneePre: 6, kneeMax: 28)], until: 4000))
        XCTAssertEqual(landings.map(\.isHigh), [false])
    }

    func testAscentAndLevelWalkingAreNotLandings() {
        // 上台阶：落地前已经屈膝；平地：落地后屈膝很小
        let input = samples([Landing(tPeak: 2000, axial: 60, kneePre: 40, kneeMax: 60),
                             Landing(tPeak: 5000, axial: 40, kneePre: 4, kneeMax: 14)], until: 7000)
        XCTAssertTrue(run(input).landings.isEmpty)
    }

    func testLandingsCloserThanOneSecondCountOnce() {
        let input = samples([Landing(tPeak: 2000, axial: 30, kneePre: 6, kneeMax: 30),
                             Landing(tPeak: 2600, axial: 30, kneePre: 6, kneeMax: 30)], until: 5000)
        XCTAssertEqual(run(input).landings.count, 1)
    }

    /// 包内回放：先两级一步下台阶 7 次，再一级一步 11 次。结果与 X5 端同一规则在原始 200 Hz 数据上的结果一致：
    /// 大冲击 6 次，全部在两级那段（第 2 次峰值 35.2 m/s² 低于阈值，漏报）；一级那段 0 次。
    func testBundledReplayClosesTheLoop() throws {
        let snapshot = DescentImpactSnapshot.replayed(try DescentDemoData.bundledSamples())
        XCTAssertEqual(snapshot.landings.count, 18)
        XCTAssertEqual(snapshot.highCount, 6)
        XCTAssertEqual(snapshot.landings.filter(\.isHigh).map(\.seq), [1, 3, 4, 5, 6, 7])

        let c = try XCTUnwrap(snapshot.comparison)
        XCTAssertEqual(c.before.count, 7)
        XCTAssertEqual(c.after.count, 11)
        XCTAssertEqual(c.before.medianAxial, 69.0, accuracy: 0.05)
        XCTAssertEqual(c.after.medianAxial, 25.4, accuracy: 0.05)
        XCTAssertEqual(c.before.medianKneeMax, 44.7, accuracy: 0.05)
        XCTAssertEqual(c.after.medianKneeMax, 25.8, accuracy: 0.05)
        XCTAssertGreaterThan(c.axialReduction, 0.6)
        XCTAssertNil(c.before.medianTauPeak)
    }

    func testComparisonNeedsLandingAfterLastHigh() {
        let high = DescentLanding(seq: 1, tPeakMs: 0, axialPeak: 70, kneePreDeg: 5, kneeMaxDeg: 45, tauPeakNm: nil,
                                  isHigh: true)
        XCTAssertNil(DescentComparison(landings: []))
        XCTAssertNil(DescentComparison(landings: [high]))
        XCTAssertEqual(DescentComparison.median([3, 1, 2, 10]), 2.5)
    }

    func testCSVWithTorqueColumn() throws {
        let s = try DescentDemoData.parseCSV("t_ms,knee_deg,axial_ms2,tau_nm\n0,5.0,1.5,30\n20,6.0,-2.0,31.5\n")
        XCTAssertEqual(s.count, 2)
        XCTAssertEqual(s[1], DescentImpactSample(tMs: 20, kneeDeg: 6, axialMs2: -2, tauNm: 31.5))
        XCTAssertThrowsError(try DescentDemoData.parseCSV("t_ms,knee_deg,axial_ms2\n0,x,1\n"))
    }

    func testFoxgloveAdvertiseAndSubscribe() {
        let advertise = #"{"op":"advertise","channels":[{"id":3,"topic":"right_alert","encoding":"json"},"#
            + #"{"id":5,"topic":"right_live","encoding":"json","schemaName":"FoxLive","schema":""}]}"#
        let channels = FoxgloveLiveProtocol.decodeAdvertise(advertise)
        XCTAssertEqual(channels?.first(where: { $0.topic == "right_live" })?.id, 5)
        XCTAssertNil(FoxgloveLiveProtocol.decodeAdvertise(#"{"op":"serverInfo","name":"x"}"#))
        XCTAssertEqual(FoxgloveLiveProtocol.subscribeMessage(subscriptionID: 1, channelID: 5),
                       #"{"op":"subscribe","subscriptions":[{"id":1,"channelId":5}]}"#)
    }

    func testFoxgloveLiveMessageDecodes() throws {
        let json = #"{"t_ms":123456,"knee_deg":41.5,"tau_nm":62.0,"tau_meas_nm":10.0,"command_nm":9.0,"#
            + #""axial_ms2":71.25,"alpha":0.25,"alert":true}"#
        var frame: [UInt8] = [0x01, 1, 0, 0, 0]
        frame += [UInt8](repeating: 0, count: 8)
        frame += Array(json.utf8)
        let decoded = try XCTUnwrap(FoxgloveLiveProtocol.decodeMessageData(Data(frame)))
        XCTAssertEqual(decoded.subscriptionID, 1)
        XCTAssertEqual(decoded.sample, DescentImpactSample(tMs: 123_456, kneeDeg: 41.5, axialMs2: 71.25, tauNm: 62))
        XCTAssertNil(FoxgloveLiveProtocol.decodeMessageData(Data([0x02] + frame.dropFirst())))
    }
}
