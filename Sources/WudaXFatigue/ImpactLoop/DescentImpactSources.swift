import Foundation

// 下台阶冲击数据的两个来源：
// 1. 回放：包内自带的右腿楼梯实测数据（50 Hz），没有外骨骼也能演示整个闭环。
// 2. 实时：通过 Foxglove WebSocket 订阅外骨骼 X5 发布的 `<腿>_live` 话题。

enum DescentDemoData {
    /// 包内回放数据：先两级一步下台阶 7 次，再一级一步下台阶 11 次（两段实测按演示顺序拼接）。
    static func bundledSamples() throws -> [DescentImpactSample] {
        guard let url = Bundle.module.url(forResource: "descent_demo_right", withExtension: "csv") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try parseCSV(String(contentsOf: url, encoding: .utf8))
    }

    /// 解析 `t_ms,knee_deg,axial_ms2[,tau_nm]`，第一行是表头。
    static func parseCSV(_ text: String) throws -> [DescentImpactSample] {
        var samples: [DescentImpactSample] = []
        for (index, line) in text.split(whereSeparator: \.isNewline).enumerated() where index > 0 {
            let cols = line.split(separator: ",").map { Double($0.trimmingCharacters(in: .whitespaces)) }
            guard cols.count >= 3, let t = cols[0], let knee = cols[1], let axial = cols[2] else {
                throw CocoaError(.fileReadCorruptFile)
            }
            let tau = cols.count >= 4 ? cols[3] : nil
            samples.append(DescentImpactSample(tMs: t, kneeDeg: knee, axialMs2: axial, tauNm: tau))
        }
        return samples
    }
}

/// Foxglove WebSocket 协议（foxglove.websocket.v1）里 App 用到的部分。
enum FoxgloveLiveProtocol {
    static let subprotocol = "foxglove.websocket.v1"

    struct Channel: Decodable, Equatable {
        let id: Int
        let topic: String
        let encoding: String
    }

    /// `<腿>_live` 话题的消息体（JSON），只取 App 用到的字段。
    struct LiveMessage: Decodable {
        let t_ms: Double
        let knee_deg: Double
        let axial_ms2: Double
        let tau_nm: Double?
    }

    /// 服务器文本消息里的 advertise：返回其中的话题列表；不是 advertise 时返回 nil。
    static func decodeAdvertise(_ text: String) -> [Channel]? {
        struct Advertise: Decodable {
            let op: String
            let channels: [Channel]?
        }
        guard let data = text.data(using: .utf8),
              let message = try? JSONDecoder().decode(Advertise.self, from: data),
              message.op == "advertise" else { return nil }
        return message.channels ?? []
    }

    static func subscribeMessage(subscriptionID: Int, channelID: Int) -> String {
        #"{"op":"subscribe","subscriptions":[{"id":\#(subscriptionID),"channelId":\#(channelID)}]}"#
    }

    /// 二进制消息：1 字节 opcode（0x01）+ u32 订阅号 + u64 时间戳（小端）+ JSON 消息体。
    static func decodeMessageData(_ data: Data) -> (subscriptionID: Int, sample: DescentImpactSample)? {
        let bytes = [UInt8](data)
        guard bytes.count > 13, bytes[0] == 0x01 else { return nil }
        let sub = (0..<4).reduce(0) { $0 | Int(bytes[1 + $1]) << (8 * $1) }
        guard let live = try? JSONDecoder().decode(LiveMessage.self, from: Data(bytes[13...])) else { return nil }
        return (sub, DescentImpactSample(tMs: live.t_ms, kneeDeg: live.knee_deg, axialMs2: live.axial_ms2,
                                         tauNm: live.tau_nm))
    }
}

/// 连接外骨骼 X5 上的 Foxglove 服务，订阅一条腿的实时话题，逐个交出样本。
final class FoxgloveLiveClient {
    private let url: URL
    private let topic: String
    private var task: URLSessionWebSocketTask?

    /// - Parameters:
    ///   - url: 例如 `ws://10.42.0.1:8765`。
    ///   - side: 订阅哪条腿（话题 `right_live` / `left_live`）。
    init(url: URL, side: SummitStrideLegSide = .right) {
        self.url = url
        self.topic = (side == .right ? "right" : "left") + "_live"
    }

    /// 连接并持续接收，直到断开或调用 `stop()`。断开时抛出错误。
    func run(onSample: @escaping (DescentImpactSample) -> Void) async throws {
        let task = URLSession.shared.webSocketTask(with: url, protocols: [FoxgloveLiveProtocol.subprotocol])
        self.task = task
        task.resume()
        let subscriptionID = 1
        var subscribed = false
        while !Task.isCancelled {
            switch try await task.receive() {
            case .string(let text):
                guard !subscribed, let channels = FoxgloveLiveProtocol.decodeAdvertise(text),
                      let channel = channels.first(where: { $0.topic == topic || $0.topic == "/" + topic }) else { continue }
                let message = FoxgloveLiveProtocol.subscribeMessage(subscriptionID: subscriptionID, channelID: channel.id)
                try await task.send(.string(message))
                subscribed = true
            case .data(let data):
                if let decoded = FoxgloveLiveProtocol.decodeMessageData(data), decoded.subscriptionID == subscriptionID {
                    onSample(decoded.sample)
                }
            @unknown default:
                continue
            }
        }
    }

    func stop() {
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
    }
}
