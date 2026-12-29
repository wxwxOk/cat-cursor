<div align="center">

# Cat Cursor for macOS

**纯 Swift 零依赖打造的 macOS 原生桌面猫咪光标伴侣**

*Native macOS desktop companion & real-time 3D procedural cat cursor — written in pure Swift with zero third-party dependencies.*

<p>
  <a href="README.md">English</a>
  &nbsp;&middot;&nbsp;
  <a href="README_CN.md"><strong>简体中文</strong></a>
</p>

<p>
  <a href="https://github.com/wxwxOk/cat-cursor/releases/latest">
    <img src="https://img.shields.io/github/v/release/wxwxOk/cat-cursor?style=flat-square&color=E9B53A&label=Release" alt="最新版本" />
  </a>
  <img src="https://img.shields.io/badge/macOS-14%2B%20(Universal)-050505?style=flat-square&logo=apple&logoColor=E9B53A" alt="macOS 14+ 通用版" />
  <img src="https://img.shields.io/badge/Swift-6.0-050505?style=flat-square&logo=swift&logoColor=E9B53A" alt="Swift 6" />
  <img src="https://img.shields.io/badge/第三方依赖-0-050505?style=flat-square" alt="零依赖" />
  <img src="https://img.shields.io/badge/程序化动画-20%20段-050505?style=flat-square" alt="20 段动画" />
  <img src="https://img.shields.io/badge/License-MIT-050505?style=flat-square" alt="MIT License" />
</p>

<br />

<img src="docs/media/hero-demo.gif" alt="Cat Cursor for macOS 桌面交互实机演示" width="880" />

<br />

<p>
  <a href="https://github.com/wxwxOk/cat-cursor/releases/latest">
    <img src="https://img.shields.io/badge/DOWNLOAD-macOS%20通用安装包%20(.dmg%20%2F%20.zip)-E9B53A?style=for-the-badge&logo=apple&logoColor=050505" alt="下载 Cat Cursor macOS 安装包" />
  </a>
</p>

</div>

---

## 核心特性

- **实时 3D 解析 IK 骨架与 SDF 贴纸渲染**：并非静态贴图帧，而是每帧由 3D 关节骨架、四肢 2-Bone IK、12 节柔性尾巴与 9 部件有向距离场（SDF）融球实时求值，经 Marching Squares 提取矢量轮廓，呈现 Retina 级高清白色贴纸描边。
- **20 段程序化猫咪动画**：完整涵盖 `Idle`、`Walk`、`Run`、`Jump`、`Sit`、`Loading`、`Lie down`、`揣手手`、`Sleep`、`Wake up`、`Left paw`、`Right paw`、`Both paws`、`Drag`、`Spin and fall`、`Purr and turn`、`Stretch`、`Meow`、`Roll` 与 `老吴状态`。
- **细腻的桌面物理交互引擎**：跨多屏 / Spaces / 全屏应用流畅追逐（含 Walk/Run 滞回切换与转弯侧倾）、远距离点击疾跑扑拍、逗猫棒式定身转头追踪 + 突袭猛扑、三段式滚轮 3D 翻滚惯性、系统音量联动 `MEOW!`、静止自动绕行回归经典 `-45°` 栖息位，以及带防误触死区的闲置入睡循环。
- **5 套毛色与 15 个音效**：内置 `Black`、`Orange`、`Tuxedo`、`Snow`、`Tabby` 五款毛色。普通喵叫随毛色改变音高，老吴叫保留原速以配合口型。
- **原生菜单栏控制 & 机制检视器**：常驻 macOS 菜单栏（全局快捷键 `⌘⌥P` 随时暂停/恢复），并内置三标签 **Mechanism & Sprites** 窗口，集成了物理毛线球沙盒、20 段精灵表浏览器与 360° 骨骼可视化转盘。

---

## 实时桌面互动反馈

<div align="center">
  <img src="docs/media/interactions.gif" alt="桌面互动合集：拍爪点击、蹭猫呼噜与转晕倒地、滚轮翻滚与音量喵叫、闲置打盹与伸懒腰" width="840" />
</div>

<br />

| 输入 / 系统事件 | 猫咪实时行为 | 视觉特效与音效 |
| :--- | :--- | :--- |
| **移动指针** | 弹性速度跟随，在 `Walk` 与 `Run` 间平滑切换并带转弯侧倾；停下后自动绕行至右上经典 `-45°` 视角坐定 | 动态地面投影 · 360° 最短路径顺滑转向 |
| **左键单击 / 中键点击** | 左爪拍击或双爪拍击。距离较远时先冲刺到位。 | 爪击冲击线 · `pat` / `pats` |
| **左键双击 / 右键点击** | 触发「老吴状态」，猫咪缩颈压耳、侧身弓背炸毛，短促出爪后退回戒备姿势。约 2.9 秒后恢复。角落模式需点猫咪附近。在「互动」里关闭「老吴状态」可恢复右键拍爪。 | 一声拖长的原声猫叫，配手绘「老吴～」气泡。声音由「喵叫」开关控制。 |
| **按住左键拖拽** | 抓住指针进入随拖拽速度变化的连续 `Drag` 动作 | 状态边沿触发 `rub` / `drop` 音效 |
| **滚轮 / 触控板滚动** | 蜷缩成 3D 毛球进入三段式物理翻滚（滚动 -> 惯性回正 -> 舒展弹跳） | 无缝循环 `roll` 音效 |
| **轻揉 / 左右逗猫 / 剧烈晃动** | 小幅轻揉触发 `Purr and turn`；宽幅左右摆动触发原地转头追踪并在停下时爆发猛扑；高速剧烈晃动触发 `Spin and fall` | 上升金色爱心 + 呼噜波纹 / 3D 环绕晕眩星星 · `purr` / `fall` |
| **调节 macOS 系统音量** | 通过 `CoreAudio` 实时监听键盘音量键、控制中心或静音切换，立即转向并张嘴 `Meow` | 手绘颤动线 `MEOW!` 气泡 · 防重复轮播 `meow1–4` / `mew1–2` |
| **指针静置闲置** | 自然过渡 `Sit` -> 半眯眼打瞌睡 -> `趴下` -> `揣手手`（依次收起前爪、眯眼、低头） -> `睡觉`；入睡后自动忽略 `< 8.5 pt` 桌面微震，轻动指针则触发伸懒腰 `Wake up` | 漂浮 `Zzz` · 渐入渐出 `sleep` 循环呼噜与醒来轻叫 |

---

## 五款毛色与个性化外观

<div align="center">
  <img src="docs/media/coats-showcase.gif" alt="五款猫咪毛色展示：Black、Orange、Tuxedo、Snow、Tabby" width="840" />
</div>

<br />

- **五种毛色**：`Black`（琥珀圆环眼黑猫）、`Orange`（暖橘条纹猫）、`Tuxedo`（暗夜礼服猫）、`Snow`（冰蓝眼雪白猫）以及 `Tabby`（银灰虎斑猫）。
- **尺寸与追随模式**：支持 `60%–160%` 自由缩放、提供 `On cursor`（前爪精准对齐点击热点）与 `Companion`（偏置伴随）两种模式，以及独立零延迟目标点样式（`Off` / 经典黑白 `Dot` / 发光红点 `Laser`）。
- **分毛色音调引擎**：`AVAudioEngine` 根据不同毛色自动应用变速变调倍率（`Black 1.06x`、`Orange 0.88x`、`Tuxedo 1.04x`、`Snow 1.08x`、`Tabby 0.96x`），并配合自然音高抖动与指数平滑循环淡入淡出。

---

## 底层原理：3D 关节骨骼与 SDF 渲染管线

<div align="center">
  <img src="docs/media/mechanism-rig.gif" alt="360度同步转盘：左侧 9 部件 SDF 贴纸渲染与右侧五色 3D 骨骼可视化对比" width="840" />
</div>

<br />

与传统桌面宠物直接播放位图序列不同，`CatCursorCore` 完全基于纯 Swift 与 `CoreGraphics` 实时计算每一帧：

1. **解析 3D 骨架与四肢 2-Bone IK（`CatSkeleton.swift`）**：实时解算骨盆、脊柱、胸腔、颈部、头部、双耳、四条二段式 IK 腿部与 12 节柔性尾巴，并经 22° 俯视正交 3/4 相机投影。
2. **9 部件 SDF 融球与 Marching Squares 轮廓提取（`CatRenderer.swift`）**：将身体各部位投射为定向 3D 椭球并在 9 部件 SDF 网格上平滑融合（保留锐利耳尖与蜷缩腹部填充），随后提取统一矢量轮廓绘制白色贴纸描边与边缘高光。
3. **分深度漫画级特效层**：支持前后深度分层的 3D 环绕星星、背部呼噜震动弧、手写抖动字体 `MEOW!` 气泡、漂浮 `Zzz`、上升爱心与爪击放射线。

---

## 动画预览

<div align="center">
  <img src="docs/media/all-clips-gallery.gif" alt="原有 17 段程序化猫咪动画实时同屏展示" width="840" />
  <br />
  <img src="docs/media/lao-wu.gif" alt="老吴状态：弓背炸毛、出爪、回撤" width="300" />
  <img src="docs/media/loaf.gif" alt="揣手手：收起前爪，眯眼后入睡" width="300" />
</div>

---

## 原生菜单栏与机制检视器

<div align="center">
  <img src="docs/media/app-ui.png" alt="Cat Cursor 原生 macOS 菜单栏面板与机制精灵检视器窗口" width="880" />
</div>

<br />

- **菜单栏控制面板**：一键暂停/恢复（`⌘⌥P`）、切换毛色、调节大小（`60%–160%`）、选择 `On cursor` / `Companion` 与目标点样式（`Off` / `Dot` / `Laser`）、调节音量与单项反应开关，并可直接点击触发 `Meow`、`Purr`、`Spin`、`Stretch`、`Roll`、`Sleep` 演示动作。
- **Mechanism & Sprites 检视器**（原生三标签窗口）：
  - **Mechanism**：支持鼠标拖拽 360° 自由旋转的观察转盘、8 方向罗盘、20 段动画切换、逐帧时间轴拖拽、`0.25x` / `0.5x` / `1x` 变速播放，以及五色 `Show bones` 3D 骨骼叠加层。
  - **Sprite sheet**：20 段动画总览网格与逐帧展开视图，点击任意帧可直接跳转至 Mechanism 精调查看。
  - **Playground**：自动隐藏系统箭头的内置互动沙盒，配备可拨动的物理毛线球与左侧垂直音量条，方便随时测试各类反应。

---

## 下载安装与源码构建

### 直接下载安装包（推荐）

前往 [GitHub Releases](https://github.com/wxwxOk/cat-cursor/releases/latest) 下载最新的 macOS 通用版（同时原生支持 Apple Silicon 与 Intel，要求 macOS 14+）：

1. 下载 **`CatCursor-v1.0.0-macos-universal.dmg`**（或 `.zip` 压缩包）。
2. 打开 DMG 并将 **`CatCursor.app`** 拖入 **`Applications`** 应用程序目录。
3. 由于安装包采用本地自签名（未使用付费 Apple Developer 证书公证），如首次打开遇到系统“已损坏 / 无法验证开发者”提示，在终端执行一次以下命令解除隔离标记即可：

```bash
xattr -dr com.apple.quarantine /Applications/CatCursor.app
open /Applications/CatCursor.app
```

### 从源码构建

环境要求：**macOS 14.0 (Sonoma)** 及以上、**Swift 6.0+** / Xcode Command Line Tools。

```bash
# 克隆仓库
git clone https://github.com/wxwxOk/cat-cursor.git
cd cat-cursor

# 运行单元测试（覆盖全部 20 段动画、状态机、IK 与离屏渲染）
swift test

# 编译 Release 版本、生成矢量 AppIcon.icns、打包音频资源并自签名输出 build/CatCursor.app
./scripts/build-app.sh

# 或编译 Apple Silicon + Intel 通用二进制版本
./scripts/build-app.sh --universal

# 启动菜单栏应用
open build/CatCursor.app
```

### 命令行校验与导出工具

```bash
# 校验 15 个内置猫声 MP3 资源是否全部正常加载解码
.build/release/CatCursor --verify-audio

# 导出 1024x1024 矢量贴纸应用图标 PNG
.build/release/CatCursor --export-icon icon.png 1024

# 生成 4x5 视觉 QA 检视图（覆盖多毛色、FX 特效与骨骼模式）
.build/release/CatCursor --render-qa-sheet qa-sheet.png
```

---

## 权限与快捷键说明

- **全局暂停 / 恢复快捷键**：`⌘⌥P`（支持在任意应用窗口中随时切换）。
- **开箱即用能力**：光标跟随、晃动/逗猫动作、闲置入睡与系统音量喵叫无需任何额外权限即可运行。
- **全局点击与滚轮响应**：如需在所有第三方应用内实时监听鼠标点击、拖拽与滚动，macOS 需要授予 **辅助功能（Accessibility）** 权限（`系统设置 -> 隐私与安全性 -> 辅助功能`）。未授权时，菜单栏面板底部会提供一键跳转入口。

---

## 项目结构

```text
cat-cursor/
├── Package.swift
├── scripts/
│   └── build-app.sh                         # Release 编译 + .app 打包 + 图标生成 + 签名脚本
├── Sources/
│   ├── CatCursorCore/                       # 纯 Swift 核心动画与渲染库
│   │   ├── App/AppSettings.swift            # UserDefaults 持久化设置
│   │   ├── Core/CatTypes.swift              # 20 段动画枚举、5 毛色、Vec3、FX 通道与音效事件
│   │   ├── Core/CatSkeleton.swift           # 解析 3D 骨骼、2-Bone IK 与 22° 相机投影
│   │   ├── Core/CatAnimations.swift         # 关键帧姿态求值与 3D 滚球合成
│   │   ├── Core/CatStateMachine.swift       # 实时行为状态机与手势/晃动分析器
│   │   └── Rendering/CatRenderer.swift      # 9 部件 SDF Marching Squares 渲染与漫画特效
│   └── CatCursor/                           # macOS AppKit / SwiftUI 菜单栏宿主应用
│       ├── main.swift                       # 应用入口及离屏校验/导出参数
│       ├── App/AppDelegate.swift            # 60Hz 主循环、状态栏图标与子系统协调
│       ├── System/InputMonitor.swift        # 全局/本地键鼠、滚轮与 ⌘⌥P 热键监听
│       ├── System/VolumeMonitor.swift       # CoreAudio 系统音量与静音实时监听
│       ├── System/SoundEngine.swift         # AVAudioEngine 15 音效管理与循环淡入淡出
│       ├── UI/CatOverlayWindow.swift        # 跨全屏穿透浮窗与零延迟目标点面板
│       ├── UI/MenuBarPopoverView.swift      # SwiftUI 菜单栏控制面板
│       ├── UI/MechanismInspectorWindow.swift# Playground、精灵表与 360° 机制检视窗口
│       ├── UI/MenuBarIconRenderer.swift     # 动态菜单栏模板图标渲染
│       └── Resources/Sounds/                # 15 个原生猫咪 MP3 音效资源
└── Tests/CatCursorTests/
    └── CatCursorCoreTests.swift             # 运动学、状态机与渲染核心单元测试
```

---

## 致谢与许可

项目灵感来源于极具巧思的网页作品 **Cat cursor**（`cat-cursor-xi.vercel.app`），本项目使用纯 Swift 从零重构为原生 macOS 桌面应用。

基于 [MIT License](LICENSE) 开源发布。
