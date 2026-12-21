import AppKit
import GuoQianDeskCore
import SwiftUI
import UniformTypeIdentifiers

/// 双模存储（单机本地自定义路径安全切换 ↔ 联机自托管同步与失败队列恢复）、3D 鎏金果币一键合并上云、主题氛围与全局热键设置舱。
public struct StorageSettingsSheet: View {
    @ObservedObject public var store: WorkspaceCoordinator
    public let palette: OrchardPalette
    public let onClose: () -> Void

    @ViewState private var serverURLInput: String = ""
    @ViewState private var allowPrivateHTTP: Bool = true
    @ViewState private var usernameInput: String = ""
    @ViewState private var passwordInput: String = ""
    @ViewState private var isRegisterTab: Bool = false

    @ViewState private var probeText: String?
    @ViewState private var authStatusMessage: String?
    @ViewState private var backupStatusMessage: String?
    @ViewState private var backupIsError: Bool = false
    @ViewState private var isAuthenticating: Bool = false
    @ViewState private var mergeReportMessage: String?
    @ViewState private var versionCheckMessage: String?

    // v2.2.0 灵犀大模型配置（API Key 仅进出 Keychain）与外部 ICS 日历订阅
    @ViewState private var aiApiKeyInput: String = ""
    @ViewState private var aiTestMessage: String?
    @ViewState private var isTestingAi: Bool = false
    @ViewState private var icsUrlInput: String = ""
    @ViewState private var icsNameInput: String = ""
    @ViewState private var icsStatusMessage: String?
    @ViewState private var isFetchingIcs: Bool = false

    public init(store: WorkspaceCoordinator, palette: OrchardPalette, onClose: @escaping () -> Void) {
        self.store = store
        self.palette = palette
        self.onClose = onClose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            // 顶部标题栏
            HStack {
                HStack(spacing: 6) {
                    FruitEmblemCanvas(kind: .tanghulu, size: 20, mode: .flat, solo: true, palette: palette)
                    Text("果签桌面端 · 存储与外观设置")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(palette.ink)
                }
                Spacer()
                Button {
                    onClose()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(palette.inkFaint)
                }
                .buttonStyle(.plain)
            }

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 12) {
                    if let banner = store.syncErrorBanner {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(palette.fruitCat(.lemon))
                            Text(banner)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(palette.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(palette.fruitTone(.lemon), in: RoundedRectangle(cornerRadius: OrchardRadius.s))
                        .overlay(
                            RoundedRectangle(cornerRadius: OrchardRadius.s)
                                .strokeBorder(palette.fruitCat(.lemon).opacity(0.55), lineWidth: 1)
                        )
                    }

                    // 1. 外观氛围三态胶囊 + 通透度滑杆 + 专注旋钮
                    sectionBox(title: "宣纸琉璃氛围与专注棘轮") {
                        VStack(alignment: .leading, spacing: 9) {
                            ElementalThemeSwitcher(
                                current: store.themeStyle,
                                palette: palette,
                                onSelect: { store.themeStyle = $0 },
                                onSelectWithOrigin: { style, ox in
                                    store.switchThemeWithCurtain(style, originNormX: ox, originNormY: 0.16)
                                }
                            )

                            HStack(spacing: 6) {
                                Text("光影意境浓度")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(palette.inkSoft)
                                Spacer()
                                ForEach(WorkspaceCoordinator.AmbientVisualIntensity.allCases, id: \.rawValue) { level in
                                    let active = (store.ambientVisualIntensity == level)
                                    Button(level.label) {
                                        HapticsEngine.tick()
                                        store.ambientVisualIntensity = level
                                    }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 10.5, weight: active ? .semibold : .regular))
                                    .foregroundStyle(active ? palette.onBrand : palette.inkSoft)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(active ? palette.brand : palette.trayBg, in: Capsule())
                                }
                            }

                            HStack(spacing: 8) {
                                Text("壁纸透景")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(palette.inkSoft)
                                Slider(value: $store.paperOpacity, in: 0.60...0.98)
                                    .tint(palette.brand)
                                Text("\(Int((1.0 - store.paperOpacity) * 100))% 透")
                                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(palette.inkFaint)
                                    .frame(width: 44, alignment: .trailing)
                            }

                            HStack {
                                Text("专注默认时长（拨动棘轮）")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(palette.inkSoft)
                                Spacer()
                                HapticTimeDial(
                                    minutesValue: $store.focusDurationMinutes,
                                    range: 5...90,
                                    step: 5,
                                    palette: palette
                                )
                            }
                        }
                    }

                    // 2. 存储模式双轨自由切换
                    sectionBox(title: "数据存储模式（随时自由切换）") {
                        VStack(alignment: .leading, spacing: 9) {
                            HStack(spacing: 6) {
                                modeSwitchCard(
                                    mode: .standalone,
                                    title: "单机本地存储",
                                    subtitle: "零网络依赖 · 可选网盘目录",
                                    icon: "internaldrive.fill"
                                )
                                modeSwitchCard(
                                    mode: .online,
                                    title: "联机网络同步",
                                    subtitle: "连接果签服务 · 离线自动重放",
                                    icon: "icloud.and.arrow.up.fill"
                                )
                            }

                            // A. 单机本地配置区
                            VStack(alignment: .leading, spacing: 7) {
                                HStack {
                                    Text("单机库位置")
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundStyle(palette.inkSoft)
                                    Spacer()
                                    Button("更改目录 (iCloud/网盘)…") {
                                        pickCustomStandaloneDirectory()
                                    }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(palette.brand)
                                }

                                Text(store.standaloneDBPath)
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(palette.inkFaint)
                                    .lineLimit(2)
                                    .textSelection(.enabled)

                                HStack(spacing: 8) {
                                    Button("导出 JSON 备份…") {
                                        exportBackupFile()
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)

                                    Button("导入 JSON 备份…") {
                                        importBackupFile()
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }

                                if let bMsg = backupStatusMessage {
                                    Text(bMsg)
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(backupIsError ? palette.brand : palette.fruitCat(.tennis))
                                }
                            }
                            .padding(8)
                            .background(palette.trayBg, in: RoundedRectangle(cornerRadius: OrchardRadius.s))

                            Divider().overlay(palette.line)

                            // B. 联机自托管服务连接、永久失败队列恢复与 3D 鎏金果币合并滑轨
                            if let session = store.authSession {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Circle()
                                            .fill(store.failedOutboxCount > 0 ? palette.fruitFill(.lemon) : Color(hex: "#36B37E"))
                                            .frame(width: 7, height: 7)
                                        Text("\(session.user.username) @ \(session.origin)")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(palette.ink)
                                            .lineLimit(1)
                                        Spacer()
                                        Button("立即同步") {
                                            Task { await store.triggerSyncNow() }
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.mini)

                                        Button("退出") {
                                            store.logoutOnlineAccount()
                                        }
                                        .buttonStyle(.plain)
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(palette.brand)
                                    }

                                    Text("\(store.lastSyncText) · 时区 \(session.user.timezone ?? "Asia/Shanghai")")
                                        .font(.system(size: 10))
                                        .foregroundStyle(palette.inkFaint)

                                    if store.failedOutboxCount > 0 {
                                        VStack(alignment: .leading, spacing: 6) {
                                            Text("有 \(store.failedOutboxCount) 项离线变更被服务端拒绝：\(store.failedOutboxFirstError ?? "关联实体已失效")")
                                                .font(.system(size: 10, weight: .semibold))
                                                .foregroundStyle(palette.brand)
                                            HStack(spacing: 8) {
                                                Button("改存至收集箱重试") {
                                                    Task { await store.retryFailedOutboxInInbox() }
                                                }
                                                .buttonStyle(.borderedProminent)
                                                .tint(palette.brand)
                                                .controlSize(.mini)

                                                Button("放弃失败项") {
                                                    store.discardFailedOutbox()
                                                }
                                                .buttonStyle(.bordered)
                                                .controlSize(.mini)
                                            }
                                        }
                                        .padding(8)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(palette.brandSoft, in: RoundedRectangle(cornerRadius: OrchardRadius.s))
                                    }

                                    // 3D 鎏金果币滑入竖向窄槽变 ✓ 一键合并单机数据上云
                                    CoinSlotActionPill(
                                        promptText: "推动果币入匣 · 将单机数据合并上云",
                                        doneText: "单机果签已并入云匣",
                                        palette: palette,
                                        isBusy: store.isSyncing
                                    ) {
                                        do {
                                            let report = try await store.mergeLocalDataToCloud()
                                            if report.failedCount > 0 {
                                                mergeReportMessage = "合并完成：上传 \(report.pushedTasks) 项、新建 \(report.createdLists) 清单，\(report.failedCount) 项未通过（\(report.firstError ?? "")）"
                                            } else {
                                                mergeReportMessage = "合并完成：上传 \(report.pushedTasks) 项任务、新建 \(report.createdLists) 个清单（跳过已存在 \(report.skippedAlreadyMerged) 项）"
                                            }
                                            return true
                                        } catch {
                                            mergeReportMessage = "合并失败：\(error.localizedDescription)"
                                            return false
                                        }
                                    }

                                    if let msg = mergeReportMessage {
                                        Text(msg)
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(palette.inkSoft)
                                    }
                                }
                            } else {
                                VStack(alignment: .leading, spacing: 7) {
                                    HStack {
                                        Text("添加网络存储位置（同项目果签服务端）")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(palette.ink)
                                        Spacer()
                                        Picker("", selection: $isRegisterTab) {
                                            Text("登录").tag(false)
                                            Text("注册").tag(true)
                                        }
                                        .pickerStyle(.segmented)
                                        .frame(width: 104)
                                        .controlSize(.mini)
                                    }

                                    HStack(spacing: 6) {
                                        TextField("例如 https://todo.example.com 或 http://100.64.x.x:8787", text: $serverURLInput)
                                            .textFieldStyle(.roundedBorder)
                                            .font(.system(size: 11))

                                        Button("探活") {
                                            probeServerHealth()
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                    }

                                    Toggle("允许局域网 / Tailscale 自托管 HTTP", isOn: $allowPrivateHTTP)
                                        .toggleStyle(.checkbox)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(palette.inkSoft)

                                    if let probe = probeText {
                                        Text(probe)
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(palette.fruitCat(.tennis))
                                    }

                                    HStack(spacing: 6) {
                                        TextField("用户名", text: $usernameInput)
                                            .textFieldStyle(.roundedBorder)
                                            .font(.system(size: 11))
                                        SecureField(isRegisterTab ? "密码（≥8位）" : "密码", text: $passwordInput)
                                            .textFieldStyle(.roundedBorder)
                                            .font(.system(size: 11))
                                        Button(isAuthenticating ? "连接中…" : (isRegisterTab ? "注册并连接" : "登录并同步")) {
                                            performConnect()
                                        }
                                        .buttonStyle(.borderedProminent)
                                        .tint(palette.brand)
                                        .controlSize(.small)
                                        .disabled(isAuthenticating || serverURLInput.isEmpty || usernameInput.isEmpty || passwordInput.isEmpty)
                                    }

                                    if let err = authStatusMessage {
                                        Text(err)
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(palette.brand)
                                    }
                                }
                            }
                        }
                    }

                    // 3. v2.2.0 灵犀大模型引擎（Keychain 硬件加密）与外部 ICS 日历订阅
                    sectionBox(title: "灵犀 AI 引擎（自然语言拆签 · 密钥加密存系统钥匙串）") {
                        VStack(alignment: .leading, spacing: 7) {
                            Toggle("启用单机直连大模型（联机模式会自动优先复用果签服务端 AI）", isOn: $store.aiConfig.enabled)
                                .toggleStyle(.checkbox)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(palette.ink)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 5) {
                                    ForEach(AiProviderPreset.allCases) { preset in
                                        let active = store.aiConfig.preset == preset
                                        Button(preset.label) {
                                            HapticsEngine.tick()
                                            var next = store.aiConfig
                                            next.preset = preset
                                            next.protocolKind = preset.defaultProtocol
                                            next.baseURL = preset.defaultBaseURL
                                            next.model = preset.defaultModel
                                            next.enabled = true
                                            store.aiConfig = next
                                        }
                                        .buttonStyle(.plain)
                                        .font(.system(size: 9.5, weight: active ? .bold : .medium))
                                        .foregroundStyle(active ? palette.onBrand : palette.inkSoft)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2.5)
                                        .background(active ? palette.brand : palette.trayBg, in: Capsule())
                                    }
                                }
                            }

                            HStack(spacing: 6) {
                                TextField("Base URL（如 https://api.deepseek.com/v1）", text: $store.aiConfig.baseURL)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 10.5, design: .monospaced))
                                TextField("模型名", text: $store.aiConfig.model)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .frame(width: 112)
                            }

                            HStack(spacing: 6) {
                                SecureField("API Key（本地 Ollama 可留空，加密存 Keychain）", text: $aiApiKeyInput)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 10.5))
                                    .onChange(of: aiApiKeyInput) { _, nextVal in
                                        store.saveAiApiKey(nextVal)
                                    }

                                Button(isTestingAi ? "探活中…" : "测试连通") {
                                    testAiConnection()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(isTestingAi)
                            }

                            if let msg = aiTestMessage {
                                Text(msg)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(msg.contains("成功") ? palette.fruitCat(.tennis) : palette.brand)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }

                    sectionBox(title: "外部日历 ICS 订阅（飞书 / Outlook / iCloud / 课表同屏）") {
                        VStack(alignment: .leading, spacing: 7) {
                            HStack(spacing: 6) {
                                TextField("日历名称", text: $icsNameInput)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 10.5))
                                    .frame(width: 92)
                                TextField("https:// 或 webcal:// 订阅链接", text: $icsUrlInput)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 10.5, design: .monospaced))
                            }

                            HStack(spacing: 6) {
                                Button(isFetchingIcs ? "拉取中…" : "添加订阅") {
                                    addIcsUrlSubscription()
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(palette.brand)
                                .controlSize(.mini)
                                .disabled(isFetchingIcs || icsUrlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                                Button("导入本地 .ics 文件…") {
                                    pickLocalIcsFile()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)

                                if !store.calendarSubscriptions.isEmpty {
                                    Button("刷新全部") {
                                        isFetchingIcs = true
                                        Task { @MainActor in
                                            await store.refreshCalendarSubscriptions()
                                            isFetchingIcs = false
                                            icsStatusMessage = "✓ 已刷新 \(store.calendarSubscriptions.count) 个外部日历"
                                        }
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                }
                            }

                            if let imsg = icsStatusMessage {
                                Text(imsg)
                                    .font(.system(size: 10))
                                    .foregroundStyle(palette.inkSoft)
                            }

                            ForEach(store.calendarSubscriptions) { sub in
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(Color(hex: sub.color))
                                        .frame(width: 7, height: 7)
                                    Text(sub.name)
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundStyle(palette.ink)
                                        .lineLimit(1)
                                    Spacer()
                                    if let err = sub.last_error {
                                        Text(err)
                                            .font(.system(size: 9))
                                            .foregroundStyle(palette.brand)
                                            .lineLimit(1)
                                    }
                                    Button {
                                        store.removeCalendarSubscription(id: sub.id)
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 10))
                                            .foregroundStyle(palette.inkFaint)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    // 4. 桌面驻留、无冲突全局快捷键开关与 GitHub 多版本检查
                    sectionBox(title: "桌面驻留与多版本维护") {
                        VStack(alignment: .leading, spacing: 7) {
                            HStack(spacing: 6) {
                                Text("窗口层级：")
                                    .font(.system(size: 11))
                                    .foregroundStyle(palette.inkSoft)
                                ForEach(WorkspaceCoordinator.WindowPinMode.allCases, id: \.rawValue) { mode in
                                    let active = (store.pinMode == mode)
                                    Button(mode.label) {
                                        HapticsEngine.tick()
                                        store.pinMode = mode
                                    }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 10.5, weight: active ? .semibold : .regular))
                                    .foregroundStyle(active ? palette.onBrand : palette.inkSoft)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(active ? palette.brand : palette.trayBg, in: Capsule())
                                }
                            }

                            Toggle("启用全局快捷键（⌃⌥G 显隐贴纸 · ⌃⌥K 屏幕速记）", isOn: $store.globalHotkeysEnabled)
                                .toggleStyle(.checkbox)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(palette.inkSoft)

                            Text("窗口内快捷键：⌘K 寻签令  ·  ⌘E 展卷/折叠月历  ·  ⌘, 打开设置")
                                .font(.system(size: 10))
                                .foregroundStyle(palette.inkFaint)

                            HStack {
                                Text("版本 v\(store.appVersion) · GitHub: \(GitHubReleaseChecker.repoSlug)")
                                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(palette.inkSoft)
                                Spacer()
                                Button("检查更新") {
                                    checkGitHubUpdate()
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }

                            if let vMsg = versionCheckMessage {
                                Text(vMsg)
                                    .font(.system(size: 10))
                                    .foregroundStyle(palette.brand)
                            }
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 360, height: 520)
        .background(palette.bg)
        .onAppear {
            if let existingOrigin = store.authSession?.origin {
                serverURLInput = existingOrigin
            } else if serverURLInput.isEmpty {
                serverURLInput = "http://127.0.0.1:8787"
            }
            aiApiKeyInput = store.loadSavedAiApiKey()
        }
    }

    @ViewBuilder
    private func sectionBox<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(palette.inkSoft)
            content()
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.card, in: RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: OrchardRadius.m, style: .continuous)
                .strokeBorder(palette.line, lineWidth: 1)
        )
    }

    private func modeSwitchCard(mode: StorageMode, title: String, subtitle: String, icon: String) -> some View {
        let selected = (store.storageMode == mode)
        return Button {
            HapticsEngine.snap()
            if mode == .online && store.authSession == nil {
                authStatusMessage = "请在下方填写果签服务地址并登录账号以启用联机同步"
            } else {
                store.switchStorageMode(mode)
            }
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(selected ? palette.brand : palette.inkFaint)
                    Text(title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(palette.ink)
                }
                Text(subtitle)
                    .font(.system(size: 9.5))
                    .foregroundStyle(palette.inkFaint)
                    .lineLimit(1)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? palette.brandSoft : palette.trayBg, in: RoundedRectangle(cornerRadius: OrchardRadius.s))
            .overlay(
                RoundedRectangle(cornerRadius: OrchardRadius.s)
                    .strokeBorder(selected ? palette.brand : palette.line, lineWidth: selected ? 1.3 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 文件面板（附带菜单栏防收起保护与网盘已有库防误覆盖弹窗）

    private func pickCustomStandaloneDirectory() {
        NotificationCenter.default.post(name: .gqBeginModalFilePanel, object: nil)
        defer { NotificationCenter.default.post(name: .gqEndModalFilePanel, object: nil) }

        let panel = NSOpenPanel()
        panel.title = "选择果签单机本地数据库存储目录（可选择 iCloud Drive / 坚果云同步文件夹）"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "选择此目录"
        guard panel.runModal() == .OK, let folder = panel.url else { return }

        var shouldCopyCurrent = true
        if store.standaloneDatabaseExists(in: folder) {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "所选目录中已存在果签单机数据库"
            alert.informativeText = "检测到「\(folder.lastPathComponent)/guoqian_local.sqlite」已有数据。若您正在多设备间通过网盘共享目录，请选择「加载该目录现有数据」；若选择覆盖，系统会先自动备份旧文件。"
            alert.addButton(withTitle: "加载该目录现有数据")
            alert.addButton(withTitle: "自动备份旧库后用当前数据覆盖")
            alert.addButton(withTitle: "取消")

            let resp = alert.runModal()
            if resp == .alertFirstButtonReturn {
                shouldCopyCurrent = false
            } else if resp == .alertSecondButtonReturn {
                shouldCopyCurrent = true
            } else {
                return
            }
        }

        do {
            try store.changeStandaloneDirectory(
                to: folder,
                copyCurrentData: shouldCopyCurrent,
                backupExistingFirst: true
            )
            backupIsError = false
            backupStatusMessage = shouldCopyCurrent
                ? "✓ 已将当前单机数据库完整迁移至 \(folder.lastPathComponent)"
                : "✓ 已切换并加载 \(folder.lastPathComponent) 中的现有数据库"
        } catch {
            backupIsError = true
            backupStatusMessage = "切换目录失败：\(error.localizedDescription)"
        }
    }

    private func exportBackupFile() {
        NotificationCenter.default.post(name: .gqBeginModalFilePanel, object: nil)
        defer { NotificationCenter.default.post(name: .gqEndModalFilePanel, object: nil) }

        let panel = NSSavePanel()
        panel.title = "导出果签 JSON 备份（含完整完成历史）"
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "guoqian-desk-backup-\(store.todayYMD).json"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            try store.exportStandaloneJSON(to: url)
            backupIsError = false
            backupStatusMessage = "✓ 已导出 JSON 备份至 \(url.lastPathComponent)"
        } catch {
            backupIsError = true
            backupStatusMessage = "导出备份失败：\(error.localizedDescription)"
        }
    }

    private func importBackupFile() {
        NotificationCenter.default.post(name: .gqBeginModalFilePanel, object: nil)
        defer { NotificationCenter.default.post(name: .gqEndModalFilePanel, object: nil) }

        let panel = NSOpenPanel()
        panel.title = "导入果签 JSON 备份至单机库（兼容桌面快照与服务端 guoqian-backup-v1）"
        panel.allowedContentTypes = [.json]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            let counts = try store.importStandaloneJSON(from: url)
            backupIsError = false
            backupStatusMessage = "✓ 已恢复 \(counts.taskCount) 项任务与 \(counts.completionCount) 条完成记录"
        } catch {
            backupIsError = true
            backupStatusMessage = "导入备份失败：\(error.localizedDescription)"
        }
    }

    private func probeServerHealth() {
        Task { @MainActor in
            do {
                let clean = try GuoQianAPIClient.normalizeOrigin(serverURLInput, allowPrivateHTTP: allowPrivateHTTP)
                let (h, ms) = try await store.apiClient.checkHealth(origin: clean)
                probeText = "✓ 服务在线（版本 \(h.version ?? "v1") · 延迟 \(ms)ms）"
                authStatusMessage = nil
            } catch {
                probeText = nil
                authStatusMessage = error.localizedDescription
            }
        }
    }

    private func performConnect() {
        isAuthenticating = true
        authStatusMessage = nil
        Task { @MainActor in
            defer { isAuthenticating = false }
            do {
                try await store.connectOnlineAccount(
                    rawOrigin: serverURLInput,
                    allowPrivateHTTP: allowPrivateHTTP,
                    username: usernameInput,
                    password: passwordInput,
                    isRegister: isRegisterTab
                )
                passwordInput = ""
            } catch {
                authStatusMessage = error.localizedDescription
            }
        }
    }

    private func checkGitHubUpdate() {
        versionCheckMessage = "正在查询 GitHub Releases…"
        Task { @MainActor in
            do {
                let (latest, hasNewer) = try await GitHubReleaseChecker.checkLatest(currentVersion: store.appVersion)
                if hasNewer {
                    versionCheckMessage = "发现新版本 \(latest.tagName)！前往 GitHub Releases 下载更新"
                    if let url = URL(string: latest.htmlURL) {
                        NSWorkspace.shared.open(url)
                    }
                } else {
                    versionCheckMessage = "当前 v\(store.appVersion) 已是最新发布版本（\(latest.tagName)）"
                }
            } catch {
                versionCheckMessage = error.localizedDescription
            }
        }
    }

    private func testAiConnection() {
        isTestingAi = true
        aiTestMessage = nil
        store.saveAiApiKey(aiApiKeyInput)
        Task { @MainActor in
            defer { isTestingAi = false }
            do {
                let msg = try await store.aiClient.testDirectConnection(config: store.aiConfig, apiKey: aiApiKeyInput)
                aiTestMessage = "✓ \(msg)"
            } catch {
                aiTestMessage = "✕ \(error.localizedDescription)"
            }
        }
    }

    private func addIcsUrlSubscription() {
        let rawURL = icsUrlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawURL.isEmpty else { return }
        isFetchingIcs = true
        icsStatusMessage = nil
        Task { @MainActor in
            let err = await store.addAndFetchCalendarSubscription(url: rawURL, name: icsNameInput)
            isFetchingIcs = false
            if let e = err {
                icsStatusMessage = "✕ \(e)"
            } else {
                icsUrlInput = ""
                icsNameInput = ""
                icsStatusMessage = "✓ 日历订阅已同步（当页命中 \(store.selectedDayIcsEvents.count) 项日程）"
            }
        }
    }

    private func pickLocalIcsFile() {
        NotificationCenter.default.post(name: .gqBeginModalFilePanel, object: nil)
        defer { NotificationCenter.default.post(name: .gqEndModalFilePanel, object: nil) }

        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [UTType(filenameExtension: "ics") ?? .plainText]
        panel.prompt = "导入 .ics 日历"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if let data = try? Data(contentsOf: url),
           let content = String(data: data, encoding: .utf8) {
            let name = icsNameInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? url.deletingPathExtension().lastPathComponent
                : icsNameInput
            store.importLocalIcsContent(icsText: content, name: name)
            icsNameInput = ""
            icsStatusMessage = "✓ 已导入本地日历「\(name)」"
        } else {
            icsStatusMessage = "✕ 读取 .ics 文件失败"
        }
    }
}
