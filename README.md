# 果签桌面端 · GuoQianDesk（macOS & Windows 双平台原生版）

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14.0%2B_(Apple_Silicon)-1E1B17?logo=apple&logoColor=white" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/Windows-10_%2F_11_(x64_Single_File)-0078D4?logo=windows11&logoColor=white" alt="Windows 10/11" />
  <img src="https://img.shields.io/badge/macOS_Core-Swift_6_%2B_AppKit_%2B_SwiftUI-F05138?logo=swift&logoColor=white" alt="Swift 6" />
  <img src="https://img.shields.io/badge/Windows_Core-.NET_8_%2B_WPF_%2B_Win32-512BD4?logo=dotnet&logoColor=white" alt=".NET 8 WPF" />
  <img src="https://img.shields.io/badge/Storage-SQLite3_Local_%2B_GuoQian_Cloud_Sync-C23A2E" alt="Dual Storage" />
  <img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="MIT License" />
</p>

> **把日子串起来，贴在桌面上——macOS 与 Windows 同仓同源，功能同步共进。**  
> 基于「果签 GuoQian · 四果铺」设计体系打造的 **macOS（Swift 6 + AppKit/SwiftUI）与 Windows 10/11（.NET 8 + WPF/Win32）纯原生宣纸琉璃日历与待办桌面插件**。双端均坚持 **零 Electron / 零 WebView** 内存开销，单机本地 SQLite 与联机果签 REST API v1 增量同步自由切换。

- **糖葫芦**（山楂红）—— **串签坊**：项目真串子果重排 + `◎●○` 线性任务延续链 + 满串拔签盖「收」印挂入短横杆陈列架
- **网球**（荧光黄绿）—— **对打球场**：一键发球定拍（每天/工作日/法定工作日/每周）+ 14 日回球落点轨迹带与下次回球预告
- **面包**（麦棕）—— **三炉烘焙坊**：早炉/午炉/晚炉双列暖麦方砖单击出炉 + 连做七天整条切片面包金黄出炉
- **柠檬**（柠檬黄）—— **鲜榨破冰台**：全局积酸度数计 + 「切一刀 · 5m 破冰首步 & 5 分钟微专注」+ 3D 扑克清酸分拣

---

## 双端界面与交互预览

### macOS 原生端（AppKit `NSPanel` + SwiftUI `Canvas`）
| 紧凑桌面贴纸（晴窗竹影 · 竹签 + 7日折页周历） | 展卷全览笺（6×7 节气月历 + 拉链专注舱 + 磨砂果袋） | 炉火夜读暗色主题（微火苗粒子 + 软胶橡皮擦滑轨） |
| :---: | :---: | :---: |
| ![macOS 紧凑桌面贴纸](docs/screenshots/compact-sticker.png) | ![macOS 展卷全览笺](docs/screenshots/expanded-folio.png) | ![macOS 炉火夜读](docs/screenshots/ember-night.png) |

| 「宋式焚香」26 节点可破风拨烟流体专注幕 | 「四时印谱」二十四节气鎏金阴阳藏印匣 |
| :---: | :---: |
| ![macOS 宋式焚香专注幕](docs/screenshots/incense-zen.png) | ![macOS 二十四节气藏印匣](docs/screenshots/seal-cabinet.png) |

| 「灵犀拟签台」自然语言段落批量提炼与大目标拆解 | 「吉日倒数置顶签 + 真实时长 ICS 双车道光轴 + 科学四象限」 |
| :---: | :---: |
| ![macOS 灵犀拟签台](docs/screenshots/ai-composer.png) | ![macOS 倒数签与四象限时间盒](docs/screenshots/quadrant-countdown.png) |

| `v2.3.1`「四果百戏 · 专属微工坊」（串签坊 · 对打球场 · 三炉烘焙坊 · 鲜榨破冰台） |
| :---: |
| ![macOS 四果专属微工坊全景](docs/screenshots/four-fruit-ateliers.png) |

### Windows 10 / 11 原生端（.NET 8 + WPF Vector + Win32 单文件便携版）
| 紧凑桌面贴纸（晴窗竹影 · 竹签 + 7日折页周历） | 展卷全览笺（6×7 节气月历 + 拉链专注舱 + 磨砂果袋） | 炉火夜读暗色主题（暖光辉映 + 软胶橡皮擦滑轨） |
| :---: | :---: | :---: |
| ![Windows 紧凑桌面贴纸](docs/screenshots/win-compact-sticker.png) | ![Windows 展卷全览笺](docs/screenshots/win-expanded-folio.png) | ![Windows 炉火夜读](docs/screenshots/win-ember-night.png) |

| 「宋式焚香」26 节点可破风拨烟流体专注幕（WPF） | 「四时印谱」二十四节气鎏金阴阳藏印匣（WPF） |
| :---: | :---: |
| ![Windows 宋式焚香专注幕](docs/screenshots/win-incense-zen.png) | ![Windows 二十四节气藏印匣](docs/screenshots/win-seal-cabinet.png) |

| 「灵犀拟签台」自然语言段落批量提炼与拆解（WPF） | 「吉日倒数置顶签 + 真实时长 ICS 双车道光轴 + 科学四象限」（WPF） |
| :---: | :---: |
| ![Windows 灵犀拟签台](docs/screenshots/win-ai-composer.png) | ![Windows 倒数签与四象限时间盒](docs/screenshots/win-quadrant-countdown.png) |

| `v2.3.1`「四果百戏 · 专属微工坊」（WPF 串签坊 · 对打球场 · 三炉烘焙坊 · 鲜榨破冰台） |
| :---: |
| ![Windows 四果专属微工坊全景](docs/screenshots/win-four-fruit-ateliers.png) |

---

## 双平台同仓架构（Co-Evolving Dual-Platform Architecture）

与 `PaperPulse` 一致，`GuoQianDesk` 采用 **单仓双原生工程 + 统一语义化版本号（`VERSION`）+ 双端并行 GitHub Actions CI/Release** 架构维护，后续所有新功能与协议演进在双端同步落地：

```text
GuoQianDesk/
├── VERSION                          # 双平台唯一语义化版本真源（当前 2.3.1）
├── CHANGELOG.md                     # 双平台统一版本演进日志
├── Package.swift                    # macOS Swift 6 工程清单
├── Sources/
│   ├── GuoQianDeskCore/             # macOS 领域引擎、四果工坊/延续链状态机、灵犀AI、ICS解析、SQLite v4、Keychain 与同步
│   ├── GuoQianDesk/                 # macOS NSPanel 四阶贴纸、四果专属微工坊、智能退让联动、灵犀拟签台、四象限与拟物控件
│   └── GuoQianDeskTestRunner/       # macOS 290+ 项自动化断言测试套件（Suites 1–13）
├── windows/
│   ├── GuoQianDesk.sln              # Windows .NET 8 解决方案
│   ├── GuoQianDesk.Core/            # C# 同构领域引擎、四果工坊/延续链状态机、灵犀AI、ICS解析、SQLite v4、DPAPI 与增量同步
│   ├── GuoQianDesk.Windows/         # WPF PerMonitorV2 多屏适配、四果专属微工坊、灵犀拟签台、四象限、宋式焚香与四阶贴纸
│   ├── GuoQianDesk.Tests/           # Windows 290+ 项自动化领域、四果工坊、延续链、SQLite v4、ICS 与 DPAPI 测试套件（Suites 1–13）
│   └── scripts/build_windows.ps1    # Windows 单文件 .exe 发布、无头四阶几何自检与 8 张 2x Retina 快照脚本
└── .github/workflows/
    └── ci-and-release.yml           # macOS-15 + Windows-Latest 并行构建测试与统一 Release 发布
```

---

## 核心特性（macOS & Windows 100% 对齐）

### 1. 单卡四阶折笺悬浮窗 + 「晴窗竹影」新中式动态光影（100% 纯视觉、零音效干扰）
- **四阶丝滑形变**：切换 **`26×192` 贴边高斯波浪放大呼吸条 ↔ `186×38` 迷你燃香专注浮囊 ↔ `368×364` 紧凑日签贴纸 ↔ `404×736/752` 展卷全览笺**（左右 `28px` 边缘磁吸贴靠，拖回屏幕中央自动解除贴边记忆，低分辨率屏幕自动钳制高度防底栏截断）。
- **「晴窗竹影 · 生宣入水 · 宋式焚香」八重纯视觉体验**：
  - **晴窗竹影与四季节气微粒**：随当前时刻平滑推移窗棂斜射光束与摇曳竹叶虚影，按春雨瓣/夏浮尘/秋银杏/冬雪晶自动飘落极淡节气微粒（支持「灵动满血 / 静谧微光」一键切换）；
  - **生宣入水 & 昼夜圆形切场帷幕**：点亮果签与钤印绽开 18 瓣极坐标生宣纤维洇染墨痕，切换昼夜主题时从点击圆心扩散新主题帷幕；
  - **毛笔飞白划销 + 四果专属粒子名场面**：浓墨飞白疾扫划过标题后，迸发糖葫芦琥珀糖晶屑（子任务满串落 `收` 印）、网球球场中线彗尾双弹跳、面包暖金蒸汽与 `新鲜出炉` 晨签、柠檬递进酸度标与 5 滴反弹汁珠；
  - **宋式焚香 26 节点可破风拨烟专注幕**：三足铜炉檀香随倒计时真实燃短，**鼠标划过青烟直接如微风劈开、卷曲吹散烟柱**，或收拢为 `186×38` 迷你燃香浮囊；
  - **钟摆拖拽入历 + `08:00–22:00` 十二时辰光轴 + 3D 扑克「清酸台」+ 24 节气阴阳藏印匣 + 2x 宣纸日课海报**。
- **三种桌面驻留层级**：
  - **钉在桌面壁纸层**（macOS `kCGDesktopIconWindowLevel + 1` / Windows `HWND_BOTTOM`）：静卧壁纸之上绝不遮挡工作窗口；
  - **全局悬浮置顶**（macOS `.floating` / Windows `HWND_TOPMOST`）；
  - **仅顶部菜单栏 / 系统托盘常驻**（不占用 Dock / 任务栏，不污染 `⌘+Tab` / `Alt+Tab`；macOS 点击菜单栏打开签匣时桌面贴纸**自动柔和退让**、收起签匣即原位还原，杜绝双窗同屏重叠；双端内置单实例排他锁与重复启动唤醒）。
- **局部隔离追光宣纸琉璃切边**：宣纸细纤维肌理底纹（`60%–98%` 壁纸透景无极调节）+ 亚表面金晕与 `1px` 光标追光高光切边（业务列表 `0` 重排开销，自动响应系统「减弱动态效果 / 关闭客户端动画」无障碍设置）。

### 2. 七大触感微拟物组件库（Tactile Physical-Metaphor Suite）
所有拟物滑轨均同时支持 **「按住跟手推拉（实时物理粒子/透视形变）」** 与 **「单击一键触发」**：
1. **「抹去」朱砂软胶橡皮擦胶囊（`EraserDeletePill`）**：向右推动 3D 倒角双色软胶橡皮块擦净墨字并剥落橡皮屑粒子——展卷态底部橡皮擦将本页已完成项**无损收纳折叠**（完整保留顶部竹签与月历 `✓N` 完成统计），单条编辑弹窗内橡皮擦执行可一键「摘回」的回收站软删。
2. **「果币入槽」3D 鎏金铜钱滑轨（`CoinSlotActionPill`）**：推动浮雕方孔鎏金果币滑入右侧黄铜窄槽 `|`，果币透视侧转入匣后窄槽弹性变形点亮为青玉 `✓` 印记。
3. **「封签」黄铜细齿拉链专注舱（`ZipperFocusCapsule`）**：拉动黄铜竹节拉头，上下链齿逐颗咬合锁定，揭幕 `专注封签中 · MM:SS` 皮牌倒计时并同步至菜单栏/系统托盘提示，自然结束时自动记入联机专注记录（`focus.create`）。
4. **磨砂宣纸果袋「悬停扇形探卡」（`FrostedBasketPocketBar`）**：鼠标悬停在糖葫芦/网球/面包/柠檬任一果袋上，袋内前 3 张待办小笺扇形探出预览（计数与当前选中日严格同源）。
5. **昼 · 宣纸 / 夜 · 炉火 / 窗 · 琉璃 元素辉光主题胶囊（`ElementalThemeSwitcher`）**。
6. **双孔手撕台历日牌 + 二十四节气七十二候篆印（`TearOffDayBadge`）**。
7. **机械棘轮调时旋钮（`HapticTimeDial`）**：支持鼠标上下左右拨动与滚轮 `5m` 步进调节。

### 3. 单机本地 ↔ 联机自托管双模式自由切换
- **单机本地模式（默认开箱即用，免注册登录）**：
  - 原生 SQLite WAL 模式毫秒级持久化 + `wal_checkpoint(TRUNCATE)` & `VACUUM INTO` 原子全表迁移；
  - 支持**自选任意本地存储文件夹**（如 `OneDrive`、`iCloud Drive`、`Dropbox`、`坚果云` 同步目录，检测到已有库时弹窗询问「直接加载现有数据库」或「自动备份旧库后覆盖」），双向兼容桌面快照与果签服务端 `guoqian-backup-v1` JSON 备份导入/导出。
- **联机网络存储模式（100% 兼容同项目果签服务端 REST API v1）**：
  - 支持填入任意自托管果签服务地址（公网强制 HTTPS，局域网 / Tailscale `100.64.x.x` 支持勾选自托管 HTTP 许可，内置延迟探活灯）；JWT 凭据分别加密存入 **macOS Keychain** 与 **Windows DPAPI（`ProtectedData` 当前用户加密库）**；
  - 内置离线 `Outbox` 变更队列、永久错误隔离恢复池（一键「改存至收集箱重试」）、手札备注离线缓冲同步、软删「摘回」远端 `/restore` 还原以及 `/api/v1/sync/pull` + `/sync/push` 增量同步；
  - **单机数据一键合并上云**：推动「果币入槽」滑轨即可将单机积攒的任务、子任务串、自建清单与标签按拓扑顺序幂等合并至云端账号。

### 4. 「灵犀理签」全闭环智能日程能力（v2.2.0 新增，macOS & Windows 双端同构）
- **自然语言自动生签与大目标拆解（「灵犀拟签台」）**：联机复用果签服务端 `/api/v1/ai/*`、单机支持 Keychain/DPAPI 加密接入 **DeepSeek / 通义千问 / Moonshot / OpenAI / Claude / 免密本地 Ollama**，离线自动无感切换本地多句上下文日期继承分词引擎；支持粘贴长段会议纪要一键提炼多条 Todo 与嵌套子步骤串，审阅勾选后一键入签（支持整批撤销）。
- **双通道准点桌面提醒与稍后提醒（Snooze）**：原生解析 `"提前15分钟提醒"`、`"20分钟后提醒我..."`、`"准点提醒"`，到点同步触发右上角无焦点宣纸朱砂提醒浮签与系统原生通知（`[✓ 完成] [+10分钟] [+1小时] [明早9点]`）。
- **「吉日倒数签」置顶折角带与纪念日匣**：支持未来倒数日（`还有 N天`）、过往正数纪念日（`已 N天`）与每年循环生日/周年跨年自动滚算。
- **「科学四象限（重要 × 紧急）」2×2 宣纸宫格**：展卷态一键切换 `列表 ↔ 四象限`（`要务急办 / 笃行蓄力 / 速决杂务 / 从容日常`），支持跨象限拖拽自动调级。
- **真实时长双车道光轴 + 外部 `.ics` 日历同屏**：支持 `https://` / `webcal://` 飞书/Outlook/iCloud/课表订阅与本地 `.ics` 导入（含 `RRULE` 周期展开），按 `duration_min` 真实比例绘制时长块、底缘 `15m` 拖拽调耗时、双车道 `撞期` 微标与 `+N` 摊开。
- **「朝理辰光」智能空闲排程 & 「夕拾复盘笺」**：晨间自动避开外部 ICS 会议排入空闲时间盒；晚间汇总今日四果收成、一键顺延未完非循环待办至明日（自动保护循环锚点），并将三言手札钤印于 2x 宣纸日课海报题跋。

### 5. 「四果百戏 · 专属微工坊」差异化舞台（v2.3.0 新增，macOS & Windows 双端同构）
- **「一主四坊」架构**：在「全部」主列表中保留高效率统一纵览与四果卡片微结构（竖竹签脊线、`◎●○` 延续链徽标、极淡球场中网、晨间新鲜出炉签、一键 5m 破冰）；展卷态点入任一磨砂果袋（或右键顶部竹签上的果子）即开启该果专属舞台，并通过 `[✦ 微工坊 | 列表 | 四象限]` 自由切换：
  1. **糖葫芦 · 串签坊**：短横杆首尾相连收签陈列架 + `prev_id` 线性任务延续链（永远接在链尾、跨清单自动断链、双端云同步兼容）+ 子果 `↑`/`↓` 重排与满串 **拔签盖「收」印** 仪式；
  2. **网球 · 对打球场**：单行句读式球场记分牌 + 未设循环任务一键 **发球定拍舱** + **14 日回球落点轨迹带** 与下次回球预告；
  3. **面包 · 三炉烘焙坊**：**7 片成条切片面包炉头**（连做 7 天扇形出炉）+ 口粮配方一键入炉 + **早炉 · 午炉 · 晚炉** 双列暖麦方砖单击出炉；
  4. **柠檬 · 鲜榨破冰台**：**全局积酸度数计** + **`[切一刀 · 5m 破冰]`** 自动生成 5 分钟零阻力首步子任务并联动 **5 分钟微专注**；
  5. **拖入果袋即赋性**：将任意未完成非循环任务直接拖入四果磨砂果袋，即刻迁入对应果篮并赋予专属果性（全程支持一键撤销）。

---

## 下载安装与从源码构建

### 方式一：直接下载预编译免安装版
前往 [GitHub Releases](https://github.com/ccccmd/GuoQianDesk/releases) 下载对应平台发行包：
- **macOS (`Apple Silicon`, macOS 14.0+)**：下载 `GuoQianDesk-macOS-arm64.zip`，解压后双击 `GuoQianDesk.app`（首次打开如遇提示可执行 `xattr -cr /Applications/GuoQianDesk.app`）。
- **Windows (`x64`, Windows 10 / 11)**：下载 `GuoQianDesk-Windows-x64.zip`，解压后直接双击单文件 **`GuoQianDesk.exe`** 即可运行（自包含 `.NET 8` 与 SQLite 原生引擎，**无需安装任何额外运行时**）。

### 方式二：从源码一行命令构建

**在 macOS 上构建（无需完整 Xcode，仅需 Command Line Tools）：**
```bash
git clone https://github.com/ccccmd/GuoQianDesk.git
cd GuoQianDesk

swift run GuoQianDeskTestRunner
bash scripts/build_app.sh
open dist/GuoQianDesk.app
```

**在 Windows 10/11 上构建（仅需 `.NET 8 SDK`）：**
```powershell
git clone https://github.com/ccccmd/GuoQianDesk.git
cd GuoQianDesk

pwsh -File windows/scripts/build_windows.ps1
Start-Process dist\win-x64\GuoQianDesk.exe
```

---

## 双平台快捷键与一句话速记语法

| 功能说明 | macOS 快捷键 | Windows 快捷键 |
| :--- | :--- | :--- |
| 全局一键显示 / 隐藏桌面果签贴纸（可在设置开关） | `⌃ + ⌥ + G` | `Ctrl + Alt + G` |
| 将桌面果签隐藏至顶部菜单栏 / 系统托盘（保留驻留层级记忆） | `⌘ + H` / `⌘ + W`（或顶栏隐藏钮） | `Ctrl + H` / `Ctrl + W` / `Alt + F4` |
| 在当前鼠标屏幕中央唤出「寻签令 · 一句话速记与全文检索台」 | `⌃ + ⌥ + K`（应用内 `⌘ + K`） | `Ctrl + Alt + K`（应用内 `Ctrl + K`） |
| 在「紧凑日签贴纸」与「6×7 展卷全览笺」之间切换 | `⌘ + E` | `Ctrl + E` |
| 打开单机/联机存储切换、目录迁移与外观设置舱 | `⌘ + ,` | `Ctrl + ,` |
| 顶部菜单栏 / 右下角系统托盘图标 | 左键开签匣（桌面贴纸自动退让，收起还原）/ 右键菜单 | 左键显隐贴纸 / 右键快捷菜单 |

**一句话自然语言速记示例（双端同构解析）**：
```text
明早9点提交实验图表 @糖葫芦 #论文 !! 45m   # 计划明天 09:00 · 糖葫芦篮 · #论文 · 急 · 45分钟
今晚8点整理实验记录 #日常                   # 自动识别晚间 20:00（而非早上 08:00）
每周一三五 晚上8点有氧慢跑 #运动           # 自动归入网球循环篮并对齐最近命中周几 20:00
工作日 早上9点晨会理签 @面包               # 周一至周五循环
法定工作日 9点半日报                       # 法定工作日循环（自动跳过周末与节假日、跟随调休补班）
周五截止 终稿校对 !                        # 死线落本周五 · 要紧火候
```

---

## 双平台同源多版本发布规范

仓库以根目录 [`VERSION`](VERSION) 与 [`CHANGELOG.md`](CHANGELOG.md) 作为双端唯一版本真源，推送 `vX.Y.Z` 标签后由 GitHub Actions（[`.github/workflows/ci-and-release.yml`](.github/workflows/ci-and-release.yml)）并行验证并汇总发布 macOS 与 Windows 双端安装包：

```bash
bash scripts/release.sh 2.3.1 "v2.3.1 独立审计加固：SQLite v4平滑升级、延续链云合并拓扑与四果微工坊精雕双端发布"
```

## License

基于 [MIT License](LICENSE) 开源。把每一天的琐碎小事，串成亮晶晶的四果签！
