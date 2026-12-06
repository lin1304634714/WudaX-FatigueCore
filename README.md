# WudaX 疲劳检测核心（Fatigue Core）

WudaX 是一款配合膝关节外骨骼使用的徒步 App。本仓库是从 App 中抽出的**疲劳检测核心逻辑**，做成独立的 Swift Package，不需要硬件和 Xcode 工程就能编译和跑测试。

```bash
swift test
```

## 疲劳检测闭环

```
外骨骼 X5（左右腿）──BLE──▶ ① MotionLoop 协议解码 ──▶ ② 对时 / 累计 / 记录
                                                         │
途中主观自评（疲劳、膝痛、水量）────────────────────────┤
                                                         ▼
                                    ③ 确定性规则引擎：准备度、疲劳风险、受控行动
                                                         │
                                    ④ 本地大模型只能通过白名单工具调用规则
                                                         ▼
                                          继续 / 谨慎继续 / 建议降级 / 建议撤退
```

1. **客观信号**（`Sources/WudaXFatigue/MotionLoop`）
   - 特征帧，40 字节，1 Hz：伸膝力矩 RMS、P95 和峰值，离心制动功率，角速度，累计制动能量。
   - 事件帧，24 字节：每一次离心下坡步的峰值力矩、制动能量和膝角范围。
   - `MotionLoopClockSync` 负责和外骨骼对时：取 RTT 最小的样本估计时钟偏移，外骨骼重启后自动重置。
   - `MotionLoopTotals` 跨重启累计整段行程的制动能量，用来衡量膝关节离心负荷。
   - `MotionLoopRecorder` 按行程、按腿记录 JSONL 原始数据，供赛后复盘和建模。
2. **规则引擎**（`Sources/WudaXFatigue/Rules/HikingRuleTools.swift`）：把主观疲劳、膝痛、剩余水量、心率和路线负荷合成为风险等级。可解释，可复现。
3. **Agent 编排**（`Sources/WudaXFatigue/Agent`）：大模型只能调用白名单里的工具，比如 `evaluate_fatigue_risk`、`select_controlled_action`，安全结论始终由规则给出。
4. **模型与示例数据**（`Models`、`RouteMatching`）：路线、行程状态、疲劳档案、GPX 匹配。

## 设计原则

- 外骨骼只负责测量，不下结论；阈值和建议都在 App 端，可以调整。
- 安全相关的判断只走确定性规则，大模型只负责组织和解释。

## 文档

- `docs/MotionLoop 闭环方案：App 端分析与答复.md`
- `docs/MotionLoop BLE 协议 v1（App 修订版）.md`

## 说明

- App 中的界面、蓝牙连接和设备绑定不在本仓库。
- `Support/SharedTypes.swift` 是从 App 抽出的共用类型，去掉了界面颜色。
- MotionLoop 的三个特征 UUID 目前仍是占位值。
