# R1999-for-Mac · R1999 Mac 助手

**在 Apple Silicon Mac 上，无黑边畅玩《重返未来：1999》。**

把 Mac App Store 里锁死 `4:3` 窗口、全屏四面黑框的 iPad 版《重返未来：1999》（Reverse: 1999），变成**16:9 自由缩放零黑边窗口、实测超 4K Retina 渲染 + 115+ FPS 高刷、键鼠直通且不卡热更新**的桌面体验——现已配备开箱即用的原生 macOS 图形应用 **「R1999 Mac 助手」**。

- **零硬编码动态引擎 + macOS 27 全面兼容**：动态 ARM64 特征码扫描 `UnityFramework`，部署时可逆磁盘预补丁 + 包内同步 `r1999-config.plist`，实测绕过 Apple Silicon / macOS 27 W^X 与沙盒 TCC 限制，已验证国服 **v4.0.0（build 210）** 与 **v4.1.0（build 220）**
- **实测超 4K & 突破 120Hz 高刷**：主动接管 `CADisplayLink`（`CAFrameRateRange` / `preferredFramesPerSecond`）并内置壳注入 **Metal Performance HUD**，Apple Silicon M5 实测 **`4676×2630` 超 4K 渲染 + `115+ FPS`**
- **原生 SwiftUI 桌面助手**：四步可视化向导、APFS + `zip -0` 约 17 秒生成本机导入包、画面/帧率/Metal HUD/输入一站式调节、实时诊断与仅移入废纸篓的安全卸载
- **纯本地兼容性辅助**：不含任何游戏本体或 IPA，所有操作均基于你自己从 Mac App Store 免费安装的合法副本

[English](README.en.md) · [日本語](README.ja.md) · [图文安装手册（guide.html）](guide.html)

> **版权与合规声明**：本仓库**不包含任何游戏可执行文件、IPA 安装包、UnityFramework 二进制或加密密钥**，仅作为个人正版 Mac 游玩体验的本地兼容性辅助工具。`assets/artwork/` 中收录的官方宣传图与 UI 视觉素材版权归深蓝互动（Bluepoch）所有，仅用于非商业个人启动器界面展示。

---

## 1. 快速上手：原生 macOS 应用「R1999 Mac 助手」

### 前置准备

1. **硬件与系统**：Apple Silicon Mac（M1/M2/M3/M4/M5 系列），macOS 14.0+（已在 macOS 26.x / 27.x 实测）。
2. **安装正版游戏**：用你自己的 Apple ID 从 Mac App Store 免费安装 iPad 版《重返未来：1999》（助手会自动识别 `/Applications/1999.app` 或本地化应用名）。
3. **安装 Xcode Command Line Tools**：
   ```bash
   xcode-select --install
   ```
4. **安装 PlayCover 3.x**：从 [PlayCover 3.1.0 发行页](https://github.com/PlayCover/PlayCover/releases/tag/3.1.0) 下载并拖入「应用程序」，打开一次直到看到应用资料库。
   > **macOS 拦截提示**：首次打开 PlayCover 若提示「无法验证开发者」或被系统拦截，请前往**「系统设置 → 隐私与安全性」**页面底部点击**「仍要打开」**放行，否则无法直接启动。

### 一键构建并启动图形助手

```bash
# 克隆仓库并进入目录
git clone https://github.com/kazunana/R1999-for-Mac.git
cd R1999-for-Mac

# 方式 A：构建并打包独立的 dist/R1999 Mac 助手.app
./scripts/package-app.sh

# 方式 B：自动构建（若尚未打包）并直接打开图形应用
./r1999 app
```

打包产物 `dist/R1999 Mac 助手.app` 已完成本机 ad-hoc 签名并内嵌启动壳源码与界面素材，可直接双击或拖入「应用程序」长期使用（也可双击仓库里的 `安装.command` 自动引导构建与打开）。

### 跟着「四步安装向导」完成部署

| 步骤 | 助手为你做什么 |
|---|---|
| **I. 环境体检** | 自动检查 Apple Silicon、Xcode CLT、PlayCover、PlayTools 以及 App Store 游戏安装状态 |
| **II. 准备本机导入包** | 编译自定义启动壳、动态特征码自检，使用 APFS 零拷贝克隆 + `zip -0`（约 17 秒，带实时 GB/百分比进度）在本机生成不含原版加密引导壳的导入 IPA，并在 Finder 中自动定位 |
| **III. 导入 PlayCover** | 点击「打开 PlayCover」，把生成的 IPA 拖入资料库等待图标出现（首次打开若被拦截，在「系统设置 → 隐私与安全性」底部点「仍要打开」），随后点「重新检测」 |
| **IV. 一键部署与启动** | 原子替换启动壳、补齐 `AKInterface` 插件、自动切换 **PlayCover 原生键鼠模式**并创建 `/Applications/重返未来：1999（PlayCover）.app` 快捷入口 |

---

## 2. 核心功能亮点

- **彻底告别四面黑框，解锁 16:9 零黑边窗口**：动态定位并放宽 `WHRateThreshold`（`0.01f → 0.7537f`），配合 PlayCover macCatalyst 自由缩放窗口，**16:9 窗口模式与 16:9 外接显示器完全零黑边**。
  > **关于 16:10 屏幕全屏与渲染分辨率的如实说明**：PlayCover + Unity 渲染输出严格为 **16:9**——在 MacBook 16:10 内置屏开启 macOS 全屏时，上下会自然保留约 5% 的极细留白，不会强行拉伸画面（已彻底消除 App Store 原版锁死 4:3 的四面黑框套娃）。此外，`DesignWidth/DesignHeight`（默认 `1920×1080`）仅是 Unity 的 **UI 布局参考比例**，**并非 1080p 渲染上限**——窗口放大时 Retina Metal 实际渲染像素可达 **4K+**；一般推荐保持默认原生 16:9（切换 16:10 / 4:3 仅微调内部 UI 缩放参考）。
- **已实测突破 60 帧锁（120Hz 高刷解锁）**：启动壳完整拦截 `CADisplayLink`（`displayLinkWithTarget:selector:`、`setPreferredFrameRateRange:` 与 `setPreferredFramesPerSecond:`）并写入 ProMotion 键值。支持默认不干预（最稳）、`60Hz` 或 `120Hz`——**Apple Silicon M5 实测可达 `4676×2630` 超 4K 渲染与 `115+ FPS`**。
  > **关于 120Hz 的实测说明**：3D 与战斗场景明显更顺滑，但 Live2D 立绘与部分 UI 动画本身按 30/60fps 制作，属游戏资源特性。
- **内置壳注入 Metal 性能浮窗（Metal HUD）**：直接在助手的「画面与输入」中一键开启 `MTL_HUD_ENABLED=1`，绕过 PlayCover 在新系统下的 TCC `Could not write domain` 报错，实时查看游戏真实 FPS、帧耗时与 Metal 渲染像素分辨率。
- **PlayCover 原生键鼠模式**：关闭触屏键位映射并启用滚轮与输入法直通，彻底解决登录页账号/密码框点不进去、无法输入的问题（缺失 PlayCover 设置文件时自动初始化，并保留已有自定义项）。
- **网络与热更新修复**：自动将 macCatalyst 下会卡死在 629 KB 并报 `Network is unreachable` 的 `NSURLSession` 后台下载会话转为默认会话；同时提供可选的 **IPv4 强制兜底**开关（默认关闭，无 IPv6 出口时可按需开启）。
- **实时诊断与安全卸载**：图形界面内置 Mach-O 与动态特征码扫描面板（UUID / `cryptid` / 十六进制偏移）、`shell-last-run.log` 日志查看器，以及按项勾选、**仅移入废纸篓**（`FileManager.trashItem`，可随时撤回）的安全清理功能。

---

## 3. 核心原理与架构

### ① 为什么不需要「解密 IPA」

在用户自己从 Mac App Store 安装的正版包（如 `/Applications/1999.app/Wrapper/1999.app/`）中：

```text
Wrapper/1999.app/1999                              ~70–90 KB   cryptid=1 (FairPlay 加密)
  └ 仅是标准 Unity iOS 引导壳，负责加载 UnityFramework 并调用 runUIApplicationMain

Frameworks/UnityFramework.framework/UnityFramework ~144 MB     cryptid=0 (明文)
  └ 全部 IL2CPP 游戏逻辑（位于 __TEXT,il2cpp）
```

本项目不解密、也不执行加密的原版 `1999` 引导壳，而是用纯开源的 `shell/entry.s` + `shell/shell.m` 在本机编译 macCatalyst 启动壳直接顶替它：

- `shell/entry.s` 在 `_main` 前保留 `.space 0x1200` 护栏，避免 PlayCover 注入 dylib 路径字符串覆写入口代码。
- 严格遵循 Unity 引导流程且**不调用 `setDataBundleId:`**，避免 IL2CPP 找不到 `global-metadata.dat`。
- 弱链并配置 `@rpath` 加载 `PlayTools.framework`，确保鼠标点击与窗口缩放正常响应。

### ② 零硬编码动态 ARM64 特征码扫描

`shell.m`（运行时）、`R1999Core`（Swift 引擎）与 `locate_offset.py`（Python 工具）共用同一套扫描引擎：

1. **覆盖全部 `__TEXT` 可执行段**：优先扫描 `__TEXT,il2cpp`，同时涵盖 `__TEXT,__text` 等带指令属性的段。
2. **唯一定位 `WHRateThreshold` 指令序列**：
   ```asm
   mov  wRd, #0xd70a               ; 529AE140 | rd
   movk wRd, #0x3c23, lsl #16      ; 72A78460 | rd  -> 0x3c23d70a (0.01f)
   str  wRd, [xRn, #8]             ; B9000800 | rd
   ```
   优先精确匹配 `w9/x8`，未命中时退回寄存器无关扫描；仅在全段唯一命中（1 处）时才写入，保证安全。
3. **反解 `ADRP + LDR D0` 定位设计分辨率**：解码紧邻序列前 12 字节的 `ADRP` 与 `LDR D0` 指令，精确推导 `DesignWidth / DesignHeight`（`1920.0f / 1080.0f`）地址。
4. **UUID 快速路径缓存**：同版本 `LC_UUID` 匹配且指令校验通过时直接命中；游戏更新导致 UUID 变化时自动重新全段扫描，无需改代码。

### ③ macOS 27 兼容性突破：磁盘预补丁、包内配置与壳注入 Metal HUD

在 Apple Silicon + macOS 27 沙盒环境下，传统运行时内存打补丁与跨沙盒读配置会遭遇系统限制，本工具已全部实测打通：

1. **可逆磁盘预补丁 + 嵌套 ad-hoc 重签**：部署时自动对 PlayCover 副本内的 `UnityFramework` 执行基于动态特征码的可逆磁盘预补丁并递归重签，彻底绕过 Apple Silicon / macOS 27 严格 W^X 导致的 `vm_protect kr=2` 拒绝写入问题（运行时仍保留内存补丁作为兜底）。
2. **随签名 `.app` 打包的 `r1999-config.plist`**：保存设置并应用到游戏时，助手会将配置同步写入签名包内的 `r1999-config.plist`（绕过 macOS 27 沙盒 TCC 无法读取外部 `~/Library/Application Support` 的限制），启动壳优先加载最新配置并把日志输出到 `shell-last-run.log`。
3. **壳注入 Metal Performance HUD**：在 `shell.m` 入口处根据配置直接设置 `MTL_HUD_ENABLED=1`，绕过 PlayCover 写系统域时触发的 TCC `Could not write domain` 报错。

| 配置键 | 可选值 / 类型 | 默认值 | 说明 |
|---|---|---|---|
| `removeLetterbox` | `Bool` | `true` | 放宽 `WHRateThreshold` 至 `0.7537f`，禁用黑边遮罩 |
| `designResolutionMode` | `native16x9` / `macbook16x10` / `ipad4x3` / `custom` | `native16x9` | Unity UI 参考比例（默认原生 16:9；不影响 Retina 超 4K 渲染像素） |
| `customDesignWidth` / `Height` | `Double` | `1920` / `1080` | `custom` 模式下的 UI 参考宽高（`640–7680` × `480–4320`） |
| `fpsCapMode` | `default` / `cap60` / `cap120` | `default` | `CADisplayLink` 帧率控制（`cap120` 实测解锁 115+ FPS；Live2D 原画为 30/60fps） |
| `enableMetalHUD` | `Bool` | `false` | 壳注入 `MTL_HUD_ENABLED=1`，实时显示 FPS 与 Metal 渲染分辨率 |
| `fixBackgroundDownload` | `Bool` | `true` | 修复 macCatalyst 下 `NSURLSession` 后台热更新卡 629 KB |
| `forceIPv4` | `Bool` | `false` | 可选 `getaddrinfo` 强制 IPv4 兜底 |
| `cachedThresholdOffset` / `cachedDesignOffset` / `cachedUnityUUID` | `UInt64` / `String` | 自动管理 | 同 UUID 快速路径缓存 |

---

## 4. 兼容性与已验证版本

| 项 | 状态 |
|---|---|
| 国服 `com.bluepoch.m.reverse1999` **v4.1.0 (build 220)** | **已实测**（动态定位 `threshold=0x5534620`, `design=0x6e6f080`） |
| 国服 `com.bluepoch.m.reverse1999` **v4.0.0 (build 210)** | **已实测**（动态定位 `threshold=0x54daafc`, `design=0x6e07a30`） |
| 国际服 `com.bluepoch.m.en.reverse1999.ios` / 日服 | 理论自动兼容（可用 `r1999-cli scan` 或 `locate_offset.py` 预先验证） |
| 硬件与系统 | Apple Silicon Mac（M 系列），图形应用需 macOS 14.0+（已在 macOS 26.x / 27.x & Apple Silicon M5 实测 `4676×2630` + `115+ FPS`） |
| PlayCover | 3.1.0（自动探测 `~/Library/Frameworks` 与 `PlayCover.app/Contents/Frameworks`） |

---

## 5. 命令行快速参考（CLI）

如果你偏好纯终端或脚本自动化，项目提供 `./r1999`、Swift CLI（`r1999-cli`）与 Python 只读诊断脚本：

```bash
# 图形应用
./r1999 app                    # 自动打包（如未构建）并打开「R1999 Mac 助手.app」
./r1999 app --rebuild          # 强制重新构建并打开

# 核心管理命令
./r1999 scan                   # 自动发现本机游戏并只读校验动态特征码
./r1999 deploy                 # 编译启动壳、动态校验、补齐 AKInterface 并原子部署到 PlayCover
./r1999 install                # 在 /Applications 创建「重返未来：1999（PlayCover）.app」快捷入口
./r1999 uninstall              # 仅移除 /Applications 快捷入口（不动游戏本体）
./r1999 start                  # 启动 PlayCover 中的游戏
./r1999 verify                 # 校验组件、动态特征码、PlayTools、Info.plist 与签名
./r1999 update                 # 快进拉取当前分支并重新部署

# PlayCover 输入模式（缺失设置文件时自动初始化）
./r1999 controls native        # 原生键鼠模式（推荐：修复登录框焦点与输入）
./r1999 controls mapped        # 切回 PlayCover 键位映射模式
./r1999 controls status        # 查看当前输入模式

# SwiftPM CLI 与 Python 只读诊断
swift run r1999-cli status
swift run r1999-cli scan /Applications/1999.app
python3 extract.py
python3 locate_offset.py
```

### 游戏本体更新后怎么升级

App Store 更新游戏后，通常**无需修改任何补丁代码**：打开「R1999 Mac 助手」重新执行「准备本机导入包」→ 拖入 PlayCover 覆盖导入 → 点击「一键部署」（或运行 `./r1999 deploy`）即可。

---

## 6. 仓库结构

```text
R1999-for-Mac/
├── Package.swift                 # SwiftPM 工程（R1999Core / r1999-cli / R1999App / R1999CoreTests）
├── Sources/
│   ├── R1999Core/                # Swift 核心引擎（Mach-O 解析、动态特征码扫描、APFS+zip-0 打包、部署、配置、安全卸载）
│   ├── R1999App/                 # 原生 macOS SwiftUI 应用「R1999 Mac 助手」
│   └── r1999-cli/                # Swift 命令行工具
├── Tests/
│   └── R1999CoreTests/           # 单元测试（Mach-O / ARM64 动态扫描 / IPA 打包 / 配置与 PlayCover 设置往返）
├── assets/
│   └── artwork/                  # 官方宣传图与 UI 视觉素材（© Bluepoch，仅用于非商业个人启动器界面）
├── scripts/
│   └── package-app.sh            # 构建并打包 dist/R1999 Mac 助手.app（内嵌界面素材、图标与签名）
├── shell/
│   ├── entry.s                   # .space 0x1200 护栏 + b _r1999_main
│   └── shell.m                   # 自定义启动壳（动态扫描 / config.plist / 下载修复 / IPv4 / FPS）
├── r1999                         # 快捷 CLI 入口（app / deploy / controls / verify / scan 等）
├── build.sh                      # 编译 → 动态校验 → 原子部署 → 自检
├── 安装.command                   # Finder 双击入口（优先引导图形应用，支持 --cli 终端向导）
├── locate_offset.py              # ARM64 动态特征码与 ADRP+LDR 偏移扫描器
├── extract.py                    # 只读元信息与兼容性自检脚本
├── deploy.py                     # 原子暂存、签名与 Darwin RENAME_SWAP 替换部署
├── patch_ipa.py                  # 解包 IPA 塞壳、补齐 ProMotion plist 键与重签
├── patch_r1999.py                # 离线静态修补脚本（支持动态特征码定位）
├── guide.html                    # 图文安装与卸载手册
├── IPA-SOURCES.md                # IPA 来源与合规说明调研
└── README.md / README.en.md / README.ja.md
```

---

## 7. 致谢与开发说明

- 本项目（包括自定义 macCatalyst 启动壳、零硬编码动态适配引擎、原生 macOS SwiftUI 应用「R1999 Mac 助手」以及配套介绍视频）全程由 **Gemini × Antigravity（反重力）** 协同开发与生成。
- 衷心感谢 **PlayCover** 开源社区提供 macCatalyst 转换与 `PlayTools` 输入适配基础设施。

---

## 8. 免责与合规

- 本仓库**完全不包含**任何游戏可执行文件、IPA 安装包、UnityFramework 二进制或加密密钥；游戏本体需由用户自行在 Mac App Store 免费下载。
- `assets/artwork/` 中收录的官方宣传图、Logo 与立绘等视觉素材版权归深蓝互动（Bluepoch）所有，仅用于本开源工具的非商业个人 Mac 启动器界面展示；如版权方有异议，请联系移除。
- 编译与签名均在用户本机完成，请勿分发任何包含游戏文件的 `.ipa` 或修改后的游戏副本。
