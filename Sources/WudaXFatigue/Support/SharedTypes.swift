import Foundation

// 从 App 中抽出的共用类型（去掉了 SwiftUI 颜色等界面相关部分）。

// MARK: - 风险等级

enum RiskLevel: String, CaseIterable, Codable {
    case low = "低"
    case medium = "中"
    case mediumHigh = "中高"
    case high = "高"


    var rank: Int {
        switch self {
        case .low: return 0
        case .medium: return 1
        case .mediumHigh: return 2
        case .high: return 3
        }
    }
}

// MARK: - Agent 结论

enum AgentVerdict: String, Codable {
    case proceed = "继续"
    case cautious = "谨慎继续"
    case downgrade = "建议降级"
    case retreat = "建议撤退"


    var icon: String {
        switch self {
        case .proceed: return "arrow.up.forward"
        case .cautious: return "eye"
        case .downgrade: return "arrow.turn.right.down"
        case .retreat: return "arrow.uturn.backward"
        }
    }
}

enum SummitStrideResultCode: UInt8, Equatable {
    case none = 0
    case accepted = 1
    case invalidLength = 2
    case unsupportedVersion = 3
    case outOfRange = 4
    case controllerOffline = 5
    case busy = 6
    case persistFailed = 7
    case internalError = 8
    case sensorFault = 9
    case notUpright = 10
    case moving = 11
    case kneeDrift = 12
    case timeout = 13
    case cancelled = 14
    case faultPresent = 15
    // MotionLoop 协议（App 修订版 6.4）追加
    case unsupportedOp = 16
    case partial = 17
    case notController = 18

    /// 网关或控制器直接拒绝、不会再有后续帧的结果。
    var isImmediateRejection: Bool {
        switch self {
        case .invalidLength, .unsupportedVersion, .controllerOffline, .busy, .internalError: return true
        default: return false
        }
    }

    /// 总表里的建议文案。ACCEPTED 的标定文案带修正量，由界面拼接。
    var failureMessage: String {
        switch self {
        case .none: return "设备没有返回结果，请重试"
        case .accepted: return "已完成"
        case .invalidLength: return "通信异常，请重试"
        case .unsupportedVersion: return "设备协议版本不兼容，请升级 App"
        case .outOfRange: return "偏差超过 15°，请检查绑带是否穿戴到位、膝盖是否伸直"
        case .controllerOffline: return "设备未就绪，请稍后重试"
        case .busy: return "正在标定，请稍候"
        case .persistFailed: return "已生效但未保存，重启后会恢复为旧值"
        case .internalError: return "设备内部错误，请重启设备"
        case .sensorFault: return "传感器异常，请重启设备或联系支持"
        case .notUpright: return "没有检测到站立姿势，请站直后重试"
        case .moving: return "身体有晃动，请保持不动后重试"
        case .kneeDrift: return "膝盖没有保持不动，请伸直膝盖后重试"
        case .timeout: return "8 秒内未完成，请站稳后重试"
        case .cancelled: return "已取消，零位未改变"
        case .faultPresent: return "设备异常，无法开启助力"
        case .unsupportedOp: return "设备软件不支持该操作，请升级"
        case .partial: return "部分历史事件已丢失"
        case .notController: return "设备正被其他手机控制，无法记录标注"
        }
    }

    /// 采样中（阶段 1）的 9–12 只用于实时提示，不代表失败。
    var liveHint: String? {
        switch self {
        case .sensorFault: return "传感器状态异常"
        case .notUpright: return "请站直"
        case .moving: return "请保持不动"
        case .kneeDrift: return "请伸直膝盖并保持不动"
        default: return nil
        }
    }
}

enum SummitStrideLegSide: UInt8, CaseIterable, Codable, Identifiable {
    case left = 1
    case right = 2

    var id: UInt8 { rawValue }

    var displayName: String {
        switch self {
        case .left: return "左腿"
        case .right: return "右腿"
        }
    }

    /// 设备名后缀，例如 SummitStride-3A7F-L。
    var nameSuffix: String {
        switch self {
        case .left: return "L"
        case .right: return "R"
        }
    }
}

enum SummitStrideProtocolError: Error, Equatable, LocalizedError {
    case invalidLength(expected: Int, actual: Int)
    case unsupportedVersion(UInt8)
    case bodyWeightOutOfRange
    case reservedRequestID

    var errorDescription: String? {
        switch self {
        case let .invalidLength(expected, actual):
            return "设备数据长度异常（应为 \(expected) 字节，实际为 \(actual) 字节）"
        case let .unsupportedVersion(version):
            return "设备协议版本不兼容（v\(version)）"
        case .bodyWeightOutOfRange:
            return "体重需在 30.0–150.0 kg 之间"
        case .reservedRequestID:
            return "请求编号无效"
        }
    }
}
