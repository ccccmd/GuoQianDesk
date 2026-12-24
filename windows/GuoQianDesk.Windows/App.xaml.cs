using System;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Threading;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Collections.Generic;
using GuoQianDesk.Core.Models;
using GuoQianDesk.Core.Store;
using GuoQianDesk.Core.Time;
using GuoQianDesk.Windows.Views;

namespace GuoQianDesk.Windows
{
    public partial class App : Application
    {
        private const string SingleInstanceMutexName = @"Local\GuoQianDesk_SingleInstance_v2";
        private const string WakeupEventName = @"Local\GuoQianDesk_Wakeup_v2";

        private Mutex? _singleInstanceMutex;
        private EventWaitHandle? _wakeupEvent;
        private RegisteredWaitHandle? _wakeupRegistration;
        private WorkspaceCoordinator? _store;

        protected override void OnStartup(StartupEventArgs e)
        {
            base.OnStartup(e);

            string appVersion = Assembly.GetExecutingAssembly()
                .GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion
                ?.Split('+')[0]
                ?? "2.3.1";

            // 1. CI 无头窗口几何与磁吸贴边自检模式
            if (e.Args.Any(a => string.Equals(a, "--verify-window-mechanics", StringComparison.OrdinalIgnoreCase)))
            {
                int exitCode = RunWindowMechanicsSelfTest(appVersion);
                Environment.Exit(exitCode);
                return;
            }

            // 2. CI 无头 2x Retina (192 DPI) 真实 WPF 视觉快照渲染模式
            string? snapshotDir = ParseOptionValue(e.Args, "--render-snapshots");
            if (!string.IsNullOrWhiteSpace(snapshotDir))
            {
                int exitCode = RenderHeadlessSnapshots(snapshotDir, appVersion);
                Environment.Exit(exitCode);
                return;
            }

            // 3. 常规桌面常驻启动（单实例互斥保护 + 二次启动自动唤醒已驻留主实例）
            _singleInstanceMutex = new Mutex(true, SingleInstanceMutexName, out bool createdNew);
            if (!createdNew)
            {
                try
                {
                    using var signal = new EventWaitHandle(false, EventResetMode.AutoReset, WakeupEventName);
                    signal.Set();
                }
                catch { }
                Shutdown(0);
                return;
            }

            try
            {
                _wakeupEvent = new EventWaitHandle(false, EventResetMode.AutoReset, WakeupEventName);
                _wakeupRegistration = ThreadPool.RegisterWaitForSingleObject(
                    _wakeupEvent,
                    (_, timedOut) =>
                    {
                        if (!timedOut)
                        {
                            Dispatcher.BeginInvoke(new Action(() =>
                            {
                                (MainWindow as MainWindow)?.RevealAndActivateFromExternalWakeup();
                            }));
                        }
                    },
                    null,
                    -1,
                    executeOnlyOnce: false);
            }
            catch { }

            _store = new WorkspaceCoordinator(appVersion: appVersion);
            var mainWin = new MainWindow(_store, headlessMode: false);
            MainWindow = mainWin;
            mainWin.Show();
        }

        protected override void OnExit(ExitEventArgs e)
        {
            if (_wakeupRegistration != null)
            {
                try { _wakeupRegistration.Unregister(null); } catch { }
                _wakeupRegistration = null;
            }
            if (_wakeupEvent != null)
            {
                try { _wakeupEvent.Dispose(); } catch { }
                _wakeupEvent = null;
            }
            _store?.Dispose();
            if (_singleInstanceMutex != null)
            {
                try { _singleInstanceMutex.ReleaseMutex(); } catch { }
                _singleInstanceMutex.Dispose();
                _singleInstanceMutex = null;
            }
            base.OnExit(e);
        }

        private static string? ParseOptionValue(string[] args, string flag)
        {
            for (int i = 0; i < args.Length; i++)
            {
                if (args[i].StartsWith(flag + "=", StringComparison.OrdinalIgnoreCase))
                    return args[i].Substring(flag.Length + 1).Trim('"');
                if (string.Equals(args[i], flag, StringComparison.OrdinalIgnoreCase) && i + 1 < args.Length)
                    return args[i + 1].Trim('"');
            }
            return null;
        }

        private static int RunWindowMechanicsSelfTest(string version)
        {
            string tmpDir = Path.Combine(Path.GetTempPath(), $"guoqian_win_mech_{Guid.NewGuid():N}");
            try
            {
                using var store = new WorkspaceCoordinator(tmpDir, version);
                var win = new MainWindow(store, headlessMode: true);
                var fhdWorkArea = new Rect(0, 0, 1920, 1040);

                // (1) Compact 尺寸校验
                win.ApplyStageGeometry(WorkspaceCoordinator.CardStage.Compact, fhdWorkArea, initialPlacement: true);
                double compactCardW = win.Width - GuoQianDesk.Windows.MainWindow.ShadowPad * 2;
                double compactCardH = win.Height - GuoQianDesk.Windows.MainWindow.ShadowPad * 2;
                AssertClose(compactCardW, GuoQianDesk.Windows.MainWindow.CompactCardWidth, "Compact 卡片宽度应为 368");
                AssertClose(compactCardH, GuoQianDesk.Windows.MainWindow.CompactCardHeight, "Compact 卡片高度应为 364");

                // (2) 右贴边展卷不越出屏幕右缘
                win.SwitchStage(WorkspaceCoordinator.CardStage.Expanded, fhdWorkArea);
                double expCardW = win.Width - GuoQianDesk.Windows.MainWindow.ShadowPad * 2;
                AssertClose(expCardW, GuoQianDesk.Windows.MainWindow.ExpandedCardWidth, "Expanded 卡片宽度应为 404");
                if (win.Left + win.Width - GuoQianDesk.Windows.MainWindow.ShadowPad > fhdWorkArea.Right + 0.5)
                    throw new InvalidOperationException("右贴边展卷后卡片溢出了显示器右边界");

                // (3) 贴边呼吸条 26x192 校验
                win.SwitchStage(WorkspaceCoordinator.CardStage.EdgeRibbon, fhdWorkArea);
                var (ribW, ribH) = GuoQianDesk.Windows.MainWindow.GetTargetCardSize(WorkspaceCoordinator.CardStage.EdgeRibbon, fhdWorkArea);
                AssertClose(ribW, GuoQianDesk.Windows.MainWindow.RibbonCardWidth, "EdgeRibbon 宽度应为 26");
                AssertClose(ribH, GuoQianDesk.Windows.MainWindow.RibbonCardHeight, "EdgeRibbon 高度应为 192");

                // (3b) Stage 3 迷你燃香灵动浮囊 186x38 尺寸及进出阶位记忆校验
                win.SwitchStage(WorkspaceCoordinator.CardStage.Expanded, fhdWorkArea);
                store.ToggleFocusZipper(locked: true, taskTitle: "测试专注灵动浮囊");
                store.EnterFocusPill();
                win.ApplyStageGeometry(store.DesktopStage, fhdWorkArea, initialPlacement: false);
                double pillCardW = win.Width - GuoQianDesk.Windows.MainWindow.ShadowPad * 2;
                double pillCardH = win.Height - GuoQianDesk.Windows.MainWindow.ShadowPad * 2;
                AssertClose(pillCardW, GuoQianDesk.Windows.MainWindow.FocusPillCardWidth, "FocusPill 宽度应为 186");
                AssertClose(pillCardH, GuoQianDesk.Windows.MainWindow.FocusPillCardHeight, "FocusPill 高度应为 38");
                store.ExitFocusPill();
                if (store.DesktopStage != WorkspaceCoordinator.CardStage.Expanded)
                    throw new InvalidOperationException("从 FocusPill 退出后未准确还原进囊前的 Expanded 阶位");
                store.ToggleFocusZipper(locked: false);

                // (4) 拖到左缘 <= 28px 自动磁吸左贴边
                win.SwitchStage(WorkspaceCoordinator.CardStage.Compact, fhdWorkArea);
                win.Left = 10 - GuoQianDesk.Windows.MainWindow.ShadowPad;
                win.EvaluateMagneticSnapAfterDrag(fhdWorkArea);
                if (store.DockedSide != WorkspaceCoordinator.DockSide.Left)
                    throw new InvalidOperationException("拖近左缘后未正确磁吸为 DockSide.Left");

                // (5) 拖到屏幕中央应解除贴边记忆（DockSide.None），随后展卷保持中心原地展开
                win.Left = 720;
                win.EvaluateMagneticSnapAfterDrag(fhdWorkArea);
                if (store.DockedSide != WorkspaceCoordinator.DockSide.None)
                    throw new InvalidOperationException("拖回屏幕中央后未重置为 DockSide.None");

                double centerBefore = win.Left + win.Width * 0.5;
                win.SwitchStage(WorkspaceCoordinator.CardStage.Expanded, fhdWorkArea);
                double centerAfter = win.Left + win.Width * 0.5;
                if (Math.Abs(centerBefore - centerAfter) > 1.5)
                    throw new InvalidOperationException($"居中态展卷未保持原地中心：{centerBefore} vs {centerAfter}");

                // (6) 13 寸低分屏（720p，工作区高 680）自动钳制高度防底栏截断
                var shortScreen = new Rect(0, 0, 1280, 680);
                win.ApplyStageGeometry(WorkspaceCoordinator.CardStage.Expanded, shortScreen, initialPlacement: false);
                double clampedCardH = win.Height - GuoQianDesk.Windows.MainWindow.ShadowPad * 2;
                if (clampedCardH > shortScreen.Height - 24 + 0.5)
                    throw new InvalidOperationException($"低分辨率屏幕未正确钳制高度：{clampedCardH}");

                // (7) 桌面贴纸显式隐藏与唤回保留原驻留层级（DesktopWallpaper / FloatingTop）及坐标持久化校验
                store.SetPinMode(WorkspaceCoordinator.WindowPinMode.DesktopWallpaper);
                store.SaveWindowPosition(312, 148);
                store.HideDesktopSticker();
                if (store.PinMode != WorkspaceCoordinator.WindowPinMode.TrayOnly)
                    throw new InvalidOperationException("HideDesktopSticker 未进入 TrayOnly 状态");
                store.ShowDesktopSticker();
                if (store.PinMode != WorkspaceCoordinator.WindowPinMode.DesktopWallpaper)
                    throw new InvalidOperationException($"ShowDesktopSticker 未恢复原壁纸驻留层级：{store.PinMode}");
                AssertClose(store.SavedWindowLeft ?? -1, 312, "SavedWindowLeft 未正确保留");
                AssertClose(store.SavedWindowTop ?? -1, 148, "SavedWindowTop 未正确保留");

                Console.WriteLine("[PASS] Windows 四阶折笺（含 186x38 燃香浮囊）、磁吸贴边、显隐层级记忆与低分屏防截断自检全部通过。");
                return 0;
            }
            catch (Exception ex)
            {
                Console.Error.WriteLine($"[FAIL] Windows 窗口几何自检失败: {ex}");
                return 1;
            }
            finally
            {
                TryDeleteDirectory(tmpDir);
            }
        }

        private static void AssertClose(double actual, double expected, string msg)
        {
            if (Math.Abs(actual - expected) > 0.5)
                throw new InvalidOperationException($"{msg}（实际 {actual}，期望 {expected}）");
        }

        private static int RenderHeadlessSnapshots(string outputDir, string version)
        {
            string tmpDir = Path.Combine(Path.GetTempPath(), $"guoqian_win_snap_{Guid.NewGuid():N}");
            try
            {
                Directory.CreateDirectory(outputDir);
                using var store = new WorkspaceCoordinator(tmpDir, version);

                // 点亮一颗日常面包任务，完整展现：顶部 1/4 四槽竹签 + 同源果篮 3 == 1+1+0+1 + 底部汇总软胶橡皮擦
                var breadTask = store.TodayTasks.FirstOrDefault(t => t.FruitKind == FruitKind.Bread && t.Status == TaskStatus.Pending);
                if (breadTask != null)
                {
                    store.ToggleComplete(breadTask);
                    store.UndoStack.Clear();
                    store.ClearActiveFlight();
                }

                var win = new MainWindow(store, headlessMode: true);

                // 1. 紧凑日签贴纸（宣纸昼光 368 x 364 @ 2x = 736 x 728）
                store.SetTheme(WorkspaceCoordinator.ThemeStyle.SolarPaper);
                store.SetPaperOpacity(0.95);
                store.ToggleFocusZipper(locked: false);
                store.SetDesktopStage(WorkspaceCoordinator.CardStage.Compact);
                RenderCardToPng(
                    win.BuildCardRootVisual(includeDropShadow: false),
                    GuoQianDesk.Windows.MainWindow.CompactCardWidth,
                    GuoQianDesk.Windows.MainWindow.CompactCardHeight,
                    Path.Combine(outputDir, "win-compact-sticker.png"));

                // 2. 展卷全览日程工作台（温润瓷白 + 专注计时中 + 三栏单主舞台 6×7 月历 404 x 576 @ 2x = 808 x 1152）
                store.SetTheme(WorkspaceCoordinator.ThemeStyle.SolarPaper);
                store.ToggleFocusZipper(locked: true);
                store.SetPrimaryTab(PrimaryWorkspaceTab.Schedule);
                store.SetScheduleLens(ScheduleLens.MonthSplit);
                store.SetExpandedCalendarCollapsed(false);
                store.SetDesktopStage(WorkspaceCoordinator.CardStage.Expanded);
                RenderCardToPng(
                    win.BuildCardRootVisual(includeDropShadow: false),
                    GuoQianDesk.Windows.MainWindow.ExpandedCardWidth,
                    GuoQianDesk.Windows.MainWindow.ExpandedCardHeight,
                    Path.Combine(outputDir, "win-expanded-folio.png"));

                // 3. 灯下曜石深色展开今日工作台（404 x 576 @ 2x = 808 x 1152）
                store.SetTheme(WorkspaceCoordinator.ThemeStyle.EmberNight);
                store.ToggleFocusZipper(locked: true);
                store.SetPrimaryTab(PrimaryWorkspaceTab.Today);
                store.SetDesktopStage(WorkspaceCoordinator.CardStage.Expanded);
                RenderCardToPng(
                    win.BuildCardRootVisual(includeDropShadow: false),
                    GuoQianDesk.Windows.MainWindow.ExpandedCardWidth,
                    GuoQianDesk.Windows.MainWindow.ExpandedCardHeight,
                    Path.Combine(outputDir, "win-ember-night.png"));

                // 4. 「宋式焚香」26 节点可破风拨烟流体专注幕（404 x 752 @ 2x = 808 x 1504）
                store.SetTheme(WorkspaceCoordinator.ThemeStyle.SolarPaper);
                store.ToggleFocusZipper(locked: true, taskTitle: "撰写第三章实验与消融分析");
                store.SetIncenseCurtainOpen(true);
                store.SetDesktopStage(WorkspaceCoordinator.CardStage.Expanded);
                RenderCardToPng(
                    win.BuildCardRootVisual(includeDropShadow: false),
                    GuoQianDesk.Windows.MainWindow.ExpandedCardWidth,
                    GuoQianDesk.Windows.MainWindow.ExpandedCardHeight,
                    Path.Combine(outputDir, "win-incense-zen.png"));
                store.SetIncenseCurtainOpen(false);

                // 5. 「鎏金扫光」二十四节气阴阳藏印匣（392 x 424 @ 2x = 784 x 848）
                var showcaseRecords = new List<SeasonalSealEngine.CompletionDayRecord>
                {
                    new("2026-02-05", 3, "立春开笔立签"),
                    new("2026-03-21", 4, "春分校准实验基线"),
                    new("2026-04-05", 5, "清明整理文献札记"),
                    new("2026-05-22", 4, "小满复盘周度任务"),
                    new("2026-06-21", 6, "夏至晨间核心推进"),
                    new("2026-09-23", 5, "秋分归档季度成果"),
                    new("2026-11-08", 4, "立冬收拢项目长串"),
                    new("2026-12-08", 7, "大雪温茶撰写第三章"),
                    new("2026-12-17", 3, "发布果签桌面端 v2.1.0")
                };
                var showcaseSeals = SeasonalSealEngine.ComputeSeals(showcaseRecords);
                var solarPalette = OrchardPalette.Resolve(WorkspaceCoordinator.ThemeStyle.SolarPaper);
                var cabinetContent = VisualSpectaclesBuilder.BuildSealCabinetCardContent(
                    showcaseSeals,
                    store.Almanac?.CurrentTerm ?? "大雪",
                    solarPalette,
                    WorkspaceCoordinator.ThemeStyle.SolarPaper,
                    onClose: () => { });
                RenderCardToPng(
                    cabinetContent,
                    392,
                    418,
                    Path.Combine(outputDir, "win-seal-cabinet.png"));

                // 6. v2.2.2 「灵犀拟签台」自然语言批量提炼与子任务拆解审阅笺（404 x 508 @ 2x = 808 x 1016）
                string sampleSeed = "明早9点半组会汇报（梳理核心结论大纲、汇总消融对比图表） 提前15分钟提醒 #科研 !!；下午2点半核对第三章表格 45m，晚上8点有氧慢跑30分钟";
                var composerBody = SmartFolioModulesBuilder.BuildAiDraftComposerCardContent(
                    store,
                    solarPalette,
                    onClose: () => { },
                    initialText: sampleSeed);
                var composerShell = OrchardTheme.CreateXuanGlassCard(
                    solarPalette,
                    WorkspaceCoordinator.ThemeStyle.SolarPaper,
                    0.97,
                    OrchardRadius.L,
                    composerBody,
                    trackHoverRim: false,
                    includeDropShadow: false,
                    animateAtmosphere: false);
                RenderCardToPng(
                    composerShell,
                    404,
                    508,
                    Path.Combine(outputDir, "win-ai-composer.png"));

                // 7. v2.2.0 「吉日倒数置顶签 + 十二时辰真实时长 ICS 双车道光轴 + 科学四象限宫格」全览笺（404 x 752 @ 2x）
                store.SetTheme(WorkspaceCoordinator.ThemeStyle.SolarPaper);
                store.ToggleFocusZipper(locked: false);
                var tz = store.ActiveTimeZone;
                string today = store.TodayYmd;
                store.SaveCountdown(null, "论文终稿截稿", TimeZoneHelper.ShiftYmd(today, 18), CountdownRecurrence.None, FruitKind.Tanghulu, isPinned: true);
                store.SaveCountdown(null, "立项纪念日", TimeZoneHelper.ShiftYmd(today, -365), CountdownRecurrence.None, FruitKind.Bread, isPinned: true);
                string ymdCompact = today.Replace("-", "");
                string demoIcs =
                    "BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VEVENT\r\n" +
                    "SUMMARY:实验室季度进展评审会\r\n" +
                    $"DTSTART:{ymdCompact}T100000\r\nDTEND:{ymdCompact}T113000\r\n" +
                    "END:VEVENT\r\nEND:VCALENDAR";
                store.ImportLocalIcsContent(demoIcs, "飞书日历", "#3B6E8C");
                if (TimeZoneHelper.ParseYmd(today) is var (sy, sm, sd))
                {
                    int? hawId = store.Lists.FirstOrDefault(l => l.Kind == ListKind.Tanghulu)?.Id;
                    int? tennisId = store.Lists.FirstOrDefault(l => l.Kind == ListKind.Tennis)?.Id;
                    int? breadId = store.Lists.FirstOrDefault(l => l.Kind == ListKind.Bread)?.Id;
                    store.CreateTask(new TaskDraft
                    {
                        Title = "汇报消融实验结论",
                        ListId = hawId,
                        PlanAt = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(sy, sm, sd, 10, 30, 0, tz)),
                        Priority = 2,
                        DurationMin = 60
                    });
                    store.CreateTask(new TaskDraft
                    {
                        Title = "精读顶会新论文两篇",
                        ListId = tennisId,
                        PlanAt = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(sy, sm, sd, 15, 0, 0, tz)),
                        Priority = 1,
                        DurationMin = 45
                    });
                    store.CreateTask(new TaskDraft
                    {
                        Title = "回复审稿邮件与报销单",
                        ListId = breadId,
                        PlanAt = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(sy, sm, sd, 13, 30, 0, tz)),
                        Priority = 0,
                        DurationMin = 30
                    });
                }
                store.UndoStack.Clear();
                store.SetPrimaryTab(PrimaryWorkspaceTab.Today);
                store.SetCalendarDisplayMode(WorkspaceCoordinator.CalendarDisplayMode.DaylightTimeline);
                store.SetTaskListDisplayMode(WorkspaceCoordinator.TaskListDisplayMode.QuadrantMatrix);
                store.SetDesktopStage(WorkspaceCoordinator.CardStage.Expanded);
                RenderCardToPng(
                    win.BuildCardRootVisual(includeDropShadow: false),
                    GuoQianDesk.Windows.MainWindow.ExpandedCardWidth,
                    GuoQianDesk.Windows.MainWindow.ExpandedCardHeight,
                    Path.Combine(outputDir, "win-quadrant-countdown.png"));

                // 8. v2.3.0 「四果百戏 · 专属微工坊」2×2 全景展示拼图（串签坊 + 对打球场 + 三炉烘焙坊 + 鲜榨破冰台，824 x 860 @ 2x）
                string atelierTmpDir = Path.Combine(Path.GetTempPath(), $"guoqian_win_atelier_snap_{Guid.NewGuid():N}");
                try
                {
                    using var atelierStore = new WorkspaceCoordinator(atelierTmpDir, version);
                    atelierStore.SetTheme(WorkspaceCoordinator.ThemeStyle.SolarPaper);
                    atelierStore.SetDesktopStage(WorkspaceCoordinator.CardStage.Expanded);
                    atelierStore.SetExpandedCalendarCollapsed(true);

                    var atTz = atelierStore.ActiveTimeZone;
                    string atToday = atelierStore.TodayYmd;
                    int? hawId = atelierStore.Lists.FirstOrDefault(l => l.Kind == ListKind.Tanghulu)?.Id;
                    int? tennisId = atelierStore.Lists.FirstOrDefault(l => l.Kind == ListKind.Tennis)?.Id;
                    int? breadId = atelierStore.Lists.FirstOrDefault(l => l.Kind == ListKind.Bread)?.Id;
                    int? lemonId = atelierStore.Lists.FirstOrDefault(l => l.Kind == ListKind.Lemon)?.Id;

                    var sealedProj = atelierStore.CreateTask(new TaskDraft { Title = "果签桌面 v2.2 双端交付", ListId = hawId });
                    if (sealedProj != null)
                    {
                        atelierStore.CreateTask(new TaskDraft { Title = "三时区单元测试全绿", ListId = hawId, ParentId = sealedProj.Id });
                        atelierStore.CreateTask(new TaskDraft { Title = "发布双平台签名安装包", ListId = hawId, ParentId = sealedProj.Id });
                        atelierStore.ToggleComplete(sealedProj);
                    }
                    var c1 = atelierStore.CreateTask(new TaskDraft { Title = "整理第三章消融实验数据", ListId = hawId });
                    if (c1 != null)
                    {
                        atelierStore.ToggleComplete(c1);
                        atelierStore.AppendContinuationTask(c1, "绘制主表与显著性误差线");
                    }

                    atelierStore.CreateTask(new TaskDraft { Title = "傍晚核心拉伸 15m", ListId = tennisId });
                    if (TimeZoneHelper.ParseYmd(atToday) is var (ay, am, ad))
                    {
                        var rallyTask = atelierStore.CreateTask(new TaskDraft
                        {
                            Title = "晨间英语听力精听",
                            ListId = tennisId,
                            DueAt = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(ay, am, ad, 8, 0, 0, atTz)),
                            Recur = new RecurRule { Freq = Freq.Daily, Interval = 1 }
                        });
                        if (rallyTask != null)
                            atelierStore.ToggleComplete(rallyTask);

                        atelierStore.SeedBreadStaplePreset(BreadStaplePreset.MorningWater);
                        var noonBread = atelierStore.SeedBreadStaplePreset(BreadStaplePreset.NoonEyeRest);
                        if (noonBread != null)
                            atelierStore.ToggleComplete(noonBread);
                        atelierStore.CreateTask(new TaskDraft
                        {
                            Title = "睡前翻阅闲书十页",
                            ListId = breadId,
                            PlanAt = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(ay, am, ad, 22, 0, 0, atTz))
                        });
                    }

                    string fourDaysAgo = TimeZoneHelper.ShiftYmd(atToday, -4);
                    if (TimeZoneHelper.ParseYmd(fourDaysAgo) is var (oy, om, od))
                    {
                        var sour1 = atelierStore.CreateTask(new TaskDraft
                        {
                            Title = "整理季度财务报销票据与水单",
                            ListId = lemonId,
                            DueAt = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(oy, om, od, 10, 0, 0, atTz)),
                            Priority = 1
                        });
                        if (sour1 != null)
                            atelierStore.SliceLemonIcebreaker(sour1, startFiveMinFocus: false);
                    }
                    atelierStore.UndoStack.Clear();
                    atelierStore.ClearActiveFlight();

                    var quadGrid = new Grid
                    {
                        Background = OrchardTheme.Brush(solarPalette.Bg),
                        Margin = new Thickness(0)
                    };
                    var innerPad = new Grid { Margin = new Thickness(12) };
                    innerPad.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
                    innerPad.RowDefinitions.Add(new RowDefinition { Height = new GridLength(12) });
                    innerPad.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
                    innerPad.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                    innerPad.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(12) });
                    innerPad.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

                    (FruitKind Fk, int Row, int Col)[] tiles =
                    {
                        (FruitKind.Tanghulu, 0, 0),
                        (FruitKind.Tennis, 0, 2),
                        (FruitKind.Bread, 2, 0),
                        (FruitKind.Lemon, 2, 2)
                    };
                    foreach (var (fk, r, c) in tiles)
                    {
                        var tileBody = new Border
                        {
                            Padding = new Thickness(10),
                            Child = FourFruitAteliersBuilder.CreateFourFruitAtelierView(fk, atelierStore, solarPalette, _ => { })
                        };
                        var tileCard = OrchardTheme.CreateXuanGlassCard(
                            solarPalette,
                            WorkspaceCoordinator.ThemeStyle.SolarPaper,
                            0.97,
                            OrchardRadius.L,
                            tileBody,
                            trackHoverRim: false,
                            includeDropShadow: false,
                            animateAtmosphere: false);
                        Grid.SetRow(tileCard, r);
                        Grid.SetColumn(tileCard, c);
                        innerPad.Children.Add(tileCard);
                    }
                    quadGrid.Children.Add(innerPad);

                    RenderCardToPng(
                        quadGrid,
                        824,
                        916,
                        Path.Combine(outputDir, "win-four-fruit-ateliers.png"));
                }
                finally
                {
                    TryDeleteDirectory(atelierTmpDir);
                }

                Console.WriteLine($"[PASS] 已成功输出 8 张 2x Retina Windows WPF 视觉快照至: {outputDir}");
                return 0;
            }
            catch (Exception ex)
            {
                Console.Error.WriteLine($"[FAIL] 渲染 Windows 视觉快照失败: {ex}");
                return 1;
            }
            finally
            {
                TryDeleteDirectory(tmpDir);
            }
        }

        private static void RenderCardToPng(FrameworkElement visual, double widthDip, double heightDip, string outPath)
        {
            var host = new Border
            {
                Width = widthDip,
                Height = heightDip,
                Background = Brushes.Transparent,
                UseLayoutRounding = true,
                SnapsToDevicePixels = true,
                Child = visual
            };
            TextOptions.SetTextFormattingMode(host, TextFormattingMode.Ideal);
            RenderOptions.SetBitmapScalingMode(host, BitmapScalingMode.HighQuality);

            var sz = new Size(widthDip, heightDip);
            host.Measure(sz);
            host.Arrange(new Rect(0, 0, widthDip, heightDip));
            host.UpdateLayout();

            int pixelW = (int)Math.Round(widthDip * 2.0);
            int pixelH = (int)Math.Round(heightDip * 2.0);
            var rtb = new RenderTargetBitmap(pixelW, pixelH, 192.0, 192.0, PixelFormats.Pbgra32);
            rtb.Render(host);

            var encoder = new PngBitmapEncoder();
            encoder.Frames.Add(BitmapFrame.Create(rtb));
            using var fs = new FileStream(outPath, FileMode.Create, FileAccess.Write);
            encoder.Save(fs);
        }

        private static void TryDeleteDirectory(string path)
        {
            try
            {
                if (Directory.Exists(path))
                    Directory.Delete(path, recursive: true);
            }
            catch { }
        }
    }
}
