using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.IO;
using System.Linq;
using System.Runtime.CompilerServices;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using GuoQianDesk.Core.Engine;
using GuoQianDesk.Core.Models;
using GuoQianDesk.Core.Storage;
using GuoQianDesk.Core.Sync;
using GuoQianDesk.Core.Time;
using TaskStatus = GuoQianDesk.Core.Models.TaskStatus;

namespace GuoQianDesk.Core.Store
{
    /// <summary>
    /// Windows 单机本地模式与联机增量同步模式的统一工作区协调状态机（与 macOS `WorkspaceCoordinator.swift` v1.0.1 100% 行为同构）。
    /// </summary>
    public sealed class WorkspaceCoordinator : INotifyPropertyChanged, IDisposable
    {
        public enum ThemeStyle { SolarPaper, EmberNight, MorningGlass, BambooGrove, FestiveGilded, IndigoStarlight }

        public enum WindowPinMode { DesktopWallpaper, FloatingTop, TrayOnly }

        public enum CardStage { EdgeRibbon, FocusPill, Compact, Expanded }

        public enum AmbientVisualIntensity { Full, Subtle }

        public enum CalendarDisplayMode { WeekOrMonth, DaylightTimeline }

        public enum TaskListDisplayMode { Stream, QuadrantMatrix }

        public sealed class TaskMutationSnapshot
        {
            public int TaskId { get; set; }
            public string? PrevPlanAt { get; init; }
            public string? PrevDueAt { get; init; }
            public string? PrevReminderAt { get; init; }
            public TaskBucket PrevBucket { get; init; } = TaskBucket.Active;
            public int PrevPriority { get; init; }
            public int? PrevListId { get; init; }
            public int? PrevDurationMin { get; init; }
            public RecurRule? PrevRecur { get; init; }
            public int? PrevPrevId { get; set; }
        }

        public enum TriageDecision { DoToday, DeferTomorrow, MoveToSomeday, CompleteNow }

        public enum DockSide { None, Left, Right }

        public sealed record InkBloomBurst(
            string Id,
            double NormX,
            double NormY,
            string ColorHex,
            DateTimeOffset CreatedAt);

        public sealed record ThemeRevealTransition(
            string Id,
            ThemeStyle PreviousTheme,
            double OriginNormX,
            double OriginNormY,
            DateTimeOffset StartedAt);

        public readonly record struct BasketFilter(bool IsAll, FruitKind? Fruit, int? CustomListId, bool IsSomeday = false)
        {
            public static BasketFilter All => new(true, null, null, false);
            public static BasketFilter Someday => new(false, null, null, true);
            public static BasketFilter FromFruit(FruitKind fk) => new(false, fk, null, false);
            public static BasketFilter FromCustomList(int id) => new(false, null, id, false);
        }

        public enum UndoActionType { Completed, SoftDeleted, FoldedCompleted, Rescheduled, BatchCreated, BatchMutated }

        public sealed class UndoTicket
        {
            public string Id { get; init; } = Guid.NewGuid().ToString("N");
            public string Message { get; init; } = "";
            public UndoActionType ActionType { get; init; }
            public int TaskId { get; set; }
            public string? PrevDueAt { get; init; }
            public string? PrevPlanAt { get; init; }
            public string? PrevReminderAt { get; init; }
            public TaskBucket PrevBucket { get; init; } = TaskBucket.Active;
            public int? CompletionRowId { get; init; }
            public List<int> SoftDeletedIds { get; set; } = new();
            public string DeletedStamp { get; init; } = "";
            public List<TargetRef> OnlineTargets { get; init; } = new();
            public int? DetachedSuccessorId { get; set; }
            public string FoldedDayYmd { get; init; } = "";
            public HashSet<string> PreviousFoldedKeys { get; init; } = new();
            public List<int> BatchCreatedIds { get; set; } = new();
            public List<TaskMutationSnapshot> BatchSnapshots { get; set; } = new();
        }

        public sealed record FlyingFruitEvent(
            string Id,
            string TaskKey,
            FruitKind? Fruit,
            string? ColorHex,
            double StartNormX = 0.09,
            double StartNormY = 0.64,
            double EndNormX = 0.56,
            double EndNormY = 0.11);

        private sealed class PersistedPreferences
        {
            public string StorageMode { get; set; } = "Standalone";
            public string? CustomStandaloneDir { get; set; }
            public string ThemeStyle { get; set; } = "SolarPaper";
            public double PaperOpacity { get; set; } = 0.88;
            public string PinMode { get; set; } = "FloatingTop";
            public string LastVisiblePinMode { get; set; } = "FloatingTop";
            public string DesktopStage { get; set; } = "Compact";
            public double? WindowLeft { get; set; }
            public double? WindowTop { get; set; }
            public bool GlobalHotkeysEnabled { get; set; } = true;
            public int FocusDurationMinutes { get; set; } = 25;
            public string DockedSide { get; set; } = "Right";
            public string AmbientVisualIntensity { get; set; } = "Full";
            public string CalendarDisplayMode { get; set; } = "WeekOrMonth";
            public string TaskListDisplayMode { get; set; } = "Stream";
            public AiProviderConfig? AiConfig { get; set; }
        }

        public event PropertyChangedEventHandler? PropertyChanged;
        public event Action? StateChanged;
        /// <summary>
        /// 仅每秒番茄倒计时跳秒时触发，供宿主窗口原地刷新时间数字与香灰进度而绝不重建整棵视觉树！
        /// </summary>
        public event Action? FocusTickChanged;
        public event Action<TaskItem>? ReminderFired;

        public string AppVersion { get; }
        public GuoQianApiClient ApiClient { get; } = new();
        public AiAssistantClient AiClient { get; } = new();
        private readonly string _appSupportRoot;
        private readonly string _prefsPath;
        private PersistedPreferences _prefs;

        private LocalTaskRepository _standaloneRepo;
        private LocalTaskRepository? _onlineRepo;
        private int? _lastKnownRemoteTaskRev;
        private int? _lastKnownRemoteCalendarRev;
        private string? _lastIcsCacheKey;
        private HashSet<string> _foldedDoneKeysForSelectedDay = new();

        public StorageMode StorageMode { get; private set; }
        public ThemeStyle CurrentTheme { get; private set; } = ThemeStyle.SolarPaper;
        public double PaperOpacity { get; private set; } = 0.88;
        public WindowPinMode PinMode { get; private set; } = WindowPinMode.FloatingTop;
        public WindowPinMode LastVisiblePinMode { get; private set; } = WindowPinMode.FloatingTop;
        public double? SavedWindowLeft => _prefs.WindowLeft;
        public double? SavedWindowTop => _prefs.WindowTop;
        public int? HighlightedTaskId { get; private set; }
        public bool GlobalHotkeysEnabled { get; private set; } = true;
        public DockSide DockedSide { get; set; } = DockSide.Right;
        public AmbientVisualIntensity VisualIntensity { get; private set; } = AmbientVisualIntensity.Full;
        public CalendarDisplayMode ActiveCalendarMode { get; private set; } = CalendarDisplayMode.WeekOrMonth;
        public TaskListDisplayMode ActiveTaskListMode { get; private set; } = TaskListDisplayMode.Stream;
        public PrimaryWorkspaceTab PrimaryTab { get; private set; } = PrimaryWorkspaceTab.Today;
        public ScheduleLens ActiveScheduleLens { get; private set; } = ScheduleLens.MonthSplit;
        public List<TaskItem> SomedayTasks { get; private set; } = new();
        public AiProviderConfig AiConfig { get; private set; } = new();

        public CardStage DesktopStage { get; private set; } = CardStage.Compact;
        public CardStage TrayFlyoutStage { get; private set; } = CardStage.Compact;
        public CardStage StageBeforeFocusPill { get; private set; } = CardStage.Compact;

        public string TodayYmd { get; private set; } = "";
        public string SelectedDayYmd { get; private set; } = "";
        public int ViewingYear { get; private set; }
        public int ViewingMonth { get; private set; }
        public BasketFilter ActiveFilter { get; private set; } = BasketFilter.All;
        public bool IsFruitAtelierActive { get; private set; } = true;
        public HashSet<int> ExpandedSubtaskParentIds { get; } = new();
        public bool IsShowingFoldedCompleted { get; private set; }

        public SolarAlmanac.AlmanacSnapshot? Almanac { get; private set; }
        public List<TaskList> Lists { get; private set; } = new();
        public List<TaskTag> Tags { get; private set; } = new();
        public List<TaskItem> TodayTasks { get; private set; } = new();
        public List<TaskItem> SelectedDayTasks { get; private set; } = new();
        public Dictionary<int, List<TaskItem>> SubtasksByParent { get; private set; } = new();
        public List<string> MonthGridDays { get; private set; } = new();
        public Dictionary<string, LocalTaskRepository.DaySummary> MonthSummaries { get; private set; } = new();

        public Dictionary<FruitKind, List<TaskItem>> PreviewTasksByFruit { get; private set; } = new();
        public Dictionary<FruitKind, int> SelectedDayPendingByFruit { get; private set; } = new();
        public int SelectedDayTotalPendingCount { get; private set; }
        public int FoldedCompletedCountForSelectedDay { get; private set; }

        public AuthSession? AuthSession { get; private set; }
        public string StandaloneDbPath { get; private set; } = "";
        public bool IsSyncing { get; private set; }
        public int PendingOutboxCount { get; private set; }
        public int FailedOutboxCount { get; private set; }
        public string? FailedOutboxFirstError { get; private set; }
        public string LastSyncText { get; private set; } = "单机本地 · 实时保存";
        public string? SyncErrorBanner { get; private set; }

        public List<UndoTicket> UndoStack { get; } = new();
        public HashSet<string> ArrivingKeys { get; } = new();
        public FlyingFruitEvent? ActiveFlight { get; private set; }
        public bool CelebrationSealVisible { get; private set; }
        public List<InkBloomBurst> InkBlooms { get; } = new();
        public ThemeRevealTransition? ActiveThemeReveal { get; private set; }
        public int? RecentlyClearedSubtaskParentId { get; private set; }
        public List<SeasonalSealEngine.StampedTermInfo> SeasonalSeals { get; private set; } = new();
        public List<TaskItem> OverdueTriageQueue { get; private set; } = new();
        public bool IsOverdueTriageOpen { get; private set; }
        public bool IsIncenseCurtainOpen { get; private set; }
        public bool IsAiComposerOpen { get; private set; }
        public string AiComposerSeedText { get; private set; } = "";
        public bool IsDailyPlanOpen { get; private set; }
        public bool IsDailyReviewOpen { get; private set; }
        public bool IsCountdownCabinetOpen { get; private set; }
        public bool IsExpandedCalendarCollapsed { get; private set; }
        public bool IsFocusZipperExpanded { get; private set; }
        public double NextSkewerTailSlotNormX { get; private set; } = 0.56;
        public double NextSkewerTailSlotNormY { get; private set; } = 0.11;

        public List<CountdownItem> Countdowns { get; private set; } = new();
        public List<CountdownItem> PinnedCountdowns { get; private set; } = new();
        public List<CalendarSubscription> CalendarSubscriptions { get; private set; } = new();
        public List<SubscribedCalendarEvent> SelectedDayIcsEvents { get; private set; } = new();
        public Dictionary<string, List<SubscribedCalendarEvent>> MonthIcsEventsByDay { get; private set; } = new();
        public List<TaskItem> ActiveReminderAlerts { get; } = new();
        public DailyReviewRecord? SelectedDayReview { get; private set; }

        // v2.3.0 四座「果袋专属微工坊」派生快照与拔签盖「收」印仪式状态
        public List<SealedSkewerRecord> SealedSkewers { get; private set; } = new();
        public List<List<TaskItem>> TanghuluChainGroups { get; private set; } = new();
        public List<TaskItem> TanghuluProjectTasks { get; private set; } = new();
        public int? PendingSealPromptTaskId { get; private set; }
        public string? ActiveSealCeremonyTitle { get; private set; }

        public List<TennisCourtItemSnapshot> TennisCourtSnapshots { get; private set; } = new();
        public List<TaskItem> UnruledTennisTasks { get; private set; } = new();
        public int TennisTodayPendingCount { get; private set; }
        public int TennisTodayReturnedCount { get; private set; }
        public int TennisBestRally { get; private set; }
        public int? PendingServeRuleTaskId { get; private set; }

        public BreadBakerySnapshot BreadBakerySnapshot { get; private set; } = new();
        public LemonAciditySnapshot LemonAciditySnapshot { get; private set; } = new();

        public bool IsFocusLocked { get; private set; }
        public int FocusDurationMinutes { get; private set; } = 25;
        public int ActiveFocusSessionMinutes { get; private set; } = 25;
        public int FocusRemainingSeconds { get; private set; } = 25 * 60;
        public string? FocusBoundTaskTitle { get; private set; }
        public int? FocusBoundTaskId { get; private set; }

        public WorkspaceCoordinator(string? appSupportRoot = null, string appVersion = "2.3.1")
        {
            AppVersion = appVersion;
            _appSupportRoot = appSupportRoot ?? Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "GuoQianDesk");
            Directory.CreateDirectory(_appSupportRoot);
            _prefsPath = Path.Combine(_appSupportRoot, "preferences.json");
            _prefs = LoadPreferences();

            if (Enum.TryParse<ThemeStyle>(_prefs.ThemeStyle, true, out var th)) CurrentTheme = th;
            PaperOpacity = Math.Clamp(_prefs.PaperOpacity, 0.60, 0.98);
            if (Enum.TryParse<WindowPinMode>(_prefs.PinMode, true, out var pm)) PinMode = pm;
            if (Enum.TryParse<WindowPinMode>(_prefs.LastVisiblePinMode, true, out var lv) && lv != WindowPinMode.TrayOnly)
                LastVisiblePinMode = lv;
            else if (PinMode != WindowPinMode.TrayOnly)
                LastVisiblePinMode = PinMode;
            if (Enum.TryParse<CardStage>(_prefs.DesktopStage, true, out var st) && st != CardStage.FocusPill)
                DesktopStage = st;
            GlobalHotkeysEnabled = _prefs.GlobalHotkeysEnabled;
            FocusDurationMinutes = Math.Clamp(_prefs.FocusDurationMinutes, 1, 180);
            ActiveFocusSessionMinutes = FocusDurationMinutes;
            FocusRemainingSeconds = FocusDurationMinutes * 60;
            if (Enum.TryParse<DockSide>(_prefs.DockedSide, true, out var ds)) DockedSide = ds;
            if (Enum.TryParse<AmbientVisualIntensity>(_prefs.AmbientVisualIntensity, true, out var vi)) VisualIntensity = vi;
            if (Enum.TryParse<CalendarDisplayMode>(_prefs.CalendarDisplayMode, true, out var cm)) ActiveCalendarMode = cm;
            if (Enum.TryParse<TaskListDisplayMode>(_prefs.TaskListDisplayMode, true, out var tm)) ActiveTaskListMode = tm;
            if (_prefs.AiConfig != null) AiConfig = _prefs.AiConfig;

            var defaultFile = Path.Combine(_appSupportRoot, "standalone", "guoqian_local.sqlite");
            var preferredFile = !string.IsNullOrWhiteSpace(_prefs.CustomStandaloneDir)
                ? Path.Combine(_prefs.CustomStandaloneDir, "guoqian_local.sqlite")
                : defaultFile;

            var opened = OpenStandaloneSafely(preferredFile, defaultFile);
            _standaloneRepo = opened.Repo;
            StandaloneDbPath = opened.ActualPath;
            SyncErrorBanner = opened.WarningMessage;

            AuthSession = CredentialVault.LoadSession(_appSupportRoot);
            if (string.Equals(_prefs.StorageMode, "Online", StringComparison.OrdinalIgnoreCase) && AuthSession != null)
            {
                StorageMode = StorageMode.Online;
                _onlineRepo = OpenOnlineCacheRepo(_appSupportRoot, AuthSession);
            }
            else
            {
                StorageMode = StorageMode.Standalone;
            }

            var tz = ActiveTimeZone;
            var nowParts = TimeZoneHelper.GetWallParts(DateTimeOffset.UtcNow, tz);
            TodayYmd = nowParts.Ymd;
            SelectedDayYmd = nowParts.Ymd;
            ViewingYear = nowParts.Year;
            ViewingMonth = nowParts.Month;
            Almanac = SolarAlmanac.Compute(nowParts.Ymd);

            ReloadAllFromActiveRepo();
        }

        public void Dispose()
        {
            _standaloneRepo.Dispose();
            _onlineRepo?.Dispose();
        }

        public TimeZoneInfo ActiveTimeZone
            => StorageMode == StorageMode.Online && AuthSession?.User.Timezone is string tzId
                ? TimeZoneHelper.Resolve(tzId)
                : TimeZoneInfo.Local;

        private LocalTaskRepository ActiveRepo
            => StorageMode == StorageMode.Online && _onlineRepo != null ? _onlineRepo : _standaloneRepo;

        private static (LocalTaskRepository Repo, string ActualPath, string? WarningMessage) OpenStandaloneSafely(string preferred, string fallback)
        {
            try
            {
                return (new LocalTaskRepository(preferred, true), preferred, null);
            }
            catch
            {
                if (!string.Equals(preferred, fallback, StringComparison.OrdinalIgnoreCase))
                {
                    try
                    {
                        return (new LocalTaskRepository(fallback, true), fallback,
                            "原自定义数据目录暂不可访问（可能未挂载或无权限），已安全回退至本地默认目录");
                    }
                    catch { }
                }
                return (new LocalTaskRepository(":memory:", true), ":memory:",
                    "本地磁盘受限，当前以临时保护库运行，请在设置中更换数据目录");
            }
        }

        private static LocalTaskRepository? OpenOnlineCacheRepo(string root, AuthSession session)
        {
            try
            {
                var safeHost = Regex.Replace(
                    session.Origin.Replace("https://", "").Replace("http://", ""),
                    @"[^a-zA-Z0-9._-]", "_");
                var cachePath = Path.Combine(root, "accounts", $"{safeHost}_u{session.User.Id}", "cache.sqlite");
                return new LocalTaskRepository(cachePath, seedStarterDataIfEmpty: false);
            }
            catch
            {
                return null;
            }
        }

        private PersistedPreferences LoadPreferences()
        {
            try
            {
                if (File.Exists(_prefsPath))
                    return JsonSerializer.Deserialize<PersistedPreferences>(File.ReadAllText(_prefsPath)) ?? new PersistedPreferences();
            }
            catch { }
            return new PersistedPreferences();
        }

        public void SavePreferences()
        {
            _prefs.StorageMode = StorageMode.ToString();
            _prefs.ThemeStyle = CurrentTheme.ToString();
            _prefs.PaperOpacity = PaperOpacity;
            _prefs.PinMode = PinMode.ToString();
            _prefs.LastVisiblePinMode = LastVisiblePinMode.ToString();
            if (DesktopStage != CardStage.FocusPill)
                _prefs.DesktopStage = DesktopStage.ToString();
            _prefs.GlobalHotkeysEnabled = GlobalHotkeysEnabled;
            _prefs.FocusDurationMinutes = FocusDurationMinutes;
            _prefs.DockedSide = DockedSide.ToString();
            _prefs.AmbientVisualIntensity = VisualIntensity.ToString();
            _prefs.CalendarDisplayMode = ActiveCalendarMode.ToString();
            _prefs.TaskListDisplayMode = ActiveTaskListMode.ToString();
            _prefs.AiConfig = AiConfig;
            try
            {
                File.WriteAllText(_prefsPath, JsonSerializer.Serialize(_prefs, new JsonSerializerOptions { WriteIndented = true }));
            }
            catch { }
        }

        // MARK: - 配置变更动作

        public void SetTheme(ThemeStyle theme)
        {
            if (CurrentTheme == theme) return;
            CurrentTheme = theme;
            SavePreferences();
            NotifyAll();
        }

        public void SwitchThemeWithCurtain(ThemeStyle nextTheme, double originNormX = 0.86, double originNormY = 0.06)
        {
            if (CurrentTheme == nextTheme) return;
            var prev = CurrentTheme;
            ActiveThemeReveal = new ThemeRevealTransition(
                Guid.NewGuid().ToString("N"),
                prev,
                Math.Clamp(originNormX, 0.02, 0.98),
                Math.Clamp(originNormY, 0.02, 0.98),
                DateTimeOffset.UtcNow);
            CurrentTheme = nextTheme;
            SavePreferences();
            NotifyAll();
            _ = ClearThemeRevealLaterAsync(ActiveThemeReveal.Id);
        }

        public void CycleThemeWithCurtain(double originNormX = 0.86, double originNormY = 0.52)
        {
            var next = CurrentTheme switch
            {
                ThemeStyle.SolarPaper => ThemeStyle.EmberNight,
                ThemeStyle.EmberNight => ThemeStyle.MorningGlass,
                ThemeStyle.MorningGlass => ThemeStyle.BambooGrove,
                ThemeStyle.BambooGrove => ThemeStyle.FestiveGilded,
                ThemeStyle.FestiveGilded => ThemeStyle.IndigoStarlight,
                _ => ThemeStyle.SolarPaper
            };
            SwitchThemeWithCurtain(next, originNormX, originNormY);
        }

        public void SetExpandedCalendarCollapsed(bool collapsed)
        {
            if (IsExpandedCalendarCollapsed == collapsed) return;
            IsExpandedCalendarCollapsed = collapsed;
            NotifyAll();
        }

        public void ToggleExpandedCalendarCollapsed() => SetExpandedCalendarCollapsed(!IsExpandedCalendarCollapsed);

        public void SetFocusZipperExpanded(bool expanded)
        {
            if (IsFocusZipperExpanded == expanded) return;
            IsFocusZipperExpanded = expanded;
            NotifyAll();
        }

        public void UpdateNextSkewerTailSlotNorm(double x, double y)
        {
            if (!double.IsFinite(x) || !double.IsFinite(y)) return;
            NextSkewerTailSlotNormX = Math.Clamp(x, 0.12, 0.95);
            NextSkewerTailSlotNormY = Math.Clamp(y, 0.04, 0.45);
        }

        private async Task ClearThemeRevealLaterAsync(string revealId)
        {
            await Task.Delay(440);
            if (ActiveThemeReveal?.Id == revealId)
            {
                ActiveThemeReveal = null;
                NotifyAll();
            }
        }

        public void SetVisualIntensity(AmbientVisualIntensity intensity)
        {
            if (VisualIntensity == intensity) return;
            VisualIntensity = intensity;
            SavePreferences();
            NotifyAll();
        }

        public void SetCalendarDisplayMode(CalendarDisplayMode mode)
        {
            if (ActiveCalendarMode == mode) return;
            ActiveCalendarMode = mode;
            SavePreferences();
            NotifyAll();
        }

        public void SetTaskListDisplayMode(TaskListDisplayMode mode)
        {
            if (ActiveTaskListMode == mode) return;
            ActiveTaskListMode = mode;
            SavePreferences();
            NotifyAll();
        }

        public void UpdateAiConfig(AiProviderConfig config, string? newApiKey = null)
        {
            AiConfig = config;
            if (newApiKey != null)
            {
                CredentialVault.SaveAiApiKey(newApiKey, _appSupportRoot);
            }
            SavePreferences();
            NotifyAll();
        }

        public string LoadSavedAiApiKey() => CredentialVault.LoadAiApiKey(_appSupportRoot) ?? "";

        public void SetOverdueTriageOpen(bool open)
        {
            if (IsOverdueTriageOpen == open) return;
            IsOverdueTriageOpen = open;
            NotifyAll();
        }

        public void SetIncenseCurtainOpen(bool open)
        {
            if (IsIncenseCurtainOpen == open) return;
            IsIncenseCurtainOpen = open;
            NotifyAll();
        }

        public void EnterFocusPill()
        {
            if (DesktopStage == CardStage.Compact || DesktopStage == CardStage.Expanded)
                StageBeforeFocusPill = DesktopStage;
            SetDesktopStage(CardStage.FocusPill);
        }

        public void ExitFocusPill()
        {
            SetDesktopStage(StageBeforeFocusPill == CardStage.Expanded ? CardStage.Expanded : CardStage.Compact);
        }

        public void TriggerInkBloom(double normX, double normY, string colorHex)
        {
            if (VisualIntensity == AmbientVisualIntensity.Subtle) return;
            var burst = new InkBloomBurst(
                Guid.NewGuid().ToString("N"),
                Math.Clamp(normX, 0.02, 0.98),
                Math.Clamp(normY, 0.02, 0.98),
                colorHex,
                DateTimeOffset.UtcNow);
            InkBlooms.Add(burst);
            while (InkBlooms.Count > 6)
                InkBlooms.RemoveAt(0);
            NotifyAll();
            _ = RemoveInkBloomLaterAsync(burst.Id);
        }

        private async Task RemoveInkBloomLaterAsync(string burstId)
        {
            await Task.Delay(520);
            if (InkBlooms.RemoveAll(b => b.Id == burstId) > 0)
                NotifyAll();
        }

        public void SetPaperOpacity(double opacity)
        {
            PaperOpacity = Math.Clamp(opacity, 0.60, 0.98);
            SavePreferences();
            NotifyAll();
        }

        public void SetPinMode(WindowPinMode mode)
        {
            if (mode != WindowPinMode.TrayOnly)
                LastVisiblePinMode = mode;
            PinMode = mode;
            SavePreferences();
            NotifyAll();
        }

        public bool IsDesktopStickerHidden => PinMode == WindowPinMode.TrayOnly;

        public void HideDesktopSticker()
        {
            if (PinMode != WindowPinMode.TrayOnly)
                LastVisiblePinMode = PinMode;
            SetPinMode(WindowPinMode.TrayOnly);
        }

        public void ShowDesktopSticker()
        {
            var restoreMode = LastVisiblePinMode == WindowPinMode.TrayOnly ? WindowPinMode.FloatingTop : LastVisiblePinMode;
            SetPinMode(restoreMode);
        }

        public void ToggleDesktopStickerVisibility()
        {
            if (IsDesktopStickerHidden) ShowDesktopSticker();
            else HideDesktopSticker();
        }

        public void SaveWindowPosition(double left, double top)
        {
            if (!double.IsFinite(left) || !double.IsFinite(top)) return;
            _prefs.WindowLeft = Math.Round(left, 1);
            _prefs.WindowTop = Math.Round(top, 1);
            SavePreferences();
        }

        public void FocusAndHighlightTask(TaskItem task)
        {
            if (TimeZoneHelper.Ymd(task.EffectiveIso, ActiveTimeZone) is string ymd)
                SelectDay(ymd);
            ActiveFilter = BasketFilter.All;
            HighlightedTaskId = task.RealTaskId;
            NotifyAll();
            _ = ClearHighlightLaterAsync(task.RealTaskId);
        }

        public void ClearHighlightedTask(int taskId)
        {
            if (HighlightedTaskId == taskId)
            {
                HighlightedTaskId = null;
            }
        }

        private async Task ClearHighlightLaterAsync(int taskId)
        {
            await Task.Delay(2200);
            if (HighlightedTaskId == taskId)
            {
                HighlightedTaskId = null;
                NotifyAll();
            }
        }

        public void SetGlobalHotkeysEnabled(bool enabled)
        {
            GlobalHotkeysEnabled = enabled;
            SavePreferences();
            NotifyAll();
        }

        public void SetFocusDurationMinutes(int minutes)
        {
            FocusDurationMinutes = Math.Clamp(minutes, 1, 180);
            if (!IsFocusLocked)
            {
                ActiveFocusSessionMinutes = FocusDurationMinutes;
                FocusRemainingSeconds = FocusDurationMinutes * 60;
            }
            SavePreferences();
            NotifyAll();
        }

        public void SetDesktopStage(CardStage stage)
        {
            if (DesktopStage == stage) return;
            DesktopStage = stage;
            if (stage == CardStage.Compact)
            {
                PrimaryTab = PrimaryWorkspaceTab.Today;
                ActiveFilter = BasketFilter.All;
                IsFruitAtelierActive = false;
                if (ActiveTaskListMode == TaskListDisplayMode.QuadrantMatrix)
                    ActiveTaskListMode = TaskListDisplayMode.Stream;
            }
            if (stage != CardStage.FocusPill)
                SavePreferences();
            NotifyAll();
        }

        public void SetTrayFlyoutStage(CardStage stage)
        {
            if (TrayFlyoutStage == stage) return;
            TrayFlyoutStage = stage;
            if (stage == CardStage.Compact)
            {
                PrimaryTab = PrimaryWorkspaceTab.Today;
                ActiveFilter = BasketFilter.All;
                IsFruitAtelierActive = false;
                if (ActiveTaskListMode == TaskListDisplayMode.QuadrantMatrix)
                    ActiveTaskListMode = TaskListDisplayMode.Stream;
            }
            NotifyAll();
        }

        public void SetDockedSide(DockSide side)
        {
            if (DockedSide == side) return;
            DockedSide = side;
            SavePreferences();
            NotifyAll();
        }

        public void SetPrimaryTab(PrimaryWorkspaceTab tab)
        {
            if (PrimaryTab == tab) return;
            PrimaryTab = tab;
            if (tab == PrimaryWorkspaceTab.Schedule)
            {
                ActiveCalendarMode = ActiveScheduleLens == ScheduleLens.Timeline
                    ? CalendarDisplayMode.DaylightTimeline
                    : CalendarDisplayMode.WeekOrMonth;
            }
            else if (ActiveCalendarMode == CalendarDisplayMode.DaylightTimeline && tab == PrimaryWorkspaceTab.Lists)
            {
                ActiveCalendarMode = CalendarDisplayMode.WeekOrMonth;
            }
            NotifyAll();
        }

        public void SetScheduleLens(ScheduleLens lens)
        {
            PrimaryTab = PrimaryWorkspaceTab.Schedule;
            ActiveScheduleLens = lens;
            ActiveCalendarMode = lens == ScheduleLens.Timeline
                ? CalendarDisplayMode.DaylightTimeline
                : CalendarDisplayMode.WeekOrMonth;
            NotifyAll();
        }

        public void SetBasketFilter(BasketFilter filter)
        {
            bool changed = ActiveFilter != filter;
            ActiveFilter = filter;
            if (changed && filter.Fruit.HasValue)
            {
                IsFruitAtelierActive = true;
                if (ActiveTaskListMode != TaskListDisplayMode.Stream)
                    ActiveTaskListMode = TaskListDisplayMode.Stream;
            }
            NotifyAll();
        }

        public void SetFruitAtelierActive(bool active)
        {
            if (IsFruitAtelierActive == active && (!active || ActiveTaskListMode == TaskListDisplayMode.Stream))
                return;
            IsFruitAtelierActive = active;
            if (active && ActiveTaskListMode != TaskListDisplayMode.Stream)
                ActiveTaskListMode = TaskListDisplayMode.Stream;
            NotifyAll();
        }

        public void EnterFruitAtelier(FruitKind fruit, bool expandStage = false)
        {
            if (expandStage && DesktopStage == CardStage.Compact)
                DesktopStage = CardStage.Expanded;
            ActiveTaskListMode = TaskListDisplayMode.Stream;
            ActiveFilter = BasketFilter.FromFruit(fruit);
            IsFruitAtelierActive = true;
            NotifyAll();
        }

        // MARK: - 数据加载与同源计数

        public FruitKind? EffectiveBasketFruit(TaskItem task, TimeZoneInfo tz)
        {
            if (task.Status == TaskStatus.Pending &&
                TimeZoneHelper.Ymd(task.EffectiveIso, tz) is string effYmd &&
                string.CompareOrdinal(effYmd, TodayYmd) < 0)
            {
                return FruitKind.Lemon;
            }
            return task.List?.Kind.ToFruit();
        }

        private static string CompletedRowHideKey(TaskItem task)
            => $"done:{task.RealTaskId}:{task.CompletionLogId ?? 0}:{task.CompletedAt ?? ""}";

        private HashSet<string> LoadFoldedDoneKeys(string dayYmd, LocalTaskRepository repo)
        {
            var raw = repo.GetMeta($"folded_done_{dayYmd}");
            if (string.IsNullOrEmpty(raw)) return new HashSet<string>();
            try
            {
                var arr = JsonSerializer.Deserialize<List<string>>(raw);
                return arr != null ? new HashSet<string>(arr) : new HashSet<string>();
            }
            catch
            {
                return new HashSet<string>();
            }
        }

        private static void SaveFoldedDoneKeys(ISet<string> keys, string dayYmd, LocalTaskRepository repo)
        {
            if (keys.Count == 0)
                repo.SetMeta($"folded_done_{dayYmd}", null);
            else
                repo.SetMeta($"folded_done_{dayYmd}", JsonSerializer.Serialize(keys.OrderBy(x => x).ToList()));
        }

        public void ReloadAllFromActiveRepo()
        {
            var tz = ActiveTimeZone;
            var curParts = TimeZoneHelper.GetWallParts(DateTimeOffset.UtcNow, tz);
            if (TodayYmd != curParts.Ymd)
            {
                bool wasViewingOldToday = SelectedDayYmd == TodayYmd;
                TodayYmd = curParts.Ymd;
                if (wasViewingOldToday) SelectedDayYmd = curParts.Ymd;
            }
            Almanac = SolarAlmanac.Compute(SelectedDayYmd);

            var repo = ActiveRepo;
            Lists = repo.FetchLists(TodayYmd, tz);
            Tags = repo.FetchTags();
            TodayTasks = repo.FetchTodayTasks(TodayYmd, tz);
            SelectedDayTasks = repo.FetchTasksForDay(SelectedDayYmd, TodayYmd, tz);
            SomedayTasks = repo.FetchAllActiveTasks()
                .Where(t => t.ParentId == null && t.Status == TaskStatus.Pending && t.Bucket == TaskBucket.Someday)
                .ToList();

            var subMap = new Dictionary<int, List<TaskItem>>();
            foreach (var task in SelectedDayTasks)
            {
                if (!task.IsSyntheticCompletionRow && (task.Subtasks.Total > 0 || ExpandedSubtaskParentIds.Contains(task.Id)))
                {
                    subMap[task.Id] = repo.FetchSubtasks(task.Id);
                }
            }

            var (days, sumMap) = repo.BuildMonthSummaries(ViewingYear, ViewingMonth, TodayYmd, tz);
            MonthGridDays = days;
            MonthSummaries = sumMap;

            var pendingOnDay = SelectedDayTasks.Where(t => t.Status == TaskStatus.Pending).ToList();
            SelectedDayTotalPendingCount = pendingOnDay.Count;
            var countsMap = new Dictionary<FruitKind, int>();
            var previewsMap = new Dictionary<FruitKind, List<TaskItem>>();
            foreach (var fk in FruitKindExtensions.All)
            {
                var matched = pendingOnDay.Where(t => EffectiveBasketFruit(t, tz) == fk).ToList();
                countsMap[fk] = matched.Count;
                previewsMap[fk] = matched.Take(3).ToList();
            }
            SelectedDayPendingByFruit = countsMap;
            PreviewTasksByFruit = previewsMap;

            var foldedKeys = LoadFoldedDoneKeys(SelectedDayYmd, repo);
            _foldedDoneKeysForSelectedDay = foldedKeys;
            FoldedCompletedCountForSelectedDay = SelectedDayTasks.Count(t =>
                t.Status == TaskStatus.Done && foldedKeys.Contains(CompletedRowHideKey(t)));

            var dailySummaries = repo.FetchDailyCompletionSummaries(tz);
            SeasonalSeals = SeasonalSealEngine.ComputeSeals(dailySummaries);
            OverdueTriageQueue = repo.FetchOverduePendingTasks(TodayYmd, tz);
            if (OverdueTriageQueue.Count == 0 && IsOverdueTriageOpen)
                IsOverdueTriageOpen = false;

            RecomputeFourFruitAtelierSnapshots(repo, tz, subMap);
            SubtasksByParent = subMap;

            Countdowns = repo.FetchCountdowns();
            PinnedCountdowns = Countdowns.Where(c => c.IsPinned).Take(2).ToList();
            CalendarSubscriptions = repo.FetchCalendarSubscriptions();
            RecomputeSubscribedCalendarEvents(tz);
            SelectedDayReview = repo.FetchDailyReview(SelectedDayYmd);

            PendingOutboxCount = repo.LoadOutbox(includePermanentErrors: false).Count;
            var permFailed = repo.LoadPermanentErrorOutbox();
            FailedOutboxCount = permFailed.Count;
            FailedOutboxFirstError = permFailed.FirstOrDefault()?.LastError;

            if (StorageMode == StorageMode.Standalone)
                LastSyncText = "本地保存 · 自动更新";

            NotifyAll();
        }

        public List<TaskItem> FilteredTasksForDisplay
        {
            get
            {
                if (ActiveFilter.IsSomeday)
                    return SomedayTasks;
                var tz = ActiveTimeZone;
                return SelectedDayTasks.Where(task =>
                {
                    if (task.Status == TaskStatus.Done &&
                        !IsShowingFoldedCompleted &&
                        _foldedDoneKeysForSelectedDay.Contains(CompletedRowHideKey(task)))
                    {
                        return false;
                    }
                    if (ActiveFilter.IsAll) return true;
                    if (ActiveFilter.Fruit is FruitKind fk)
                        return EffectiveBasketFruit(task, tz) == fk;
                    if (ActiveFilter.CustomListId is int lid)
                        return task.ListId == lid;
                    return true;
                }).ToList();
            }
        }

        public List<(string DayYmd, List<TaskItem> Tasks)> FetchUpcoming14DayGroups()
        {
            var repo = ActiveRepo;
            var tz = ActiveTimeZone;
            var result = new List<(string DayYmd, List<TaskItem> Tasks)>();
            for (int offset = 0; offset < 14; offset++)
            {
                string ymd = TimeZoneHelper.ShiftYmd(TodayYmd, offset);
                var dayItems = repo.FetchTasksForDay(ymd, TodayYmd, tz)
                    .Where(t => t.Status == TaskStatus.Pending || ymd == TodayYmd)
                    .ToList();
                if (dayItems.Count > 0 || offset <= 2)
                    result.Add((ymd, dayItems));
            }
            return result;
        }

        public List<TaskItem> PreviewTasks(FruitKind fruit, int limit = 3)
            => PreviewTasksByFruit.TryGetValue(fruit, out var list) ? list.Take(limit).ToList() : new List<TaskItem>();

        public string TrayStatusTitle
        {
            get
            {
                if (IsFocusLocked)
                {
                    int mm = FocusRemainingSeconds / 60;
                    int ss = FocusRemainingSeconds % 60;
                    return $"专注中 {mm:D2}:{ss:D2}";
                }
                int done = TodayTasks.Count(t => t.Status == TaskStatus.Done && !ArrivingKeys.Contains($"t-{t.RealTaskId}"));
                return $"今日待办 {done}/{TodayTasks.Count}";
            }
        }

        // MARK: - 日历导航

        public void SelectDay(string ymd)
        {
            SelectedDayYmd = ymd;
            IsShowingFoldedCompleted = false;
            if (TimeZoneHelper.ParseYmd(ymd) is var (y, m, _))
            {
                ViewingYear = y;
                ViewingMonth = m;
            }
            ReloadAllFromActiveRepo();
        }

        public void JumpToToday()
        {
            var p = TimeZoneHelper.GetWallParts(DateTimeOffset.UtcNow, ActiveTimeZone);
            ViewingYear = p.Year;
            ViewingMonth = p.Month;
            SelectedDayYmd = p.Ymd;
            IsShowingFoldedCompleted = false;
            ReloadAllFromActiveRepo();
        }

        public void ShiftMonth(int delta)
        {
            int total = Math.Max(2000 * 12, ViewingYear * 12 + (ViewingMonth - 1) + delta);
            ViewingYear = total / 12;
            ViewingMonth = (total % 12) + 1;
            ReloadAllFromActiveRepo();
        }

        public List<string> CurrentWeekDays
        {
            get
            {
                if (TimeZoneHelper.DaysFromYmd(SelectedDayYmd) is not int curDays)
                    return new List<string>();
                int dow0Sun = TimeZoneHelper.Weekday0Sun(curDays);
                int monday = curDays - ((dow0Sun + 6) % 7);
                return Enumerable.Range(0, 7).Select(i => TimeZoneHelper.YmdFromDays(monday + i)).ToList();
            }
        }

        // MARK: - 任务增删改与底部橡皮擦无损收纳

        public TaskItem? QuickAdd(string rawInput, FruitKind? defaultFruit = null)
        {
            var trimmed = rawInput.Trim();
            if (string.IsNullOrEmpty(trimmed)) return null;

            var tz = ActiveTimeZone;
            var parsed = QuickCaptureParser.Parse(trimmed, Lists, Tags, tz);

            int? chosenListId = parsed.ListId;
            if (!chosenListId.HasValue && defaultFruit.HasValue)
                chosenListId = Lists.FirstOrDefault(l => l.Kind.ToFruit() == defaultFruit.Value)?.Id;
            if (!chosenListId.HasValue)
            {
                if (ActiveFilter.Fruit is FruitKind fk && fk != FruitKind.Lemon)
                    chosenListId = Lists.FirstOrDefault(l => l.Kind.ToFruit() == fk)?.Id;
                else if (ActiveFilter.CustomListId is int lid)
                    chosenListId = lid;
            }

            var planIso = parsed.PlanIso;
            if (parsed.Bucket != TaskBucket.Someday &&
                planIso == null &&
                parsed.DueIso == null &&
                SelectedDayYmd != TodayYmd &&
                TimeZoneHelper.ParseYmd(SelectedDayYmd) is var (y, m, d))
            {
                planIso = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(y, m, d, 9, 0, 0, tz));
            }

            var effectiveBucket = (parsed.Recur != null || parsed.DueIso != null || planIso != null)
                ? TaskBucket.Active
                : parsed.Bucket;

            return CreateTask(new TaskDraft
            {
                Title = parsed.Title,
                ListId = chosenListId,
                DueAt = parsed.DueIso,
                PlanAt = planIso,
                ReminderAt = parsed.ReminderIso,
                RemindOffsetMin = parsed.RemindOffsetMin,
                Priority = parsed.Priority,
                DurationMin = parsed.DurationMin,
                Bucket = effectiveBucket,
                Recur = parsed.Recur,
                TagIds = parsed.MatchedTagIds.Count > 0 ? parsed.MatchedTagIds : null,
                TagNames = parsed.NewTagNames.Count > 0 ? parsed.NewTagNames : null
            });
        }

        public TaskItem? CreateTask(TaskDraft draft)
        {
            var tz = ActiveTimeZone;
            var repo = ActiveRepo;
            bool isOnline = StorageMode == StorageMode.Online && AuthSession != null;
            var tempId = isOnline ? $"tmp_{Guid.NewGuid():D}".ToLowerInvariant() : null;

            TaskItem created;
            try
            {
                created = repo.CreateTask(draft, tz, useNegativeTempId: isOnline, clientTempId: tempId);
            }
            catch
            {
                return null;
            }

            if (isOnline && tempId != null)
            {
                var safeBucket = (created.Recur != null || created.DueAt != null || created.PlanAt != null)
                    ? "active"
                    : (draft.Bucket ?? TaskBucket.Active).ToString().ToLowerInvariant();
                var payload = new JsonObject
                {
                    ["title"] = draft.Title,
                    ["priority"] = draft.Priority,
                    ["bucket"] = safeBucket
                };
                if (!string.IsNullOrEmpty(draft.Notes)) payload["notes"] = draft.Notes;
                if (draft.ListId is int lid && lid > 0) payload["list_id"] = lid;
                if (draft.ParentId is int pid)
                {
                    if (pid > 0) payload["parent_id"] = pid;
                    else if (repo.FetchTaskById(pid)?.ClientTempId is string pTemp) payload["parent_id"] = pTemp;
                }
                if (created.PrevId is int prevId)
                {
                    if (prevId > 0) payload["prev_id"] = prevId;
                    else if (repo.FetchTaskById(prevId)?.ClientTempId is string prevTemp) payload["prev_id"] = prevTemp;
                }
                if (created.DueAt != null) payload["due_at"] = created.DueAt;
                if (created.PlanAt != null) payload["plan_at"] = created.PlanAt;
                if (created.ReminderAt != null) payload["reminder_at"] = created.ReminderAt;
                if (created.RemindOffsetMin.HasValue) payload["remind_offset_min"] = created.RemindOffsetMin.Value;
                if (created.DurationMin.HasValue) payload["duration_min"] = created.DurationMin.Value;
                if (created.Recur != null)
                {
                    var rc = created.Recur.Clone();
                    rc.Anchor = null;
                    payload["recur"] = JsonSerializer.SerializeToNode(rc);
                }
                if (draft.TagIds != null)
                {
                    var posIds = draft.TagIds.Where(x => x > 0).ToList();
                    if (posIds.Count > 0)
                    {
                        var arr = new JsonArray();
                        foreach (int x in posIds) arr.Add(x);
                        payload["tag_ids"] = arr;
                    }
                }
                if (draft.TagNames != null && draft.TagNames.Count > 0)
                {
                    var arr = new JsonArray();
                    foreach (var s in draft.TagNames) arr.Add(s);
                    payload["tag_names"] = arr;
                }

                repo.EnqueueMutation(new MutationItem { Op = MutationOp.TaskCreate, TempId = tempId, Payload = payload });
                _ = TriggerSyncNowAsync();
            }

            ReloadAllFromActiveRepo();
            return created;
        }

        public void ToggleComplete(TaskItem task, double? sourceNormX = null, double? sourceNormY = null)
        {
            if (task.VirtualOccurrence) return;

            if (task.Status == TaskStatus.Done)
            {
                UndoComplete(
                    task.RealTaskId,
                    task.IsSyntheticCompletionRow ? task.DueAt : null,
                    task.CompletionLogId);
                return;
            }

            var tz = ActiveTimeZone;
            var repo = ActiveRepo;
            var outcome = repo.CompleteTask(task.RealTaskId, tz);
            if (outcome == null) return;

            if (outcome.AllSubtasksJustCleared && task.ParentId is int pid)
            {
                RecentlyClearedSubtaskParentId = pid;
                if (repo.FetchTaskById(pid) is TaskItem parentTask && parentTask.Status == TaskStatus.Pending)
                    PendingSealPromptTaskId = pid;
                _ = ClearSubtaskStampLaterAsync(pid);
            }
            if (!task.ParentId.HasValue && PendingSealPromptTaskId == task.RealTaskId)
                PendingSealPromptTaskId = null;

            var key = $"t-{task.RealTaskId}";
            if (!task.ParentId.HasValue)
            {
                ArrivingKeys.Add(key);
                ActiveFlight = new FlyingFruitEvent(
                    Guid.NewGuid().ToString("N"),
                    key,
                    task.FruitKind,
                    task.List?.Color,
                    Math.Clamp(sourceNormX ?? 0.09, 0.03, 0.97),
                    Math.Clamp(sourceNormY ?? 0.64, 0.03, 0.97),
                    NextSkewerTailSlotNormX,
                    NextSkewerTailSlotNormY);
                _ = ClearArrivingKeyLaterAsync(key);
            }

            string completionToast = $"已点亮「{task.Title}」";
            if (task.Recur != null && outcome.UpdatedTask.DueAt is string nextIso && outcome.UpdatedTask.Status == TaskStatus.Pending)
            {
                string nextServe = FormatServeMomentLabel(nextIso, TodayYmd, tz, "下次回球：");
                completionToast = $"已挥拍「{task.Title}」· {nextServe}";
            }
            else if (TimeZoneHelper.Ymd(task.EffectiveIso, tz) is string effYmd &&
                     TimeZoneHelper.DaysFromYmd(effYmd) is int effDays &&
                     TimeZoneHelper.DaysFromYmd(TodayYmd) is int tDays &&
                     (tDays - effDays) >= 1)
            {
                int overdueDays = tDays - effDays;
                int dropDeg = Math.Min(14, overdueDays);
                completionToast = $"积压 {overdueDays} 天的酸，挤掉了（-{dropDeg}°）· {task.Title}";
            }
            else if (outcome.AllSubtasksJustCleared &&
                     task.ParentId is int clearedPid &&
                     repo.FetchTaskById(clearedPid) is TaskItem clearedParent &&
                     clearedParent.Status == TaskStatus.Pending)
            {
                completionToast = $"「{clearedParent.Title}」子果已满 · 可拔签收印";
            }

            PushUndoTicket(new UndoTicket
            {
                Message = completionToast,
                ActionType = UndoActionType.Completed,
                TaskId = task.RealTaskId,
                PrevDueAt = outcome.PreviousDueAt,
                CompletionRowId = outcome.CompletionRowId
            });

            if (StorageMode == StorageMode.Online && AuthSession != null)
            {
                var payload = new JsonObject();
                if (task.Recur != null && outcome.PreviousDueAt != null)
                    payload["occurrence"] = outcome.PreviousDueAt;

                repo.EnqueueMutation(new MutationItem
                {
                    Op = MutationOp.TaskComplete,
                    TargetId = GetTargetRef(task),
                    Payload = payload
                });
                _ = TriggerSyncNowAsync();
            }

            ReloadAllFromActiveRepo();

            if (TodayTasks.Count > 0 && TodayTasks.All(t => t.Status == TaskStatus.Done))
            {
                CelebrationSealVisible = true;
                NotifyAll();
                _ = ClearCelebrationLaterAsync();
            }
        }

        private async Task ClearCelebrationLaterAsync()
        {
            await Task.Delay(2200);
            CelebrationSealVisible = false;
            ActiveFlight = null;
            NotifyAll();
        }

        private async Task ClearArrivingKeyLaterAsync(string key)
        {
            await Task.Delay(420);
            SettleArrivingKey(key);
        }

        public void SettleArrivingKey(string key)
        {
            bool changed = ArrivingKeys.Remove(key);
            if (ActiveFlight?.TaskKey == key)
            {
                ActiveFlight = null;
                changed = true;
            }
            if (changed) NotifyAll();
        }

        public void ClearActiveFlight()
        {
            ActiveFlight = null;
            ArrivingKeys.Clear();
            NotifyAll();
        }

        private async Task ClearSubtaskStampLaterAsync(int parentId)
        {
            await Task.Delay(1400);
            if (RecentlyClearedSubtaskParentId == parentId)
            {
                RecentlyClearedSubtaskParentId = null;
                NotifyAll();
            }
        }

        public void UpdateTask(
            TaskItem task,
            string? title = null,
            string? notes = null,
            bool updateListId = false,
            int? listId = null,
            bool updatePrevId = false,
            int? prevId = null,
            int? priority = null,
            bool updatePlanAt = false,
            string? planAt = null,
            bool updateDueAt = false,
            string? dueAt = null,
            bool updateReminderAt = false,
            string? reminderAt = null,
            bool updateRemindOffsetMin = false,
            int? remindOffsetMin = null,
            bool updateDurationMin = false,
            int? durationMin = null,
            TaskBucket? bucket = null,
            bool updateRecur = false,
            RecurRule? recur = null)
        {
            if (task.IsSyntheticCompletionRow) return;
            var repo = ActiveRepo;
            var updated = repo.UpdateTask(task.RealTaskId, new LocalTaskRepository.TaskPatch
            {
                Title = title,
                Notes = notes,
                UpdateListId = updateListId,
                ListId = listId,
                UpdatePrevId = updatePrevId,
                PrevId = prevId,
                Priority = priority,
                UpdatePlanAt = updatePlanAt,
                PlanAt = planAt,
                UpdateDueAt = updateDueAt,
                DueAt = dueAt,
                UpdateReminderAt = updateReminderAt,
                ReminderAt = reminderAt,
                UpdateRemindOffsetMin = updateRemindOffsetMin,
                RemindOffsetMin = remindOffsetMin,
                UpdateDurationMin = updateDurationMin,
                DurationMin = durationMin,
                Bucket = bucket,
                UpdateRecur = updateRecur,
                Recur = recur
            });
            if (updated == null) return;

            if (StorageMode == StorageMode.Online && AuthSession != null)
            {
                var payload = new JsonObject();
                if (title != null) payload["title"] = title;
                if (updateListId) payload["list_id"] = listId.HasValue ? listId.Value : null;
                if (updatePrevId)
                {
                    if (updated.PrevId is int pVal)
                    {
                        if (pVal > 0) payload["prev_id"] = pVal;
                        else if (repo.FetchTaskById(pVal)?.ClientTempId is string pTemp) payload["prev_id"] = pTemp;
                    }
                    else
                    {
                        payload["prev_id"] = null;
                    }
                }
                if (priority.HasValue) payload["priority"] = priority.Value;
                if (updateDueAt) payload["due_at"] = dueAt;
                if (updatePlanAt) payload["plan_at"] = planAt;
                if (updateReminderAt) payload["reminder_at"] = reminderAt;
                if (updateRemindOffsetMin) payload["remind_offset_min"] = remindOffsetMin.HasValue ? remindOffsetMin.Value : null;
                if (updateDurationMin) payload["duration_min"] = durationMin.HasValue ? durationMin.Value : null;
                if (bucket.HasValue) payload["bucket"] = bucket.Value.ToString().ToLowerInvariant();
                if (updateRecur)
                {
                    if (updated.Recur != null)
                    {
                        var rc = updated.Recur.Clone();
                        rc.Anchor = null;
                        payload["recur"] = JsonSerializer.SerializeToNode(rc);
                    }
                    else
                    {
                        payload["recur"] = null;
                    }
                }

                if (payload.Count > 0)
                {
                    repo.EnqueueMutation(new MutationItem
                    {
                        Op = MutationOp.TaskUpdate,
                        TargetId = GetTargetRef(updated),
                        Payload = payload
                    });
                }
                if (notes != null)
                {
                    RecordPendingOnlineNotesPatch(updated, notes, repo);
                }
                if (payload.Count > 0 || notes != null)
                    _ = TriggerSyncNowAsync();
            }
            ReloadAllFromActiveRepo();
        }

        public int UnlockedSealCount => SeasonalSeals.Count(s => s.Unlocked);

        public SeasonalSealEngine.AtmosphericParticleKind CurrentAtmosphericParticle
            => SeasonalSealEngine.ParticleKindForTerm(Almanac?.CurrentTerm);

        private (bool ShouldUpdate, string? NextIso) ComputeShiftedReminderIso(TaskItem task, string? nextEffectiveIso, TimeZoneInfo tz)
        {
            if (!task.RemindOffsetMin.HasValue && string.IsNullOrEmpty(task.ReminderAt))
                return (false, null);
            if (string.IsNullOrEmpty(nextEffectiveIso) || TimeZoneHelper.ParseIso(nextEffectiveIso, tz) is not DateTimeOffset nextDt)
                return (true, null);

            if (task.RemindOffsetMin.HasValue)
                return (true, TimeZoneHelper.FormatIso(nextDt.AddMinutes(-task.RemindOffsetMin.Value)));

            if (!string.IsNullOrEmpty(task.ReminderAt) &&
                TimeZoneHelper.ParseIso(task.ReminderAt, tz) is DateTimeOffset oldRemDt &&
                TimeZoneHelper.ParseIso(task.EffectiveIso, tz) is DateTimeOffset oldEffDt)
            {
                var delta = nextDt - oldEffDt;
                return (true, TimeZoneHelper.FormatIso(oldRemDt + delta));
            }
            return (false, null);
        }

        public bool ScheduleTaskOnDate(TaskItem task, string targetYmd)
        {
            if (task.IsSyntheticCompletionRow || task.VirtualOccurrence || task.Recur != null) return false;
            if (TimeZoneHelper.ParseYmd(targetYmd) is not var (y, m, d)) return false;

            var tz = ActiveTimeZone;
            int hh = 9, mm = 0;
            if (TimeZoneHelper.ParseIso(task.EffectiveIso, tz) is DateTimeOffset curDt)
            {
                var wp = TimeZoneHelper.GetWallParts(curDt, tz);
                hh = wp.Hour;
                mm = wp.Minute;
            }
            var nextIso = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(y, m, d, hh, mm, 0, tz));
            var prevPlan = task.PlanAt;
            var prevDue = task.DueAt;
            var prevRem = task.ReminderAt;
            var prevBucket = task.Bucket;
            var shiftedRem = ComputeShiftedReminderIso(task, nextIso, tz);

            if (task.DueAt != null)
                UpdateTask(task, updateDueAt: true, dueAt: nextIso, updateReminderAt: shiftedRem.ShouldUpdate, reminderAt: shiftedRem.NextIso, bucket: TaskBucket.Active);
            else
                UpdateTask(task, updatePlanAt: true, planAt: nextIso, updateReminderAt: shiftedRem.ShouldUpdate, reminderAt: shiftedRem.NextIso, bucket: TaskBucket.Active);

            PushUndoTicket(new UndoTicket
            {
                Message = $"已排入 {targetYmd} · {task.Title}",
                ActionType = UndoActionType.Rescheduled,
                TaskId = task.RealTaskId,
                PrevPlanAt = prevPlan,
                PrevDueAt = prevDue,
                PrevReminderAt = prevRem,
                PrevBucket = prevBucket
            });
            NotifyAll();
            return true;
        }

        public bool ScheduleTaskAtClock(TaskItem task, string dayYmd, int hour, int quarterMinute)
        {
            if (task.IsSyntheticCompletionRow || task.VirtualOccurrence || task.Recur != null) return false;
            if (TimeZoneHelper.ParseYmd(dayYmd) is not var (y, m, d)) return false;

            int clampedHour = Math.Clamp(hour, 0, 23);
            int snappedQuarter = Math.Clamp(((quarterMinute + 7) / 15) * 15, 0, 45);
            var tz = ActiveTimeZone;
            var nextIso = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(y, m, d, clampedHour, snappedQuarter, 0, tz));
            var prevPlan = task.PlanAt;
            var prevDue = task.DueAt;
            var prevRem = task.ReminderAt;
            var prevBucket = task.Bucket;
            var shiftedRem = ComputeShiftedReminderIso(task, nextIso, tz);

            if (task.DueAt != null)
                UpdateTask(task, updateDueAt: true, dueAt: nextIso, updateReminderAt: shiftedRem.ShouldUpdate, reminderAt: shiftedRem.NextIso, bucket: TaskBucket.Active);
            else
                UpdateTask(task, updatePlanAt: true, planAt: nextIso, updateReminderAt: shiftedRem.ShouldUpdate, reminderAt: shiftedRem.NextIso, bucket: TaskBucket.Active);

            PushUndoTicket(new UndoTicket
            {
                Message = $"已定于 {clampedHour:D2}:{snappedQuarter:D2} · {task.Title}",
                ActionType = UndoActionType.Rescheduled,
                TaskId = task.RealTaskId,
                PrevPlanAt = prevPlan,
                PrevDueAt = prevDue,
                PrevReminderAt = prevRem,
                PrevBucket = prevBucket
            });
            NotifyAll();
            return true;
        }

        public void ApplyTriageDecision(TaskItem task, TriageDecision decision)
        {
            switch (decision)
            {
                case TriageDecision.DoToday:
                    ScheduleTaskOnDate(task, TodayYmd);
                    break;
                case TriageDecision.DeferTomorrow:
                    ScheduleTaskOnDate(task, TimeZoneHelper.ShiftYmd(TodayYmd, 1));
                    break;
                case TriageDecision.MoveToSomeday:
                    if (task.IsSyntheticCompletionRow || task.Recur != null) return;
                    var prevPlan = task.PlanAt;
                    var prevDue = task.DueAt;
                    var prevRem = task.ReminderAt;
                    var prevBucket = task.Bucket;
                    var shiftedRem = ComputeShiftedReminderIso(task, null, ActiveTimeZone);
                    UpdateTask(task, updatePlanAt: true, planAt: null, updateDueAt: true, dueAt: null, updateReminderAt: shiftedRem.ShouldUpdate, reminderAt: shiftedRem.NextIso, bucket: TaskBucket.Someday);
                    PushUndoTicket(new UndoTicket
                    {
                        Message = $"已移到「待定」 · {task.Title}",
                        ActionType = UndoActionType.Rescheduled,
                        TaskId = task.RealTaskId,
                        PrevPlanAt = prevPlan,
                        PrevDueAt = prevDue,
                        PrevReminderAt = prevRem,
                        PrevBucket = prevBucket
                    });
                    NotifyAll();
                    break;
                case TriageDecision.CompleteNow:
                    ToggleComplete(task);
                    break;
            }
        }

        public List<TaskItem> SearchTasks(string query, int limit = 16)
            => ActiveRepo.SearchTasks(query, TodayYmd, ActiveTimeZone, limit);

        public void RescheduleTask(TaskItem inputTask, int dayOffsetFromToday)
        {
            if (inputTask.IsSyntheticCompletionRow) return;
            var task = ActiveRepo.FetchTaskById(inputTask.RealTaskId) ?? inputTask;
            if (task.Recur != null) return;
            var tz = ActiveTimeZone;
            var targetYmd = TimeZoneHelper.ShiftYmd(TodayYmd, dayOffsetFromToday);
            if (TimeZoneHelper.ParseYmd(targetYmd) is not var (y, m, d)) return;

            int hh = 9, mm = 0;
            if (TimeZoneHelper.ParseIso(task.EffectiveIso, tz) is DateTimeOffset curDt)
            {
                var wp = TimeZoneHelper.GetWallParts(curDt, tz);
                hh = wp.Hour;
                mm = wp.Minute;
            }
            var nextIso = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(y, m, d, hh, mm, 0, tz));
            var prevPlan = task.PlanAt;
            var prevDue = task.DueAt;
            var prevRem = task.ReminderAt;
            var prevBucket = task.Bucket;
            var shiftedRem = ComputeShiftedReminderIso(task, nextIso, tz);

            if (task.DueAt != null)
                UpdateTask(task, updateDueAt: true, dueAt: nextIso, updateReminderAt: shiftedRem.ShouldUpdate, reminderAt: shiftedRem.NextIso, bucket: TaskBucket.Active);
            else
                UpdateTask(task, updatePlanAt: true, planAt: nextIso, updateReminderAt: shiftedRem.ShouldUpdate, reminderAt: shiftedRem.NextIso, bucket: TaskBucket.Active);

            PushUndoTicket(new UndoTicket
            {
                Message = $"已改期至 {targetYmd} · {task.Title}",
                ActionType = UndoActionType.Rescheduled,
                TaskId = task.RealTaskId,
                PrevPlanAt = prevPlan,
                PrevDueAt = prevDue,
                PrevReminderAt = prevRem,
                PrevBucket = prevBucket
            });
            NotifyAll();
        }

        public void DeleteTaskWithEraser(TaskItem task)
        {
            if (task.IsSyntheticCompletionRow)
            {
                UndoComplete(task.RealTaskId, task.DueAt, task.CompletionLogId);
                return;
            }

            var repo = ActiveRepo;
            var target = GetTargetRef(task);
            int? detachedSuccId = repo.FetchDirectActiveSuccessor(task.RealTaskId)?.RealTaskId;
            var stamp = repo.SoftDeleteTask(task.RealTaskId);

            PushUndoTicket(new UndoTicket
            {
                Message = $"已抹去「{task.Title}」",
                ActionType = UndoActionType.SoftDeleted,
                SoftDeletedIds = new List<int> { task.RealTaskId },
                DeletedStamp = stamp,
                OnlineTargets = new List<TargetRef> { target },
                DetachedSuccessorId = detachedSuccId
            });

            if (StorageMode == StorageMode.Online && AuthSession != null)
            {
                repo.EnqueueMutation(new MutationItem { Op = MutationOp.TaskDelete, TargetId = target });
                _ = TriggerSyncNowAsync();
            }
            ReloadAllFromActiveRepo();
        }

        /// <summary>
        /// 展卷态底部汇总橡皮擦：无损收纳折叠本页已完成项（不删库、不发远端删除，完整保留顶部竹签与月历 ✓N 统计）。
        /// </summary>
        public void SweepCompletedTodayWithEraser()
        {
            var repo = ActiveRepo;
            var prevKeys = LoadFoldedDoneKeys(SelectedDayYmd, repo);
            var visibleDone = SelectedDayTasks.Where(t =>
                t.Status == TaskStatus.Done && !prevKeys.Contains(CompletedRowHideKey(t))).ToList();
            if (visibleDone.Count == 0) return;

            var updatedKeys = new HashSet<string>(prevKeys);
            foreach (var item in visibleDone)
                updatedKeys.Add(CompletedRowHideKey(item));

            SaveFoldedDoneKeys(updatedKeys, SelectedDayYmd, repo);
            IsShowingFoldedCompleted = false;

            PushUndoTicket(new UndoTicket
            {
                Message = $"已收纳 {visibleDone.Count} 项已完成（统计保留）",
                ActionType = UndoActionType.FoldedCompleted,
                FoldedDayYmd = SelectedDayYmd,
                PreviousFoldedKeys = prevKeys
            });

            ReloadAllFromActiveRepo();
        }

        public void ToggleShowFoldedCompleted()
        {
            IsShowingFoldedCompleted = !IsShowingFoldedCompleted;
            NotifyAll();
        }

        public void RestoreFoldedCompletedForSelectedDay()
        {
            SaveFoldedDoneKeys(new HashSet<string>(), SelectedDayYmd, ActiveRepo);
            IsShowingFoldedCompleted = false;
            ReloadAllFromActiveRepo();
        }

        public void PerformUndo(UndoTicket ticket)
        {
            UndoStack.RemoveAll(t => t.Id == ticket.Id);
            var repo = ActiveRepo;

            switch (ticket.ActionType)
            {
                case UndoActionType.Completed:
                    UndoComplete(ticket.TaskId, ticket.PrevDueAt, ticket.CompletionRowId);
                    break;

                case UndoActionType.SoftDeleted:
                    foreach (int tid in ticket.SoftDeletedIds)
                        repo.RestoreSoftDeletedTask(tid, ticket.DeletedStamp);

                    bool canReattachSuccessorLocally = StorageMode == StorageMode.Standalone;
                    if (StorageMode == StorageMode.Online && AuthSession is AuthSession session)
                    {
                        var serverIdsToRestore = new List<int>();
                        for (int i = 0; i < ticket.SoftDeletedIds.Count; i++)
                        {
                            int tid = ticket.SoftDeletedIds[i];
                            var target = i < ticket.OnlineTargets.Count ? ticket.OnlineTargets[i] : TargetRef.FromId(tid);
                            bool cancelledLocal = repo.CancelQueuedDeleteIfPresent(target);
                            if (cancelledLocal)
                                canReattachSuccessorLocally = true;
                            else if (tid > 0)
                                serverIdsToRestore.Add(tid);
                        }
                        if (serverIdsToRestore.Count > 0)
                        {
                            _ = Task.Run(async () =>
                            {
                                foreach (int sid in serverIdsToRestore)
                                {
                                    try { await ApiClient.RestoreTaskAsync(session, sid); } catch { }
                                }
                                await TriggerSyncNowAsync();
                            });
                        }
                    }

                    if (canReattachSuccessorLocally &&
                        ticket.DetachedSuccessorId is int succId &&
                        ticket.SoftDeletedIds.Count > 0)
                    {
                        int restoredId = ticket.SoftDeletedIds[0];
                        var succTask = repo.FetchTaskById(succId);
                        if (succTask != null && !succTask.PrevId.HasValue && repo.FetchDirectActiveSuccessor(restoredId) == null)
                        {
                            repo.UpdateTask(succId, new LocalTaskRepository.TaskPatch { UpdatePrevId = true, PrevId = restoredId });
                        }
                    }
                    ReloadAllFromActiveRepo();
                    break;

                case UndoActionType.FoldedCompleted:
                    SaveFoldedDoneKeys(ticket.PreviousFoldedKeys, ticket.FoldedDayYmd, repo);
                    IsShowingFoldedCompleted = false;
                    ReloadAllFromActiveRepo();
                    break;

                case UndoActionType.Rescheduled:
                    if (repo.FetchTaskById(ticket.TaskId) is TaskItem existing)
                    {
                        UpdateTask(
                            existing,
                            updatePlanAt: true,
                            planAt: ticket.PrevPlanAt,
                            updateDueAt: true,
                            dueAt: ticket.PrevDueAt,
                            updateReminderAt: true,
                            reminderAt: ticket.PrevReminderAt,
                            bucket: ticket.PrevBucket);
                    }
                    break;

                case UndoActionType.BatchCreated:
                    foreach (int tid in ticket.BatchCreatedIds)
                    {
                        if (repo.FetchTaskById(tid) is TaskItem createdItem)
                        {
                            var target = GetTargetRef(createdItem);
                            repo.SoftDeleteTask(tid);
                            if (StorageMode == StorageMode.Online && AuthSession != null)
                            {
                                repo.EnqueueMutation(new MutationItem { Op = MutationOp.TaskDelete, TargetId = target });
                            }
                        }
                    }
                    if (StorageMode == StorageMode.Online && AuthSession != null)
                        _ = TriggerSyncNowAsync();
                    ReloadAllFromActiveRepo();
                    break;

                case UndoActionType.BatchMutated:
                    foreach (int cid in ticket.BatchCreatedIds)
                    {
                        if (repo.FetchTaskById(cid) is TaskItem autoCreated)
                        {
                            var target = GetTargetRef(autoCreated);
                            repo.SoftDeleteTask(cid);
                            if (StorageMode == StorageMode.Online && AuthSession != null)
                            {
                                repo.EnqueueMutation(new MutationItem { Op = MutationOp.TaskDelete, TargetId = target });
                            }
                        }
                    }
                    foreach (var snap in ticket.BatchSnapshots)
                    {
                        if (repo.FetchTaskById(snap.TaskId) is TaskItem mutatedItem)
                        {
                            UpdateTask(
                                mutatedItem,
                                updateListId: true,
                                listId: snap.PrevListId,
                                updatePrevId: true,
                                prevId: snap.PrevPrevId,
                                priority: snap.PrevPriority,
                                updatePlanAt: true,
                                planAt: snap.PrevPlanAt,
                                updateDueAt: true,
                                dueAt: snap.PrevDueAt,
                                updateReminderAt: true,
                                reminderAt: snap.PrevReminderAt,
                                updateDurationMin: true,
                                durationMin: snap.PrevDurationMin,
                                bucket: snap.PrevBucket,
                                updateRecur: true,
                                recur: snap.PrevRecur);
                        }
                    }
                    if (ticket.BatchCreatedIds.Count > 0)
                    {
                        if (StorageMode == StorageMode.Online && AuthSession != null)
                            _ = TriggerSyncNowAsync();
                        ReloadAllFromActiveRepo();
                    }
                    break;
            }
        }

        public void DismissUndo(string ticketId)
        {
            UndoStack.RemoveAll(t => t.Id == ticketId);
            NotifyAll();
        }

        private void UndoComplete(int taskId, string? restoreDueAt, int? completionRowId)
        {
            var repo = ActiveRepo;
            var existing = repo.FetchTaskById(taskId);
            repo.UncompleteTask(taskId, restoreDueAt, completionRowId, ActiveTimeZone);

            if (StorageMode == StorageMode.Online && AuthSession != null)
            {
                var payload = new JsonObject();
                TargetRef target;
                if (existing != null)
                {
                    target = GetTargetRef(existing);
                    if (existing.Recur == null && existing.CompletedAt != null)
                        payload["completed_at"] = existing.CompletedAt;
                }
                else
                {
                    target = TargetRef.FromId(taskId);
                }
                repo.EnqueueMutation(new MutationItem { Op = MutationOp.TaskUncomplete, TargetId = target, Payload = payload });
                _ = TriggerSyncNowAsync();
            }
            ReloadAllFromActiveRepo();
        }

        private void PushUndoTicket(UndoTicket ticket)
        {
            UndoStack.Insert(0, ticket);
            while (UndoStack.Count > 3)
                UndoStack.RemoveAt(UndoStack.Count - 1);
        }

        private static TargetRef GetTargetRef(TaskItem task)
        {
            int rid = task.RealTaskId;
            return rid > 0 ? TargetRef.FromId(rid) : TargetRef.FromTemp(task.ClientTempId ?? $"tmp_{Math.Abs(rid)}");
        }

        private void RemapPromotedTaskIds(IReadOnlyDictionary<int, int> negToServer)
        {
            if (negToServer.Count == 0) return;
            foreach (var t in UndoStack)
            {
                if (negToServer.TryGetValue(t.TaskId, out int mappedTid)) t.TaskId = mappedTid;
                t.SoftDeletedIds = t.SoftDeletedIds.Select(id => negToServer.TryGetValue(id, out int m) ? m : id).ToList();
                t.BatchCreatedIds = t.BatchCreatedIds.Select(id => negToServer.TryGetValue(id, out int m) ? m : id).ToList();
                if (t.DetachedSuccessorId.HasValue && negToServer.TryGetValue(t.DetachedSuccessorId.Value, out int dsm))
                    t.DetachedSuccessorId = dsm;
                foreach (var snap in t.BatchSnapshots)
                {
                    if (negToServer.TryGetValue(snap.TaskId, out int sm)) snap.TaskId = sm;
                    if (snap.PrevPrevId.HasValue && negToServer.TryGetValue(snap.PrevPrevId.Value, out int pm))
                        snap.PrevPrevId = pm;
                }
            }
            var nextExpanded = ExpandedSubtaskParentIds.Select(id => negToServer.TryGetValue(id, out int m) ? m : id).ToList();
            ExpandedSubtaskParentIds.Clear();
            foreach (int id in nextExpanded) ExpandedSubtaskParentIds.Add(id);

            if (FocusBoundTaskId.HasValue && negToServer.TryGetValue(FocusBoundTaskId.Value, out int fMapped))
                FocusBoundTaskId = fMapped;
            if (PendingSealPromptTaskId.HasValue && negToServer.TryGetValue(PendingSealPromptTaskId.Value, out int sealMapped))
                PendingSealPromptTaskId = sealMapped;
            if (PendingServeRuleTaskId.HasValue && negToServer.TryGetValue(PendingServeRuleTaskId.Value, out int serveMapped))
                PendingServeRuleTaskId = serveMapped;
        }

        // MARK: - 番茄专注倒计时推进

        public void ToggleFocusZipper(bool locked, string? taskTitle = null, int? taskId = null, int? overrideDurationMinutes = null)
        {
            IsFocusLocked = locked;
            if (locked)
            {
                if (!string.IsNullOrEmpty(taskTitle)) FocusBoundTaskTitle = taskTitle;
                if (taskId.HasValue) FocusBoundTaskId = taskId;
                int sessionMins = Math.Clamp(overrideDurationMinutes ?? FocusDurationMinutes, 1, 240);
                ActiveFocusSessionMinutes = sessionMins;
                FocusRemainingSeconds = Math.Max(60, sessionMins * 60);
            }
            else
            {
                ActiveFocusSessionMinutes = FocusDurationMinutes;
                FocusRemainingSeconds = Math.Max(60, FocusDurationMinutes * 60);
                IsFocusZipperExpanded = false;
                IsIncenseCurtainOpen = false;
                if (DesktopStage == CardStage.FocusPill)
                    DesktopStage = StageBeforeFocusPill == CardStage.Expanded ? CardStage.Expanded : CardStage.Compact;
            }
            NotifyAll();
        }

        public void StepFocusSecond()
        {
            if (!IsFocusLocked) return;
            if (FocusRemainingSeconds > 1)
            {
                FocusRemainingSeconds--;
                PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(nameof(FocusRemainingSeconds)));
                FocusTickChanged?.Invoke();
            }
            else
            {
                FocusRemainingSeconds = 0;
                IsFocusLocked = false;
                IsFocusZipperExpanded = false;
                IsIncenseCurtainOpen = false;
                if (DesktopStage == CardStage.FocusPill)
                    DesktopStage = StageBeforeFocusPill == CardStage.Expanded ? CardStage.Expanded : CardStage.Compact;
                var completedDay = TimeZoneHelper.TodayKey(ActiveTimeZone);
                int durMin = Math.Clamp(ActiveFocusSessionMinutes, 1, 240);
                ActiveFocusSessionMinutes = FocusDurationMinutes;
                FocusRemainingSeconds = Math.Max(60, FocusDurationMinutes * 60);
                ActiveRepo.AddFocusMinutes(completedDay, durMin);

                if (StorageMode == StorageMode.Online && AuthSession != null)
                {
                    var payload = new JsonObject
                    {
                        ["duration_min"] = durMin,
                        ["completed_on"] = completedDay
                    };
                    if (!string.IsNullOrEmpty(FocusBoundTaskTitle)) payload["task_title"] = FocusBoundTaskTitle;
                    if (FocusBoundTaskId is int tid && tid > 0) payload["task_id"] = tid;
                    ActiveRepo.EnqueueMutation(new MutationItem { Op = MutationOp.FocusCreate, Payload = payload });
                    _ = TriggerSyncNowAsync();
                }

                CelebrationSealVisible = true;
                ReloadAllFromActiveRepo();
                _ = ClearCelebrationLaterAsync();
            }
        }

        // MARK: - 单机自定义目录与双向兼容备份

        public void SwitchStorageMode(StorageMode nextMode)
        {
            if (nextMode == StorageMode.Online && AuthSession == null) return;
            ResetTransientUiState();
            StorageMode = nextMode;
            SavePreferences();
            ReloadAllFromActiveRepo();
            if (nextMode == StorageMode.Online)
                _ = TriggerSyncNowAsync();
        }

        public bool StandaloneDatabaseExists(string folderPath)
        {
            var targetDb = Path.GetFullPath(Path.Combine(folderPath, "guoqian_local.sqlite"));
            if (string.Equals(targetDb, Path.GetFullPath(StandaloneDbPath), StringComparison.OrdinalIgnoreCase))
                return false;
            var info = new FileInfo(targetDb);
            return info.Exists && info.Length > 0;
        }

        public void ChangeStandaloneDirectory(string newFolderPath, bool copyCurrentData, bool backupExistingFirst = true)
        {
            Directory.CreateDirectory(newFolderPath);
            var targetDbFile = Path.GetFullPath(Path.Combine(newFolderPath, "guoqian_local.sqlite"));

            if (!string.Equals(targetDbFile, Path.GetFullPath(StandaloneDbPath), StringComparison.OrdinalIgnoreCase))
            {
                if (copyCurrentData)
                {
                    if (backupExistingFirst && File.Exists(targetDbFile))
                    {
                        var bakPath = Path.Combine(newFolderPath, $"guoqian_local.bak-{DateTime.Now:yyyyMMdd-HHmmss}.sqlite");
                        try
                        {
                            using var oldRepo = new LocalTaskRepository(targetDbFile, seedStarterDataIfEmpty: false);
                            oldRepo.AtomicCopyDatabase(bakPath);
                        }
                        catch
                        {
                            File.Copy(targetDbFile, bakPath, overwrite: true);
                        }
                    }

                    _standaloneRepo.AtomicCopyDatabase(targetDbFile);
                    var old = _standaloneRepo;
                    _standaloneRepo = new LocalTaskRepository(targetDbFile, seedStarterDataIfEmpty: false);
                    old.Dispose();
                }
                else
                {
                    var old = _standaloneRepo;
                    _standaloneRepo = new LocalTaskRepository(targetDbFile, seedStarterDataIfEmpty: true);
                    old.Dispose();
                }
            }

            StandaloneDbPath = targetDbFile;
            _prefs.CustomStandaloneDir = newFolderPath;
            SavePreferences();
            if (SyncErrorBanner?.Contains("原自定义数据目录") == true)
                SyncErrorBanner = null;
            ReloadAllFromActiveRepo();
        }

        public void ExportStandaloneJson(string filePath)
        {
            var snap = ActiveRepo.ExportSnapshot(ActiveTimeZone.Id);
            var json = JsonSerializer.Serialize(snap, new JsonSerializerOptions { WriteIndented = true });
            File.WriteAllText(filePath, json);
        }

        public (int TaskCount, int CompletionCount) ImportStandaloneJson(string filePath)
        {
            var raw = File.ReadAllText(filePath);
            var counts = _standaloneRepo.ImportFlexibleJsonData(raw);
            ReloadAllFromActiveRepo();
            return counts;
        }

        // MARK: - 联机登录 / Outbox 永久错误恢复 / 增量同步 / 合并上云

        public async Task RetryFailedOutboxInInboxAsync()
        {
            if (_onlineRepo == null) return;
            _onlineRepo.RetryPermanentErrorsInInbox();
            SyncErrorBanner = null;
            ReloadAllFromActiveRepo();
            await TriggerSyncNowAsync();
        }

        public void DiscardFailedOutbox()
        {
            _onlineRepo?.DiscardPermanentErrorOutbox();
            SyncErrorBanner = null;
            ReloadAllFromActiveRepo();
        }

        public async Task ConnectOnlineAccountAsync(
            string rawOrigin,
            bool allowPrivateHttp,
            string username,
            string password,
            bool isRegister)
        {
            var cleanOrigin = GuoQianApiClient.NormalizeOrigin(rawOrigin, allowPrivateHttp);
            var authResp = isRegister
                ? await ApiClient.RegisterAsync(cleanOrigin, username, password)
                : await ApiClient.LoginAsync(cleanOrigin, username, password);

            var newSession = new AuthSession
            {
                Origin = cleanOrigin,
                Token = authResp.Token,
                User = authResp.User,
                AllowPrivateHttp = allowPrivateHttp
            };
            CredentialVault.SaveSession(newSession, _appSupportRoot);

            ResetTransientUiState();
            AuthSession = newSession;
            _onlineRepo?.Dispose();
            _onlineRepo = OpenOnlineCacheRepo(_appSupportRoot, newSession);
            StorageMode = StorageMode.Online;
            _lastKnownRemoteTaskRev = null;
            SyncErrorBanner = null;
            SavePreferences();

            ReloadAllFromActiveRepo();
            await TriggerSyncNowAsync(forceBaselineIfEmpty: true);
        }

        public void LogoutOnlineAccount()
        {
            CredentialVault.DeleteSession(_appSupportRoot);
            ResetTransientUiState();
            AuthSession = null;
            _onlineRepo?.Dispose();
            _onlineRepo = null;
            _lastKnownRemoteTaskRev = null;
            SyncErrorBanner = null;
            StorageMode = StorageMode.Standalone;
            SavePreferences();
            ReloadAllFromActiveRepo();
        }

        public void ResetTransientUiState()
        {
            UndoStack.Clear();
            ArrivingKeys.Clear();
            ActiveFlight = null;
            CelebrationSealVisible = false;
            InkBlooms.Clear();
            ActiveThemeReveal = null;
            RecentlyClearedSubtaskParentId = null;
            IsOverdueTriageOpen = false;
            IsIncenseCurtainOpen = false;
            IsAiComposerOpen = false;
            IsDailyPlanOpen = false;
            IsDailyReviewOpen = false;
            IsCountdownCabinetOpen = false;
            ActiveReminderAlerts.Clear();
            PendingSealPromptTaskId = null;
            ActiveSealCeremonyTitle = null;
            PendingServeRuleTaskId = null;
            IsFruitAtelierActive = true;
            _lastIcsCacheKey = null;
            ExpandedSubtaskParentIds.Clear();
            IsShowingFoldedCompleted = false;
            ActiveFilter = BasketFilter.All;
            IsFocusLocked = false;
            if (DesktopStage == CardStage.FocusPill)
                DesktopStage = StageBeforeFocusPill == CardStage.Expanded ? CardStage.Expanded : CardStage.Compact;
            FocusBoundTaskTitle = null;
            FocusBoundTaskId = null;
        }

        public async Task<CloudMergeService.MergeReport> MergeLocalDataToCloudAsync()
        {
            if (AuthSession == null)
                throw new GuoQianApiClient.ApiException("请先登录果签联机账号", 401);

            IsSyncing = true;
            NotifyAll();
            try
            {
                var report = await CloudMergeService.MergeStandaloneIntoCloudAsync(_standaloneRepo, ApiClient, AuthSession);
                IsSyncing = false;
                await TriggerSyncNowAsync(forceBaselineIfEmpty: true);
                return report;
            }
            finally
            {
                IsSyncing = false;
                NotifyAll();
            }
        }

        public async Task TriggerSyncNowAsync(bool forceBaselineIfEmpty = false)
        {
            if (StorageMode != StorageMode.Online || AuthSession is not AuthSession session || _onlineRepo is not LocalTaskRepository repo)
                return;
            if (IsSyncing) return;

            IsSyncing = true;
            NotifyAll();
            var usedToken = session.Token;
            try
            {
                await DrainOutboxAsync(session, repo);

                var state = await ApiClient.FetchWorkspaceStateAsync(session);
                if (state.User.Timezone != AuthSession?.User.Timezone)
                {
                    session.User = state.User;
                    AuthSession = session;
                    CredentialVault.SaveSession(session, _appSupportRoot);
                }

                int? savedEpoch = int.TryParse(repo.GetMeta("sync_epoch"), out var ep) ? ep : null;
                int? savedSeq = int.TryParse(repo.GetMeta("sync_seq"), out var sq) ? sq : null;
                int? curEpoch = savedEpoch;
                int? curSeq = savedSeq;
                bool baselineTruncated = false;

                for (int page = 0; page < 5; page++)
                {
                    var pull = await ApiClient.SyncPullAsync(session, curEpoch, curSeq);
                    curEpoch = pull.Epoch;
                    curSeq = pull.NextSeq;
                    repo.SetMeta("sync_epoch", pull.Epoch.ToString());
                    repo.SetMeta("sync_seq", pull.NextSeq.ToString());

                    if (pull.FullReset || (forceBaselineIfEmpty && !savedSeq.HasValue))
                    {
                        var baseline = await ApiClient.FetchBaselineAsync(session);
                        baselineTruncated = baseline.Truncated;
                        repo.ReplaceRemoteBaseline(baseline.Lists, baseline.Tags, baseline.Tasks, baseline.TodayRecurringCompletions, baseline.CalendarSubscriptions);
                        ReapplyUnsentNotesPatchesLocally(repo);
                        break;
                    }
                    else
                    {
                        repo.ApplyIncrementalDelta(pull);
                        ReapplyUnsentNotesPatchesLocally(repo);
                        if (!pull.HasMore) break;
                    }
                }

                var subsNeedingFetch = repo.FetchCalendarSubscriptions()
                    .Where(s => !s.Url.StartsWith("local://", StringComparison.OrdinalIgnoreCase) && string.IsNullOrEmpty(s.RawIcsCache))
                    .ToList();
                foreach (var sub in subsNeedingFetch)
                {
                    await FetchSingleSubscriptionIcsAsync(sub, repo);
                }

                if (state.Revisions.TryGetValue("tasks", out int rev))
                    _lastKnownRemoteTaskRev = rev;
                if (state.Revisions.TryGetValue("calendar", out int calRev))
                    _lastKnownRemoteCalendarRev = calRev;

                var syncWp = TimeZoneHelper.GetWallParts(DateTimeOffset.UtcNow, ActiveTimeZone);
                string timeStamp = $"{syncWp.Hour:D2}:{syncWp.Minute:D2}:{syncWp.Second:D2}";
                LastSyncText = baselineTruncated
                    ? $"已同步 {timeStamp}（待办超 500 条截断）"
                    : $"已同步 {timeStamp}";

                var permErrors = repo.LoadPermanentErrorOutbox();
                SyncErrorBanner = permErrors.Count > 0
                    ? $"有 {permErrors.Count} 项离线变更被拒绝：{permErrors[0].LastError ?? "校验未通过"}（可在设置页处理）"
                    : null;
            }
            catch (GuoQianApiClient.ApiException apiErr)
            {
                if (apiErr.IsSessionExpired && AuthSession?.Token == usedToken)
                {
                    LogoutOnlineAccount();
                    SyncErrorBanner = "登录会话已过期，请重新登录";
                }
                else
                {
                    SyncErrorBanner = apiErr.Message;
                    int pending = repo.LoadOutbox(includePermanentErrors: false).Count;
                    LastSyncText = $"离线缓存运行中（待发 {pending} 项）";
                }
            }
            catch (Exception ex)
            {
                SyncErrorBanner = ex.Message;
                LastSyncText = "离线缓存运行中";
            }
            finally
            {
                IsSyncing = false;
                ReloadAllFromActiveRepo();
            }
        }

        public async Task PollBackgroundSyncTickAsync()
        {
            if (StorageMode != StorageMode.Online || AuthSession is not AuthSession session) return;
            if (PendingOutboxCount > 0)
            {
                await TriggerSyncNowAsync();
                return;
            }
            try
            {
                var state = await ApiClient.FetchWorkspaceStateAsync(session);
                state.Revisions.TryGetValue("tasks", out int remoteRev);
                state.Revisions.TryGetValue("calendar", out int remoteCalRev);
                if (remoteRev != _lastKnownRemoteTaskRev ||
                    remoteCalRev != _lastKnownRemoteCalendarRev ||
                    state.Today != TodayYmd)
                {
                    await TriggerSyncNowAsync();
                }
            }
            catch { }
        }

        private async Task DrainOutboxAsync(AuthSession session, LocalTaskRepository repo)
        {
            var rows = repo.LoadOutbox(includePermanentErrors: false);
            var crossIdMap = new Dictionary<string, int>();

            for (int idx = 0; idx < rows.Count; idx += 50)
            {
                var batchItems = rows.Skip(idx).Take(50).Select(r => r.Item.Rewritten(crossIdMap)).ToList();
                var byMutId = batchItems.ToDictionary(m => m.MutationId, m => m);
                var resp = await ApiClient.SyncPushAsync(session, batchItems);
                foreach (var (k, v) in resp.IdMap)
                    crossIdMap[k] = v;

                var succeeded = new HashSet<string>();
                var failures = new Dictionary<string, (int Status, string Message)>();
                foreach (var res in resp.Results)
                {
                    byMutId.TryGetValue(res.MutationId, out var origItem);
                    if (res.Ok || (origItem?.Op == MutationOp.TaskDelete && res.Status == 404))
                        succeeded.Add(res.MutationId);
                    else
                        failures[res.MutationId] = (res.Status, res.Error ?? $"同步失败（HTTP {res.Status}）");
                }

                var negToServer = repo.CompleteOutboxPush(succeeded, resp.IdMap, failures);
                RemapPromotedTaskIds(negToServer);
            }

            await FlushPendingOnlineNotesPatchesAsync(session, repo, crossIdMap);
        }

        private static Dictionary<string, string> LoadPendingNotesPatches(LocalTaskRepository repo)
        {
            var raw = repo.GetMeta("pending_notes_patches");
            if (string.IsNullOrEmpty(raw)) return new Dictionary<string, string>();
            try { return JsonSerializer.Deserialize<Dictionary<string, string>>(raw) ?? new Dictionary<string, string>(); }
            catch { return new Dictionary<string, string>(); }
        }

        private static void SavePendingNotesPatches(Dictionary<string, string> dict, LocalTaskRepository repo)
        {
            repo.SetMeta("pending_notes_patches", dict.Count == 0 ? null : JsonSerializer.Serialize(dict));
        }

        private static void RecordPendingOnlineNotesPatch(TaskItem task, string notes, LocalTaskRepository repo)
        {
            var dict = LoadPendingNotesPatches(repo);
            string key = task.RealTaskId > 0
                ? $"id:{task.RealTaskId}"
                : (!string.IsNullOrEmpty(task.ClientTempId) ? $"temp:{task.ClientTempId}" : $"id:{task.RealTaskId}");
            dict[key] = notes;
            SavePendingNotesPatches(dict, repo);
        }

        private async Task FlushPendingOnlineNotesPatchesAsync(AuthSession session, LocalTaskRepository repo, IReadOnlyDictionary<string, int> idMap)
        {
            var dict = LoadPendingNotesPatches(repo);
            if (dict.Count == 0) return;

            var remaining = new Dictionary<string, string>();
            foreach (var (key, notesText) in dict)
            {
                int? sid = null;
                if (key.StartsWith("id:", StringComparison.Ordinal) && int.TryParse(key.AsSpan(3), out int parsedId) && parsedId > 0)
                    sid = parsedId;
                else if (key.StartsWith("temp:", StringComparison.Ordinal) && idMap.TryGetValue(key.Substring(5), out int mappedId))
                    sid = mappedId;

                if (sid.HasValue)
                {
                    try
                    {
                        await ApiClient.PatchTaskNotesAsync(session, sid.Value, notesText);
                    }
                    catch (GuoQianApiClient.ApiException ex) when (ex.Status == 404)
                    {
                        // 远端任务已删，丢弃过期备注补丁
                    }
                    catch
                    {
                        remaining[$"id:{sid.Value}"] = notesText;
                        SavePendingNotesPatches(remaining, repo);
                        throw;
                    }
                }
                else
                {
                    remaining[key] = notesText;
                }
            }
            SavePendingNotesPatches(remaining, repo);
        }

        private static void ReapplyUnsentNotesPatchesLocally(LocalTaskRepository repo)
        {
            var dict = LoadPendingNotesPatches(repo);
            foreach (var (key, notesText) in dict)
            {
                if (key.StartsWith("id:", StringComparison.Ordinal) && int.TryParse(key.AsSpan(3), out int idVal))
                {
                    repo.UpdateTask(idVal, new LocalTaskRepository.TaskPatch { Notes = notesText });
                }
            }
        }

        private void NotifyAll([CallerMemberName] string? prop = null)
        {
            PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(prop));
            StateChanged?.Invoke();
        }

        // MARK: - v2.2.0 「灵犀理签」批量入签、准点提醒、吉日倒数、四象限调级、ICS 日历与朝夕复盘

        public void OpenAiComposer(string seedText = "")
        {
            AiComposerSeedText = seedText ?? "";
            IsAiComposerOpen = true;
            NotifyAll();
        }

        public void SetAiComposerOpen(bool open)
        {
            if (IsAiComposerOpen == open) return;
            IsAiComposerOpen = open;
            NotifyAll();
        }

        public void SetDailyPlanOpen(bool open)
        {
            if (IsDailyPlanOpen == open) return;
            IsDailyPlanOpen = open;
            NotifyAll();
        }

        public void SetDailyReviewOpen(bool open)
        {
            if (IsDailyReviewOpen == open) return;
            IsDailyReviewOpen = open;
            NotifyAll();
        }

        public void SetCountdownCabinetOpen(bool open)
        {
            if (IsCountdownCabinetOpen == open) return;
            IsCountdownCabinetOpen = open;
            NotifyAll();
        }

        public int CommitProposedBatch(IReadOnlyList<ProposedTaskDraft> drafts)
        {
            var createdIds = new List<int>();
            var tz = ActiveTimeZone;

            foreach (var item in drafts.Where(d => d.Selected))
            {
                var cleanTitle = (item.Title ?? "").Trim();
                if (string.IsNullOrEmpty(cleanTitle)) continue;

                int? resolvedListId = item.ListId;
                if (!resolvedListId.HasValue && item.FruitKind.HasValue)
                    resolvedListId = Lists.FirstOrDefault(l => l.Kind.ToFruit() == item.FruitKind.Value)?.Id;

                string? planIso = item.PlanIso;
                if (planIso == null && item.DueIso == null && TimeZoneHelper.ParseYmd(SelectedDayYmd) is var (y, m, d))
                    planIso = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(y, m, d, 0, 0, 0, tz));

                var parent = CreateTask(new TaskDraft
                {
                    Title = cleanTitle,
                    ListId = resolvedListId,
                    DueAt = item.DueIso,
                    PlanAt = planIso,
                    ReminderAt = item.ReminderIso,
                    RemindOffsetMin = item.RemindOffsetMin,
                    Priority = item.Priority,
                    DurationMin = item.DurationMin,
                    Bucket = TaskBucket.Active,
                    TagNames = item.TagNames.Count > 0 ? item.TagNames : null
                });

                if (parent != null)
                {
                    createdIds.Add(parent.RealTaskId);
                    foreach (var sub in item.Subtasks)
                    {
                        var st = (sub ?? "").Trim();
                        if (string.IsNullOrEmpty(st)) continue;
                        var child = CreateTask(new TaskDraft
                        {
                            Title = st,
                            ListId = resolvedListId,
                            ParentId = parent.RealTaskId
                        });
                        if (child != null) createdIds.Add(child.RealTaskId);
                    }
                }
            }

            if (createdIds.Count > 0)
            {
                TriggerInkBloom(0.5, 0.45, FruitKind.Tanghulu.DefaultColorHex());
                int topCount = drafts.Count(d => d.Selected && !string.IsNullOrWhiteSpace(d.Title));
                PushUndoTicket(new UndoTicket
                {
                    Message = $"灵犀已入签 {topCount} 项任务",
                    ActionType = UndoActionType.BatchCreated,
                    BatchCreatedIds = createdIds
                });
                NotifyAll();
            }
            return createdIds.Count;
        }

        public int CommitDecomposedSubtasks(TaskItem inputParent, IReadOnlyList<DecomposeStepItem> steps)
        {
            var parent = ActiveRepo.FetchTaskById(inputParent.RealTaskId) ?? inputParent;
            var createdIds = new List<int>();
            foreach (var step in steps.Where(s => s.Selected))
            {
                var st = (step.Title ?? "").Trim();
                if (string.IsNullOrEmpty(st)) continue;
                var child = CreateTask(new TaskDraft
                {
                    Title = st,
                    ListId = parent.ListId,
                    ParentId = parent.RealTaskId,
                    DurationMin = step.DurationMin
                });
                if (child != null) createdIds.Add(child.RealTaskId);
            }

            if (createdIds.Count > 0)
            {
                ExpandedSubtaskParentIds.Add(parent.RealTaskId);
                ReloadAllFromActiveRepo();
                PushUndoTicket(new UndoTicket
                {
                    Message = $"已拆入 {createdIds.Count} 个子步骤 · {parent.Title}",
                    ActionType = UndoActionType.BatchCreated,
                    BatchCreatedIds = createdIds
                });
                NotifyAll();
            }
            return createdIds.Count;
        }

        public void CheckDueRemindersNow(DateTimeOffset? now = null)
        {
            var repo = ActiveRepo;
            var dueItems = repo.FetchDueUndeliveredReminders(ActiveTimeZone, now);
            if (dueItems.Count == 0) return;

            foreach (var item in dueItems)
            {
                if (!string.IsNullOrEmpty(item.ReminderAt))
                    repo.MarkReminderDelivered(item.RealTaskId, item.ReminderAt);

                if (!ActiveReminderAlerts.Any(a => a.RealTaskId == item.RealTaskId))
                    ActiveReminderAlerts.Add(item);

                ReminderFired?.Invoke(item);
            }
            NotifyAll();
        }

        public void SnoozeReminder(TaskItem task, int minutes, DateTimeOffset? now = null)
        {
            int clamped = Math.Clamp(minutes, 1, 24 * 60);
            var nextIso = TimeZoneHelper.FormatIso((now ?? DateTimeOffset.UtcNow).AddMinutes(clamped));
            ActiveReminderAlerts.RemoveAll(a => a.RealTaskId == task.RealTaskId);
            UpdateTask(task, updateReminderAt: true, reminderAt: nextIso, bucket: TaskBucket.Active);
            NotifyAll();
        }

        public void SnoozeReminderTomorrowMorning(TaskItem task)
        {
            var tomorrowYmd = TimeZoneHelper.ShiftYmd(TodayYmd, 1);
            if (TimeZoneHelper.ParseYmd(tomorrowYmd) is not var (y, m, d)) return;
            var nextIso = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(y, m, d, 9, 0, 0, ActiveTimeZone));
            ActiveReminderAlerts.RemoveAll(a => a.RealTaskId == task.RealTaskId);
            UpdateTask(task, updateReminderAt: true, reminderAt: nextIso, bucket: TaskBucket.Active);
            NotifyAll();
        }

        public void CompleteFromReminder(TaskItem task)
        {
            ActiveReminderAlerts.RemoveAll(a => a.RealTaskId == task.RealTaskId);
            if (task.Status != TaskStatus.Done)
                ToggleComplete(task);
            else
                NotifyAll();
        }

        public void DismissReminderAlert(int taskId)
        {
            if (ActiveReminderAlerts.RemoveAll(a => a.RealTaskId == taskId) > 0)
                NotifyAll();
        }

        public CountdownItem? SaveCountdown(
            int? id,
            string title,
            string targetYmd,
            CountdownRecurrence recurrence = CountdownRecurrence.None,
            FruitKind fruitKind = FruitKind.Tanghulu,
            bool isPinned = true,
            string notes = "")
        {
            if (TimeZoneHelper.ParseYmd(targetYmd) == null || string.IsNullOrWhiteSpace(title))
                return null;
            var saved = ActiveRepo.UpsertCountdown(id, title, targetYmd, recurrence, fruitKind, isPinned, notes);
            if (isPinned && saved != null)
            {
                var otherPinned = ActiveRepo.FetchCountdowns()
                    .Where(c => c.IsPinned && c.Id != saved.Id)
                    .OrderBy(c => c.Id)
                    .ToList();
                if (otherPinned.Count >= 2)
                {
                    foreach (var overflow in otherPinned.Take(otherPinned.Count - 1))
                    {
                        ActiveRepo.UpsertCountdown(
                            overflow.Id,
                            overflow.Title,
                            overflow.TargetYmd,
                            overflow.Recurrence,
                            overflow.FruitKind,
                            false,
                            overflow.Notes);
                    }
                }
            }
            ReloadAllFromActiveRepo();
            return saved;
        }

        public void DeleteCountdown(int id)
        {
            ActiveRepo.DeleteCountdown(id);
            ReloadAllFromActiveRepo();
        }

        public CountdownItem? PinTaskAsCountdown(TaskItem task)
        {
            string target = TimeZoneHelper.Ymd(task.DueAt ?? task.PlanAt, ActiveTimeZone) ?? SelectedDayYmd;
            return SaveCountdown(null, task.Title, target, CountdownRecurrence.None, task.FruitKind ?? FruitKind.Tanghulu, true, task.Notes);
        }

        public bool MoveTaskToQuadrant(TaskItem inputTask, EisenhowerQuadrant quadrant)
        {
            if (inputTask.IsSyntheticCompletionRow) return false;
            var task = ActiveRepo.FetchTaskById(inputTask.RealTaskId) ?? inputTask;
            var tz = ActiveTimeZone;
            var current = EisenhowerQuadrantExtensions.Classify(task, TodayYmd, tz);
            if (current == quadrant) return false;

            int hh = 9, mm = 0;
            if (TimeZoneHelper.ParseIso(task.EffectiveIso, tz) is DateTimeOffset curDt)
            {
                var wp = TimeZoneHelper.GetWallParts(curDt, tz);
                hh = wp.Hour;
                mm = wp.Minute;
            }

            string? MakeIso(string ymd)
            {
                if (TimeZoneHelper.ParseYmd(ymd) is not var (y, m, d)) return null;
                return TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(y, m, d, hh, mm, 0, tz));
            }

            string? effYmd = TimeZoneHelper.Ymd(task.EffectiveIso, tz);
            string? dueYmd = TimeZoneHelper.Ymd(task.DueAt, tz);
            string anchorDayYmd = string.CompareOrdinal(SelectedDayYmd, TodayYmd) > 0 ? SelectedDayYmd : TodayYmd;
            int nextPriority = task.Priority;
            int? nextListId = task.ListId;
            string? nextPlan = task.PlanAt;
            string? nextDue = task.DueAt;

            switch (quadrant)
            {
                case EisenhowerQuadrant.UrgentImportant:
                    nextPriority = 2;
                    if (task.Recur == null && (effYmd == null || string.CompareOrdinal(effYmd, TodayYmd) > 0) && MakeIso(TodayYmd) is string iso1)
                    {
                        if (task.DueAt != null) nextDue = iso1; else nextPlan = iso1;
                    }
                    break;
                case EisenhowerQuadrant.NotUrgentImportant:
                    nextPriority = 1;
                    if (task.Recur == null)
                    {
                        string targetDay = (effYmd != null && string.CompareOrdinal(effYmd, TodayYmd) >= 0) ? effYmd : anchorDayYmd;
                        if (MakeIso(targetDay) is string iso2)
                        {
                            nextPlan = iso2;
                            if (dueYmd != null && string.CompareOrdinal(dueYmd, TodayYmd) <= 0)
                                nextDue = null;
                        }
                    }
                    break;
                case EisenhowerQuadrant.UrgentNotImportant:
                    nextPriority = 0;
                    if (task.Recur == null && task.FruitKind == FruitKind.Tanghulu)
                        nextListId = Lists.FirstOrDefault(l => l.Kind == ListKind.Bread)?.Id ?? nextListId;
                    if (task.Recur == null && MakeIso(TodayYmd) is string iso3)
                    {
                        nextDue = iso3;
                    }
                    break;
                default:
                    nextPriority = 0;
                    if (task.Recur == null && task.FruitKind == FruitKind.Tanghulu)
                        nextListId = Lists.FirstOrDefault(l => l.Kind == ListKind.Bread)?.Id ?? nextListId;
                    if (task.Recur == null)
                    {
                        string targetDay = (effYmd != null && string.CompareOrdinal(effYmd, TodayYmd) >= 0) ? effYmd : anchorDayYmd;
                        if (MakeIso(targetDay) is string iso4)
                        {
                            nextPlan = iso4;
                            if (dueYmd != null && string.CompareOrdinal(dueYmd, TodayYmd) <= 0)
                                nextDue = null;
                        }
                    }
                    break;
            }

            string? nextEff = nextPlan ?? nextDue;
            var shiftedRem = nextEff != task.EffectiveIso
                ? ComputeShiftedReminderIso(task, nextEff, tz)
                : (ShouldUpdate: false, NextIso: null);

            var snapshots = MakeMutationSnapshotsForListChange(task, nextListId);
            UpdateTask(
                task,
                updateListId: true,
                listId: nextListId,
                priority: nextPriority,
                updatePlanAt: true,
                planAt: nextPlan,
                updateDueAt: true,
                dueAt: nextDue,
                updateReminderAt: shiftedRem.ShouldUpdate,
                reminderAt: shiftedRem.NextIso,
                bucket: TaskBucket.Active);

            PushUndoTicket(new UndoTicket
            {
                Message = $"已移入「{quadrant.Title()}」· {task.Title}",
                ActionType = UndoActionType.BatchMutated,
                BatchSnapshots = snapshots
            });
            NotifyAll();
            return true;
        }

        public void ResizeTaskDuration(TaskItem inputTask, int minutes)
        {
            if (inputTask.IsSyntheticCompletionRow) return;
            var task = ActiveRepo.FetchTaskById(inputTask.RealTaskId) ?? inputTask;
            int clamped = Math.Clamp(((minutes + 7) / 15) * 15, 15, 360);
            if (task.DurationMin == clamped) return;

            var snapshot = MakeMutationSnapshot(task);
            UpdateTask(task, updateDurationMin: true, durationMin: clamped);
            PushUndoTicket(new UndoTicket
            {
                Message = $"已调整时长为 {clamped} 分钟 · {task.Title}",
                ActionType = UndoActionType.BatchMutated,
                BatchSnapshots = new List<TaskMutationSnapshot> { snapshot }
            });
            NotifyAll();
        }

        private void RecomputeSubscribedCalendarEvents(TimeZoneInfo tz)
        {
            if (CalendarSubscriptions.Count == 0)
            {
                SelectedDayIcsEvents = new List<SubscribedCalendarEvent>();
                MonthIcsEventsByDay = new Dictionary<string, List<SubscribedCalendarEvent>>();
                _lastIcsCacheKey = null;
                return;
            }

            string firstGrid = MonthGridDays.FirstOrDefault() ?? TimeZoneHelper.ShiftYmd(SelectedDayYmd, -15);
            string lastGrid = MonthGridDays.LastOrDefault() ?? TimeZoneHelper.ShiftYmd(SelectedDayYmd, 30);
            string subStamp = string.Join(";", CalendarSubscriptions.Select(s =>
                $"{s.Id}:{s.Color}:{s.Name}:{s.LastFetchedAt ?? ""}:{s.RawIcsCache?.Length ?? 0}:{s.RawIcsCache?.GetHashCode() ?? 0}"));
            string nextCacheKey = $"{tz.Id}|{firstGrid}|{lastGrid}|{subStamp}";

            if (nextCacheKey == _lastIcsCacheKey)
            {
                SelectedDayIcsEvents = MonthIcsEventsByDay.TryGetValue(SelectedDayYmd, out var cachedDayList)
                    ? cachedDayList.OrderByDescending(e => e.AllDay).ThenBy(e => e.StartIso, StringComparer.Ordinal).ToList()
                    : new List<SubscribedCalendarEvent>();
                return;
            }

            if (TimeZoneHelper.ParseYmd(firstGrid) is not var (fy, fm, fd) ||
                TimeZoneHelper.ParseYmd(lastGrid) is not var (ly, lm, ld))
                return;

            var winStart = TimeZoneHelper.Instant(fy, fm, fd, 0, 0, 0, tz).AddDays(-1);
            var winEnd = TimeZoneHelper.Instant(ly, lm, ld, 23, 59, 0, tz).AddDays(2);

            var allEvents = new List<SubscribedCalendarEvent>();
            foreach (var sub in CalendarSubscriptions)
            {
                if (string.IsNullOrEmpty(sub.RawIcsCache)) continue;
                allEvents.AddRange(IcsAndTimelineLayoutEngine.ParseIcsEvents(
                    sub.RawIcsCache,
                    sub.Id,
                    sub.Name,
                    sub.Color,
                    winStart,
                    winEnd,
                    tz));
            }

            var byDay = new Dictionary<string, List<SubscribedCalendarEvent>>(StringComparer.Ordinal);
            foreach (var ev in allEvents)
            {
                if (ev.AllDay)
                {
                    string startDay = ev.StartIso.Length >= 10 ? ev.StartIso.Substring(0, 10) : SelectedDayYmd;
                    string endExcl = ev.EndIso.Length >= 10 ? ev.EndIso.Substring(0, 10) : startDay;
                    string cur = startDay;
                    int guardSteps = 0;
                    while ((string.CompareOrdinal(cur, endExcl) < 0 || (cur == startDay && string.CompareOrdinal(endExcl, startDay) <= 0)) && guardSteps < 60)
                    {
                        if (!byDay.TryGetValue(cur, out var arr)) { arr = new List<SubscribedCalendarEvent>(); byDay[cur] = arr; }
                        arr.Add(ev);
                        cur = TimeZoneHelper.ShiftYmd(cur, 1);
                        guardSteps++;
                        if (string.CompareOrdinal(endExcl, startDay) <= 0) break;
                    }
                }
                else if (TimeZoneHelper.ParseIso(ev.StartIso, tz) is DateTimeOffset sDt &&
                         TimeZoneHelper.ParseIso(ev.EndIso, tz) is DateTimeOffset eDt)
                {
                    string sDay = TimeZoneHelper.GetWallParts(sDt, tz).Ymd;
                    string eDay = TimeZoneHelper.GetWallParts(eDt > sDt ? eDt.AddSeconds(-1) : sDt, tz).Ymd;
                    string cur = sDay;
                    int guardSteps = 0;
                    while (string.CompareOrdinal(cur, eDay) <= 0 && guardSteps < 60)
                    {
                        if (!byDay.TryGetValue(cur, out var arr)) { arr = new List<SubscribedCalendarEvent>(); byDay[cur] = arr; }
                        arr.Add(ev);
                        cur = TimeZoneHelper.ShiftYmd(cur, 1);
                        guardSteps++;
                    }
                }
            }

            _lastIcsCacheKey = nextCacheKey;
            MonthIcsEventsByDay = byDay;
            SelectedDayIcsEvents = byDay.TryGetValue(SelectedDayYmd, out var dayList)
                ? dayList.OrderByDescending(e => e.AllDay).ThenBy(e => e.StartIso, StringComparer.Ordinal).ToList()
                : new List<SubscribedCalendarEvent>();
        }

        public void ImportLocalIcsContent(string icsText, string name, string color = "#3B6E8C")
        {
            string capped = (icsText ?? "").Length > 5 * 1024 * 1024 ? icsText!.Substring(0, 5 * 1024 * 1024) : (icsText ?? "");
            string cleanName = string.IsNullOrWhiteSpace(name) ? "本地导入日历" : name.Trim();
            ActiveRepo.UpsertCalendarSubscription(
                null,
                null,
                $"local://{cleanName}",
                cleanName,
                color,
                capped,
                TimeZoneHelper.FormatIso(DateTimeOffset.UtcNow),
                null);
            ReloadAllFromActiveRepo();
        }

        public async Task<string?> AddAndFetchCalendarSubscriptionAsync(string rawUrl, string name, string color = "#C8362B")
        {
            string normUrl = IcsAndTimelineLayoutEngine.NormalizeSubscriptionUrl(rawUrl);
            if (!Uri.TryCreate(normUrl, UriKind.Absolute, out var uri) ||
                (uri.Scheme != Uri.UriSchemeHttp && uri.Scheme != Uri.UriSchemeHttps))
            {
                return "请输入合法的 https:// 或 webcal:// 日历订阅链接";
            }

            string cleanName = string.IsNullOrWhiteSpace(name) ? (uri.Host ?? "订阅日历") : name.Trim();
            int? remoteId = null;
            if (StorageMode == StorageMode.Online && AuthSession is AuthSession session)
            {
                try
                {
                    var createdRemote = await ApiClient.CreateCalendarSubscriptionAsync(session, normUrl, cleanName, color);
                    remoteId = createdRemote.Id;
                }
                catch { }
            }
            var sub = ActiveRepo.UpsertCalendarSubscription(null, remoteId, normUrl, cleanName, color);
            string? err = await FetchSingleSubscriptionIcsAsync(sub);
            ReloadAllFromActiveRepo();
            return err;
        }

        public async Task RefreshCalendarSubscriptionsAsync()
        {
            var subs = ActiveRepo.FetchCalendarSubscriptions();
            foreach (var sub in subs.Where(s => !s.Url.StartsWith("local://", StringComparison.OrdinalIgnoreCase)))
            {
                await FetchSingleSubscriptionIcsAsync(sub);
            }
            ReloadAllFromActiveRepo();
        }

        private async Task<string?> FetchSingleSubscriptionIcsAsync(CalendarSubscription sub, LocalTaskRepository? targetRepo = null)
        {
            var repo = targetRepo ?? ActiveRepo;
            try
            {
                using var http = new System.Net.Http.HttpClient { Timeout = TimeSpan.FromSeconds(12) };
                using var resp = await http.GetAsync(sub.Url);
                if (!resp.IsSuccessStatusCode)
                {
                    string err = $"拉取失败（HTTP {(int)resp.StatusCode}）";
                    repo.UpsertCalendarSubscription(sub.Id, sub.RemoteId, sub.Url, sub.Name, sub.Color, lastError: err);
                    return err;
                }
                string text = await resp.Content.ReadAsStringAsync();
                if (text.Length > 5 * 1024 * 1024) text = text.Substring(0, 5 * 1024 * 1024);
                repo.UpsertCalendarSubscription(
                    sub.Id,
                    sub.RemoteId,
                    sub.Url,
                    sub.Name,
                    sub.Color,
                    rawIcsCache: text,
                    lastFetchedAt: TimeZoneHelper.FormatIso(DateTimeOffset.UtcNow),
                    lastError: null);
                return null;
            }
            catch (Exception ex)
            {
                string err = $"拉取异常：{ex.Message}";
                repo.UpsertCalendarSubscription(sub.Id, sub.RemoteId, sub.Url, sub.Name, sub.Color, lastError: err);
                return err;
            }
        }

        public void RemoveCalendarSubscription(int id)
        {
            var existing = ActiveRepo.FetchCalendarSubscriptions().FirstOrDefault(s => s.Id == id);
            ActiveRepo.DeleteCalendarSubscription(id);
            if (StorageMode == StorageMode.Online && AuthSession is AuthSession session && existing?.RemoteId is int rid)
            {
                _ = Task.Run(async () =>
                {
                    try { await ApiClient.DeleteCalendarSubscriptionAsync(session, rid); } catch { }
                });
            }
            ReloadAllFromActiveRepo();
        }

        public int ApplyDailyPlanSlots(IReadOnlyList<DailyPlanSlot> slots, string dateYmd)
        {
            if (TimeZoneHelper.ParseYmd(dateYmd) is not var (y, m, d)) return 0;
            var tz = ActiveTimeZone;
            var repo = ActiveRepo;
            var snapshots = new List<TaskMutationSnapshot>();

            foreach (var slot in slots.Where(s => s.Selected && s.TaskId.HasValue))
            {
                var task = repo.FetchTaskById(slot.TaskId!.Value);
                if (task == null || task.Recur != null) continue;

                var sParts = slot.StartHm.Split(':');
                var eParts = slot.EndHm.Split(':');
                if (sParts.Length < 2 || !int.TryParse(sParts[0], out int sh) || !int.TryParse(sParts[1], out int sm))
                    continue;

                int dur = task.DurationMin ?? 30;
                if (eParts.Length >= 2 && int.TryParse(eParts[0], out int eh) && int.TryParse(eParts[1], out int em))
                {
                    int diff = (eh * 60 + em) - (sh * 60 + sm);
                    if (diff is >= 15 and <= 360) dur = diff;
                }

                snapshots.Add(MakeMutationSnapshot(task));

                string nextIso = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(y, m, d, sh, sm, 0, tz));
                var shiftedRem = ComputeShiftedReminderIso(task, nextIso, tz);
                if (task.DueAt != null)
                    UpdateTask(task, updateDueAt: true, dueAt: nextIso, updateReminderAt: shiftedRem.ShouldUpdate, reminderAt: shiftedRem.NextIso, updateDurationMin: true, durationMin: dur, bucket: TaskBucket.Active);
                else
                    UpdateTask(task, updatePlanAt: true, planAt: nextIso, updateReminderAt: shiftedRem.ShouldUpdate, reminderAt: shiftedRem.NextIso, updateDurationMin: true, durationMin: dur, bucket: TaskBucket.Active);
            }

            if (snapshots.Count > 0)
            {
                ActiveCalendarMode = CalendarDisplayMode.DaylightTimeline;
                PushUndoTicket(new UndoTicket
                {
                    Message = $"已采纳 {snapshots.Count} 项今日时间盒排程",
                    ActionType = UndoActionType.BatchMutated,
                    BatchSnapshots = snapshots
                });
                NotifyAll();
            }
            return snapshots.Count;
        }

        public int SaveEveningReview(string dayYmd, string reflectionText, bool deferRemainingToTomorrow)
        {
            var tz = ActiveTimeZone;
            var snapshots = new List<TaskMutationSnapshot>();
            string tomorrowYmd = TimeZoneHelper.ShiftYmd(TodayYmd, 1);

            if (deferRemainingToTomorrow && TimeZoneHelper.ParseYmd(tomorrowYmd) is var (ty, tm, td))
            {
                var candidates = SelectedDayTasks
                    .Where(t => t.Status == TaskStatus.Pending && t.ParentId == null && !t.IsSyntheticCompletionRow && t.Recur == null)
                    .ToList();

                foreach (var task in candidates)
                {
                    snapshots.Add(MakeMutationSnapshot(task));

                    int hh = 9, mm = 0;
                    if (TimeZoneHelper.ParseIso(task.EffectiveIso, tz) is DateTimeOffset curDt)
                    {
                        var wp = TimeZoneHelper.GetWallParts(curDt, tz);
                        hh = wp.Hour;
                        mm = wp.Minute;
                    }
                    string nextIso = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(ty, tm, td, hh, mm, 0, tz));
                    var shiftedRem = ComputeShiftedReminderIso(task, nextIso, tz);
                    if (task.DueAt != null)
                        UpdateTask(task, updateDueAt: true, dueAt: nextIso, updateReminderAt: shiftedRem.ShouldUpdate, reminderAt: shiftedRem.NextIso, bucket: TaskBucket.Active);
                    else
                        UpdateTask(task, updatePlanAt: true, planAt: nextIso, updateReminderAt: shiftedRem.ShouldUpdate, reminderAt: shiftedRem.NextIso, bucket: TaskBucket.Active);
                }

                if (snapshots.Count > 0)
                {
                    PushUndoTicket(new UndoTicket
                    {
                        Message = $"今日小结已将 {snapshots.Count} 项未完待办移到明天",
                        ActionType = UndoActionType.BatchMutated,
                        BatchSnapshots = snapshots
                    });
                }
            }

            int doneCount = SelectedDayTasks.Count(t => t.Status == TaskStatus.Done);
            int savedFocus = ActiveRepo.FetchDailyReview(dayYmd)?.FocusMinutes ?? 0;
            int activeElapsed = (dayYmd == TodayYmd && IsFocusLocked)
                ? Math.Max(0, ActiveFocusSessionMinutes - FocusRemainingSeconds / 60)
                : 0;
            int focusMin = Math.Max(savedFocus, savedFocus + (savedFocus == 0 ? activeElapsed : 0));
            ActiveRepo.SaveDailyReview(dayYmd, (reflectionText ?? "").Trim(), doneCount, focusMin, snapshots.Count);
            ReloadAllFromActiveRepo();
            return snapshots.Count;
        }

        // MARK: - v2.3.0 「四果百戏 · 专属微工坊」快照推演与专属交互动作

        private void RecomputeFourFruitAtelierSnapshots(
            LocalTaskRepository repo,
            TimeZoneInfo tz,
            Dictionary<int, List<TaskItem>> subMap)
        {
            // 1. 糖葫芦 · 串签坊与收签陈列架
            SealedSkewers = repo.FetchSealedSkewers(12, tz);
            var allChains = repo.FetchAllChainGroups(FruitKind.Tanghulu);
            TanghuluChainGroups = allChains
                .Where(g => g.Any(t => t.Status == TaskStatus.Pending && t.Bucket == TaskBucket.Active) ||
                            g.Any(t => TimeZoneHelper.Ymd(t.CompletedAt, tz) == SelectedDayYmd))
                .ToList();
            var chainedIds = TanghuluChainGroups.SelectMany(g => g.Select(t => t.Id)).ToHashSet();
            var allHawActive = repo.FetchActiveTasksInFruitList(FruitKind.Tanghulu, TodayYmd, tz);
            TanghuluProjectTasks = allHawActive
                .Where(t => !chainedIds.Contains(t.Id) &&
                            (t.Status == TaskStatus.Pending || TimeZoneHelper.Ymd(t.CompletedAt, tz) == SelectedDayYmd))
                .ToList();
            foreach (var p in TanghuluProjectTasks)
            {
                if (!subMap.ContainsKey(p.Id) && (p.Subtasks.Total > 0 || ExpandedSubtaskParentIds.Contains(p.Id)))
                    subMap[p.Id] = repo.FetchSubtasks(p.Id);
            }

            // 2. 网球 · 14 日对打球场与待定拍发球舱
            string windowStartYmd = TimeZoneHelper.ShiftYmd(TodayYmd, -13);
            string streakLookbackYmd = TimeZoneHelper.ShiftYmd(TodayYmd, -60);
            var dayYmds14 = Enumerable.Range(0, 14).Select(i => TimeZoneHelper.ShiftYmd(TodayYmd, i - 13)).ToList();
            var recentCompletionMap = repo.FetchRecentCompletionDaysByTask(streakLookbackYmd, tz);
            var allTennisActive = repo.FetchActiveTasksInFruitList(FruitKind.Tennis, TodayYmd, tz);

            UnruledTennisTasks = allTennisActive.Where(t => t.Status == TaskStatus.Pending && t.Recur == null).ToList();
            if (PendingServeRuleTaskId.HasValue && !UnruledTennisTasks.Any(t => t.RealTaskId == PendingServeRuleTaskId.Value))
                PendingServeRuleTaskId = null;

            var recurringTennis = allTennisActive
                .Where(t => t.Recur != null && (t.Status == TaskStatus.Pending || TimeZoneHelper.Ymd(t.CompletedAt, tz) == TodayYmd))
                .ToList();

            var courtItems = new List<TennisCourtItemSnapshot>();
            int pendingBalls = 0;
            int returnedBalls = 0;
            int bestRally = 0;

            foreach (var task in recurringTennis)
            {
                var rule = task.Recur!;
                var rawDoneSet = recentCompletionMap.TryGetValue(task.Id, out var ds) ? ds : new HashSet<string>(StringComparer.Ordinal);
                bool returnedToday = rawDoneSet.Contains(TodayYmd);
                string? dueYmd = TimeZoneHelper.Ymd(task.DueAt ?? task.PlanAt, tz);
                bool isDueTodayOrEarlier = task.Status == TaskStatus.Pending &&
                                           dueYmd != null &&
                                           string.CompareOrdinal(dueYmd, TodayYmd) <= 0;

                if (returnedToday) returnedBalls++;
                if (isDueTodayOrEarlier && !returnedToday) pendingBalls++;

                var candidateStarts = new List<string>();
                if (TimeZoneHelper.Ymd(rule.Anchor, tz) is string anchorYmd) candidateStarts.Add(anchorYmd);
                if (dueYmd != null) candidateStarts.Add(dueYmd);
                if (rawDoneSet.Count > 0) candidateStarts.Add(rawDoneSet.Min(StringComparer.Ordinal)!);
                if (StorageMode == StorageMode.Online && (task.Streak ?? 0) > 0)
                    candidateStarts.Add(windowStartYmd);
                string activeSinceYmd = candidateStarts.Count > 0
                    ? candidateStarts.Min(StringComparer.Ordinal)!
                    : TodayYmd;

                string seedIso = task.DueAt ?? task.PlanAt ?? TimeZoneHelper.FormatIso(DateTimeOffset.UtcNow);
                var scheduledSet = RecurrenceEngine.ScheduledDayKeys(
                    rule,
                    seedIso,
                    windowStartYmd,
                    TodayYmd,
                    activeSinceYmd,
                    tz);

                var effectiveDoneSet = new HashSet<string>(rawDoneSet, StringComparer.Ordinal);
                if (StorageMode == StorageMode.Online && (task.Streak ?? 0) is int onlineStreak && onlineStreak > 0)
                {
                    int remainingInferred = onlineStreak - (effectiveDoneSet.Contains(TodayYmd) ? 1 : 0);
                    for (int idx = dayYmds14.Count - 2; idx >= 0 && remainingInferred > 0; idx--)
                    {
                        string pastDay = dayYmds14[idx];
                        if (effectiveDoneSet.Contains(pastDay))
                        {
                            remainingInferred--;
                        }
                        else if (scheduledSet.Contains(pastDay))
                        {
                            effectiveDoneSet.Add(pastDay);
                            remainingInferred--;
                        }
                    }
                }

                var cells = new List<VolleyCellState>(14);
                foreach (var dYmd in dayYmds14)
                {
                    if (effectiveDoneSet.Contains(dYmd))
                        cells.Add(VolleyCellState.Returned);
                    else if (dYmd == TodayYmd)
                        cells.Add(isDueTodayOrEarlier ? VolleyCellState.PendingToday : VolleyCellState.Rest);
                    else if (string.CompareOrdinal(dYmd, activeSinceYmd) < 0)
                        cells.Add(VolleyCellState.Rest);
                    else
                        cells.Add(scheduledSet.Contains(dYmd) ? VolleyCellState.Missed : VolleyCellState.Rest);
                }

                int trailingReturns = 0;
                for (int i = cells.Count - 1; i >= 0; i--)
                {
                    if (cells[i] == VolleyCellState.Returned) trailingReturns++;
                    else if (cells[i] == VolleyCellState.Rest || cells[i] == VolleyCellState.PendingToday) continue;
                    else break;
                }
                int liveStreak = EffectiveLiveStreak(task, recentCompletionMap, TodayYmd, tz);
                int rally = Math.Max(liveStreak, trailingReturns);
                bestRally = Math.Max(bestRally, rally);

                string nextServeText;
                if (returnedToday)
                    nextServeText = FormatServeMomentLabel(task.DueAt ?? task.PlanAt, TodayYmd, tz, "下次发球：");
                else if (isDueTodayOrEarlier)
                    nextServeText = WallClockHmIfExplicit(task.DueAt ?? task.PlanAt, tz) is string hm ? $"今日待接 {hm}" : "今日待接发球";
                else
                    nextServeText = FormatServeMomentLabel(task.DueAt ?? task.PlanAt, TodayYmd, tz, "下次发球：");

                task.Streak = rally > 0 ? rally : null;
                courtItems.Add(new TennisCourtItemSnapshot
                {
                    Task = task,
                    Cells14Days = cells,
                    DayYmds14 = dayYmds14,
                    NextServeLabel = nextServeText,
                    CurrentRally = rally,
                    IsReturnedToday = returnedToday
                });
            }
            TennisCourtSnapshots = courtItems;
            TennisTodayPendingCount = pendingBalls;
            TennisTodayReturnedCount = returnedBalls;
            TennisBestRally = bestRally;

            // 3. 面包 · 早/午/晚三炉烘焙托盘与七片金黄整炉
            var allBreadActive = repo.FetchActiveTasksInFruitList(FruitKind.Bread, TodayYmd, tz);
            var dayBreadTasks = SelectedDayTasks.Where(t => t.List?.Kind == ListKind.Bread).ToList();
            foreach (var bt in dayBreadTasks)
            {
                int live = EffectiveLiveStreak(bt, recentCompletionMap, TodayYmd, tz);
                bt.Streak = live > 0 ? live : null;
            }
            int bakedTodayCount = TodayTasks.Count(t => t.List?.Kind == ListKind.Bread && t.Status == TaskStatus.Done);
            int rawMaxStreak = allBreadActive
                .Select(t => EffectiveLiveStreak(t, recentCompletionMap, TodayYmd, tz))
                .DefaultIfEmpty(0)
                .Max();
            int maxStreak = Math.Max(rawMaxStreak, bakedTodayCount > 0 ? 1 : 0);
            int sliceLit = maxStreak <= 0 ? 0 : (maxStreak % 7 == 0 ? 7 : maxStreak % 7);
            int totalLoaves = allBreadActive.Sum(t => (t.Streak ?? 0) / 7);

            var morning = new List<TaskItem>();
            var noon = new List<TaskItem>();
            var evening = new List<TaskItem>();
            foreach (var bt in dayBreadTasks)
            {
                switch (BreadOvenBatchExtensions.Classify(bt, tz))
                {
                    case BreadOvenBatch.MorningOven: morning.Add(bt); break;
                    case BreadOvenBatch.NoonOven: noon.Add(bt); break;
                    default: evening.Add(bt); break;
                }
            }
            BreadBakerySnapshot = new BreadBakerySnapshot
            {
                MaxDailyStreak = maxStreak,
                SliceLitCount = sliceLit,
                TotalBakedLoaves = totalLoaves,
                MorningTasks = morning,
                NoonTasks = noon,
                EveningTasks = evening
            };

            // 4. 柠檬 · 全局酸度计与鲜榨破冰队列（排除 Someday 搁置项与已改期至明日及以后的非酸任务）
            var explicitLemonPending = repo.FetchActiveTasksInFruitList(FruitKind.Lemon, TodayYmd, tz)
                .Where(t =>
                {
                    if (t.Status != TaskStatus.Pending || t.Bucket != TaskBucket.Active)
                        return false;
                    if (TimeZoneHelper.Ymd(t.EffectiveIso, tz) is string effYmd &&
                        string.CompareOrdinal(effYmd, TodayYmd) > 0)
                        return false;
                    return true;
                })
                .ToList();
            var seenSour = new HashSet<int>();
            var mergedSour = new List<TaskItem>();
            foreach (var item in OverdueTriageQueue.Concat(explicitLemonPending))
            {
                if (seenSour.Add(item.RealTaskId))
                    mergedSour.Add(item);
            }

            var sortedSour = mergedSour
                .OrderByDescending(t => ComputeOverdueDays(t, TodayYmd, tz))
                .ThenByDescending(t => t.Priority)
                .ToList();

            int totalAcid = 0;
            int oldestDays = 0;
            string? oldestTitle = null;
            foreach (var st in sortedSour)
            {
                int od = ComputeOverdueDays(st, TodayYmd, tz);
                totalAcid += od > 0 ? Math.Min(14, od) : 1;
                if (od >= oldestDays && oldestTitle == null)
                {
                    oldestDays = od;
                    oldestTitle = st.Title;
                }
                if (!subMap.ContainsKey(st.Id) && (st.Subtasks.Total > 0 || ExpandedSubtaskParentIds.Contains(st.Id)))
                    subMap[st.Id] = repo.FetchSubtasks(st.Id);
            }

            string acidLevel = totalAcid switch
            {
                0 => "没有过期事项",
                <= 5 => "少量逾期",
                <= 15 => "多项过期",
                _ => "较多积压"
            };
            LemonAciditySnapshot = new LemonAciditySnapshot
            {
                TotalAcidDegrees = totalAcid,
                SourTaskCount = sortedSour.Count,
                OldestSourTaskTitle = oldestTitle,
                OldestOverdueDays = oldestDays,
                LevelLabel = acidLevel,
                SortedSourTasks = sortedSour
            };
        }

        private static int ComputeOverdueDays(TaskItem task, string todayYmd, TimeZoneInfo tz)
        {
            if (TimeZoneHelper.Ymd(task.EffectiveIso, tz) is not string effYmd) return 0;
            return Math.Max(0, TimeZoneHelper.DiffDays(effYmd, todayYmd));
        }

        private static string? WallClockHmIfExplicit(string? iso, TimeZoneInfo tz)
        {
            if (string.IsNullOrEmpty(iso) || TimeZoneHelper.ParseIso(iso, tz) is not DateTimeOffset dt)
                return null;
            var wp = TimeZoneHelper.GetWallParts(dt, tz);
            return (wp.Hour == 0 && wp.Minute == 0) ? null : $"{wp.Hour:D2}:{wp.Minute:D2}";
        }

        public static string FormatServeMomentLabel(string? iso, string todayYmd, TimeZoneInfo tz, string prefix)
        {
            if (string.IsNullOrEmpty(iso) || TimeZoneHelper.ParseIso(iso, tz) is not DateTimeOffset dt)
                return $"{prefix}待定";

            var wp = TimeZoneHelper.GetWallParts(dt, tz);
            string hmSuffix = (wp.Hour == 0 && wp.Minute == 0) ? "" : $" {wp.Hour:D2}:{wp.Minute:D2}";
            int delta = TimeZoneHelper.DiffDays(todayYmd, wp.Ymd);
            if (delta == 0) return $"{prefix}今日{hmSuffix}";
            if (delta == 1) return $"{prefix}明日{hmSuffix}";
            if (delta == 2) return $"{prefix}后日{hmSuffix}";
            if (delta is > 2 and <= 7 && TimeZoneHelper.DaysFromYmd(wp.Ymd) is int dNum)
            {
                string[] names = { "周日", "周一", "周二", "周三", "周四", "周五", "周六" };
                int dow = TimeZoneHelper.Weekday0Sun(dNum);
                return $"{prefix}{names[Math.Clamp(dow, 0, 6)]}{hmSuffix}";
            }
            return $"{prefix}{wp.Month:D2}/{wp.Day:D2}{hmSuffix}";
        }

        private int EffectiveLiveStreak(
            TaskItem task,
            IReadOnlyDictionary<int, HashSet<string>> recentCompletionMap,
            string todayYmd,
            TimeZoneInfo tz)
        {
            int stored = task.Streak ?? 0;
            if (stored <= 0) return 0;
            if (task.Recur is not RecurRule rule || StorageMode != StorageMode.Standalone)
                return stored;

            if (!recentCompletionMap.TryGetValue(task.RealTaskId, out var doneDays) || doneDays.Count == 0)
                return 0;
            if (doneDays.Contains(todayYmd))
                return stored;

            string yesterdayYmd = TimeZoneHelper.ShiftYmd(todayYmd, -1);
            string lookbackYmd = TimeZoneHelper.ShiftYmd(todayYmd, -60);
            string? seedIso = task.DueAt ?? task.PlanAt;
            if (string.IsNullOrEmpty(seedIso))
                return stored;

            var sinceCandidates = new List<string>();
            if (TimeZoneHelper.Ymd(rule.Anchor, tz) is string anchorYmd) sinceCandidates.Add(anchorYmd);
            if (doneDays.Min(StringComparer.Ordinal) is string minDone) sinceCandidates.Add(minDone);
            string activeSince = sinceCandidates.Count > 0 ? sinceCandidates.Min(StringComparer.Ordinal)! : lookbackYmd;

            var pastRequired = RecurrenceEngine.ScheduledDayKeys(rule, seedIso, lookbackYmd, yesterdayYmd, activeSince, tz);
            if (pastRequired.Count > 0)
            {
                string lastRequired = pastRequired.Max(StringComparer.Ordinal)!;
                if (!doneDays.Contains(lastRequired))
                    return 0;
            }
            return stored;
        }

        private static string AlignSeedDayToPreset(string rawYmd, TennisServePreset preset)
        {
            string cur = rawYmd;
            switch (preset)
            {
                case TennisServePreset.Daily:
                case TennisServePreset.WeeklySameDay:
                    return cur;
                case TennisServePreset.WeekdayMonFri:
                    for (int i = 0; i < 7; i++)
                    {
                        if (TimeZoneHelper.DaysFromYmd(cur) is int d)
                        {
                            int dow = TimeZoneHelper.Weekday0Sun(d);
                            if (dow is >= 1 and <= 5) return cur;
                        }
                        cur = TimeZoneHelper.ShiftYmd(cur, 1);
                    }
                    return cur;
                default:
                    for (int i = 0; i < 30; i++)
                    {
                        if (CnHolidayCalendar.IsWorkday(cur)) return cur;
                        cur = TimeZoneHelper.ShiftYmd(cur, 1);
                    }
                    return cur;
            }
        }

        public List<TaskItem> GetChainMembers(TaskItem task)
            => ActiveRepo.FetchChainMembers(task.RealTaskId);

        public TaskItem? AppendContinuationTask(TaskItem inputSource, string rawTitle)
        {
            string clean = (rawTitle ?? "").Trim();
            if (string.IsNullOrEmpty(clean) || inputSource.IsSyntheticCompletionRow)
                return null;
            var sourceTask = ActiveRepo.FetchTaskById(inputSource.RealTaskId) ?? inputSource;
            if (sourceTask.ParentId.HasValue)
                return null;

            int tailId = ActiveRepo.ResolveChainTailId(sourceTask.RealTaskId);
            var tailTask = ActiveRepo.FetchTaskById(tailId) ?? sourceTask;
            var tz = ActiveTimeZone;

            string? nextPlanIso = null;
            if (!string.IsNullOrEmpty(tailTask.EffectiveIso) && TimeZoneHelper.ParseIso(tailTask.EffectiveIso, tz) is DateTimeOffset dt)
            {
                var wp = TimeZoneHelper.GetWallParts(dt, tz);
                string nextDay = TimeZoneHelper.ShiftYmd(wp.Ymd, 1);
                if (TimeZoneHelper.ParseYmd(nextDay) is var (ny, nm, nd))
                    nextPlanIso = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(ny, nm, nd, wp.Hour, wp.Minute, 0, tz));
            }
            else if (TimeZoneHelper.ParseYmd(SelectedDayYmd) is var (sy, sm, sd))
            {
                nextPlanIso = TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(sy, sm, sd, 9, 0, 0, tz));
            }

            var created = CreateTask(new TaskDraft
            {
                Title = clean,
                ListId = tailTask.ListId,
                PrevId = tailId,
                PlanAt = nextPlanIso,
                Priority = tailTask.Priority,
                Bucket = TaskBucket.Active
            });
            if (created == null) return null;

            PushUndoTicket(new UndoTicket
            {
                Message = $"已添加到「{tailTask.Title}」之后 · {created.Title}",
                ActionType = UndoActionType.BatchCreated,
                BatchCreatedIds = new List<int> { created.RealTaskId }
            });
            NotifyAll();
            return created;
        }

        public void UnlinkTaskFromChain(TaskItem inputTask)
        {
            if (inputTask.IsSyntheticCompletionRow) return;
            var members = GetChainMembers(inputTask);
            var task = members.FirstOrDefault(m => m.Id == inputTask.RealTaskId);
            if (task == null || task.Chain == null) return;
            var snapshots = new List<TaskMutationSnapshot>();

            if (task.PrevId.HasValue)
            {
                snapshots.Add(MakeMutationSnapshot(task));
                UpdateTask(task, updatePrevId: true, prevId: null);
            }
            int idx = members.FindIndex(m => m.Id == task.RealTaskId);
            if (idx >= 0 && idx + 1 < members.Count)
            {
                var succ = members[idx + 1];
                if (succ.PrevId == task.RealTaskId)
                {
                    snapshots.Add(MakeMutationSnapshot(succ));
                    UpdateTask(succ, updatePrevId: true, prevId: null);
                }
            }
            if (snapshots.Count > 0)
            {
                PushUndoTicket(new UndoTicket
                {
                    Message = $"已取消顺序关联 · {task.Title}",
                    ActionType = UndoActionType.BatchMutated,
                    BatchSnapshots = snapshots
                });
                NotifyAll();
            }
        }

        public void ReorderSubtasks(int parentId, IReadOnlyList<int> orderedSubtaskIds)
        {
            ActiveRepo.ReorderSubtasks(parentId, orderedSubtaskIds);
            ReloadAllFromActiveRepo();
            if (StorageMode == StorageMode.Online && AuthSession is AuthSession session)
            {
                var serverIds = orderedSubtaskIds.Where(x => x > 0).ToList();
                if (serverIds.Count > 0)
                {
                    _ = Task.Run(async () =>
                    {
                        try { await ApiClient.ReorderTasksAsync(session, serverIds); } catch { }
                    });
                }
            }
        }

        public void SealTanghuluProject(TaskItem parentTask)
        {
            if (parentTask.IsSyntheticCompletionRow || parentTask.Status != TaskStatus.Pending) return;
            PendingSealPromptTaskId = null;
            string ceremonyTitle = parentTask.Title;
            ActiveSealCeremonyTitle = ceremonyTitle;
            ToggleComplete(parentTask);
            TriggerInkBloom(0.5, 0.36, FruitKind.Tanghulu.DefaultColorHex());
            NotifyAll();
            _ = ClearSealCeremonyLaterAsync(ceremonyTitle);
        }

        public void DismissSealCeremony()
        {
            if (ActiveSealCeremonyTitle != null)
            {
                ActiveSealCeremonyTitle = null;
                NotifyAll();
            }
        }

        private async Task ClearSealCeremonyLaterAsync(string expectedTitle)
        {
            await Task.Delay(1450);
            if (ActiveSealCeremonyTitle == expectedTitle)
            {
                ActiveSealCeremonyTitle = null;
                NotifyAll();
            }
        }

        public void ApplyTennisServePreset(TaskItem inputTask, TennisServePreset preset)
        {
            if (inputTask.IsSyntheticCompletionRow) return;
            var task = ActiveRepo.FetchTaskById(inputTask.RealTaskId) ?? inputTask;
            if (task.ParentId.HasValue) return;
            var tz = ActiveTimeZone;
            int? tennisListId = Lists.FirstOrDefault(l => l.Kind == ListKind.Tennis)?.Id ?? task.ListId;
            var snapshots = MakeMutationSnapshotsForListChange(task, tennisListId);

            string candidateYmd = TimeZoneHelper.Ymd(task.EffectiveIso, tz) ?? SelectedDayYmd;
            string rawAnchorYmd = string.CompareOrdinal(candidateYmd, TodayYmd) > 0 ? candidateYmd : TodayYmd;
            string anchorDayYmd = AlignSeedDayToPreset(rawAnchorYmd, preset);
            int hh = 9, mm = 0;
            if (!string.IsNullOrEmpty(task.EffectiveIso) && TimeZoneHelper.ParseIso(task.EffectiveIso, tz) is DateTimeOffset dt)
            {
                var wp = TimeZoneHelper.GetWallParts(dt, tz);
                if (!(wp.Hour == 0 && wp.Minute == 0))
                {
                    hh = wp.Hour;
                    mm = wp.Minute;
                }
            }
            string seedDueIso = TimeZoneHelper.ParseYmd(anchorDayYmd) is var (y, m, d)
                ? TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(y, m, d, hh, mm, 0, tz))
                : TimeZoneHelper.FormatIso(DateTimeOffset.UtcNow);

            var rule = preset.MakeRule(anchorDayYmd);
            var shiftedRem = ComputeShiftedReminderIso(task, seedDueIso, tz);
            if (PendingServeRuleTaskId == task.RealTaskId)
                PendingServeRuleTaskId = null;

            UpdateTask(
                task,
                updateListId: true,
                listId: tennisListId,
                updatePlanAt: true,
                planAt: seedDueIso,
                updateDueAt: true,
                dueAt: seedDueIso,
                updateReminderAt: shiftedRem.ShouldUpdate,
                reminderAt: shiftedRem.NextIso,
                bucket: TaskBucket.Active,
                updateRecur: true,
                recur: rule);

            PushUndoTicket(new UndoTicket
            {
                Message = $"已设置重复周期「{preset.Label()}」· {task.Title}",
                ActionType = UndoActionType.BatchMutated,
                BatchSnapshots = snapshots
            });
            NotifyAll();
        }

        public TaskItem? SeedBreadStaplePreset(BreadStaplePreset preset)
        {
            var tz = ActiveTimeZone;
            var existingBread = ActiveRepo.FetchActiveTasksInFruitList(FruitKind.Bread, TodayYmd, tz);
            var already = existingBread.FirstOrDefault(t => t.Title == preset.Title() && t.Status == TaskStatus.Pending);
            if (already != null) return already;

            int? breadListId = Lists.FirstOrDefault(l => l.Kind == ListKind.Bread)?.Id;
            var (hour, minute) = preset.DefaultClock();
            string targetDay = string.CompareOrdinal(SelectedDayYmd, TodayYmd) > 0 ? SelectedDayYmd : TodayYmd;
            string? seedIso = TimeZoneHelper.ParseYmd(targetDay) is var (y, m, d)
                ? TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(y, m, d, hour, minute, 0, tz))
                : null;

            var created = CreateTask(new TaskDraft
            {
                Title = preset.Title(),
                ListId = breadListId,
                DueAt = seedIso,
                PlanAt = seedIso,
                Bucket = TaskBucket.Active,
                Recur = new RecurRule { Freq = Freq.Daily, Interval = 1 }
            });
            if (created == null) return null;

            PushUndoTicket(new UndoTicket
            {
                Message = $"已添加常用日常「{preset.Title()}」",
                ActionType = UndoActionType.BatchCreated,
                BatchCreatedIds = new List<int> { created.RealTaskId }
            });
            NotifyAll();
            return created;
        }

        public TaskItem? SliceLemonIcebreaker(TaskItem inputTask, bool startFiveMinFocus = false, bool recordUndo = true)
        {
            if (inputTask.IsSyntheticCompletionRow) return null;
            var task = ActiveRepo.FetchTaskById(inputTask.RealTaskId) ?? inputTask;
            if (task.ParentId.HasValue) return null;
            var existingSubs = ActiveRepo.FetchSubtasks(task.RealTaskId);
            var sliceSub = existingSubs.FirstOrDefault(s => s.Status == TaskStatus.Pending);

            if (sliceSub == null)
            {
                string sliceTitle = MakeFiveMinuteIcebreakerTitle(task.Title, task.Notes);
                var created = CreateTask(new TaskDraft
                {
                    Title = sliceTitle,
                    ListId = task.ListId,
                    ParentId = task.RealTaskId,
                    DurationMin = 5,
                    Bucket = TaskBucket.Active
                });
                if (created != null)
                {
                    sliceSub = created;
                    if (recordUndo)
                    {
                        PushUndoTicket(new UndoTicket
                        {
                            Message = $"已拆出 5 分钟第一步 · {task.Title}",
                            ActionType = UndoActionType.BatchCreated,
                            BatchCreatedIds = new List<int> { created.RealTaskId }
                        });
                    }
                }
            }

            ExpandedSubtaskParentIds.Add(task.RealTaskId);
            if (startFiveMinFocus && sliceSub != null)
            {
                IsFocusZipperExpanded = true;
                ToggleFocusZipper(true, sliceSub.Title, task.RealTaskId, overrideDurationMinutes: 5);
                ReloadAllFromActiveRepo();
            }
            else
            {
                ReloadAllFromActiveRepo();
            }
            return sliceSub;
        }

        public static string MakeFiveMinuteIcebreakerTitle(string rawTitle, string notes = "")
        {
            var decomposed = NaturalLanguageBatchEngine.HeuristicDecompose(rawTitle ?? "", notes ?? "");
            if (decomposed.Count > 0)
            {
                string t = (decomposed[0].Title ?? "").Trim();
                if (!string.IsNullOrEmpty(t) && t != rawTitle)
                {
                    string clipped = t.Length > 24 ? t.Substring(0, 24) : t;
                    return t.StartsWith("5m", StringComparison.OrdinalIgnoreCase) || t.StartsWith("先做 5 分钟") ? t : $"先做 5 分钟：{clipped}";
                }
            }
            string clean = (rawTitle ?? "").Trim();
            string shortTitle = clean.Length > 12 ? $"{clean.Substring(0, 12)}…" : clean;
            return $"先做 5 分钟：理清「{shortTitle}」的第一小步";
        }

        public bool EndowTaskIntoFruitPocket(TaskItem inputTask, FruitKind targetFruit)
        {
            if (inputTask.IsSyntheticCompletionRow || inputTask.VirtualOccurrence)
                return false;
            var task = ActiveRepo.FetchTaskById(inputTask.RealTaskId) ?? inputTask;
            if (task.Status != TaskStatus.Pending || task.Recur != null || task.ParentId.HasValue)
                return false;

            int? targetListId = Lists.FirstOrDefault(l => l.Kind.ToFruit() == targetFruit)?.Id;
            if (!targetListId.HasValue) return false;

            var tz = ActiveTimeZone;
            var snapshots = MakeMutationSnapshotsForListChange(task, targetListId);

            switch (targetFruit)
            {
                case FruitKind.Tanghulu:
                    UpdateTask(task, updateListId: true, listId: targetListId, bucket: TaskBucket.Active);
                    ExpandedSubtaskParentIds.Add(task.RealTaskId);
                    ReloadAllFromActiveRepo();
                    PushUndoTicket(new UndoTicket
                    {
                        Message = $"已移入项目清单 · {task.Title}",
                        ActionType = UndoActionType.BatchMutated,
                        BatchSnapshots = snapshots
                    });
                    break;

                case FruitKind.Tennis:
                    UpdateTask(task, updateListId: true, listId: targetListId, bucket: TaskBucket.Active);
                    PendingServeRuleTaskId = task.RealTaskId;
                    PushUndoTicket(new UndoTicket
                    {
                        Message = $"已移入习惯清单 · 请选择重复周期 · {task.Title}",
                        ActionType = UndoActionType.BatchMutated,
                        BatchSnapshots = snapshots
                    });
                    break;

                case FruitKind.Bread:
                {
                    var curParts = TimeZoneHelper.GetWallParts(DateTimeOffset.UtcNow, tz);
                    int hh = curParts.Hour < 12 ? 8 : (curParts.Hour < 18 ? 14 : 20);
                    int mm = 30;
                    if (!string.IsNullOrEmpty(task.EffectiveIso) && TimeZoneHelper.ParseIso(task.EffectiveIso, tz) is DateTimeOffset dt)
                    {
                        var wp = TimeZoneHelper.GetWallParts(dt, tz);
                        if (!(wp.Hour == 0 && wp.Minute == 0))
                        {
                            hh = wp.Hour;
                            mm = wp.Minute;
                        }
                    }
                    string targetDay = string.CompareOrdinal(SelectedDayYmd, TodayYmd) > 0 ? SelectedDayYmd : TodayYmd;
                    string? nextIso = TimeZoneHelper.ParseYmd(targetDay) is var (y, m, d)
                        ? TimeZoneHelper.FormatIso(TimeZoneHelper.Instant(y, m, d, hh, mm, 0, tz))
                        : (task.PlanAt ?? task.DueAt);
                    var shiftedRem = ComputeShiftedReminderIso(task, nextIso, tz);
                    if (task.DueAt != null)
                        UpdateTask(task, updateListId: true, listId: targetListId, updateDueAt: true, dueAt: nextIso, updateReminderAt: shiftedRem.ShouldUpdate, reminderAt: shiftedRem.NextIso, bucket: TaskBucket.Active);
                    else
                        UpdateTask(task, updateListId: true, listId: targetListId, updatePlanAt: true, planAt: nextIso, updateReminderAt: shiftedRem.ShouldUpdate, reminderAt: shiftedRem.NextIso, bucket: TaskBucket.Active);

                    PushUndoTicket(new UndoTicket
                    {
                        Message = $"已移入日常清单 · {task.Title}",
                        ActionType = UndoActionType.BatchMutated,
                        BatchSnapshots = snapshots
                    });
                    break;
                }

                case FruitKind.Lemon:
                {
                    UpdateTask(task, updateListId: true, listId: targetListId, bucket: TaskBucket.Active);
                    var autoCreatedIds = new List<int>();
                    if (task.Subtasks.Total == 0)
                    {
                        var existingIds = ActiveRepo.FetchSubtasks(task.RealTaskId).Select(s => s.RealTaskId).ToHashSet();
                        var createdSlice = SliceLemonIcebreaker(task, startFiveMinFocus: false, recordUndo: false);
                        if (createdSlice != null && !existingIds.Contains(createdSlice.RealTaskId))
                            autoCreatedIds.Add(createdSlice.RealTaskId);
                    }
                    else
                    {
                        ExpandedSubtaskParentIds.Add(task.RealTaskId);
                        ReloadAllFromActiveRepo();
                    }
                    PushUndoTicket(new UndoTicket
                    {
                        Message = $"已拆出 5 分钟第一步 · {task.Title}",
                        ActionType = UndoActionType.BatchMutated,
                        BatchSnapshots = snapshots,
                        BatchCreatedIds = autoCreatedIds
                    });
                    break;
                }
            }

            TriggerInkBloom(0.5, 0.48, targetFruit.DefaultColorHex());
            NotifyAll();
            return true;
        }

        private List<TaskMutationSnapshot> MakeMutationSnapshotsForListChange(TaskItem task, int? nextListId)
        {
            var list = new List<TaskMutationSnapshot> { MakeMutationSnapshot(task) };
            if (nextListId != task.ListId && ActiveRepo.FetchDirectActiveSuccessor(task.RealTaskId) is TaskItem succ)
            {
                list.Add(MakeMutationSnapshot(succ));
            }
            return list;
        }

        private static TaskMutationSnapshot MakeMutationSnapshot(TaskItem task) => new()
        {
            TaskId = task.RealTaskId,
            PrevPlanAt = task.PlanAt,
            PrevDueAt = task.DueAt,
            PrevReminderAt = task.ReminderAt,
            PrevBucket = task.Bucket,
            PrevPriority = task.Priority,
            PrevListId = task.ListId,
            PrevDurationMin = task.DurationMin,
            PrevRecur = task.Recur?.Clone(),
            PrevPrevId = task.PrevId
        };
    }
}
