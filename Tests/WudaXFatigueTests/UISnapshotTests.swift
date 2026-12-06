import XCTest
@testable import WudaXFatigue

final class MotionLoopLegSnapshotTests: XCTestCase {
    private func feature(_ flags: MotionLoopFeatureFlags) -> MotionLoopFeature {
        MotionLoopFeature(
            flags: flags, seq: 1, bootID: 1, tEndMs: 0, windowSeconds: 20, coveragePercent: 100,
            extensionRMS: 0, extensionP95: 0, extensionPeak: 0, brakePower: 0, concentricPower: 0,
            omegaRMS: 0, brakeEnergyTotal: 0, concentricEnergyTotal: 0, extensionImpulseTotal: 0,
            lastEventSeq: 0, alphaPercent: 100, saturated: false)
    }

    private func leg(connected: Bool = true, supported: Bool = true, synced: Bool = true,
                     feature: MotionLoopFeature? = nil) -> MotionLoopLegSnapshot {
        MotionLoopLegSnapshot(side: .left, isConnected: connected, isSupported: supported,
                              isSynced: synced, latestFeature: feature)
    }

    func testStatusTextMatchesApp() {
        XCTAssertEqual(leg(connected: false, supported: false).statusText, "未连接")
        XCTAssertEqual(leg(supported: false).statusText, "这条腿暂未提供指标")
        XCTAssertEqual(leg(synced: false).statusText, "正在对时")
        XCTAssertEqual(leg().statusText, "等待数据")
        XCTAssertEqual(leg(feature: feature([])).statusText, "数据不足")
        XCTAssertEqual(leg(feature: feature([.sensorFault])).statusText, "传感器异常，数据不足")
        XCTAssertEqual(leg(feature: feature([.valid])).statusText, "静止")
        XCTAssertEqual(leg(feature: feature([.valid, .moving])).statusText, "运动中")
    }
}
