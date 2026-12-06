# WUDAX：徒步膝关节外骨骼的疲劳检测与安全决策

> 话题：#DDC2026 #地瓜机器人
>
> 本仓库是 WUDAX 项目公开的**核心与可复现部分**：外骨骼蓝牙数据解码、疲劳规则引擎、端侧 Agent 编排，以及配套的 SwiftUI 界面。完整 iOS App 的其余部分（地图、HealthKit、端侧大模型资源等）不在本仓库。

<p align="center">
  <img src="docs/images/app/binding.jpg" alt="扫码绑定左右腿套装" width="19%" />
  <img src="docs/images/app/device.jpg" alt="外骨骼设备页：左右腿连接状态" width="19%" />
  <img src="docs/images/app/calibration.jpg" alt="穿戴零位标定" width="19%" />
  <img src="docs/images/app/motionloop.jpg" alt="助力开关与运动负荷" width="19%" />
  <img src="docs/images/app/torque.jpg" alt="实时力矩曲线" width="19%" />
</p>
<p align="center"><sub>从左到右：扫码绑定套装 · 左右腿连接 · 穿戴零位标定 · 助力开关与运动负荷（MotionLoop） · 实时力矩（50 Hz）<br/>截图来自 iOS 模拟器的设备演示模式（<code>-device-demo</code>），数据为模拟数据。</sub></p>

---

## 1. 项目介绍与应用场景

**问题。** 长距离徒步中，膝关节的离心负荷（下坡、下楼时肌肉一边用力一边被拉长）是疲劳和膝痛的主要来源，但徒步者往往在疼痛出现后才意识到。到那时，人可能已经越过了“不可逆点”，只能硬撑着走完剩下的长下坡。

**方案。** WUDAX 用一套左右腿膝关节外骨骼**实时测量**膝关节负荷，手机 App 把客观负荷、主观自评（疲劳、水量、补给）和路线信息合在一起，用**确定性规则**给出“继续 / 谨慎继续 / 建议降级 / 建议撤退”，并在关键节点（长下坡前、日落前、进度落后时）主动提醒。

**应用场景：**
- 长距离、大落差徒步，尤其是长下坡路段。
- 膝关节有旧伤或需要助力的徒步者。
- 无网络的山区：所有判断都在手机本地完成。

**比赛演示。** 下台阶时一步跨两级，膝关节受到的冲击明显更大。外骨骼测到大冲击后，App 立即在屏幕上提示“冲击过大”，使用者改为一级一级下台阶，页面上能看到每次落地的冲击降下来。见下文“下台阶大冲击闭环”。

## 2. 方案架构

```mermaid
flowchart LR
    subgraph EXO["外骨骼（左右腿各一块 X5 控制板）"]
        L["左腿 X5<br/>力矩 / 膝角 / 助力控制"]
        R["右腿 X5<br/>力矩 / 膝角 / 助力控制"]
    end
    subgraph APP["iPhone App"]
        BLE["BLE 连接层<br/>套装绑定 · 加密连接 · 自动重连"]
        ML["① MotionLoop 解码<br/>特征帧 1 Hz · 事件帧"]
        SYNC["② 对时 / 累计 / JSONL 记录"]
        RULE["③ 确定性规则引擎<br/>疲劳风险 · 受控行动"]
        AGENT["④ 端侧 Agent<br/>只能调用白名单工具"]
        UI["界面<br/>负荷面板 · 状态自评 · 撤退决策"]
    end
    L -- "BLE GATT" --> BLE
    R -- "BLE GATT" --> BLE
    BLE --> ML --> SYNC --> RULE
    SELF["主观自评<br/>疲劳 · 水量 · 补给"] --> RULE
    RULE --> AGENT --> UI
    RULE --> UI
    UI -- "助力开关 · 零位标定 · 地形标注" --> BLE
```

设计原则：
- **外骨骼只负责测量，不下结论。** 阈值和建议都在 App 端，可以随时调整，不用改固件。
- **安全相关的判断只走确定性规则。** 大模型只负责组织语言和解释，模型不可用时规则照常工作。
- **左右腿相互独立。** 每条腿一条加密 BLE 连接，一条腿断开不影响另一条；也支持只绑定一条腿。

### 本仓库的代码结构

| 目录 | 内容 |
|---|---|
| `Sources/WudaXFatigue/MotionLoop` | MotionLoop 协议解码（特征帧 40 字节、事件帧 24 字节、控制回包）、对时 `MotionLoopClockSync`、跨重启累计 `MotionLoopTotals`、JSONL 记录 `MotionLoopRecorder` |
| `Sources/WudaXFatigue/Rules` | 规则引擎：准备度、疲劳风险、受控行动 |
| `Sources/WudaXFatigue/Agent` | Agent 编排：白名单工具调用 |
| `Sources/WudaXFatigue/Models`、`RouteMatching` | 路线、行程状态、疲劳档案、GPX 匹配 |
| `Sources/WudaXFatigue/ImpactLoop` | 下台阶大冲击闭环：判定规则 `DescentImpactDetector`、回放数据读取、Foxglove 实时连接、会话 `DescentImpactSession` |
| `Sources/WudaXFatigue/Resources` | 回放用的楼梯实测数据 `descent_demo_right.csv` |
| `Sources/WudaXFatigue/UI` | SwiftUI 界面：运动负荷面板、状态自评卡片、撤退决策页、下台阶冲击页 `DescentImpactView`、设计系统 |
| `Tests/WudaXFatigueTests` | 单元测试 |
| `docs/` | MotionLoop BLE 协议（App 修订版）、闭环方案分析、AI native 开发记录 |

### 本仓库中的界面

这三个界面从 App 中抽出，改为传入数据、通过回调返回操作，可以单独编译和预览：

<p align="center">
  <img src="docs/images/ui/motionloop-panel.png" alt="运动负荷面板" width="30%" />
  <img src="docs/images/ui/checkin-card.png" alt="行中状态自评卡片" width="30%" />
  <img src="docs/images/ui/retreat-decision.png" alt="撤退决策页" width="30%" />
</p>
<p align="center"><sub>运动负荷面板 · 行中状态自评 · 撤退决策（由 <code>RenderScreenshotsTests</code> 渲染，示例数据）</sub></p>

### 下台阶大冲击闭环（比赛演示）

这是本次比赛演示的最小闭环：**测量 → 判定 → 提醒 → 调整 → 看到冲击变小**。

1. **测量**：外骨骼实时发出两个量（约 50 Hz）：小腿轴向冲击（小腿 IMU 加速度去掉重力后沿小腿轴的分量）和膝角。
2. **判定**（App 端，`DescentImpactDetector`，规则完全公开）：
   - 轴向冲击超过 15 m/s² 时开始一次候选，在 60 ms 内取峰值。
   - 落地前 150 ms 膝角 ≤ 15°（腿是直的，排除上台阶），落地后 400 ms 内最大屈膝 ≥ 19°（屈膝缓冲，排除平地步行），才算一次下台阶落地。
   - 冲击峰值 ≥ 45 m/s² **且** 最大屈膝 ≥ 35° 记为大冲击。两次落地至少间隔 1 s。
3. **提醒**：大冲击后屏幕显示红色“冲击过大”3 秒，iPhone 同时震动。演示时由人提示使用者改为一级一级下台阶。
4. **调整后对比**：以最后一次大冲击为界，统计前后的冲击峰值和落地后最大屈膝（中位数），在页面上画出每次落地的冲击和前后对比。

```mermaid
flowchart LR
    X5["右腿 X5<br/>Foxglove 话题 right_live"] -- "WebSocket<br/>knee_deg · axial_ms2" --> DET["DescentImpactDetector<br/>落地 · 大冲击"]
    CSV["包内回放<br/>楼梯实测 50 Hz"] --> DET
    DET --> UI["DescentImpactView<br/>冲击过大提示 · 每次落地 · 前后对比 · 实时曲线"]
```

两种数据来源：
- **回放**：`Sources/WudaXFatigue/Resources/descent_demo_right.csv`，右腿外骨骼在楼梯上的实测数据（50 Hz：时刻、膝角、轴向冲击），没有外骨骼也能完整演示。原始记录里先走了一级一步、再走了两级一步；为了演示“先大冲击、提醒后改正”，回放文件把两段按“先两级、后一级”的顺序拼接。文件里不含力矩，也不含外骨骼的控制参数。
- **实时**：连接外骨骼 X5 上的 Foxglove WebSocket 服务（`ws://<X5 地址>:8765`，子协议 `foxglove.websocket.v1`），订阅 `right_live` 话题，读取其中的 `t_ms`、`knee_deg`、`axial_ms2`（和可选的 `tau_nm`）。X5 端只负责发数据，判定在 App 里做。

<p align="center">
  <img src="docs/images/ui/descent-impact-alert.png" alt="大冲击提示" width="30%" />
  <img src="docs/images/ui/descent-impact.png" alt="调整前后对比" width="30%" />
</p>
<p align="center"><sub>回放到第 3 次两级下台阶：提示“冲击过大” · 回放结束：一级下台阶后冲击明显变小（由 <code>RenderScreenshotsTests</code> 渲染，楼梯实测数据）</sub></p>

回放数据上的结果（右腿，一名使用者）：

| | 两级一步（调整前） | 一级一步（调整后） |
|---|---|---|
| 检测到的落地 | 7 次 | 11 次 |
| 判为大冲击 | 6 次 | 0 次 |
| 冲击峰值中位数 | 69.0 m/s² | 25.4 m/s²（下降约 63%） |
| 落地后最大屈膝中位数 | 44.7° | 25.8° |

两级那段漏报 1 次（峰值 35.2 m/s²，低于 45 的阈值）。阈值只在这一名使用者、这一段楼梯上调过，换人或换楼梯需要重新确认。

## 3. 成员贡献

| 成员 | 分工 |
|---|---|
| 【待填写】 | 【待填写：如外骨骼机械与 X5 固件】 |
| 【待填写】 | 【待填写：如 iOS App 与蓝牙协议对接】 |
| 【待填写】 | 【待填写】 |

## 4. 已有基础与现场新增

**已有基础（参赛前完成）：**
- iOS App 主体：GPX 路线导入与分析、行前报告、行中提醒、行后复盘、疲劳档案、端侧小模型对话。
- 确定性规则引擎和 Agent 白名单编排。
- 外骨骼 BLE 协议 v1：力矩遥测（50 Hz）、设备状态、使用者 Profile 同步。

**本阶段新增：**【请按比赛现场的实际时间点调整这一段】
- BLE 协议 v1.1 对齐：穿戴零位标定（左右腿同时标定，带超时和查询恢复）、助力开关、控制权与配对管理、新增状态位和共用结果码。
- 左右腿一套的快速连接：广播识别、扫码 / 手动输入套装码绑定、开机自动重连、只绑一条腿和事后补绑。
- MotionLoop：协议评审与 App 修订版、特征帧 / 事件帧解码、对时、事件补发、地形标注、行程 JSONL 记录、运动负荷界面。
- 把疲劳检测相关代码抽成本仓库这个独立 Swift Package，并补齐测试和界面预览。
- 下台阶大冲击闭环：在楼梯实测数据上确定判定规则和阈值，App 端实现判定、提示、前后对比和实时曲线，支持回放实测数据或通过 Foxglove WebSocket 连接外骨骼。

## 5. 测试结果

| 项目 | 结果 | 说明 |
|---|---|---|
| 本仓库单元测试（`swift test`） | 26 个全部通过 | 协议解码、对时、累计、规则引擎、Agent 编排、界面状态文案、下台阶大冲击（另有 1 个截图生成测试默认跳过） |
| 下台阶大冲击测试（`DescentImpactTests`，10 个） | 10 个全部通过 | 合成数据（两级 / 一级 / 上台阶 / 平地）、包内回放（6 次大冲击全在两级那段）、Foxglove 消息解码。同一规则的 Python 版本在回放数据上的结果与上表一致 |
| 下台阶大冲击实机 | 【待填写】 | 右腿外骨骼 X5 已发布 `right_live` 话题；App 实时连接尚未在实机上验证 |
| 本仓库 iOS 编译 | 通过 | `xcodebuild` 目标 iOS Simulator |
| 完整 App 单元测试 | 57 个全部通过 | 在完整 App 工程中运行，包含 BLE 协议、套装绑定、MotionLoop |
| 模拟器演示 | 通过 | 绑定、零位标定、助力开关、运动负荷、实时力矩，见上方截图 |
| TestFlight | 已上传构建 | 含 v1.1 功能和单腿绑定 |
| 外骨骼实机联调 | 【待填写】 | 零位标定、助力开关、单腿绑定的实机结果；MotionLoop 的三个特征 UUID 仍是占位值，需等网关分配后联调 |

## 6. 复现说明

### 版本与依赖

| 项目 | 版本 |
|---|---|
| Swift tools | 5.9 及以上（已在 Swift 6.4.2 上测试） |
| Xcode | 已在 Xcode 27.2 上测试 |
| 最低系统 | iOS 17 / macOS 14（命令行测试用 macOS） |
| 第三方依赖 | 无，只用系统框架 Foundation、SwiftUI、Swift Charts、CoreBluetooth |

### 运行方法

```bash
git clone https://github.com/lin1304634714/WudaX-FatigueCore.git
cd WudaX-FatigueCore
swift test
```

看界面预览：用 Xcode 打开 `Package.swift`，打开 `Sources/WudaXFatigue/UI` 下任一视图文件，在画布中查看预览。

演示下台阶大冲击闭环：在 App 中放入 `DescentImpactScreen()`，点“回放楼梯实测数据”（默认 4 倍速，约 80 秒）；或者填入外骨骼地址（例如 X5 开热点时为 `ws://10.42.0.1:8765`）后点“连接外骨骼”。

重新生成 README 里的界面图片：

```bash
RENDER_SCREENSHOTS=1 swift test --filter RenderScreenshotsTests
```

### 硬件连接

- **外骨骼**：左右腿各一块 X5 控制板，各自广播、各自建立加密 BLE 连接。【待确认：X5 是否为地瓜 RDK X5，以及 RDK 在系统中承担的具体功能】
- **广播识别**：Manufacturer Data，公司号 `0xFFFF`（开发期），载荷含版本、腿侧、套装号、序列号。外骨骼上的二维码格式为 `summitstride://set?v=1&id=3A7F&l=B0F3&r=C21A`。
- **GATT 特征值**：
  - v1.1：力矩遥测、设备状态、使用者 Profile、零位标定、助力控制、配对控制。
  - MotionLoop：特征帧、事件帧、控制。
  - 字段定义见 `docs/MotionLoop BLE 协议 v1（App 修订版）.md`。
- **下台阶冲击演示**：手机和右腿 X5 在同一个 Wi-Fi（或手机连 X5 开的热点），App 连接 X5 的 Foxglove WebSocket 服务 `ws://<X5 地址>:8765`，订阅 `right_live`。iOS 上连接局域网地址需要在 App 的 Info.plist 里加 `NSLocalNetworkUsageDescription`；如果明文 `ws://` 被 App Transport Security 拦截，再设置 `NSAppTransportSecurity` → `NSAllowsLocalNetworking`。
- **手机**：iPhone（iOS 17 及以上），需要授权蓝牙和相机（扫码）。

## 7. AI native 开发记录

见 [docs/AI-native-开发记录.md](docs/AI-native-开发记录.md)：记录了用 AI 编程助手完成协议对齐、套装连接、MotionLoop 和本仓库拆分的过程，人工检查和修改了哪些地方，以及模拟器 / TestFlight / 实机的验证结果。
