# 果签桌面端 · GuoQianDesk

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14.0%2B_(Apple_Silicon)-1E1B17?logo=apple&logoColor=white" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/Swift_6.0-AppKit_%2B_SwiftUI_Canvas-F05138?logo=swift&logoColor=white" alt="Swift 6" />
  <img src="https://img.shields.io/badge/Storage-SQLite3_Local_%2B_GuoQian_Cloud_Sync-C23A2E" alt="Dual Storage" />
  <img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="MIT License" />
</p>

> **把日子串起来，贴在桌面上。**  
> 基于「果签 GuoQian · 四果铺」设计体系打造的 **macOS 纯原生宣纸琉璃日历与待办桌面插件**（零 Electron / WebView 内存开销，隐藏时 `0%` CPU/GPU 占用；免完整 Xcode，仅需 macOS Command Line Tools 一行命令直出签名 `.app`）。

- **糖葫芦**（山楂红）—— 项目串：把一件大事拆成几颗小果，串在一根竖竹签上，点亮一颗少一颗
- **网球**（荧光黄绿）—— 循环事：每天、每周、法定工作日，来回对打不断拍
- **面包**（麦棕）—— 日常口粮：每天例行的小事，连做七天新鲜出炉
- **柠檬**（柠檬黄）—— 积压酸任务：拖得越久左缘柠檬晕染越深，满 7 天亮出「酸 N 天」提醒趁早挤掉

---

## 界面与交互预览

| 紧凑桌面贴纸（宣纸昼光 · 竹签 + 7日折页周历） | 展卷全览笺（6×7 节气月历 + 拉链专注舱 + 磨砂果袋） | 炉火夜读暗色主题（微火苗粒子 + 软胶橡皮擦滑轨） |
| :---: | :---: | :---: |
| ![紧凑桌面贴纸](docs/screenshots/compact-sticker.png) | ![展卷全览笺](docs/screenshots/expanded-folio.png) | ![炉火夜读](docs/screenshots/ember-night.png) |

---

## 核心特性

### 1. 单卡三阶弹簧折笺 + 三种桌面驻留形态
- **三阶连续弹簧形变**：桌面贴纸与菜单栏弹窗各自独立持有尺寸阶段，丝滑切换 **`26×192pt` 贴边竹签呼吸感应条 ↔ `368×364pt` 紧凑日签贴纸 ↔ `404×736pt` 展卷全览笺**（自动适配 13 寸等矮屏幕防遮挡）。
- **写代码零遮挡驻留**：支持 **「钉在桌面壁纸层（`kCGDesktopIconWindowLevel + 1`，静卧壁纸之上不挡窗口，点击输入框或弹出编辑层时自动激活中文输入法与焦点）」**、**「全局悬浮置顶」** 与 **「仅顶部菜单栏常驻」** 一键切换，不污染 Dock 与 `⌘ + Tab`。
- **局部隔离追光宣纸琉璃切边**：底层采用 `NSVisualEffectView` 实时透射桌面壁纸柔和散景，中层铺宣纸细纤维肌理（支持 `60%–98%` 通透度无极调节），顶层 `1pt` 琉璃边框在独立子图层追踪光标折射（业务列表 `0` 重绘开销，支持系统「减弱动态效果」自动降级）。

### 2. 触感微拟物组件库（Tactile Physical-Metaphor Suite）
融合现代精工 UI 与真实物理桌面隐喻，所有滑轨均同时支持 **「按住跟手推拉（物理粒子 + MacBook Force Touch 触控板震动）」**、**「单击极速触发」** 与 **「VoiceOver 读屏无障碍动作」**：
- **「抹去」朱砂软胶橡皮擦胶囊（`EraserDeletePill`）**：向右推动 3D 倒角软胶橡皮块，前缘实时擦净黑色墨字并散落重力橡皮屑微粒子——展卷态底部橡皮擦将本页已完成项**无损收纳折叠**（完整保留顶部竹签与月历 `✓N` 完成统计），单条编辑卡内的橡皮擦执行可一键「摘回」的回收站软删。
- **「果币入槽」3D 鎏金铜钱滑轨（`CoinSlotActionPill`）**：推动浮雕方孔鎏金果币滑过胡桃松烟墨漆导轨，抵达右侧窄槽时绕 Y 轴作 `84°` 3D 透视侧转落入槽内，窄槽随即弹性变形点亮为青玉 `✓` 完成印记。
- **「封签」黄铜细齿拉链专注舱（`ZipperFocusCapsule`）**：拉动竹节黄铜拉头，上下敞开的链齿逐颗咬合锁定，揭幕番茄专注倒计时并联动顶部菜单栏实时显示剩余时间，自然结束时自动记入联机专注记录（`focus.create`）。
- **磨砂宣纸果袋「悬停扇形探卡」（`FrostedBasketPocketBar`）**：鼠标悬停在糖葫芦/网球/面包/柠檬任一果袋上，袋内待办小笺按物理弹簧扇形探出预览（计数与当前选中日严格同源，边缘果袋自动内收防越界）。
- **昼 · 宣纸 / 夜 · 炉火 / 窗 · 琉璃 元素辉光胶囊 + 手撕台历日牌 + 触控板棘轮调时旋钮**。

### 3. 单机本地 ↔ 联机自托管双模式自由切换
- **单机本地模式（默认开箱即用，免注册登录）**：
  - 基于 macOS 系统内置 `libsqlite3`（WAL 模式 + 原子级 `VACUUM INTO` 备份）毫秒级实时持久化，网盘未挂载时自动安全回退绝不崩溃；
  - 支持**自选任意本地存储文件夹**（如 `iCloud Drive`、`Dropbox`、`坚果云` 同步目录，检测到已有库时弹窗询问「加载现有数据」或「自动备份后覆盖」），并双向兼容桌面快照与服务端 `guoqian-backup-v1` JSON 备份导入/导出。
- **联机网络存储模式（100% 兼容果签服务端 REST API v1）**：
  - 支持填入任意自托管果签服务地址（公网强制 HTTPS，局域网 / Tailscale `100.64.x.x` 支持勾选自托管 HTTP 许可，内置延迟探活灯），JWT 令牌安全存入 **macOS 系统钥匙串（Keychain）**；
  - 内置离线 `Outbox` 变更队列、永久错误隔离恢复池（支持一键「改存至收集箱重试」）、手札备注离线缓冲同步、软删「摘回」远端还原以及 `/api/v1/sync/pull` + `/sync/push` 增量同步引擎；
  - **单机数据一键合并上云**：推动「果币入槽」滑轨即可将单机积攒的四果任务、子任务串（含已存在父任务下的新增子任务）、自建清单与标签按拓扑顺序幂等合并至云端账号。

### 4. 一句话自然语言水彩荧光笔速记 & 二十四节气月历
- **实时分词高亮胶囊**：输入 `明早9点半组会汇报 @糖葫芦 #科研 !! 45分钟`、`今晚8点复盘` 或 `每周一三五 晚8点挥拍`，框上即时绽开水彩荧光笔识别胶囊，回车果子直接串上今日竹签。
- **二十四节气七十二候 + 法定调休月历**：内置 2000–2099 寿星天文常数节气速算（带月度内存缓存）、系统农历初一/十五/传统节日与 2024–2030 法定休/班角标；循环引擎完整支持月末锚点恢复（1 月 31 日 -> 2 月 28 日 -> 3 月 31 日）与工作日顺延。

---

## 安装与从源码一行构建

### 方式一：下载预编译免安装版
前往 [GitHub Releases](https://github.com/ccccmd/GuoQianDesk/releases) 下载最新 `GuoQianDesk-macOS-arm64.zip`，解压后双击 `GuoQianDesk.app`（或拖入 `/Applications`）即可运行。

> 若首次打开提示未签名开发者，可在终端执行一次：`xattr -cr /Applications/GuoQianDesk.app`

### 方式二：从源码一行命令构建（无需完整 Xcode，仅需 Command Line Tools）

```bash
git clone https://github.com/ccccmd/GuoQianDesk.git
cd GuoQianDesk

# 运行全套核心领域引擎、SQLite 迁移与离线同步协议自包含测试
swift run GuoQianDeskTestRunner

# 编译 Release (arm64) 二进制、自动绘制高清四果图标并签名打包 .app
bash scripts/build_app.sh
open dist/GuoQianDesk.app
```

---

## 快捷键与一句话速记语法

| 快捷键 / 操作 | 功能说明 |
| :--- | :--- |
| `⌃ + ⌥ + G`（全局，可开关） | 在任意应用中一键显示 / 隐藏果签桌面贴纸（不抢占 Finder `⌘⇧G`） |
| `⌃ + ⌥ + K`（全局，可开关） | 在当前光标所在屏幕中央唤出「一句话灵动速记胶囊」，回车即记、`Esc` 即隐 |
| `⌘ + E`（面板内） | 在「紧凑日签贴纸」与「6×7 展卷全览笺」之间弹簧切换 |
| `⌘ + ,`（面板内） | 打开单机/联机存储切换、本地目录迁移与外观氛围设置舱 |
| `⌘ + C / V / X / A / Z` | 全局速记框、手札编辑框与设置输入框完整支持标准剪贴板与撤销/重做 |
| 状态栏图标左键 / 右键 | 左键即时弹出菜单栏果签匣；右键快速切换桌面驻留层级与同步模式 |

**一句话速记示例**：
```text
明早9点提交实验图表 @糖葫芦 #论文 !! 45m   # 计划明天 09:00 · 糖葫芦篮 · #论文 · 急 · 45分钟
今晚8点整理实验记录 #日常                   # 自动识别晚间 20:00（而非早上 08:00）
每周一三五 晚上8点有氧慢跑 #运动           # 自动归入网球循环篮并对齐最近命中周几 20:00
工作日 早上9点晨会理签 @面包               # 周一至周五循环
法定工作日 9点半日报                       # 法定工作日循环（自动跳过周末与节假日、跟随调休补班）
周五截止 终稿校对 !                        # 死线落本周五 · 要紧火候
```

---

## 多版本发布规范

仓库以根目录 [`VERSION`](VERSION) 与 [`CHANGELOG.md`](CHANGELOG.md) 作为唯一版本真源，配合 GitHub Actions（[`.github/workflows/ci-and-release.yml`](.github/workflows/ci-and-release.yml)）维护多版本演进：

```bash
# 校验 Semver 与工作区干净度 -> 跑通测试门禁 -> 签名打包 -> 打 Tag 并发布 GitHub Release
bash scripts/release.sh 1.0.1 "全面审计加固与跨端同步一致性升级"
```

## License

基于 [MIT License](LICENSE) 开源。把每一天的琐碎小事，串成亮晶晶的四果签！
