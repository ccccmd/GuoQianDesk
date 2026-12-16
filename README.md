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
- **柠檬**（柠檬黄）—— 积压酸任务：拖得越久左缘柠檬晕染越深，趁早挤掉

---

## 界面与交互预览

| 紧凑桌面贴纸（宣纸昼光 · 竹签 + 7日折页周历） | 展卷全览笺（6×7 节气月历 + 拉链专注舱 + 磨砂果袋） | 炉火夜读暗色主题（微火苗粒子 + 软胶橡皮擦滑轨） |
| :---: | :---: | :---: |
| ![紧凑桌面贴纸](docs/screenshots/compact-sticker.png) | ![展卷全览笺](docs/screenshots/expanded-folio.png) | ![炉火夜读](docs/screenshots/ember-night.png) |

---

## 核心特性

### 1. 单卡三阶弹簧折笺 + 三种桌面驻留形态
- **三阶连续弹簧形变**：在同一张无边框透明 `NSPanel` 内丝滑切换 **`26pt` 贴边竹签呼吸感应条 ↔ `344×340pt` 紧凑日签贴纸 ↔ `382×660pt` 展卷全览笺**。
- **写代码零遮挡驻留**：支持 **「钉在桌面壁纸层（`kCGDesktopIconWindowLevel + 1`，像原生桌面贴纸一样静卧壁纸之上、绝不遮挡编辑器或浏览器）」**、**「全局悬浮置顶」** 与 **「仅顶部菜单栏常驻」** 一键切换，不污染 Dock 与 `⌘ + Tab`。
- **光标追光宣纸琉璃切边**：底层采用 `NSVisualEffectView` 实时透射桌面壁纸柔和散景，中层铺宣纸细纤维肌理（支持 `60%–98%` 通透度无极调节），顶层 `1pt` 琉璃边框随鼠标角度产生细腻光学折射。

### 2. 触感微拟物组件库（Tactile Physical-Metaphor Suite）
融合现代精工 UI 与真实物理桌面隐喻，所有滑轨均同时支持 **「按住跟手推拉（物理粒子 + MacBook Force Touch 触控板震动）」** 与 **「单击/双击极速触发」**：
- **「抹去」朱砂软胶橡皮擦胶囊（`EraserDeletePill`）**：向右推动 3D 倒角软胶橡皮块，前缘实时擦净黑色墨字并散落重力橡皮屑微粒子（配合底部层叠弹簧小笺可随时一键「摘回」）。
- **「果币入槽」3D 鎏金铜钱滑轨（`CoinSlotActionPill`）**：推动浮雕方孔鎏金果币滑过深色内凹轨道，抵达右侧窄槽时绕 Y 轴作 `84°` 3D 透视侧转落入槽内，窄槽随即弹性变形点亮为翠绿 `✓` 完成印记。
- **「封签」黄铜细齿拉链专注舱（`ZipperFocusCapsule`）**：拉动竹节黄铜拉头，上下敞开的链齿沿正弦曲线逐颗咬合锁定，揭幕番茄专注倒计时并联动顶部菜单栏实时显示剩余时间。
- **磨砂宣纸果袋「悬停扇形探卡」（`FrostedBasketPocketBar`）**：鼠标悬停在糖葫芦/网球/面包/柠檬任一果袋上，袋内待办小笺按 `-7.5° / 0° / +8°` 物理弹簧扇形探出预览。
- **昼 · 宣纸 / 夜 · 炉火 / 窗 · 琉璃 元素辉光胶囊 + 手撕台历日牌 + 触控板棘轮调时旋钮**。

### 3. 单机本地 ↔ 联机自托管双模式自由切换
- **单机本地模式（默认开箱即用，免注册登录）**：
  - 基于 macOS 系统内置 `libsqlite3`（WAL 模式）毫秒级实时持久化；
  - 支持**自选任意本地存储文件夹**（如 `iCloud Drive`、`Dropbox`、`坚果云` 同步目录）与标准 JSON 全量备份导入/导出。
- **联机网络存储模式（100% 兼容果签服务端 REST API v1）**：
  - 支持填入任意自托管果签服务地址（公网强制 HTTPS，局域网 / Tailscale 支持勾选自托管 HTTP 许可，内置延迟探活灯），JWT 令牌安全存入 **macOS 系统钥匙串（Keychain）**；
  - 内置离线 `Outbox` 变更队列与 `/api/v1/sync/pull` + `/sync/push` 增量同步引擎（支持离线连续建父子任务的 `temp_id` 级联映射），断网照常记签勾选，联网静默补发；
  - **单机数据一键合并上云**：从单机切换联机后，推动「果币入槽」滑轨即可将单机积攒的四果任务、子任务串、自建清单与标签按拓扑顺序幂等合并至云端账号（内置 SHA-256 指纹防重）。

### 4. 一句话自然语言水彩荧光笔速记 & 二十四节气月历
- **实时分词高亮胶囊**：输入 `明早9点半组会汇报 @糖葫芦 #科研 !! 45分钟` 或 `每周一三五 晚8点挥拍`，框上即时绽开斜切水彩荧光笔识别胶囊，回车果子直接串上今日竹签。
- **二十四节气七十二候 + 法定调休月历**：内置 2000–2099 寿星天文常数节气速算、系统农历初一/十五/传统节日与 2024–2030 法定休/班角标；循环引擎完整支持「每月 31 号二月夹逼至 28 号、三月自动恢复 31 号」锚点机制与工作日顺延。

---

## 安装与从源码一行构建

### 方式一：下载预编译免安装版
前往 [GitHub Releases](https://github.com/ccccmd/GuoQianDesk/releases) 下载最新 `GuoQianDesk-macOS-arm64.zip`，解压后双击 `GuoQianDesk.app`（或拖入 `/Applications`）即可运行。

> 若首次打开提示未签名开发者，可在终端执行一次：`xattr -cr /Applications/GuoQianDesk.app`

### 方式二：从源码一行命令构建（无需完整 Xcode，仅需 Command Line Tools）

```bash
git clone https://github.com/ccccmd/GuoQianDesk.git
cd GuoQianDesk

# 运行全套核心领域引擎与 SQLite 自包含测试
swift run GuoQianDeskTestRunner

# 编译 Release 二进制、自动绘制高清四果图标并签名打包 .app
bash scripts/build_app.sh
open dist/GuoQianDesk.app
```

---

## 快捷键与一句话速记语法

| 快捷键 / 操作 | 功能说明 |
| :--- | :--- |
| `⌘ + ⇧ + G`（全局） | 在任意应用中一键显示 / 隐藏果签桌面贴纸 |
| `⌘ + ⇧ + K`（全局） | 在屏幕中央唤出独立「一句话灵动速记胶囊」，回车即记即隐 |
| `⌘ + E`（面板内） | 在「紧凑日签贴纸」与「6×7 展卷全览笺」之间弹簧切换 |
| `⌘ + ,`（面板内） | 打开单机/联机存储切换、本地目录迁移与外观氛围设置舱 |
| 状态栏图标左键 / 右键 | 左键弹出菜单栏果签匣；右键快速切换桌面驻留层级与同步模式 |

**一句话速记示例**：
```text
明早9点提交实验图表 @糖葫芦 #论文 !! 45m   # 计划明天 09:00 · 糖葫芦篮 · #论文 · 急 · 45分钟
每周一三五 晚上8点有氧慢跑 #运动           # 自动归入网球循环篮 · 每周一三五 20:00
工作日 早上9点晨会理签 @面包               # 法定工作日循环（自动跳过周末与法定节假日）
周五截止 终稿校对 !                        # 死线落本周五 · 要紧火候
```

---

## 多版本发布规范

仓库以根目录 [`VERSION`](VERSION) 与 [`CHANGELOG.md`](CHANGELOG.md) 作为唯一版本真源，配合 GitHub Actions（[`.github/workflows/ci-and-release.yml`](.github/workflows/ci-and-release.yml)）维护多版本演进：

```bash
# 跑通测试门禁 -> 更新版本号 -> 重新签名打包 -> 打语义化 Tag 并发布 GitHub Release
bash scripts/release.sh 1.1.0 "新增特性与优化说明"
```

## License

基于 [MIT License](LICENSE) 开源。把每一天的琐碎小事，串成亮晶晶的四果签！
