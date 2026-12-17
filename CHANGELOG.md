# 更新日志 · Changelog

本项目遵循语义化版本规范（Semantic Versioning），在同一仓库同源维护 `GuoQianDesk` **macOS & Windows 双平台**各版本的共同演进。

## [2.0.0] - 2026-12-17

### 新增（Added — Windows 10/11 原生桌面端同步发布与双平台同仓共进）
- **零 Electron / 零 WebView 的 Windows 10/11 原生单文件插件（`windows/`，`.NET 8 + WPF + Win32`）**：
  - 编译为自包含免安装便携单文件 `GuoQianDesk.exe`（内置原生 SQLite 运行时自动解包，无需用户额外安装 `.NET` 运行环境）；
  - 完整复刻 **单卡三阶折笺悬浮窗**（`26×192` 贴边竹签呼吸条 ↔ `368×364` 紧凑日签贴纸 ↔ `404×752` 展卷全览月历笺）、左右边缘 `28px` 磁吸贴边、拖回屏幕中央自动解除贴边记忆及 `720p` 低分辨率屏幕高度自适应防截断；
  - Win32 原生驻留控制器（`TrayAndWin32Controller`）：支持 **「钉在桌面壁纸层（`HWND_BOTTOM` 不挡工作窗口）」**、**「全局悬浮置顶（`HWND_TOPMOST`）」** 与 **「仅系统托盘常驻」**，设置 `WS_EX_TOOLWINDOW` 不污染任务栏与 `Alt + Tab`；
  - 注册无冲突 Windows 全局快捷键 **`Ctrl + Alt + G`**（一键显隐桌面果签）与 **`Ctrl + Alt + K`**（在当前鼠标所在显示器中央唤出 Spotlight 一句话速记浮窗），支持在设置舱随时开关。
- **1:1 同构「四果铺 · 宣纸琉璃」矢量渲染器与七大拟物触感交互套件**：
  - 纯 WPF 几何矢量重绘糖葫芦、网球、面包、柠檬四果（线稿/实色双态、`≤34px` 单颗山楂、无果清单素圈与微倾墨印方章、全站零水果 Emoji 零字体图标依赖）与四槽立体竹签进度串；
  - 完整移植 7 大触感拟物组件：`EraserDeletePill` 软胶橡皮擦掉屑无损收纳/软删胶囊、`CoinSlotActionPill` 3D 鎏金果币侧转入槽变青玉 `✓`、`ZipperFocusCapsule` 首帧确定性咬合黄铜拉链番茄专注舱、`FrostedBasketPocketBar` 磨砂果袋悬停扇形探卡、`ElementalThemeSwitcher` 三态元素辉光胶囊、`TearOffDayBadge` 双孔手撕台历日牌与 `HapticTimeDial` 鼠标拖拽/滚轮棘轮调时旋钮。
- **C# 同构核心引擎、SQLite WAL 仓储、Windows DPAPI 凭据加密与双模同步**：
  - `GuoQianDesk.Core` 100% 对齐 `v1.0.1` 全部 26 项审计加固（跨平台 IANA/Windows 时区换算、寿星二十四节气七十二候与农历缓存、2024–2030 法定调休、月末锚点循环推进、一句话自然语言全部 6 项边界解析）；
  - 本地 `Microsoft.Data.Sqlite` WAL 仓储（Schema `v2` `ON UPDATE CASCADE`、零幽灵行撤销、句柄池即时清理防 NTFS 文件锁、`VACUUM INTO` 原子目录迁移与已有库加载/备份覆盖保护、兼容服务端 `guoqian-backup-v1` JSON 导入导出）；
  - 基于 Windows **DPAPI（`ProtectedData` 当前用户级加密）** 的 JWT 凭据保险库、离线 `Outbox` 增量 `/sync/pull` + `/sync/push`、永久错误隔离恢复池与单机数据一键拓扑合并上云。
- **双平台统一 CI / 无头 2x Retina 视觉快照与同源 Release 流水线**：
  - `.github/workflows/ci-and-release.yml` 升级为 `macos-15` + `windows-latest` 并行测试、无头窗口几何自检（`--verify-window-mechanics`）、2x Retina WPF 快照渲染（`--render-snapshots`）及统一双平台 GitHub Release 产物发布（同时产出 `GuoQianDesk-macOS-arm64.zip` 与 `GuoQianDesk-Windows-x64.zip`）。

## [1.0.1] - 2026-12-17

### 修复与加固（Fixed & Hardened — 26 项全量审计闭环）
- **原生窗口、输入焦点与无冲突热键**：
  - 挂载标准 AppKit 隐藏式 `NSApp.mainMenu`，彻底恢复 `.accessory` 模式下全局输入框的 `⌘C / ⌘V / ⌘X / ⌘A / ⌘Z / ⌘⇧Z` 快捷键响应；
  - 拆分桌面贴纸（`desktopStage`）与顶部菜单栏弹窗（`popoverStage`）独立折笺尺寸状态，修复跨入口切换导致的窗口卡死；
  - 壁纸层贴纸在输入框获焦或打开编辑弹窗/设置面板时自动激活中文输入法并临时抬升层级，文件选择器运行期间锁定菜单栏弹窗防意外收起；
  - 全局热键默认改为无冲突的 `⌃⌥G`（显隐贴纸）与 `⌃⌥K`（跟随当前光标所在显示器居中唤出速记，支持 `Esc` 关闭），并在设置页新增全局热键开关；修复贴纸拖至屏幕中部后 `dockedSide` 归位与 13 寸矮屏高度自适应钳制。
- **单机 SQLite 数据安全与完成日志一致性**：
  - 移除启动路径中的强制解包 `try!`，遇网盘未挂载或权限受限时自动安全回退至默认本地目录并横幅提示；
  - 更改单机目录检测到已有 `guoqian_local.sqlite` 时弹出「加载该目录现有数据 / 自动备份旧库后覆盖」确认框，目录迁移升级为 `wal_checkpoint` + `VACUUM INTO` 原子全表拷贝；
  - 修复 `importSnapshot` 完整恢复 `completions` 完成历史，并兼容导入果签 Web/服务端 `guoqian-backup-v1` JSON 备份；
  - 根除勾选撤销与软删后因残留 `completions` 产生的 `-900_000 - log.id` 幽灵已完成副本，补齐父子任务同刻完成级联撤销、循环任务 `plan_at`/`reminder_at` 同步推进与连续自然日 `streak` 计算；
  - 展卷态底部汇总橡皮擦升级为「无损收纳折叠本页已完成项」（不删库、不发远端 `task.delete`，完整保留顶部竹签与月历 `✓N` 完成统计，支持随时展开或摘回）。
- **联机 REST API v1 与离线 Outbox 增量同步**：
  - Schema 自动迁移至 `v2`（`task_tags` 与子任务 `ON UPDATE CASCADE`），修复新建带 `#标签` 任务在 `negID -> serverID` 主键晋升时的外键约束冲突与双份残留；
  - 修复 `drainOutbox` 对 `task.create (404)` 误判成功丢数据问题，新增 `is_permanent_error` 永久错误隔离池（杜绝 `400/409/424` 15 秒无限重放），并在设置页提供一键「改存至收集箱重试」与「放弃失败项」；
  - 修复 `fetchBaseline` 拉取 `scope=today` 时已打卡循环投影覆写 `pending` 循环母任务问题；
  - 补齐联机手札备注 `PATCH /api/v1/tasks/:id` 离线缓冲同步、软删「摘回」撤回队列/调用 `/restore` 远端还原、主键晋升同步重映射 `undoStack`，以及番茄专注自然结束入队 `focus.create`；
  - 修复 `CloudMergeService` 已存在父任务下新增子任务的 `localParentID -> remoteTaskID` 挂载与仅对 `ok == true` 项记录合并指纹；为打包 `Info.plist` 配置 `NSAppTransportSecurity` 以支持 Tailscale（`http://100.64.x.x`）自托管连接并细化 `URLError` 中文诊断。
- **解析器同构、120fps 性能、「四果铺」视觉宪法与 CI**：
  - 对齐 `QuickCaptureParser` 与上游 `shared/capture.ts` 全部 6 处边界（无前导空格 `周五截止`、`今晚8点` 20:00、`3200点` 防误吞与时长后置、`工作日` vs `法定工作日`、`每周一三五` 首日对齐、`~搁置` 与循环/日期正交归一）；
  - 将 `.onContinuousHover` 下沉至 `XuanGlassCardSurface` 内部 1pt 描边子层，内存预计算果袋预览与 `SolarAlmanac` 节气农历缓存，彻底消除鼠标滑动时的主线程高频 SQLite 查询；
  - 统一果袋计数口径（`全部` 严格等于分项之和）、竹签固定四槽竹节与纤细分隔牌、移除子任务迷你签外层胶囊底衬、修复最右侧「柠檬」果袋悬停扇形探卡越界裁切、完善编辑弹窗二次确认与全体清单选择、补齐系统 `accessibilityReduceMotion` 降级与无障碍动作；
  - GitHub Actions 升级至 `runs-on: macos-15`，加固 `release.sh` Semver/Git 校验与 `build_app.sh --arch arm64` 构建。

## [1.0.0] - 2026-12-17

### 新增（Added）
- **单卡三阶弹簧折笺桌面插件 + 顶部菜单栏签匣**：支持「贴边 `26×192pt` 竹签呼吸条 ↔ `368×364pt` 紧凑日签贴纸 ↔ `404×736pt` 展卷全览笺」无缝弹簧形变，提供「钉在桌面壁纸层不挡窗口」「全局悬浮置顶」「仅菜单栏常驻」三种驻留模式。
- **「四果铺 · 宣纸琉璃」原生视觉体系**：纯 SwiftUI `Canvas` 矢量重绘糖葫芦、网球、面包、柠檬四果（线稿/实色双态，`≤34pt` 单颗山楂，无果清单素圈与手盖微倾墨印），顶部立体竹签进度串 `ProgressSkewerView` 与飞果入签抛物线动效，宣纸微噪点毛玻璃材质与光标追光 `1pt` 琉璃切边。
- **触感微拟物交互组件库（Tactile Physical-Metaphor Suite）**：`EraserDeletePill` 软胶橡皮擦滑轨、`CoinSlotActionPill` 3D 鎏金果币入槽变 `✓`、`ZipperFocusCapsule` 黄铜细齿拉链番茄专注舱、`FrostedBasketPocket` 半透明磨砂果袋悬停扇形探卡、`ElementalThemeSwitcher` 三态氛围胶囊、`TearOffDayBadge` 手撕台历日牌与 `HapticTimeDial` 触控板棘轮调时旋钮。
- **单机本地 ↔ 联机自托管双模式自由切换**：单机原生 `SQLite3` WAL 持久化与自选网盘目录/JSON 备份；联机兼容果签 REST API v1 离线 Outbox 增量同步与单机数据一键拓扑合并上云。
- **同构核心领域引擎**：一句话自然语言分词解析器、支持月末锚点恢复与中国法定调休的循环推进引擎、2000–2099 二十四节气七十二候与农历速算。
