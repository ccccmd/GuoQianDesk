# 果签 · GuoQianDesk（macOS & Windows 双平台原生桌面版）

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14.0%2B_(Apple_Silicon)-1E1B17?logo=apple&logoColor=white" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/Windows-10_%2F_11_(x64_Single_File)-0078D4?logo=windows11&logoColor=white" alt="Windows 10/11" />
  <img src="https://img.shields.io/badge/macOS_Core-Swift_6_%2B_AppKit_%2B_SwiftUI-F05138?logo=swift&logoColor=white" alt="Swift 6" />
  <img src="https://img.shields.io/badge/Windows_Core-.NET_8_%2B_WPF_%2B_Win32-512BD4?logo=dotnet&logoColor=white" alt=".NET 8 WPF" />
  <img src="https://img.shields.io/badge/Storage-本机保存_%2B_自有服务器云同步-C23A2E" alt="Dual Storage" />
  <img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="MIT License" />
</p>

> **现代极简常驻桌面的日历与待办应用——macOS 与 Windows 同仓单主线维护，功能同步演进。**  
> 基于「果签 GuoQian」数据生态与 **`Atlas / Lumina` 现代极简灵动岛胶囊设计** 打造的 **macOS（Swift 6 + AppKit/SwiftUI）与 Windows 10/11（.NET 8 + WPF/Win32）纯原生桌面插件**。坚持 **零 Electron / 零 WebView** 极低内存开销、**顶栏中央「灵动岛」流光状态胶囊**、**无卡片嵌套的扁平高信噪比界面** 与 **一眼即懂的直白中文文案**，支持 **仅保存在本机（免登录开箱即用）** 与 **连接自有服务器多设备云同步** 自由切换。

- **项目**（糖葫芦图标）—— 大目标拆分子任务、按顺序推进的顺序任务、已完成项目自动归档
- **习惯**（网球图标）—— 一键设定重复周期（每天 / 工作日 / 法定工作日 / 每周 / 每月）+ 近 14 天打卡记录
- **日常**（面包图标）—— 按上午 / 下午 / 晚上分组的日常小事 + 连续 7 天完成进度
- **逾期**（柠檬图标）—— 自动汇总过期未做事项 + 「拆出 5 分钟第一步」轻松开始与逐条快速处理

---

## 目录

1. [双端界面与交互预览](#一双端界面与交互预览)
2. [快速安装与源码构建](#二快速安装与源码构建)
3. [数据保存方式与服务端联机配置指南](#三数据保存方式与服务端联机配置指南)
4. [核心产品与交互特性](#四核心产品与交互特性)
5. [双平台快捷键与一句话快速输入](#五双平台快捷键与一句话快速输入)
6. [单仓双原生工程架构与发布规范](#六单仓双原生工程架构与发布规范)

---

## 一、双端界面与交互预览

### 1. macOS 原生端（AppKit `NSPanel` + SwiftUI 现代温润极简界面）
| 六套 OKLCH 温润和谐主题全景（温润瓷白 · 雾透冰青 · 茗烟苔青 · 暖砂琥珀 · 灯下曜石 · 星夜黛蓝） |
| :---: |
| ![macOS 六套 OKLCH 温润和谐主题全景](docs/screenshots/six-themes-showcase.png) |

| 现代极简日期选择器 · 24 小时时间选择器 · 任务右键快捷菜单 · 菜单栏快捷面板 |
| :---: |
| ![macOS 全定制选择器与菜单](docs/screenshots/bespoke-pickers-and-menus.png) |

| 简洁小窗（同色系灵动岛 + 无框周历 + 零遮挡新建坞） | 展开大窗（灵动岛专注计时 + 分类筛选） | 灯下曜石深色模式（Lumina Dark） |
| :---: | :---: | :---: |
| ![macOS 小窗口](docs/screenshots/compact-sticker.png) | ![macOS 展开大窗口](docs/screenshots/expanded-folio.png) | ![macOS 灯下曜石](docs/screenshots/ember-night.png) |

| 灵动岛下拉同色系四果进度与专注悬浮卡 | 四栏「设置」面板（外观 / 窗口 / 数据与同步 / AI与日历） |
| :---: | :---: |
| ![macOS 灵动岛悬浮控制卡](docs/screenshots/incense-zen.png) | ![macOS 设置面板](docs/screenshots/settings-studio-appearance.png) |

| AI 批量添加待办与子任务拆分 | 顶部倒数日 + 日历时间轴 + 重要紧急四象限 |
| :---: | :---: |
| ![macOS AI 批量添加待办](docs/screenshots/ai-composer.png) | ![macOS 倒数日与四象限](docs/screenshots/quadrant-countdown.png) |

### 2. Windows 10 / 11 原生端（.NET 8 + WPF Vector + Win32 单文件便携版）
| 简洁小窗（同色系灵动岛 + 无框周历 + 零遮挡新建坞） | 展开大窗（无框月历 + 灵动岛专注计时 + 分类胶囊） | 灯下曜石深色模式（Lumina Dark） |
| :---: | :---: | :---: |
| ![Windows 小窗口](docs/screenshots/win-compact-sticker.png) | ![Windows 展开大窗口](docs/screenshots/win-expanded-folio.png) | ![Windows 灯下曜石](docs/screenshots/win-ember-night.png) |

| 灵动岛下拉同色系四果进度与专注悬浮卡（WPF） | 二十四节气纪念章（WPF） |
| :---: | :---: |
| ![Windows 灵动岛悬浮卡](docs/screenshots/win-incense-zen.png) | ![Windows 节气纪念章](docs/screenshots/win-seal-cabinet.png) |

| AI 批量添加待办与拆分（WPF） | 顶部倒数日 + 日历时间轴 + 重要紧急四象限（WPF） |
| :---: | :---: |
| ![Windows AI 批量添加待办](docs/screenshots/win-ai-composer.png) | ![Windows 倒数日与四象限](docs/screenshots/win-quadrant-countdown.png) |

| 四类专属视图（WPF 项目看板 · 打卡记录 · 分时段 · 逾期清理） |
| :---: |
| ![Windows 四类专属视图](docs/screenshots/win-four-fruit-ateliers.png) |

---

## 二、快速安装与源码构建

### 方式一：下载预编译免安装发行包
前往 [GitHub Releases](https://github.com/ccccmd/GuoQianDesk/releases) 下载对应平台最新发行包：
- **macOS（Apple Silicon, macOS 14.0+）**：下载 `GuoQianDesk-macOS-arm64.zip`，解压后将 `GuoQianDesk.app` 拖入 `/Applications` 双击运行（首次打开如遇系统安全提示，可在终端执行 `xattr -cr /Applications/GuoQianDesk.app`）。
- **Windows（x64, Windows 10 / 11）**：下载 `GuoQianDesk-Windows-x64.zip`，解压后直接双击单文件 **`GuoQianDesk.exe`** 即可运行（已内置 `.NET 8` 与 SQLite 运行时，无需额外安装环境）。

### 方式二：从源码一行构建

**macOS（仅需 Command Line Tools，无需完整 Xcode）：**
```bash
git clone https://github.com/ccccmd/GuoQianDesk.git
cd GuoQianDesk
swift run GuoQianDeskTestRunner
bash scripts/build_app.sh
open dist/GuoQianDesk.app
```

**Windows 10 / 11（仅需 `.NET 8 SDK`）：**
```powershell
git clone https://github.com/ccccmd/GuoQianDesk.git
cd GuoQianDesk
pwsh -File windows/scripts/build_windows.ps1
Start-Process dist\win-x64\GuoQianDesk.exe
```

---

## 三、数据保存方式与服务端联机配置指南

`GuoQianDesk` 原生支持 **「仅保存在本机」** 与 **「云端同步」** 两种方式，随时可在设置（`⌘,` / `Ctrl+,`）中无缝切换。

### 3.1 仅保存在本机（默认免登录开箱即用）
- 所有数据保存在本地 SQLite 文件中，无需部署任何后端服务器。
- **支持更改本地保存文件夹**：可将本地数据文件夹改到 `iCloud Drive`、`OneDrive`、`Dropbox` 或 `坚果云` 同步目录中（检测到文件夹已有数据时，支持选择「使用该文件夹现有数据」或「备份旧文件并用当前数据覆盖」）。
- **备份导入导出**：导出的 JSON 备份文件与果签服务端 `guoqian-backup-v1` 格式完全兼容。

### 3.2 云端同步模式（与果签服务端网页端 / 手机端多设备实时互通）
桌面端内置完整的果签 **REST API v1** 增量同步客户端（`/api/v1/health`、`/auth/*`、`/workspace/state`、`/sync/pull`、`/sync/push`）及本地离线自动补推队列：
- **服务端零代码修改、无需配置 CORS**：直接连接现有的果签 `server` 即可与网页端、手机端实时同步。
- **登录凭证系统级加密**：登录令牌分别加密保存在 **macOS 钥匙串（Keychain）** 与 **Windows DPAPI** 中。

#### （1）三种网络接入方式
为保护账号安全，桌面端对服务器地址执行严格校验（**不自动跟随 `301/302/307` 重定向**，请直接填写最终根地址）：

| 部署场景 | 服务器地址填写示例 | HTTPS 要求 | 桌面端配置要点 |
| :--- | :--- | :--- | :--- |
| **公网云服务器（绑定域名）** | `https://todo.yourdomain.com` | **必须 HTTPS**（拦截公网明文 `http://`） | 直接填入 `https://` 根地址 |
| **Tailscale / ZeroTier 异地组网或局域网 NAS** | `http://100.x.y.z:1226`<br>`http://192.168.x.x:1226` | 允许内网 HTTP（自动识别 `192.168.*`、`10.*`、`172.16-31.*`、Tailscale `100.64-127.*`、`.local`） | 在设置中勾选 **「允许局域网或内网连接（HTTP）」** |
| **本机开发联调** | `http://127.0.0.1:8787` | 无需 | 直接连接 |

#### （2）果签服务端部署（Docker Compose 一键启动）
在果签主仓库（含 `server/`、`web/`、`shared/`、`Dockerfile`、`docker-compose.yml`）根目录下执行：

```bash
# 1. 创建持久化数据目录，并赋权给容器内非 root 的 node 用户 (uid 1000)
mkdir -p ./data
sudo chown -R 1000:1000 ./data

# 2. 创建生产环境 .env 密钥文件（GUOQIAN_JWT_SECRET 为必填项）
cat > .env <<EOF
GUOQIAN_JWT_SECRET=$(openssl rand -hex 32)
GUOQIAN_AI_KEY_SECRET=$(openssl rand -hex 32)
GUOQIAN_BACKUP_KEEP=14
EOF
chmod 600 .env

# 3. 构建并后台启动容器（默认宿主机 1226 端口映射容器内 8787 端口）
docker compose up -d --build

# 4. 验证服务运行状态（返回 {"ok":true,...} 即就绪）
curl http://127.0.0.1:1226/api/v1/health
```

**裸机直接运行（无需 Docker，仅需 Node.js ≥ 22 内置 `node:sqlite`）：**
```bash
cd server && npm ci
GUOQIAN_JWT_SECRET="$(openssl rand -hex 32)" PORT=8787 npm start
```

#### （3）公网 HTTPS 反向代理与关闭公开注册
1. **配置 HTTPS 反向代理（Caddy / Nginx）**：将域名 HTTPS 流量转发至 `127.0.0.1:1226`（例如 Caddyfile 仅需两行：`todo.yourdomain.com` + `reverse_proxy 127.0.0.1:1226`），并在 `.env` 中开启代理解析：
   ```env
   GUOQIAN_BEHIND_PROXY=1
   ```
2. **注册完成后关闭公开注册（推荐私人/家庭服务器开启）**：创建完自己的账号后，在 `.env` 追加以下配置并执行 `docker compose up -d`：
   ```env
   GUOQIAN_DISABLE_REGISTER=1
   ```
   此后陌生人注册将返回 `403`，已有账号登录与多端同步完全不受影响。

#### （4）服务端环境变量一览

| 环境变量 | 默认值 | 用途说明 |
| :--- | :--- | :--- |
| `GUOQIAN_JWT_SECRET` | 开发默认值 | **生产必改**（如 `openssl rand -hex 32`），用于签发登录令牌 |
| `PORT` | `8787` | 服务端监听端口（Docker Compose 默认映射宿主机 `1226:8787`） |
| `GUOQIAN_DB` | `server/data/guoqian.db` | 数据库文件路径（Compose 内为 `/data/guoqian.db`） |
| `GUOQIAN_BEHIND_PROXY` | 未开启 | 位于 Caddy / Nginx 反向代理后时设为 `1` |
| `GUOQIAN_DISABLE_REGISTER` | 未开启 | 设为 `1` 关闭新用户注册（自建服务器建好账号后建议开启） |
| `GUOQIAN_BACKUP_ENABLE` | `1`（开启） | 启动 15 秒后及每 24 小时自动生成数据库备份（设 `0` 关闭） |
| `GUOQIAN_BACKUP_KEEP` | `7` | 自动保留最近 `1–90` 份按日期命名的每日备份 |
| `GUOQIAN_AI_KEY_SECRET` | 回退至 JWT 密钥 | 单独加密服务端已保存的 AI 密钥 |
| `GUOQIAN_ALLOW_HOSTS` | 空 | 服务端 AI 接口允许访问的内网模型地址白名单（逗号分隔 `IP:端口`） |
| `GUOQIAN_CORS_ORIGINS` | 空 | 仅第三方 WebView 客户端需要时放行；原生桌面端与同源网页端无需配置 |

#### （5）桌面端登录与本地数据合并到云端
1. 在桌面端按下 `⌘,`（macOS）或 `Ctrl+,`（Windows）打开设置 → 进入「数据与同步」页。
2. 填入服务器地址（如 `https://todo.yourdomain.com` 或 `http://100.x.y.z:1226`，**无需**加 `/api/v1`；内网 HTTP 勾选允许开关）→ 点击 **「测试连接」**。
3. 登录或注册账号（服务端自动同步账号时区，桌面端「今天」与循环任务严格按账号时区对齐）。
4. 若此前在本地已有待办、子任务或自建清单，点击 **「将本地数据合并到云端」** 即可一键上传；断网期间的一切修改会自动暂存本地，恢复联网后自动同步。

---

## 四、核心产品与交互特性

1. **120Hz 丝滑窗口变形、四种窗口形态与三种显示方式**
   - **四种形态丝滑切换**：屏幕边缘侧边栏（`26×192`）↔ 迷你专注计时条（`186×38`）↔ 小窗口（`368×364`）↔ 展开大窗口（`404×576`），采用零视图销毁单主干舞台与 ProMotion `120Hz` / WPF `CompositionTarget.Rendering` 逐帧贝塞尔变形（菜单栏面板打开时桌面窗口自动礼貌隐藏，避免出现双窗口重叠）。
   - **三种显示方式**：**固定在桌面**（不遮挡其他软件窗口）/ **始终置顶** / **仅菜单栏或系统托盘**（内置单实例锁防止重复多开）。
2. **直观好懂的分类体系与四类专属视图**
   - **项目（糖葫芦）**：拆分子任务、支持上下排序、`1/2/3` 顺序任务与已完成项目归档；
   - **习惯（网球）**：一键设置重复周期（每天 / 工作日 / 法定工作日 / 每周 / 每月）与近 14 天打卡记录；
   - **日常（面包）**：上午 / 下午 / 晚上分时段日常小事与连续 7 天完成进度；
   - **逾期（柠檬）**：自动归集过期未做事项，支持「拆出 5 分钟第一步」与卡片逐条快速处理；
   - 同时完整支持 **收集箱、待定事项、自定义颜色清单、未来 14 天日程、#标签与独立截止日、回收站还原**。
3. **AI 批量添加待办、外部日历订阅与四象限视图**
   - **AI 批量识别与拆分子任务**：云同步模式自动复用服务端 AI，本地模式支持接入 DeepSeek / 通义千问 / Kimi / OpenAI / Claude / 本地 Ollama，未配 AI 时也可按行快速识别多条待办。
   - **时间轴与外部 `.ics` 日历同屏**：支持 `https://` / `webcal://` 飞书、iCloud、Outlook、课程表订阅与本地 `.ics` 文件导入，支持拖拽排期与调整时长。
   - **重要 × 紧急四象限**、**顶部倒数日/纪念日**、**自动安排今日空闲时间** 与 **今日小结 / 完成纪念卡导出**。
4. **精算双轨灵动岛胶囊、四果单徽勾选、零遮挡内联新建坞与三层光学景深主题（零音效打扰）**
   - 顶栏配备 **台历日期块（含农历/节气）** 与 **双轨进度环 + 四果微缩点灵动岛状态胶囊**（点击平滑展开四果本色分段进度与番茄专注悬浮控制卡）；
   - 任务行直接以所属四果（**线稿未做 → 实色做完**，无果清单为清单色素圈 → 墨印方章）作为唯一勾选徽标，搭配竖竹签串山楂子任务徽标与悬停 `[▶ 专注] [⋯]` 快捷操作；
   - 底部配备 **零遮挡两行内联新建待办坞**（整条点击即聚焦，聚焦后向下平滑展开 `日期 · 清单 · 优先级 · 详情` 属性栏，配备显式 **`[添加]`** 按钮与拼音输入法防误交保护）；
   - 内置 **温润瓷白、雾透冰青、茗烟苔青、暖砂琥珀、灯下曜石、星夜黛蓝** 六套三层物理景深（`wellBg < bg < card < cardRaised`）与双圈高光边圈主题，支持 `72%–98%` 窗口不透明度无级调节。

---

## 五、双平台快捷键与一句话快速输入

| 功能说明 | macOS 快捷键 | Windows 快捷键 |
| :--- | :--- | :--- |
| 全局显示 / 隐藏桌面窗口（可在设置中开关） | `⌃ + ⌥ + G` | `Ctrl + Alt + G` |
| 关闭当前弹窗，或将桌面窗口收起至菜单栏 / 托盘 | `⌘ + H` / `⌘ + W` | `Ctrl + H` / `Ctrl + W` / `Alt + F4` |
| 主页面一键聚焦底部「添加待办」输入框 | `⌘ + N` | `Ctrl + N` |
| 全局呼出「快速添加待办与搜索」 | `⌃ + ⌥ + K`（应用内 `⌘ + K`） | `Ctrl + Alt + K`（应用内 `Ctrl + K`） |
| 在「小窗口」与「展开大窗口」之间切换 | `⌘ + E` | `Ctrl + E` |
| 打开设置面板 | `⌘ + ,` | `Ctrl + ,` |

**一句话快速输入示例（点击底部「＋ 添加待办…」任意位置即展开 `日期 · 清单 · 优先级 · 详情` 内联属性栏，点击右侧「添加」或按回车即可提交）：**
```text
明早9点提交周会汇报 @项目 #工作 !! 45m     # 明天 09:00 · 项目 · #工作 · 紧急 · 预计 45 分钟
今晚8点整理桌面文件 #日常                   # 自动识别晚上 20:00
每周一三五 晚上8点慢跑30分钟 @习惯 #运动    # 自动设为每周一三五重复习惯
法定工作日 早上9点查看今日计划               # 自动跳过周末与法定节假日、跟随调休补班
周五截止 核对报销单 !                       # 设定本周五截止 · 优先级「重要」
学吉他 ~待定                                # 放进「待定」，暂不排入具体日期
```

---

## 六、单仓双原生工程架构与发布规范

`GuoQianDesk` 沿单一 `main` 主线同源维护 macOS 与 Windows 双原生工程，以根目录 [`VERSION`](VERSION) 与 [`CHANGELOG.md`](CHANGELOG.md) 作为唯一版本真源：

```text
GuoQianDesk/
├── VERSION                          # 双平台统一版本号（当前 3.1.0）
├── CHANGELOG.md                     # 双平台版本演进日志
├── Package.swift                    # macOS Swift 6 工程清单
├── Sources/
│   ├── GuoQianDeskCore/             # macOS 数据模型、SQLite 存储、Keychain、自然语言解析、日历订阅与云同步
│   ├── GuoQianDesk/                 # macOS 120Hz 丝滑窗口变形、六套三层光学景深主题与全定制交互控件
│   └── GuoQianDeskTestRunner/       # macOS 18 套跨时区自动化回归测试（537 项断言）
├── windows/
│   ├── GuoQianDesk.sln              # Windows .NET 8 解决方案
│   ├── GuoQianDesk.Core/            # C# 同构数据模型、SQLite、DPAPI 与增量同步
│   ├── GuoQianDesk.Windows/         # WPF 丝滑变形悬浮窗、四类专属视图与定制快捷弹层
│   ├── GuoQianDesk.Tests/           # Windows 14 套自动化回归测试套件
│   └── scripts/build_windows.ps1    # Windows 单文件打包与自检脚本
├── scripts/
│   ├── build_app.sh                 # macOS Release 签名打包脚本
│   └── release.sh                   # 双平台版本号同步与发版打标脚本
└── .github/workflows/
    └── ci-and-release.yml           # macOS-15 + Windows-Latest 并行测试构建与统一 GitHub Release 发布
```

推送 `vX.Y.Z` 标签后由 GitHub Actions 自动完成双端测试、构建并汇总发布：
```bash
bash scripts/release.sh 3.1.0 "120Hz 丝滑窗口变形、三层光学景深与全站细节精修"
```

## License

基于 [MIT License](LICENSE) 开源。
