import SwiftUI
#if os(macOS)
import AppKit
#endif
import XCTest
@testable import WudaXFatigue

/// 把界面渲染成 README 用的图片。平时跳过；需要更新图片时运行：
/// `RENDER_SCREENSHOTS=1 swift test --filter RenderScreenshotsTests`
@MainActor
final class RenderScreenshotsTests: XCTestCase {
    private var outputDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("docs/images/ui")
    }

    func testRenderScreenshots() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["RENDER_SCREENSHOTS"] == "1")
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        try render(CheckinCardView_Previews.previews, name: "checkin-card")
        try render(RetreatDecisionView_Previews.previews, name: "retreat-decision")
        try render(MotionLoopPanelView_Previews.previews, name: "motionloop-panel")
        try render(DescentImpactView_Previews.previews, name: "descent-impact")
        try render(DescentImpactView_Previews.alerting, name: "descent-impact-alert")
    }

    private func render<V: View>(_ view: V, name: String) throws {
        #if os(macOS)
        let size = CGSize(width: 393, height: 852)
        let host = NSHostingView(rootView: view
            .frame(width: size.width, height: size.height)
            .background(WDColor.inkPine)
            .environment(\.colorScheme, .light))
        host.frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        // 让 onAppear 动画和布局跑完再截图。
        RunLoop.main.run(until: Date().addingTimeInterval(1.5))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return XCTFail("渲染失败：\(name)") }
        host.cacheDisplay(in: host.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else { return XCTFail("编码失败：\(name)") }
        try data.write(to: outputDirectory.appendingPathComponent("\(name).png"))
        #endif
    }
}
