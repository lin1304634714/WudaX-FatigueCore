<div align="center">

# WUDAX

**徒步膝关节外骨骼的疲劳检测与安全决策**

MotionLoop 在地瓜 RDK X5 上实时感知膝关节负荷，在膝盖受伤之前提醒你

[![Swift](https://img.shields.io/badge/Swift-5.9+-F05138?logo=swift&logoColor=white)](https://www.swift.org)
[![Platform](https://img.shields.io/badge/iOS_17_%7C_macOS_14-000000?logo=apple&logoColor=white)](#6-复现说明)
[![Tests](https://img.shields.io/badge/tests-26_passed-4C8163)](#5-测试结果)
[![Dependencies](https://img.shields.io/badge/third--party_deps-0-4C8163)](#版本与依赖)
[![Hardware](https://img.shields.io/badge/RDK_X5-MotionLoop-C24A3E)](#2-方案架构)

`#DDC2026` `#地瓜机器人`

[演示视频](#-演示视频) · [MotionLoop 原理](#motionloop-原理) · [闭环演示](#下台阶大冲击闭环) · [架构](#2-方案架构) · [快速开始](#6-复现说明) · [AI native 开发记录](docs/AI-native-开发记录.md)

<br/>

<img src="docs/images/hardware/exoskeleton-right-leg.jpg" alt="穿戴中的右腿膝关节外骨骼" height="420" />
&nbsp;&nbsp;
<img src="docs/images/ui/descent-impact-alert.png" alt="下台阶大冲击提示" height="420" />
&nbsp;&nbsp;
<img src="docs/images/ui/descent-impact.png" alt="调整前后冲击对比" height="420" />

<sub>右腿外骨骼实物 · RDK X5 上的 MotionLoop 识别出落地大冲击 → 提示“冲击过大” → 使用者调整落地方式后，冲击回到小冲击范围（楼梯实测数据，App 显示界面）</sub>

</div>

<br/>

| 🎯 大冲击识别 | 📉 调整后冲击 | 🧪 单元测试 | 📦 第三方依赖 |
|:---:|:---:|:---:|:---:|
| **6** 次大冲击全部提示<br/><sub>小冲击落地 0 次误报</sub> | **−63%**<br/><sub>冲击峰值中位数 69.0 → 25.4 m/s²</sub> | **26** 个全部通过<br/><sub>含 10 个闭环测试</sub> | **0**<br/><sub>只用 Apple 系统框架</sub> |

> [!NOTE]
> 本仓库公开的是 MotionLoop 的**数据协议、判定规则和可视化**：App 端的协议解码、与板端同一规则的参考实现、下台阶冲击显示页、疲劳规则引擎、端侧 Agent 编排和配套 SwiftUI 界面。MotionLoop 在 RDK X5 上的实现，以及控制和助力算法属于商业机密，不在本仓库；完整 iOS App 的其余部分（地图、HealthKit、端侧大模型资源等）也不在本仓库。

## 📺 演示视频

小红书：【待填写链接】

## 目录

1. [项目介绍与应用场景](#1-项目介绍与应用场景)
2. [方案架构](#2-方案架构)（含 [硬件实物](#硬件实物)、[MotionLoop 原理](#motionloop-原理)、[下台阶大冲击闭环](#下台阶大冲击闭环)）
3. [成员贡献](#3-成员贡献)
4. [已有基础与现场新增](#4-已有基础与现场新增)
5. [测试结果](#5-测试结果)
6. [复现说明](#6-复现说明)
7. [AI native 开发记录](#7-ai-native-开发记录)

---

## 1. 项目介绍与应用场景

**问题。** 长距离徒步中，膝关节的离心负荷（下坡、下楼时肌肉一边用力一边被拉长）是疲劳和膝痛的主要来源，但徒步者往往在疼痛出现后才意识到。到那时，人可能已经越过了“不可逆点”，只能硬撑着走完剩下的长下坡。

**方案。** WUDAX 是一套左右腿膝关节助力外骨骼，核心是运行在每条腿地瓜 RDK X5 上的 **MotionLoop**：在板端实时计算膝关节负荷指标、识别离心事件和下台阶大冲击，并给出提醒，不依赖手机和网络。手机 App 和 Foxglove 负责把这些结果可视化；App 还会把客观负荷、主观自评（疲劳、水量、补给）和路线信息合在一起，用**确定性规则**给出“继续 / 谨慎继续 / 建议降级 / 建议撤退”。

| 🥾 长下坡徒步 | 🦵 膝关节旧伤 | 🏔️ 无网络山区 |
|---|---|---|
| 长距离、大落差路线，尤其是长下坡路段 | 膝关节有旧伤或需要助力的徒步者 | 感知和判定在 RDK X5 上完成，行程建议在手机本地完成，都不依赖网络 |

**比赛演示：下台阶大冲击闭环。** 同样是下台阶，落地有轻有重：**小冲击**时小腿受到的冲击小、膝关节缓冲浅；**大冲击**时落地重、膝关节被迫深屈缓冲，负荷集中在一瞬间，是膝关节最容易受伤的时刻。RDK X5 上的 MotionLoop 在每次落地时区分大冲击和小冲击，测到大冲击后立即提示“冲击过大”（显示在 Foxglove 面板和 App 上）；使用者调整落地方式后，曲线上能看到每次落地的冲击回到小冲击范围。

## 2. 方案架构

```mermaid
flowchart LR
    subgraph EXO["外骨骼（左右腿各一套）"]
        STM["自研 STM32 载板<br/>关节电机驱动 · 大腿 IMU · 小腿 IMU · 编码器"]
        X5["地瓜 RDK X5 · MotionLoop<br/>负荷指标 · 离心事件 · 下台阶冲击判定<br/>助力控制 · 力矩估计 · BLE 网关"]
        STM <--> X5
    end
    FOX["Foxglove 桌面端<br/>实时曲线 · 冲击提示"]
    subgraph APP["iPhone App（可视化与行程决策）"]
        BLE["BLE 连接层<br/>套装绑定 · 加密连接 · 自动重连"]
        ML["MotionLoop 解码<br/>特征帧 1 Hz · 事件帧"]
        IMPACT["下台阶冲击显示<br/>提示 · 每次落地 · 前后对比"]
        RULE["确定性规则引擎<br/>疲劳风险 · 受控行动"]
        AGENT["端侧 Agent<br/>只能调用白名单工具"]
        UI["界面<br/>冲击提示 · 负荷面板 · 状态自评 · 撤退决策"]
    end
    X5 -- "BLE GATT（加密）" --> BLE
    X5 -- "Wi-Fi WebSocket" --> FOX
    X5 -- "Wi-Fi WebSocket<br/>膝角 · 小腿冲击 50 Hz" --> IMPACT
    BLE --> ML --> RULE
    SELF["主观自评<br/>疲劳 · 水量 · 补给"] --> RULE
    RULE --> AGENT --> UI
    RULE --> UI
    IMPACT --> UI
    UI -- "助力开关 · 零位标定 · 地形标注" --> BLE
```

- **自研 STM32 载板**：驱动关节电机，采集大腿 IMU、小腿 IMU 和关节编码器，把数据交给 RDK X5
- **地瓜 RDK X5**：外骨骼主控，**MotionLoop 运行在这里**：实时计算运动负荷指标和离心事件，判定下台阶大冲击；同时运行助力控制和膝关节力矩估计。结果通过 BLE 发给手机，并通过 Wi-Fi 上的 Foxglove WebSocket 服务实时发布。这部分实现不公开
- **iPhone App**：可视化和记录 MotionLoop 的结果；结合主观自评和路线做行程级的疲劳决策（本仓库）
- **Foxglove**（可视化）：电脑上的可视化工具，通过 Wi-Fi 连接 RDK X5，实时显示曲线和“冲击过大”提示，用于调试和现场演示

> [!NOTE]
> **为什么调试时用 Foxglove。** 调试阶段 BLE 连接还不够稳定，50 Hz 的实时曲线容易断流。为了不让调试和演示受影响，我们在 RDK X5 上通过 Wi-Fi 运行 Foxglove WebSocket 服务，用 Foxglove 桌面端看实时数据。BLE 仍是产品的正式通信方式，负责套装绑定、零位标定、助力开关和 MotionLoop。

**设计原则**

- 🧠 **感知和判定在端侧完成。** MotionLoop 在 RDK X5 上实时计算和判定，不依赖手机和网络；App 和 Foxglove 只负责显示和记录。判定结果只用于提醒，不会改动助力控制。
- 🛡️ **安全相关的判断只走确定性规则。** 大模型只负责组织语言和解释，模型不可用时规则照常工作。
- 🦿 **左右腿相互独立。** 每条腿一条加密 BLE 连接，一条腿断开不影响另一条；也支持只绑定一条腿。

### 硬件实物

<p align="center">
  <img src="docs/images/hardware/exoskeleton-right-leg.jpg" alt="穿戴中的右腿膝关节外骨骼" width="30%" />
  <img src="docs/images/hardware/carrier-board-rdk-x5.jpg" alt="自研载板与地瓜 RDK X5 Module" width="30%" />
  <img src="docs/images/hardware/carrier-board-stm32.jpg" alt="自研 STM32 载板背面" width="30%" />
</p>
<p align="center"><sub>穿戴中的右腿外骨骼 · 自研载板 + 地瓜 RDK X5 Module · 自研 STM32 载板（背面）</sub></p>

<sub>照片中只装了右腿。左腿是同样的一套硬件（载板 + RDK X5 + 关节电机）。</sub>

### MotionLoop 原理

MotionLoop 的出发点是：**膝关节疲劳主要来自离心负荷**，而离心负荷要靠关节力矩和角速度一起才能看出来。外骨骼上没有力传感器，所以我们让 RDK X5 上的神经网络根据大腿 IMU、小腿 IMU 和关节编码器实时估计膝关节伸膝力矩 τ̂，MotionLoop 的全部负荷指标都围绕这个网络输出来设计。

**传感器**（每条腿）

| 传感器 | 用途 |
|---|---|
| 大腿 IMU（六轴） | 网络输入；大腿姿态（坐姿识别、穿戴零位标定时检查大腿是否竖直） |
| 小腿 IMU（六轴） | 网络输入；去掉重力后得到小腿轴向冲击，用于下台阶判定 |
| 关节电机编码器 | 网络输入；膝角和膝角速度 ω，用于功率分解、逐步趋势和下台阶判定 |

```mermaid
flowchart LR
    IMU["大腿 IMU · 小腿 IMU<br/>（六轴，STM32 载板）"] --> NN["神经网络<br/>膝关节伸膝力矩 τ̂"]
    KNEE["关节编码器<br/>膝角 · 膝角速度 ω"] --> SYNC
    KNEE --> NN
    NN --> SYNC["时间对齐 · 同一低通滤波<br/>质量检查"]
    SYNC --> POW["功率分解 P = τ̂ · ω<br/>离心（制动） / 向心"]
    POW --> WIN["窗口指标（20 s，每秒 1 帧）<br/>伸膝 RMS · 峰值 · 制动功率"]
    POW --> EVT["离心负荷事件<br/>每次“重踩”的峰值和能量"]
    POW --> TOT["累计量<br/>制动能量 · 向心能量 · 伸膝冲量"]
    SYNC --> STR["逐步趋势<br/>相对基线的变化"]
    SHANK["小腿 IMU 轴向冲击"] --> DESC["下台阶大冲击判定"]
    KNEE --> DESC
```

**1. 网络输出是“机械需求代理”。** τ̂ 是网络对伸膝力矩的估计，伸膝为正。它反映的是这个动作对膝关节提出了多大的机械需求，适合看趋势和相对变化，不当作精确的关节力矩，所以 MotionLoop 只输出趋势指标，不用 τ̂ 的绝对值去控制任何东西。

**2. 功率分解：把“用力”分成离心和向心。** 同样大小的力矩，膝关节在弯曲时承受和在伸直时发力，对肌肉的意义完全不同。MotionLoop 把 τ̂ 和膝角速度 ω（屈膝为正）相乘：

| τ̂ | ω | 含义 |
|:------:|:------:|------|
| > 0 | > 0 | **离心（制动）**：伸膝肌一边用力一边被拉长，例如下坡、下台阶时的缓冲。这是膝关节疲劳的主要来源 |
| > 0 | < 0 | **向心**：伸膝肌主动把腿伸直，例如上坡、起身 |

**3. 三个时间尺度的负荷。**
- **秒级窗口**：每秒输出最近 20 s 的伸膝 RMS、95 分位、峰值，以及平均制动功率和向心功率，反映“现在有多累”。
- **单次事件**：滤波后的 τ̂ 超过 10 N·m 开始、低于 5 N·m 持续 50 ms 结束，算一次离心负荷事件，记录峰值、持续时间、制动和向心能量。一次“重踩”就是一个事件。
- **整段行程**：开机以来的累计制动能量、向心能量和伸膝冲量，反映“今天一共承受了多少”。手机断开期间也不会丢，重连后从累计量接着算。

**4. 保证数字可信。** τ̂ 和 ω 先按时间对齐，再经过同一个低通滤波器，两路延迟相同，乘出来的功率才不会错位。传感器异常、推理中断的样本不计入；一个窗口里有效样本不到 90% 时，这一帧标记为无效，App 显示“数据不足”。

**5. 疲劳看相对变化。** 每一步记录步长时间、摆动屈膝角、活动范围、屈膝角速度和 τ̂ 峰值。先用开始一段的稳定步建立个人基线，之后只拿步速相近的步和基线比较，输出相对变化。不设绝对阈值，因为不同人、不同路况的绝对值差别很大。

**6. 下台阶为什么还要看冲击。** 楼梯实测里，网络输出能区分大冲击和小冲击落地，但两组有重叠；落地瞬间的小腿冲击和落地后的屈膝更直接、更及时。所以“冲击过大”提示用小腿轴向冲击加膝角来判定，τ̂ 继续用来累计负荷。右腿楼梯实测（中位数；实测时用一步一级产生小冲击落地、一步两级产生大冲击落地）：

| 指标 | 小冲击落地 | 大冲击落地 | 两组是否重叠 |
|---|:---:|:---:|:---:|
| 小腿轴向冲击峰值 | 27.3 m/s² | 62.0 m/s² | 少量重叠 |
| 落地后最大屈膝 | 24.3° | 44.9° | 不重叠 |
| 网络输出 τ̂ 峰值 | 49 N·m | 72 N·m | 少量重叠 |
| 伸膝 RMS | 15 N·m | 25 N·m | 少量重叠 |
| 向心能量 | 10 J | 24 J | 不重叠 |
| 制动能量 | 36 J | 45 J | 少量重叠 |

### 下台阶大冲击闭环

运行在 RDK X5 上的最小闭环：

<div align="center">

**测量** → **判定** → **提醒** → **调整** → **看到冲击变小**

</div>

1. **测量**：RDK X5 读取 STM32 载板送来的大腿、小腿 IMU 和关节编码器：小腿 IMU（200 Hz）去掉重力后得到**小腿轴向冲击**，编码器给出**膝角**；两路 IMU 和编码器同时输入网络估计 τ̂
2. **判定**：RDK X5 上的 MotionLoop 实时判定（规则见下表，完全公开）
3. **提醒**：大冲击后显示红色“冲击过大”：Foxglove 面板（调试和现场演示），或 App（3 秒，iPhone 同时震动）
4. **调整**：使用者看到提示后放轻落地（演示中改为一步一级）
5. **对比**：以最后一次大冲击为界，统计前后的冲击峰值和落地后最大屈膝（中位数），画出每次落地的冲击和前后对比

**判定规则**（本仓库的 `DescentImpactDetector` 是同一规则的 Swift 参考实现，用于回放复现和 App 显示）

| 判断 | 条件 | 目的 |
|---|---|---|
| 候选 | 轴向冲击 > 15 m/s²，在 60 ms 内取峰值 | 找到落地瞬间 |
| 下台阶 | 落地前 150 ms 膝角 ≤ 15° | 落地前腿是直的，排除上台阶 |
| | 落地后 400 ms 内最大屈膝 ≥ 19° | 落地后屈膝缓冲，排除平地步行 |
| 大冲击 | 冲击峰值 ≥ 45 m/s² **且** 最大屈膝 ≥ 35° | 落地重、缓冲深，即大冲击 |
| 去重 | 两次落地至少间隔 1 s | 一次落地只算一次 |

```mermaid
flowchart LR
    subgraph X5["右腿 RDK X5 · MotionLoop"]
        IMU["小腿 IMU 200 Hz<br/>编码器膝角"] --> DETX["下台阶冲击判定"]
    end
    DETX -- "right_alert · right_descent · right_live" --> FOX["Foxglove 桌面端<br/>冲击过大指示灯 · 每次落地 · 实时曲线"]
    DETX -- "right_live<br/>knee_deg · axial_ms2" --> APPV["App DescentImpactView<br/>提示 · 每次落地 · 前后对比"]
    CSV["楼梯实测回放 50 Hz"] --> APPV
```

**显示方式**

- **Foxglove（调试和现场演示）**：Foxglove 桌面端连接 RDK X5 上的 Foxglove WebSocket 服务（`ws://<X5 地址>:8765`），直接显示 MotionLoop 的判定结果（话题 `right_alert`、`right_descent`）和实时曲线（`right_live`：冲击、膝角、力矩）。
- **App（实时）**：订阅同一服务的 `right_live` 话题（子协议 `foxglove.websocket.v1`），读取 `t_ms`、`knee_deg`、`axial_ms2`，用同一规则的参考实现在手机上显示每次落地和前后对比。
- **App（回放）**：[`descent_demo_right.csv`](Sources/WudaXFatigue/Resources/descent_demo_right.csv)，右腿外骨骼在楼梯上的实测数据（50 Hz：时刻、膝角、轴向冲击）。实测时分别录了大冲击落地（一步两级）和小冲击落地（一步一级）两段；为了演示“先大冲击、提醒后改正”，回放文件把两段按“先大冲击、后小冲击”的顺序拼接。文件里不含力矩，也不含外骨骼的控制参数。

> [!TIP]
> 没有外骨骼也能完整复现：`swift test --filter DescentImpactTests` 会用回放数据跑一遍判定，得到下表的结果。

**回放数据上的结果**（右腿，一名使用者）

| | 调整前（大冲击段） | 调整后（小冲击段） |
|---|:---:|:---:|
| 检测到的落地 | 7 次 | 11 次 |
| 判为大冲击 | 🔴 6 次 | 🟢 0 次 |
| 冲击峰值中位数 | 69.0 m/s² | **25.4 m/s²**（−63%） |
| 落地后最大屈膝中位数 | 44.7° | 25.8° |

<!-- 调试截图（Foxglove 面板）补到这里：docs/images/debug/ -->

> [!IMPORTANT]
> 调整前那段有 1 次落地没有提示（峰值 35.2 m/s²，低于 45 的阈值）。阈值是在这一名使用者、这一段楼梯上确定的，换人或换楼梯需要重新确认。

### 本仓库的代码结构

| 目录 | 内容 |
|---|---|
| [`ImpactLoop`](Sources/WudaXFatigue/ImpactLoop) | 下台阶大冲击：与 RDK X5 端同一规则的 Swift 参考实现 `DescentImpactDetector`、回放数据读取、Foxglove 实时连接、会话 `DescentImpactSession` |
| [`Resources`](Sources/WudaXFatigue/Resources) | 回放用的楼梯实测数据 `descent_demo_right.csv` |
| [`MotionLoop`](Sources/WudaXFatigue/MotionLoop) | MotionLoop 的 App 端：协议解码（特征帧 40 字节、事件帧 24 字节、控制回包）、对时 `MotionLoopClockSync`、跨重启累计 `MotionLoopTotals`、JSONL 记录 `MotionLoopRecorder` |
| [`Rules`](Sources/WudaXFatigue/Rules) | 规则引擎：准备度、疲劳风险、受控行动 |
| [`Agent`](Sources/WudaXFatigue/Agent) | Agent 编排：白名单工具调用 |
| [`Models`](Sources/WudaXFatigue/Models) | 路线、行程状态、疲劳档案 |
| [`RouteMatching`](Sources/WudaXFatigue/RouteMatching) | GPX 路线匹配 |
| [`UI`](Sources/WudaXFatigue/UI) | SwiftUI 界面：下台阶冲击页 `DescentImpactView`、运动负荷面板、状态自评卡片、撤退决策页、设计系统 |
| [`Tests`](Tests/WudaXFatigueTests) | 单元测试 |
| [`docs`](docs) | MotionLoop BLE 协议（App 修订版）、闭环方案分析、AI native 开发记录 |

<sub>`Sources/WudaXFatigue/` 下的目录省略了前缀。</sub>

### App 界面

**完整 App**（iOS 模拟器设备演示模式，模拟数据）

<p align="center">
  <img src="docs/images/app/binding.jpg" alt="扫码绑定左右腿套装" width="19%" />
  <img src="docs/images/app/device.jpg" alt="外骨骼设备页：左右腿连接状态" width="19%" />
  <img src="docs/images/app/calibration.jpg" alt="穿戴零位标定" width="19%" />
  <img src="docs/images/app/motionloop.jpg" alt="助力开关与运动负荷" width="19%" />
  <img src="docs/images/app/torque.jpg" alt="实时力矩曲线" width="19%" />
</p>
<p align="center"><sub>扫码绑定套装 · 左右腿连接 · 穿戴零位标定 · 助力开关与运动负荷（MotionLoop） · 实时力矩（50 Hz）</sub></p>

**本仓库中的界面**（从 App 中抽出，改为传入数据、通过回调返回操作，可以单独编译和预览）

<p align="center">
  <img src="docs/images/ui/motionloop-panel.png" alt="运动负荷面板" width="30%" />
  <img src="docs/images/ui/checkin-card.png" alt="行中状态自评卡片" width="30%" />
  <img src="docs/images/ui/retreat-decision.png" alt="撤退决策页" width="30%" />
</p>
<p align="center"><sub>运动负荷面板 · 行中状态自评 · 撤退决策（由 <code>RenderScreenshotsTests</code> 渲染，示例数据）</sub></p>

## 3. 成员贡献

| 成员 | 分工 |
|---|---|
| 毛榉 | 产品定义与需求识别 |
| 林宇 | 硬件和软件的集成与开发 |
| 李其轩 | 算法设计与开发 |
| 钟民昊 | 视频剪辑 |

## 4. 已有基础与现场新增

<table>
<tr>
<th width="50%">已有基础（参赛前完成）</th>
<th width="50%">本阶段新增</th>
</tr>
<tr>
<td valign="top">

- 外骨骼硬件：膝关节助力机构、自研 STM32 载板、RDK X5 主控，以及助力控制
- iOS App 主体：GPX 路线导入与分析、行前报告、行中提醒、行后复盘、疲劳档案、端侧小模型对话
- 确定性规则引擎和 Agent 白名单编排
- 外骨骼 BLE 协议 v1：力矩遥测（50 Hz）、设备状态、使用者 Profile 同步

</td>
<td valign="top">

- ⭐ **RDK X5 上的 MotionLoop**：在板端实时计算运动负荷指标和离心事件，并新增下台阶大冲击判定（采集楼梯实测数据，比较多种指标后选出“小腿轴向冲击峰值 + 落地后最大屈膝”）；结果通过 BLE 和 Foxglove 输出
- 可视化：Foxglove 调试面板；App 端下台阶冲击页（提示、每次落地、前后对比、实时曲线，支持回放实测数据）
- BLE 协议 v1.1 对齐：穿戴零位标定（左右腿同时标定，带超时和查询恢复）、助力开关、控制权与配对管理、新增状态位和共用结果码
- 左右腿一套的快速连接：广播识别、扫码 / 手动输入套装码绑定、开机自动重连、只绑一条腿和事后补绑
- MotionLoop 协议：评审与 App 修订版；App 端特征帧 / 事件帧解码、对时、事件补发、地形标注、行程 JSONL 记录、运动负荷界面
- 把疲劳检测相关代码抽成本仓库这个独立 Swift Package，并补齐测试和界面预览

</td>
</tr>
</table>

## 5. 测试结果

- ✅ **单元测试**：26 个通过。`swift test`：协议解码、对时、累计、规则引擎、Agent 编排、界面状态文案、下台阶大冲击（另有 1 个截图生成测试默认跳过）
- ✅ **闭环测试**：10 个通过。`DescentImpactTests`：合成数据（大冲击 / 小冲击 / 上台阶 / 平地）、包内回放（6 次大冲击提示全在调整前那段，调整后 0 次）、Foxglove 消息解码
- ✅ **楼梯实测**：已完成。右腿外骨骼实机：分别采集大冲击和小冲击下台阶落地，结果见第 2 节
- ✅ **板端判定**：已部署。右腿 X5 上的 MotionLoop 实时判定，向 Foxglove 发布 `right_live`、`right_alert`、`right_descent` 话题
- ✅ **Foxglove**：调试中使用。电脑通过 Wi-Fi 连接右腿 X5，实时查看冲击提示和曲线；BLE 不稳定时以此代替
- ✅ **MotionLoop**：已部署。左腿 X5 上运行；在板上验证了特征值读取、对时、事件补发、地形标注
- ✅ **iOS 编译**：通过。本仓库，`xcodebuild` 目标 iOS Simulator
- ✅ **完整 App**：57 个通过。在完整 App 工程中运行，包含 BLE 协议、套装绑定、MotionLoop
- ✅ **模拟器**：通过。绑定、零位标定、助力开关、运动负荷、实时力矩，见第 2 节截图
- ✅ **TestFlight**：已上传。含 v1.1 功能和单腿绑定

## 6. 复现说明

### 版本与依赖

| 项目 | 版本 |
|---|---|
| Swift tools | 5.9 及以上（已在 Swift 6.4.2 上测试） |
| Xcode | 已在 Xcode 27.2 上测试 |
| 最低系统 | iOS 17 / macOS 14（命令行测试用 macOS） |
| 依赖 | 无，只用系统框架 Foundation、SwiftUI、Swift Charts、CoreBluetooth |

### 运行方法

```bash
git clone https://github.com/lin1304634714/WudaX-FatigueCore.git
cd WudaX-FatigueCore
swift test                                   # 全部测试
swift test --filter DescentImpactTests       # 只跑下台阶冲击闭环，复现第 2 节的结果表
```

**看界面**：用 Xcode 打开 `Package.swift`，打开 `Sources/WudaXFatigue/UI/DescentImpactView.swift`（或该目录下其他视图），在画布中查看预览。

**在 App 中使用下台阶冲击页**：放入 `DescentImpactScreen()`。

- 没有外骨骼：点“回放楼梯实测数据”（默认 4 倍速，约 80 秒）。
- 有外骨骼：填入 X5 地址（例如 X5 开热点时为 `ws://10.42.0.1:8765`）后点“连接外骨骼”。

**重新生成 README 里的界面图片**：

```bash
RENDER_SCREENSHOTS=1 swift test --filter RenderScreenshotsTests
```

### 硬件连接

<details>
<summary>展开：外骨骼、BLE 和实时连接的细节</summary>

<br/>

- **外骨骼**：左右腿各一套“地瓜 RDK X5 + 自研 STM32 载板 + 关节电机”，各自广播、各自建立加密 BLE 连接。
- **广播识别**：Manufacturer Data，公司号 `0xFFFF`（开发期），载荷含版本、腿侧、套装号、序列号。外骨骼上的二维码格式为 `summitstride://set?v=1&id=3A7F&l=B0F3&r=C21A`。
- **GATT 特征值**：
  - v1.1：力矩遥测、设备状态、使用者 Profile、零位标定、助力控制、配对控制。
  - MotionLoop：特征帧、事件帧、控制。
  - 字段和 UUID 见 [`docs/MotionLoop BLE 协议 v1（App 修订版）.md`](docs/MotionLoop%20BLE%20协议%20v1（App%20修订版）.md)。
- **下台阶冲击实时连接**：手机和右腿 X5 在同一个 Wi-Fi（或手机连 X5 开的热点），App 连接 X5 的 Foxglove WebSocket 服务 `ws://<X5 地址>:8765`，订阅 `right_live`。iOS 上连接局域网地址需要在 App 的 Info.plist 里加 `NSLocalNetworkUsageDescription`；如果明文 `ws://` 被 App Transport Security 拦截，再设置 `NSAppTransportSecurity` → `NSAllowsLocalNetworking`。
- **Foxglove 调试**：电脑和右腿 X5 在同一个 Wi-Fi，打开 Foxglove 桌面端 → Open connection → Foxglove WebSocket → `ws://<X5 地址>:8765`，订阅 `right_live`、`right_alert`、`right_descent`。
- **手机**：iPhone（iOS 17 及以上），需要授权蓝牙和相机（扫码）。

</details>

## 7. AI native 开发记录

见 [docs/AI-native-开发记录.md](docs/AI-native-开发记录.md)：记录了用 AI 编程助手完成下台阶冲击闭环、协议对齐、套装连接、MotionLoop 和本仓库拆分的过程，人工检查和修改了哪些地方，以及模拟器 / TestFlight / 实机的验证结果。

---

<div align="center">

### 📋 提交材料对照

| 要求 | 位置 |
|---|---|
| 实物演示 | [硬件实物](#硬件实物) · [下台阶大冲击闭环](#下台阶大冲击闭环) |
| 3 分钟演示视频 | [演示视频](#-演示视频) |
| 项目说明 | 本 README 第 1–5 节 |
| 公开仓库与复现说明 | [复现说明](#6-复现说明) |
| AI native 开发记录 | [docs/AI-native-开发记录.md](docs/AI-native-开发记录.md) |

</div>
