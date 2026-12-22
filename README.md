# 果签桌面端 · GuoQianDesk（macOS & Windows 双平台原生版）

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14.0%2B_(Apple_Silicon)-1E1B17?logo=apple&logoColor=white" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/Windows-10_%2F_11_(x64_Single_File)-0078D4?logo=windows11&logoColor=white" alt="Windows 10/11" />
  <img src="https://img.shields.io/badge/macOS_Core-Swift_6_%2B_AppKit_%2B_SwiftUI-F05138?logo=swift&logoColor=white" alt="Swift 6" />
  <img src="https://img.shields.io/badge/Windows_Core-.NET_8_%2B_WPF_%2B_Win32-512BD4?logo=dotnet&logoColor=white" alt=".NET 8 WPF" />
  <img src="https://img.shields.io/badge/Storage-SQLite3_Local_%2B_GuoQian_Cloud_Sync-C23A2E" alt="Dual Storage" />
  <img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="MIT License" />
</p>

> **把日子串起来，贴在桌面上——macOS 与 Windows 同仓单主线维护，功能同步演进。**  
> 基于「果签 GuoQian · 四果铺」设计体系（宣纸为底、墨为字、朱砂为印）打造的 **macOS（Swift 6 + AppKit/SwiftUI）与 Windows 10/11（.NET 8 + WPF/Win32）纯原生宣纸琉璃日历与待办桌面插件**。坚持 **零 Electron / 零 WebView** 内存开销，支持 **单机本地 SQLite** 与 **自托管果签服务端 REST API v1 增量同步** 自由切换。

- **糖葫芦**（山楂红 · 项目与子步骤）—— 项目真串子果重排、`◎●○` 线性延续链、满串拔签盖「收」印陈列架
- **网球**（荧光黄绿 · 循环习惯）—— 一键设定重复周期（每天/工作日/法定工作日/每周）+ 14 日打卡落点轨迹
- **面包**（麦棕 · 每日日常）—— 早/午/晚三炉暖麦方砖一键完成 + 连续 7 天切片面包金黄出炉
- **柠檬**（柠檬黄 · 逾期与破冰）—— 自动汇聚逾期待办 + 「拆出 5 分钟第一步 & 5 分钟微专注」零阻力起步

---

## 目录

1. [双端界面与交互预览](#一双端界面与交互预览)
2. [快速安装与源码构建](#二快速安装与源码构建)
3. [存储模式与服务端联机配置指南](#三存储模式与服务端联机配置指南)
4. [核心产品与交互特性](#四核心产品与交互特性)
5. [双平台快捷键与自然语言速记语法](#五双平台快捷键与自然语言速记语法)
6. [单仓双原生工程架构与发布规范](#六单仓双原生工程架构与发布规范)

---

## 一、双端界面与交互预览

### 1. macOS 原生端（AppKit `NSPanel` + SwiftUI `Canvas`）
| 紧凑桌面贴纸（晴窗竹影 · 竹签 + 7日折页周历） | 展卷全览笺（6×7 节气月历 + 拉链专注舱 + 磨砂果袋） | 炉火夜读暗色主题（微火苗粒子 + 软胶橡皮擦滑轨） |
| :---: | :---: | :---: |
| ![macOS 紧凑桌面贴纸](docs/screenshots/compact-sticker.png) | ![macOS 展卷全览笺](docs/screenshots/expanded-folio.png) | ![macOS 炉火夜读](docs/screenshots/ember-night.png) |

| 「宋式焚香」26 节点可破风拨烟流体专注幕 | 「四时印谱」二十四节气鎏金阴阳藏印匣 |
| :---: | :---: |
| ![macOS 宋式焚香专注幕](docs/screenshots/incense-zen.png) | ![macOS 二十四节气藏印匣](docs/screenshots/seal-cabinet.png) |

| AI 自然语言段落批量提炼与大目标拆解 | 置顶倒数日 + 真实时长 ICS 双车道光轴 + 科学四象限 |
| :---: | :---: |
| ![macOS 灵犀拟签台](docs/screenshots/ai-composer.png) | ![macOS 倒数签与四象限时间盒](docs/screenshots/quadrant-countdown.png) |

| 「四果百戏 · 专属微工坊」（串签坊 · 对打球场 · 三炉烘焙坊 · 鲜榨破冰台） |
| :---: |
| ![macOS 四果专属微工坊全景](docs/screenshots/four-fruit-ateliers.png) |

### 2. Windows 10 / 11 原生端（.NET 8 + WPF Vector + Win32 单文件便携版）
| 紧凑桌面贴纸（晴窗竹影 · 竹签 + 7日折页周历） | 展卷全览笺（6×7 节气月历 + 拉链专注舱 + 磨砂果袋） | 炉火夜读暗色主题（暖光辉映 + 软胶橡皮擦滑轨） |
| :---: | :---: | :---: |
| ![Windows 紧凑桌面贴纸](docs/screenshots/win-compact-sticker.png) | ![Windows 展卷全览笺](docs/screenshots/win-expanded-folio.png) | ![Windows 炉火夜读](docs/screenshots/win-ember-night.png) |

| 「宋式焚香」26 节点可破风拨烟流体专注幕（WPF） | 「四时印谱」二十四节气鎏金阴阳藏印匣（WPF） |
| :---: | :---: |
| ![Windows 宋式焚香专注幕](docs/screenshots/win-incense-zen.png) | ![Windows 二十四节气藏印匣](docs/screenshots/win-seal-cabinet.png) |

| AI 自然语言段落批量提炼与拆解（WPF） | 置顶倒数日 + 真实时长 ICS 双车道光轴 + 科学四象限（WPF） |
| :---: | :---: |
| ![Windows 灵犀拟签台](docs/screenshots/win-ai-composer.png) | ![Windows 倒数签与四象限时间盒](docs/screenshots/win-quadrant-countdown.png) |

| 「四果百戏 · 专属微工坊」（WPF 串签坊 · 对打球场 · 三炉烘焙坊 · 鲜榨破冰台） |
| :---: |
| ![Windows 四果专属微工坊全景](docs/screenshots/win-four-fruit-ateliers.png) |

---

## 二、快速安装与源码构建

### 方式一：下载预编译免安装发行包
前往 [GitHub Releases](https://github.com/ccccmd/GuoQianDesk/releases) 下载对应平台最新发行包：
- **macOS（Apple Silicon, macOS 14.0+）**：下载 `GuoQianDesk-macOS-arm64.zip`，解压后将 `GuoQianDesk.app` 拖入 `/Applications` 双击运行（首次打开如遇系统隔离提示，可在终端执行 `xattr -cr /Applications/GuoQianDesk.app`）。
- **Windows（x64, Windows 10 / 11）**：下载 `GuoQianDesk-Windows-x64.zip`，解压后直接双击单文件 **`GuoQianDesk.exe`** 即可运行（已内置 `.NET 8` 与 SQLite 原生运行时，无需额外安装任何环境）。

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

## 三、存储模式与服务端联机配置指南

`GuoQianDesk` 原生支持 **「单机本地模式」** 与 **「联机云同步模式」**，随时可在设置（`⌘,` / `Ctrl+,`）中无缝切换。

### 3.1 单机本地模式（默认免登录开箱即用）
- 所有数据存储在本地 SQLite（WAL 模式毫秒级持久化），无需额外部署任何后端。
- **支持自定义本地存储目录**：可将数据库目录迁入 `iCloud Drive`、`OneDrive`、`Dropbox` 或 `坚果云` 同步文件夹（检测到目标目录已有数据库时支持「直接加载现有库」或「自动备份后迁移覆盖」）。
- **JSON 备份双向互通**：导出的备份快照完全兼容果签服务端 `guoqian-backup-v1` 格式。

### 3.2 联机云同步模式（与果签服务端 Web / 移动端多端实时互通）
桌面端内置完整的果签 **REST API v1** 增量同步客户端（`/api/v1/health`、`/auth/*`、`/workspace/state`、`/sync/pull`、`/sync/push`）及本地离线 `Outbox` 队列：
- **服务端零代码改造、免配 CORS**：桌面端使用系统原生网络栈（macOS `URLSession` / Windows `HttpClient`），不受浏览器 CORS 限制，直接连接现有的果签 `server` 即可与 Web 网页端、Android / iOS 客户端实时互通。
- **凭证系统级加密**：登录 JWT 分别加密保存在 **macOS Keychain** 与 **Windows DPAPI** 中。

#### （1）网络接入方式与桌面端地址安全规则
为防止账号凭证在公网明文泄露或遭受重定向劫持，桌面端对服务地址执行严格校验（**不自动跟随 `301/302/307` 重定向**，请直接填写最终根地址）：

| 部署场景 | 服务地址填写示例 | HTTPS 要求 | 桌面端配置要点 |
| :--- | :--- | :--- | :--- |
| **公网云服务器（推荐绑定域名）** | `https://todo.yourdomain.com` | **强制 HTTPS**（拒绝公网明文 `http://`） | 直接填入 `https://` 根地址 |
| **Tailscale / ZeroTier 异地组网或局域网 NAS** | `http://100.x.y.z:1226`<br>`http://192.168.x.x:1226` | 允许私网 HTTP（自动识别 `192.168.*`、`10.*`、`172.16-31.*`、Tailscale `100.64-127.*`、`.local`） | 在桌面端登录处勾选 **「允许局域网自托管 HTTP」** |
| **本机开发联调** | `http://127.0.0.1:8787` | 无需 | 直接连接 |

#### （2）果签服务端部署（Docker Compose 一键拉起）
在果签主仓库（含 `server/`、`web/`、`shared/`、`Dockerfile`、`docker-compose.yml`）根目录下执行：

```bash
# 1. 创建持久化 SQLite 数据目录，并赋权给容器内非 root 的 node 用户 (uid 1000)
mkdir -p ./data
sudo chown -R 1000:1000 ./data

# 2. 创建生产环境 .env 密钥文件（GUOQIAN_JWT_SECRET 为核心必填项）
cat > .env <<EOF
GUOQIAN_JWT_SECRET=$(openssl rand -hex 32)
GUOQIAN_AI_KEY_SECRET=$(openssl rand -hex 32)
GUOQIAN_BACKUP_KEEP=14
EOF
chmod 600 .env

# 3. 构建并后台启动容器（默认宿主机 1226 端口映射容器内 8787 端口）
docker compose up -d --build

# 4. 验证健康检查（返回 {"ok":true,"version":"0.1.0",...} 即就绪）
curl http://127.0.0.1:1226/api/v1/health
```

**裸机直接运行（无需 Docker，仅需 Node.js ≥ 22 内置 `node:sqlite`）：**
```bash
cd server && npm ci
GUOQIAN_JWT_SECRET="$(openssl rand -hex 32)" PORT=8787 npm start
```

#### （3）公网 HTTPS 反向代理与安全收口
1. **挂载 HTTPS 反代（Caddy / Nginx）**：将域名 HTTPS 流量反代至 `127.0.0.1:1226`（例如 Caddyfile 仅需两行：`todo.yourdomain.com` + `reverse_proxy 127.0.0.1:1226`），并在 `.env` 中开启单跳代理解析（防止所有客户端共享同一反代 IP 触发登录限流）：
   ```env
   GUOQIAN_BEHIND_PROXY=1
   ```
2. **注册完成后关闭公开注册（推荐私人/家庭自托管开启）**：创建完自己的账号后，在 `.env` 追加以下配置并执行 `docker compose up -d`：
   ```env
   GUOQIAN_DISABLE_REGISTER=1
   ```
   此后陌生人注册将返回 `403`，已有账号登录与多端同步完全不受影响。

#### （4）服务端环境变量速查表

| 环境变量 | 默认值 | 用途说明 |
| :--- | :--- | :--- |
| `GUOQIAN_JWT_SECRET` | 开发默认值 | **生产必改**（如 `openssl rand -hex 32`），用于签发登录 JWT |
| `PORT` | `8787` | 服务端监听端口（Docker Compose 默认映射宿主机 `1226:8787`） |
| `GUOQIAN_DB` | `server/data/guoqian.db` | SQLite 数据库文件路径（Compose 内为 `/data/guoqian.db`） |
| `GUOQIAN_BEHIND_PROXY` | 未开启 | 位于 Caddy / Nginx 反代后时设为 `1`，按真实客户端 IP 统计登录限流 |
| `GUOQIAN_DISABLE_REGISTER` | 未开启 | 设为 `1` 关闭新用户注册（自托管建好账号后建议开启） |
| `GUOQIAN_BACKUP_ENABLE` | `1`（开启） | 启动 15 秒后及每 24 小时自动生成在线 SQLite 热备快照（设 `0` 关闭） |
| `GUOQIAN_BACKUP_KEEP` | `7` | 自动保留最近 `1–90` 份按日期命名的快照备份 |
| `GUOQIAN_AI_KEY_SECRET` | 回退至 JWT 密钥 | 单独加密服务端已存 AI API Key，配置后轮换 JWT 密钥不影响 AI 配置 |
| `GUOQIAN_ALLOW_HOSTS` | 空 | 服务端 AI `base_url` 允许访问的局域网模型白名单（逗号分隔 `IP:端口`） |
| `GUOQIAN_CORS_ORIGINS` | 空 | 仅第三方 WebView 客户端需要时精确放行；原生桌面端与同源 Web 无需配置 |

#### （5）桌面端连接与单机数据合并上云步骤
1. 在桌面端按下 `⌘,`（macOS）或 `Ctrl+,`（Windows）打开设置 → 进入联机/云同步页。
2. 填入服务根地址（如 `https://todo.yourdomain.com` 或 `http://100.x.y.z:1226`，**无需**拼接 `/api/v1`；私网 HTTP 勾选允许开关）→ 点击 **「测试连通」** 确认探活绿灯。
3. 登录或注册账号（服务端自动下发账号所属 IANA 时区，桌面端「今天」与循环推进严格按账号时区对齐）。
4. 若此前在单机模式已有积攒的待办、子任务或自建清单，点击 **「将单机数据合并上云」** 即可按父子与延续链拓扑顺序幂等迁入云端；断网期间的一切增删改查自动暂存本地 `Outbox`，网络恢复后自动补推同步。

---

## 四、核心产品与交互特性

1. **单卡四阶悬浮形态与三种驻留层级**
   - **四阶自由切换**：`26×192` 贴边呼吸感应条 ↔ `186×38` 迷你燃香专注浮囊 ↔ `368×364` 紧凑桌面贴纸 ↔ 展卷全览工作台（左右边缘磁吸贴靠，菜单栏弹窗展开时桌面贴纸自动柔和退让，零双窗重叠）。
   - **三档驻留模式**：**钉在桌面壁纸层**（写代码不挡任何窗口）/ **全局悬浮置顶** / **仅顶部菜单栏或系统托盘常驻**（内置进程文件锁/互斥锁防多开）。
2. **「四果百戏」专属微工坊与正交清单体系**
   - **糖葫芦 · 串签坊**：短横杆收签陈列架、`prev_id` 线性任务延续链、子步骤上下重排与满串盖印仪式；
   - **网球 · 对打球场**：一键周期定拍（每天 / 工作日 / 法定工作日 / 每周 / 每月）与近 14 日打卡轨迹；
   - **面包 · 三炉烘焙坊**：早/午/晚三炉日常卡片与 7 日连签切片面包炉头；
   - **柠檬 · 鲜榨破冰台**：自动归集逾期积压待办，支持「拆出 5 分钟第一步 + 5 分钟破冰微专注」与 3D 扑克快速分拣；
   - 同时完整支持 **收集箱、暂缓阁（Someday）、自建矿物色清单、近期 14 天日程流、标签与独立截止日、回收站还原**。
3. **AI 智能拟签、外部 ICS 日历光轴与四象限时间盒**
   - **AI 自然语言批量创建与拆解**：联机复用服务端 AI 接口，单机支持接入 DeepSeek / 通义千问 / Moonshot / OpenAI / Claude / 本地 Ollama，离线自动回退本地多句日期继承分词引擎。
   - **十二时辰双车道光轴 + `.ics` 订阅同屏**：支持 `https://` / `webcal://` 飞书、iCloud、Outlook 日历订阅与本地 `.ics` 导入，支持拖拽排期与底缘调整耗时。
   - **重要 × 紧急四象限矩阵**、**置顶倒数日/纪念日带**、**晨间空闲排程与晚间小结 2x 海报导出**。
4. **纯视觉新中式光影与微拟物触感控件（零音效打扰）**
   - 晴窗竹影推移、四季节气微粒、生宣入水洇染、宋式焚香 26 节点可拨烟流体专注幕、黄铜拉链番茄专注舱、软胶橡皮擦收纳滑轨与二十四节气阴阳金石藏印匣（自动响应系统「减弱动态效果」无障碍设置）。

---

## 五、双平台快捷键与自然语言速记语法

| 功能说明 | macOS 快捷键 | Windows 快捷键 |
| :--- | :--- | :--- |
| 全局一键显示 / 隐藏桌面果签贴纸（可在设置开关） | `⌃ + ⌥ + G` | `Ctrl + Alt + G` |
| 将桌面贴纸收起至顶部菜单栏 / 系统托盘 | `⌘ + H` / `⌘ + W` | `Ctrl + H` / `Ctrl + W` / `Alt + F4` |
| 全局唤出「寻签令 · 一句话速记与全文检索台」 | `⌃ + ⌥ + K`（应用内 `⌘ + K`） | `Ctrl + Alt + K`（应用内 `Ctrl + K`） |
| 在「紧凑桌面贴纸」与「展卷工作台」之间切换 | `⌘ + E` | `Ctrl + E` |
| 打开外观、操控与本地/云端同步设置 | `⌘ + ,` | `Ctrl + ,` |

**一句话自然语言速记示例（双端同构解析）：**
```text
明早9点提交实验图表 @糖葫芦 #论文 !! 45m   # 明天 09:00 · 糖葫芦 · #论文 · 急 · 耗时 45 分钟
今晚8点整理实验记录 #日常                   # 自动识别晚间 20:00
每周一三五 晚上8点有氧慢跑 #运动           # 自动归入网球循环习惯并对齐最近周几 20:00
法定工作日 9点半晨会理签                    # 自动跳过周末与法定节假日、跟随调休补班
周五截止 终稿校对 !                         # 设定本周五截止 · 优先级「要紧」
```

---

## 六、单仓双原生工程架构与发布规范

`GuoQianDesk` 沿单一 `main` 主线同源维护 macOS 与 Windows 双原生工程，以根目录 [`VERSION`](VERSION) 与 [`CHANGELOG.md`](CHANGELOG.md) 作为唯一版本真源：

```text
GuoQianDesk/
├── VERSION                          # 双平台统一语义化版本号
├── CHANGELOG.md                     # 双平台版本演进日志
├── Package.swift                    # macOS Swift 6 工程清单
├── Sources/
│   ├── GuoQianDeskCore/             # macOS 领域模型、SQLite 存储、Keychain、自然语言解析、ICS 与增量同步
│   ├── GuoQianDesk/                 # macOS NSPanel 四阶悬浮窗、四果微工坊、日历光轴与文房拟物界面
│   └── GuoQianDeskTestRunner/       # macOS 跨时区自动化回归测试套件
├── windows/
│   ├── GuoQianDesk.sln              # Windows .NET 8 解决方案
│   ├── GuoQianDesk.Core/            # C# 同构领域引擎、SQLite、DPAPI 与增量同步
│   ├── GuoQianDesk.Windows/         # WPF PerMonitorV2 多屏悬浮贴纸、四果微工坊与矢量交互组件
│   ├── GuoQianDesk.Tests/           # Windows 自动化回归测试套件
│   └── scripts/build_windows.ps1    # Windows 单文件打包、窗口几何自检与 2x 快照脚本
├── scripts/
│   ├── build_app.sh                 # macOS Release 签名打包脚本
│   └── release.sh                   # 双平台版本号同步与发版打标脚本
└── .github/workflows/
    └── ci-and-release.yml           # macOS-15 + Windows-Latest 并行测试构建与统一 GitHub Release 发布
```

推送 `vX.Y.Z` 标签后由 GitHub Actions 自动完成双端测试、构建并汇总发布：
```bash
bash scripts/release.sh 2.3.1 "版本更新说明"
```

## License

基于 [MIT License](LICENSE) 开源。把每一天的琐碎小事，串成亮晶晶的四果签！
