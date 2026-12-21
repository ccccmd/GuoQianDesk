using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Globalization;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Shapes;
using System.Windows.Threading;
using GuoQianDesk.Core.Models;
using GuoQianDesk.Core.Store;
using GuoQianDesk.Core.Time;
using GuoQianDesk.Windows.Interop;
using GuoQianDesk.Windows.Views;
using TaskStatus = GuoQianDesk.Core.Models.TaskStatus;

namespace GuoQianDesk.Windows
{
    /// <summary>
    /// 果签桌面端 Windows 单卡三阶折笺悬浮窗（Stage 0 贴边 26pt 竹签呼吸条 ↔ Stage 1 紧凑贴纸 ↔ Stage 2 展卷全览月历笺）。
    /// </summary>
    public partial class MainWindow : Window
    {
        public const double ShadowPad = 12.0;
        public const double EdgeSnapThreshold = 28.0;

        public const double RibbonCardWidth = 26.0;
        public const double RibbonCardHeight = 192.0;

        public const double FocusPillCardWidth = 186.0;
        public const double FocusPillCardHeight = 38.0;

        public const double CompactCardWidth = 368.0;
        public const double CompactCardHeight = 364.0;

        public const double ExpandedCardWidth = 404.0;
        public const double ExpandedCardHeight = 752.0;

        private readonly WorkspaceCoordinator _store;
        private readonly bool _headlessMode;
        private readonly StickerDragSessionWpf _dragSession = new();
        private TrayAndWin32Controller? _trayController;
        private ReminderNotificationController? _reminderController;
        private DispatcherTimer? _pomodoroTimer;
        private DispatcherTimer? _syncTimer;

        private StorageSettingsWindow? _activeSettingsWindow;
        private SpotlightQuickCaptureWindow? _activeSpotlightWindow;
        private SeasonalSealCabinetWindow? _activeSealCabinetWindow;
        private DaySummaryPosterWindow? _activeDayPosterWindow;
        private AiDraftComposerWindow? _activeAiComposerWindow;
        private CountdownCabinetWindow? _activeCountdownWindow;
        private DailySmartPlanWindow? _activeDailyPlanWindow;
        private EveningReviewWindow? _activeEveningReviewWindow;
        private int? _highlightedTaskId;
        private bool _isCommandPaletteOpen;
        private bool _playMonthDominoFlipOnce;
        private WorkspaceCoordinator.WindowPinMode _lastAppliedPinMode;
        private WorkspaceCoordinator.CardStage _lastAppliedStage;
        private bool _suppressRebuild;
        private bool _allowExplicitClose;
        private bool _pendingRebuildAfterEdit;
        private Point? _pendingWindowDragStart;

        private IFocusTickUpdatable? _activeZipperVisual;
        private IFocusTickUpdatable? _activeCurtainVisual;
        private IFocusTickUpdatable? _activePillVisual;

        public MainWindow(WorkspaceCoordinator store, bool headlessMode = false)
        {
            InitializeComponent();

            _store = store;
            _headlessMode = headlessMode;
            _lastAppliedPinMode = store.PinMode;
            _lastAppliedStage = store.DesktopStage;

            PreviewKeyDown += OnWindowPreviewKeyDown;
            PreviewMouseLeftButtonDown += OnWindowPreviewMouseLeftButtonDown;
            PreviewMouseMove += OnWindowPreviewMouseMove;
            PreviewMouseLeftButtonUp += OnWindowPreviewMouseLeftButtonUp;

            if (!_headlessMode)
            {
                Loaded += OnMainWindowLoaded;
                Closed += OnMainWindowClosed;
                Activated += OnMainWindowActivated;
                Deactivated += OnMainWindowDeactivated;
                LocationChanged += OnMainWindowLocationChanged;
            }

            _store.StateChanged += OnStoreStateChanged;
            _store.FocusTickChanged += OnStoreFocusTickChanged;
            RebuildCardSurface(includeDropShadow: !_headlessMode);
        }

        private void OnMainWindowLoaded(object sender, RoutedEventArgs e)
        {
            _trayController = new TrayAndWin32Controller(
                this,
                _store,
                ToggleStickerVisibility,
                OpenSpotlightQuickCapture,
                ToggleCompactExpandedStage,
                DockToNearestEdgeRibbon,
                OpenSettingsDialog,
                RequestExplicitAppShutdown);
            _trayController.Initialize();
            _reminderController = new ReminderNotificationController(_store, _trayController);

            Rect wa;
            if (_store.SavedWindowLeft.HasValue && _store.SavedWindowTop.HasValue)
            {
                wa = _trayController.GetWindowMonitorWorkAreaDip(
                    _store.SavedWindowLeft.Value + CompactCardWidth * 0.5,
                    _store.SavedWindowTop.Value + CompactCardHeight * 0.5);
            }
            else
            {
                wa = _trayController.GetActiveMonitorWorkAreaDip();
            }
            ApplyStageGeometry(_store.DesktopStage, wa, initialPlacement: true);

            if (_store.PinMode == WorkspaceCoordinator.WindowPinMode.TrayOnly)
                Hide();

            _pomodoroTimer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(1) };
            _pomodoroTimer.Tick += (_, _) =>
            {
                if (_store.IsFocusLocked)
                    _store.StepFocusSecond();
            };
            _pomodoroTimer.Start();

            _syncTimer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(15) };
            _syncTimer.Tick += async (_, _) =>
            {
                await _store.PollBackgroundSyncTickAsync();
            };
            _syncTimer.Start();

            if (_store.StorageMode == StorageMode.Online && _store.AuthSession != null)
            {
                _ = _store.TriggerSyncNowAsync(forceBaselineIfEmpty: true);
            }
        }

        private void RequestExplicitAppShutdown()
        {
            _allowExplicitClose = true;
            CloseOwnedTransientWindows();
            Application.Current.Shutdown();
        }

        protected override void OnClosing(CancelEventArgs e)
        {
            if (!_headlessMode && !_allowExplicitClose)
            {
                // 拦截 Alt+F4 / 任务栏关闭请求，优雅隐入系统托盘而不残留无壳僵尸互斥进程
                e.Cancel = true;
                HideStickerToTray();
                return;
            }
            base.OnClosing(e);
        }

        protected override void OnStateChanged(EventArgs e)
        {
            base.OnStateChanged(e);
            if (!_headlessMode && WindowState == WindowState.Minimized)
            {
                WindowState = WindowState.Normal;
                HideStickerToTray();
            }
        }

        private void OnMainWindowLocationChanged(object? sender, EventArgs e)
        {
            if (_headlessMode || !IsLoaded || Visibility != Visibility.Visible) return;
            if (!double.IsNaN(Left) && !double.IsNaN(Top))
            {
                _store.SaveWindowPosition(Left, Top);
            }
        }

        private void OnMainWindowClosed(object? sender, EventArgs e)
        {
            _store.StateChanged -= OnStoreStateChanged;
            _store.FocusTickChanged -= OnStoreFocusTickChanged;
            _pomodoroTimer?.Stop();
            _syncTimer?.Stop();
            _reminderController?.Dispose();
            _trayController?.Dispose();
        }

        private void OnMainWindowActivated(object? sender, EventArgs e)
        {
            // 壁纸层模式下获得焦点可临时输入，失焦后自动沉回桌面底
        }

        private void OnMainWindowDeactivated(object? sender, EventArgs e)
        {
            if (_store.PinMode == WorkspaceCoordinator.WindowPinMode.DesktopWallpaper)
            {
                _trayController?.SendToDesktopBottom();
            }
        }

        private void OnStoreFocusTickChanged()
        {
            if (!Dispatcher.CheckAccess())
            {
                Dispatcher.BeginInvoke(new Action(OnStoreFocusTickChanged));
                return;
            }

            int activeFocusMins = _store.IsFocusLocked ? _store.ActiveFocusSessionMinutes : _store.FocusDurationMinutes;
            _activeZipperVisual?.UpdateFocusTick(_store.FocusRemainingSeconds, activeFocusMins, _store.FocusBoundTaskTitle);
            _activeCurtainVisual?.UpdateFocusTick(_store.FocusRemainingSeconds, activeFocusMins, _store.FocusBoundTaskTitle);
            _activePillVisual?.UpdateFocusTick(_store.FocusRemainingSeconds, activeFocusMins, _store.FocusBoundTaskTitle);
            _trayController?.RefreshTrayState();
        }

        private void OnStoreStateChanged()
        {
            if (_suppressRebuild) return;
            if (!Dispatcher.CheckAccess())
            {
                Dispatcher.BeginInvoke(new Action(OnStoreStateChanged));
                return;
            }

            if (_store.HighlightedTaskId.HasValue && _highlightedTaskId != _store.HighlightedTaskId)
            {
                _highlightedTaskId = _store.HighlightedTaskId;
                _ = ClearHighlightLaterAsync(_highlightedTaskId.Value);
            }

            if (!_headlessMode && _trayController != null)
            {
                if (_store.PinMode != _lastAppliedPinMode)
                {
                    if (_store.PinMode == WorkspaceCoordinator.WindowPinMode.TrayOnly)
                    {
                        CloseOwnedTransientWindows();
                        _isCommandPaletteOpen = false;
                    }
                    _lastAppliedPinMode = _store.PinMode;
                    _trayController.ApplyWindowPinLevel(_store.PinMode);
                }
                if (_store.DesktopStage != _lastAppliedStage)
                {
                    _lastAppliedStage = _store.DesktopStage;
                    ApplyStageGeometry(_store.DesktopStage, GetCurrentMonitorWorkArea(), initialPlacement: false);
                }
                _trayController.RefreshTrayState();
            }

            if (!_headlessMode)
            {
                if (_store.IsAiComposerOpen)
                {
                    string seed = _store.AiComposerSeedText;
                    _suppressRebuild = true;
                    _store.SetAiComposerOpen(false);
                    _suppressRebuild = false;
                    OpenAiDraftComposerDialog(seed);
                }
                if (_store.IsCountdownCabinetOpen)
                {
                    _suppressRebuild = true;
                    _store.SetCountdownCabinetOpen(false);
                    _suppressRebuild = false;
                    OpenCountdownCabinetDialog();
                }
                if (_store.IsDailyPlanOpen)
                {
                    _suppressRebuild = true;
                    _store.SetDailyPlanOpen(false);
                    _suppressRebuild = false;
                    OpenDailySmartPlanDialog();
                }
                if (_store.IsDailyReviewOpen)
                {
                    _suppressRebuild = true;
                    _store.SetDailyReviewOpen(false);
                    _suppressRebuild = false;
                    OpenEveningReviewDialog();
                }
            }

            string? restoreFocusedInputTag = null;
            if (Keyboard.FocusedElement is TextBox focusedTb && IsAncestorOf(focusedTb))
            {
                // 若用户正在输入未提交文本或正在寻签令搜索框中，则暂缓整卡重建以免打断输入法；提交清空后立即刷新并自动恢复光标！
                if (!string.IsNullOrEmpty(focusedTb.Text) || _isCommandPaletteOpen)
                {
                    if (!_pendingRebuildAfterEdit)
                    {
                        _pendingRebuildAfterEdit = true;
                        focusedTb.LostFocus += FlushDeferredRebuildOnLostFocus;
                    }
                    return;
                }
                restoreFocusedInputTag = focusedTb.Tag as string;
            }

            _pendingRebuildAfterEdit = false;
            RebuildCardSurface(includeDropShadow: !_headlessMode);

            if (!string.IsNullOrEmpty(restoreFocusedInputTag))
            {
                RestoreInputFocusByTag(CardMountContainer, restoreFocusedInputTag);
            }
        }

        private void FlushDeferredRebuildOnLostFocus(object sender, RoutedEventArgs e)
        {
            if (sender is TextBox tb)
                tb.LostFocus -= FlushDeferredRebuildOnLostFocus;
            if (_pendingRebuildAfterEdit)
            {
                _pendingRebuildAfterEdit = false;
                Dispatcher.BeginInvoke(new Action(() =>
                {
                    if (!(Keyboard.FocusedElement is TextBox activeTb && IsAncestorOf(activeTb) && !string.IsNullOrEmpty(activeTb.Text)))
                    {
                        RebuildCardSurface(includeDropShadow: !_headlessMode);
                    }
                }), DispatcherPriority.Background);
            }
        }

        private static bool RestoreInputFocusByTag(DependencyObject root, string targetTag)
        {
            int count = VisualTreeHelper.GetChildrenCount(root);
            for (int i = 0; i < count; i++)
            {
                var child = VisualTreeHelper.GetChild(root, i);
                if (child is TextBox tb && string.Equals(tb.Tag as string, targetTag, StringComparison.Ordinal))
                {
                    tb.Loaded += (_, _) =>
                    {
                        tb.Focus();
                        Keyboard.Focus(tb);
                    };
                    tb.Focus();
                    Keyboard.Focus(tb);
                    return true;
                }
                if (RestoreInputFocusByTag(child, targetTag))
                    return true;
            }
            return false;
        }

        // =====================================================================
        // 窗口尺寸、三阶折笺变形、磁吸贴边与低分辨率屏高度钳制
        // =====================================================================

        public static (double CardWidth, double CardHeight) GetTargetCardSize(
            WorkspaceCoordinator.CardStage stage,
            Rect workArea)
        {
            double rawW = stage switch
            {
                WorkspaceCoordinator.CardStage.EdgeRibbon => RibbonCardWidth,
                WorkspaceCoordinator.CardStage.FocusPill => FocusPillCardWidth,
                WorkspaceCoordinator.CardStage.Expanded => ExpandedCardWidth,
                _ => CompactCardWidth
            };
            double rawH = stage switch
            {
                WorkspaceCoordinator.CardStage.EdgeRibbon => RibbonCardHeight,
                WorkspaceCoordinator.CardStage.FocusPill => FocusPillCardHeight,
                WorkspaceCoordinator.CardStage.Expanded => ExpandedCardHeight,
                _ => CompactCardHeight
            };

            double maxAllowedH = Math.Max(38, workArea.Height - 24);
            double maxAllowedW = Math.Max(26, workArea.Width - 16);
            return (Math.Min(rawW, maxAllowedW), Math.Min(rawH, maxAllowedH));
        }

        public void SwitchStage(WorkspaceCoordinator.CardStage nextStage, Rect? overrideWorkArea = null)
        {
            var prevStage = _lastAppliedStage;
            _suppressRebuild = true;
            _store.SetDesktopStage(nextStage);
            _lastAppliedStage = nextStage;
            _suppressRebuild = false;

            Rect wa = overrideWorkArea ?? GetCurrentMonitorWorkArea();
            ApplyStageGeometry(nextStage, wa, initialPlacement: false);
            RebuildCardSurface(includeDropShadow: !_headlessMode);

            if (!_headlessMode && !OrchardTheme.ReduceMotion && prevStage != nextStage)
            {
                var ease = new CubicEase { EasingMode = EasingMode.EaseOut };
                var slide = new TranslateTransform(0, nextStage == WorkspaceCoordinator.CardStage.Expanded ? -6.0 : 5.0);
                CardMountContainer.RenderTransform = slide;
                CardMountContainer.BeginAnimation(
                    UIElement.OpacityProperty,
                    new DoubleAnimation(0.76, 1.0, TimeSpan.FromMilliseconds(160)) { EasingFunction = ease });
                slide.BeginAnimation(
                    TranslateTransform.YProperty,
                    new DoubleAnimation(slide.Y, 0.0, TimeSpan.FromMilliseconds(175)) { EasingFunction = ease });
            }
        }

        public void ApplyStageGeometry(WorkspaceCoordinator.CardStage stage, Rect workArea, bool initialPlacement)
        {
            var (cardW, cardH) = GetTargetCardSize(stage, workArea);
            double padLeft = ShadowPad;
            double padRight = ShadowPad;

            if (stage == WorkspaceCoordinator.CardStage.EdgeRibbon)
            {
                if (_store.DockedSide == WorkspaceCoordinator.DockSide.Left)
                    padLeft = 0;
                else
                    padRight = 0;
            }

            CardMountContainer.Margin = new Thickness(padLeft, ShadowPad, padRight, ShadowPad);
            double nextWinW = cardW + padLeft + padRight;
            double nextWinH = cardH + ShadowPad * 2;

            double prevWinW = double.IsNaN(Width) || Width <= 0 ? nextWinW : Width;
            double prevLeft = double.IsNaN(Left) ? workArea.Right - nextWinW - 14 : Left;
            double prevTop = double.IsNaN(Top) ? workArea.Top + 44 : Top;

            Width = nextWinW;
            Height = nextWinH;

            if (initialPlacement)
            {
                if (!_headlessMode && _store.SavedWindowLeft.HasValue && _store.SavedWindowTop.HasValue)
                {
                    double initMinL = workArea.Left - padLeft + (stage == WorkspaceCoordinator.CardStage.EdgeRibbon ? 0 : 4);
                    double initMaxL = workArea.Right - cardW - padLeft - (stage == WorkspaceCoordinator.CardStage.EdgeRibbon ? 0 : 4);
                    double initMinT = workArea.Top - ShadowPad + 4;
                    double initMaxT = workArea.Bottom - cardH - ShadowPad - 4;
                    Left = Math.Clamp(_store.SavedWindowLeft.Value, initMinL, Math.Max(initMinL, initMaxL));
                    Top = Math.Clamp(_store.SavedWindowTop.Value, initMinT, Math.Max(initMinT, initMaxT));
                    return;
                }

                if (_store.DockedSide == WorkspaceCoordinator.DockSide.Left)
                    Left = workArea.Left + (stage == WorkspaceCoordinator.CardStage.EdgeRibbon ? 0 : 8 - padLeft);
                else
                    Left = workArea.Right - nextWinW - (stage == WorkspaceCoordinator.CardStage.EdgeRibbon ? 0 : Math.Max(0, 8 - padRight));
                Top = workArea.Top + Math.Max(16, Math.Min(48, (workArea.Height - nextWinH) * 0.16));
                return;
            }

            if (stage == WorkspaceCoordinator.CardStage.EdgeRibbon)
            {
                var side = _store.DockedSide == WorkspaceCoordinator.DockSide.Left
                    ? WorkspaceCoordinator.DockSide.Left
                    : WorkspaceCoordinator.DockSide.Right;
                _store.SetDockedSide(side);
                Left = side == WorkspaceCoordinator.DockSide.Left
                    ? workArea.Left
                    : workArea.Right - nextWinW;
            }
            else if (_store.DockedSide == WorkspaceCoordinator.DockSide.Right)
            {
                Left = workArea.Right - cardW - 8 - padLeft;
            }
            else if (_store.DockedSide == WorkspaceCoordinator.DockSide.Left)
            {
                Left = workArea.Left + 8 - padLeft;
            }
            else
            {
                // 居中自由摆放（DockSide.None）：保持水平中心原地展卷，并夹紧于屏幕可视区内
                double centerX = prevLeft + prevWinW * 0.5;
                Left = centerX - nextWinW * 0.5;
            }

            // 边界安全钳制：确保卡片绝不溢出显示器工作区或被底部任务栏截断
            double minLeft = workArea.Left - padLeft + (stage == WorkspaceCoordinator.CardStage.EdgeRibbon ? 0 : 4);
            double maxLeft = workArea.Right - cardW - padLeft - (stage == WorkspaceCoordinator.CardStage.EdgeRibbon ? 0 : 4);
            Left = Math.Clamp(Left, minLeft, Math.Max(minLeft, maxLeft));

            double minTop = workArea.Top - ShadowPad + 4;
            double maxTop = workArea.Bottom - cardH - ShadowPad - 4;
            Top = Math.Clamp(prevTop, minTop, Math.Max(minTop, maxTop));
        }

        public void EvaluateMagneticSnapAfterDrag(Rect workArea)
        {
            double padL = CardMountContainer.Margin.Left;
            double cardW = Width - CardMountContainer.Margin.Left - CardMountContainer.Margin.Right;
            double cardLeft = Left + padL;
            double cardRight = cardLeft + cardW;

            if (cardLeft - workArea.Left <= EdgeSnapThreshold)
            {
                _store.SetDockedSide(WorkspaceCoordinator.DockSide.Left);
                Left = workArea.Left + 8 - padL;
            }
            else if (workArea.Right - cardRight <= EdgeSnapThreshold)
            {
                _store.SetDockedSide(WorkspaceCoordinator.DockSide.Right);
                Left = workArea.Right - cardW - 8 - padL;
            }
            else
            {
                // 拖至屏幕中部：解除贴边记忆，后续展卷原地居中缩放
                _store.SetDockedSide(WorkspaceCoordinator.DockSide.None);
            }

            double minTop = workArea.Top - ShadowPad + 4;
            double maxTop = workArea.Bottom - (Height - ShadowPad * 2) - ShadowPad - 4;
            Top = Math.Clamp(Top, minTop, Math.Max(minTop, maxTop));

            if (!_headlessMode && !double.IsNaN(Left) && !double.IsNaN(Top))
            {
                _store.SaveWindowPosition(Left, Top);
            }
        }

        private Rect GetCurrentMonitorWorkArea()
        {
            if (_trayController != null)
            {
                double cx = (double.IsNaN(Left) ? 200 : Left) + Width * 0.5;
                double cy = (double.IsNaN(Top) ? 200 : Top) + Height * 0.5;
                return _trayController.GetWindowMonitorWorkAreaDip(cx, cy);
            }
            return SystemParameters.WorkArea;
        }

        // =====================================================================
        // 交互动作（托盘、快捷键、拖拽、设置、速记）
        // =====================================================================

        private void CloseOwnedTransientWindows()
        {
            try { _activeSpotlightWindow?.Close(); } catch { }
            try { _activeSettingsWindow?.Close(); } catch { }
            try { _activeSealCabinetWindow?.Close(); } catch { }
            try { _activeDayPosterWindow?.Close(); } catch { }
            try { _activeAiComposerWindow?.Close(); } catch { }
            try { _activeCountdownWindow?.Close(); } catch { }
            try { _activeDailyPlanWindow?.Close(); } catch { }
            try { _activeEveningReviewWindow?.Close(); } catch { }
            foreach (Window owned in OwnedWindows.Cast<Window>().ToList())
            {
                try { owned.Close(); } catch { }
            }
        }

        public void HideStickerToTray()
        {
            CloseOwnedTransientWindows();
            _isCommandPaletteOpen = false;
            _store.HideDesktopSticker();
            if (Visibility == Visibility.Visible)
                Hide();
            _trayController?.RefreshTrayState();
        }

        public void RevealAndActivateFromExternalWakeup()
        {
            _store.ShowDesktopSticker();
            if (Visibility != Visibility.Visible)
                Show();
            if (_store.DesktopStage == WorkspaceCoordinator.CardStage.EdgeRibbon)
                SwitchStage(WorkspaceCoordinator.CardStage.Compact);
            if (_store.PinMode == WorkspaceCoordinator.WindowPinMode.DesktopWallpaper)
            {
                Activate();
                _trayController?.SendToDesktopBottom();
            }
            else
            {
                Activate();
            }
            _trayController?.RefreshTrayState();
        }

        private void EnsureDesktopStickerVisibleForDialog(bool requireExpanded = false)
        {
            if (_store.PinMode == WorkspaceCoordinator.WindowPinMode.TrayOnly)
                _store.ShowDesktopSticker();
            if (Visibility != Visibility.Visible)
                Show();
            if (requireExpanded && _store.DesktopStage != WorkspaceCoordinator.CardStage.Expanded)
                SwitchStage(WorkspaceCoordinator.CardStage.Expanded);
            else if (_store.DesktopStage == WorkspaceCoordinator.CardStage.EdgeRibbon)
                SwitchStage(WorkspaceCoordinator.CardStage.Compact);
        }

        private void ToggleStickerVisibility()
        {
            if (Visibility == Visibility.Visible && _store.PinMode != WorkspaceCoordinator.WindowPinMode.TrayOnly)
            {
                if (_store.DesktopStage == WorkspaceCoordinator.CardStage.EdgeRibbon)
                {
                    SwitchStage(WorkspaceCoordinator.CardStage.Compact);
                    if (_store.PinMode == WorkspaceCoordinator.WindowPinMode.DesktopWallpaper)
                        _trayController?.SendToDesktopBottom();
                    else
                        Activate();
                }
                else
                {
                    HideStickerToTray();
                }
            }
            else
            {
                _store.ShowDesktopSticker();
                Show();
                if (_store.DesktopStage == WorkspaceCoordinator.CardStage.EdgeRibbon)
                    SwitchStage(WorkspaceCoordinator.CardStage.Compact);
                if (_store.PinMode == WorkspaceCoordinator.WindowPinMode.DesktopWallpaper)
                    _trayController?.SendToDesktopBottom();
                else
                    Activate();
            }
        }

        private void ToggleCompactExpandedStage()
        {
            EnsureDesktopStickerVisibleForDialog();
            var next = _store.DesktopStage == WorkspaceCoordinator.CardStage.Expanded
                ? WorkspaceCoordinator.CardStage.Compact
                : WorkspaceCoordinator.CardStage.Expanded;
            SwitchStage(next);
        }

        private void DockToNearestEdgeRibbon()
        {
            var wa = GetCurrentMonitorWorkArea();
            if (_store.DockedSide == WorkspaceCoordinator.DockSide.None)
            {
                double center = Left + Width * 0.5;
                double midScreen = wa.Left + wa.Width * 0.5;
                _store.SetDockedSide(center < midScreen
                    ? WorkspaceCoordinator.DockSide.Left
                    : WorkspaceCoordinator.DockSide.Right);
            }
            SwitchStage(WorkspaceCoordinator.CardStage.EdgeRibbon, wa);
        }

        private void OpenSpotlightQuickCapture()
        {
            if (_activeSpotlightWindow != null && _activeSpotlightWindow.IsVisible)
            {
                _activeSpotlightWindow.Close();
                _activeSpotlightWindow = null;
                return;
            }
            var wa = _trayController?.GetActiveMonitorWorkAreaDip() ?? SystemParameters.WorkArea;
            _activeSpotlightWindow = new SpotlightQuickCaptureWindow(
                _store,
                wa,
                onOpenSealCabinet: () => { EnsureDesktopStickerVisibleForDialog(); OpenSealCabinetDialog(); },
                onOpenDayPoster: () => { EnsureDesktopStickerVisibleForDialog(); OpenDaySummaryPosterDialog(); },
                onSelectTask: tapped => { EnsureDesktopStickerVisibleForDialog(); FocusAndHighlightTask(tapped); },
                onOpenAiComposer: seed => { EnsureDesktopStickerVisibleForDialog(); OpenAiDraftComposerDialog(seed); },
                onOpenCountdowns: () => { EnsureDesktopStickerVisibleForDialog(); OpenCountdownCabinetDialog(); },
                onOpenDailyPlan: () => { EnsureDesktopStickerVisibleForDialog(); OpenDailySmartPlanDialog(); },
                onOpenEveningReview: () => { EnsureDesktopStickerVisibleForDialog(); OpenEveningReviewDialog(); },
                onEnsureExpandedStage: () => EnsureDesktopStickerVisibleForDialog(requireExpanded: true),
                onToggleDesktopVisibility: ToggleStickerVisibility);
            _activeSpotlightWindow.Closed += (_, _) => _activeSpotlightWindow = null;
            _activeSpotlightWindow.Show();
            _activeSpotlightWindow.Activate();
        }

        private void OpenSettingsDialog()
        {
            if (_activeSettingsWindow != null && _activeSettingsWindow.IsVisible)
            {
                _activeSettingsWindow.Activate();
                return;
            }
            EnsureDesktopStickerVisibleForDialog();

            _activeSettingsWindow = new StorageSettingsWindow(this, _store);
            _activeSettingsWindow.Closed += (_, _) =>
            {
                _activeSettingsWindow = null;
                if (_store.PinMode == WorkspaceCoordinator.WindowPinMode.DesktopWallpaper)
                    _trayController?.SendToDesktopBottom();
            };
            _activeSettingsWindow.Show();
            _activeSettingsWindow.Activate();
        }

        private void OpenSealCabinetDialog()
        {
            if (_activeSealCabinetWindow != null && _activeSealCabinetWindow.IsVisible)
            {
                _activeSealCabinetWindow.Activate();
                return;
            }
            if (Visibility != Visibility.Visible) Show();
            _activeSealCabinetWindow = new SeasonalSealCabinetWindow(this, _store);
            _activeSealCabinetWindow.Closed += (_, _) =>
            {
                _activeSealCabinetWindow = null;
                if (_store.PinMode == WorkspaceCoordinator.WindowPinMode.DesktopWallpaper)
                    _trayController?.SendToDesktopBottom();
            };
            _activeSealCabinetWindow.Show();
            _activeSealCabinetWindow.Activate();
        }

        private void OpenDaySummaryPosterDialog()
        {
            if (_activeDayPosterWindow != null && _activeDayPosterWindow.IsVisible)
            {
                _activeDayPosterWindow.Activate();
                return;
            }
            if (Visibility != Visibility.Visible) Show();
            _activeDayPosterWindow = new DaySummaryPosterWindow(this, _store, OpenEveningReviewDialog);
            _activeDayPosterWindow.Closed += (_, _) =>
            {
                _activeDayPosterWindow = null;
                if (_store.PinMode == WorkspaceCoordinator.WindowPinMode.DesktopWallpaper)
                    _trayController?.SendToDesktopBottom();
            };
            _activeDayPosterWindow.Show();
            _activeDayPosterWindow.Activate();
        }

        private void OpenAiDraftComposerDialog(string seedText = "")
        {
            if (!string.IsNullOrEmpty(seedText))
            {
                _suppressRebuild = true;
                _store.OpenAiComposer(seedText);
                _store.SetAiComposerOpen(false);
                _suppressRebuild = false;
            }
            if (_activeAiComposerWindow != null && _activeAiComposerWindow.IsVisible)
            {
                _activeAiComposerWindow.Activate();
                return;
            }
            if (Visibility != Visibility.Visible) Show();
            _activeAiComposerWindow = new AiDraftComposerWindow(this, _store);
            _activeAiComposerWindow.Closed += (_, _) =>
            {
                _activeAiComposerWindow = null;
                if (_store.PinMode == WorkspaceCoordinator.WindowPinMode.DesktopWallpaper)
                    _trayController?.SendToDesktopBottom();
            };
            _activeAiComposerWindow.Show();
            _activeAiComposerWindow.Activate();
        }

        private void OpenCountdownCabinetDialog()
        {
            if (_activeCountdownWindow != null && _activeCountdownWindow.IsVisible)
            {
                _activeCountdownWindow.Activate();
                return;
            }
            if (Visibility != Visibility.Visible) Show();
            _activeCountdownWindow = new CountdownCabinetWindow(this, _store);
            _activeCountdownWindow.Closed += (_, _) =>
            {
                _activeCountdownWindow = null;
                if (_store.PinMode == WorkspaceCoordinator.WindowPinMode.DesktopWallpaper)
                    _trayController?.SendToDesktopBottom();
            };
            _activeCountdownWindow.Show();
            _activeCountdownWindow.Activate();
        }

        private void OpenDailySmartPlanDialog()
        {
            if (_activeDailyPlanWindow != null && _activeDailyPlanWindow.IsVisible)
            {
                _activeDailyPlanWindow.Activate();
                return;
            }
            if (Visibility != Visibility.Visible) Show();
            _activeDailyPlanWindow = new DailySmartPlanWindow(this, _store);
            _activeDailyPlanWindow.Closed += (_, _) =>
            {
                _activeDailyPlanWindow = null;
                if (_store.PinMode == WorkspaceCoordinator.WindowPinMode.DesktopWallpaper)
                    _trayController?.SendToDesktopBottom();
            };
            _activeDailyPlanWindow.Show();
            _activeDailyPlanWindow.Activate();
        }

        private void OpenEveningReviewDialog()
        {
            if (_activeEveningReviewWindow != null && _activeEveningReviewWindow.IsVisible)
            {
                _activeEveningReviewWindow.Activate();
                return;
            }
            if (Visibility != Visibility.Visible) Show();
            _activeEveningReviewWindow = new EveningReviewWindow(this, _store, OpenDaySummaryPosterDialog);
            _activeEveningReviewWindow.Closed += (_, _) =>
            {
                _activeEveningReviewWindow = null;
                if (_store.PinMode == WorkspaceCoordinator.WindowPinMode.DesktopWallpaper)
                    _trayController?.SendToDesktopBottom();
            };
            _activeEveningReviewWindow.Show();
            _activeEveningReviewWindow.Activate();
        }

        private void OpenTaskEditorDialog(TaskItem task)
        {
            var palette = OrchardPalette.Resolve(_store.CurrentTheme);
            var editor = new TaskEditWindow(
                this,
                task,
                _store.Lists,
                palette,
                _store.CurrentTheme,
                onSave: (title, notes, prio) => _store.UpdateTask(task, title: title, notes: notes, priority: prio),
                onReschedule: offset => _store.RescheduleTask(task, offset),
                onMoveList: lid => _store.UpdateTask(task, updateListId: true, listId: lid),
                onErase: () => _store.DeleteTaskWithEraser(task),
                onAiDecompose: async (title, notes) =>
                {
                    var onlineSess = _store.StorageMode == StorageMode.Online ? _store.AuthSession : null;
                    int? remoteId = (_store.StorageMode == StorageMode.Online && task.RealTaskId > 0) ? task.RealTaskId : null;
                    var res = await _store.AiClient.DecomposeTaskGoalAsync(
                        remoteId,
                        title,
                        notes,
                        onlineSess,
                        _store.AiConfig,
                        _store.LoadSavedAiApiKey());
                    return res.Steps;
                },
                onCommitDecomposedSteps: steps => _store.CommitDecomposedSubtasks(task, steps),
                onPinAsCountdown: (editedTitle, editedNotes, editedListId) =>
                {
                    FruitKind fk = _store.Lists.FirstOrDefault(l => l.Id == editedListId)?.Kind.ToFruit()
                        ?? task.FruitKind
                        ?? FruitKind.Tanghulu;
                    string targetYmd = TimeZoneHelper.Ymd(task.EffectiveIso, _store.ActiveTimeZone) ?? _store.SelectedDayYmd;
                    _store.SaveCountdown(null, editedTitle, targetYmd, CountdownRecurrence.None, fk, isPinned: true, notes: editedNotes);
                },
                chainMembers: _store.GetChainMembers(task),
                onAppendChainContinuation: nextTitle => _store.AppendContinuationTask(task, nextTitle),
                onUnlinkChain: () => _store.UnlinkTaskFromChain(task),
                onApplyServePreset: preset => _store.ApplyTennisServePreset(task, preset));
            editor.Closed += (_, _) =>
            {
                if (_store.PinMode == WorkspaceCoordinator.WindowPinMode.DesktopWallpaper)
                    _trayController?.SendToDesktopBottom();
            };
            editor.Show();
            editor.Activate();
        }

        private void OnWindowPreviewKeyDown(object sender, KeyEventArgs e)
        {
            if ((Keyboard.Modifiers & ModifierKeys.Control) == ModifierKeys.Control)
            {
                if (e.Key == Key.K)
                {
                    e.Handled = true;
                    _isCommandPaletteOpen = !_isCommandPaletteOpen;
                    RebuildCardSurface(includeDropShadow: !_headlessMode);
                }
                else if (e.Key == Key.E)
                {
                    e.Handled = true;
                    ToggleCompactExpandedStage();
                }
                else if (e.Key == Key.OemComma)
                {
                    e.Handled = true;
                    OpenSettingsDialog();
                }
                else if (e.Key == Key.H)
                {
                    e.Handled = true;
                    HideStickerToTray();
                }
                else if (e.Key == Key.W)
                {
                    e.Handled = true;
                    if (_isCommandPaletteOpen || _store.IsOverdueTriageOpen || _store.IsIncenseCurtainOpen || !string.IsNullOrEmpty(_store.ActiveSealCeremonyTitle))
                    {
                        _isCommandPaletteOpen = false;
                        _store.SetOverdueTriageOpen(false);
                        _store.SetIncenseCurtainOpen(false);
                        _store.DismissSealCeremony();
                        RebuildCardSurface(includeDropShadow: !_headlessMode);
                    }
                    else
                    {
                        HideStickerToTray();
                    }
                }
            }
            else if (e.Key == Key.Escape && (_isCommandPaletteOpen || _store.IsOverdueTriageOpen || _store.IsIncenseCurtainOpen || !string.IsNullOrEmpty(_store.ActiveSealCeremonyTitle)))
            {
                e.Handled = true;
                if (!string.IsNullOrEmpty(_store.ActiveSealCeremonyTitle))
                    _store.DismissSealCeremony();
                else if (_isCommandPaletteOpen)
                    _isCommandPaletteOpen = false;
                else if (_store.IsOverdueTriageOpen)
                    _store.SetOverdueTriageOpen(false);
                else if (_store.IsIncenseCurtainOpen)
                    _store.SetIncenseCurtainOpen(false);
                RebuildCardSurface(includeDropShadow: !_headlessMode);
            }
        }

        private void OnWindowPreviewMouseLeftButtonDown(object sender, MouseButtonEventArgs e)
        {
            _pendingWindowDragStart = null;
            if (e.ChangedButton != MouseButton.Left || e.ButtonState != MouseButtonState.Pressed || e.ClickCount > 1)
                return;

            if (OrchardTheme.IsInteractiveElement(e.OriginalSource as DependencyObject))
                return;

            Point ptInCard = e.GetPosition(CardMountContainer);
            double cardW = Math.Max(26, CardMountContainer.ActualWidth);
            double cardH = Math.Max(38, CardMountContainer.ActualHeight);

            bool allowDragZone;
            if (_store.DesktopStage == WorkspaceCoordinator.CardStage.EdgeRibbon ||
                _store.DesktopStage == WorkspaceCoordinator.CardStage.FocusPill)
            {
                allowDragZone = true;
            }
            else if (_isCommandPaletteOpen || _store.IsOverdueTriageOpen || _store.IsIncenseCurtainOpen || !string.IsNullOrEmpty(_store.ActiveSealCeremonyTitle))
            {
                // 浮层开启时仅允许外沿 12px 留白拖拽，避免拦截浮层内部手势
                allowDragZone = ptInCard.X <= 12 || ptInCard.X >= cardW - 12 || ptInCard.Y <= 10 || ptInCard.Y >= cardH - 10;
            }
            else
            {
                // 仅顶栏留白（Y <= 50）与卡片四周外沿留白支持拖拽移动，内部竹签/日历/四象限/拉链/橡皮擦手势 100% 零劫持
                allowDragZone = ptInCard.Y <= 50 || ptInCard.X <= 12 || ptInCard.X >= cardW - 12 || ptInCard.Y >= cardH - 10;
            }

            if (allowDragZone)
            {
                _pendingWindowDragStart = e.GetPosition(this);
            }
        }

        private void OnWindowPreviewMouseMove(object sender, MouseEventArgs e)
        {
            if (!_pendingWindowDragStart.HasValue) return;
            if (e.LeftButton != MouseButtonState.Pressed)
            {
                _pendingWindowDragStart = null;
                return;
            }

            Point cur = e.GetPosition(this);
            Vector delta = cur - _pendingWindowDragStart.Value;
            if (delta.Length < 4.0)
                return;

            _pendingWindowDragStart = null;
            try
            {
                DragMove();
                if (_store.DesktopStage != WorkspaceCoordinator.CardStage.EdgeRibbon)
                {
                    EvaluateMagneticSnapAfterDrag(GetCurrentMonitorWorkArea());
                }
                else if (!double.IsNaN(Left) && !double.IsNaN(Top))
                {
                    _store.SaveWindowPosition(Left, Top);
                }
                if (_store.PinMode == WorkspaceCoordinator.WindowPinMode.DesktopWallpaper)
                {
                    _trayController?.SendToDesktopBottom();
                }
            }
            catch { }
        }

        private void OnWindowPreviewMouseLeftButtonUp(object sender, MouseButtonEventArgs e)
        {
            _pendingWindowDragStart = null;
        }

        // =====================================================================
        // 卡片主界面渲染树构建（桌面运行态与 2x Retina 离屏快照 100% 同源复用）
        // =====================================================================

        public void RebuildCardSurface(bool includeDropShadow = true)
        {
            CardMountContainer.Children.Clear();
            CardMountContainer.Children.Add(BuildCardRootVisual(includeDropShadow));
        }

        public static double GaussianDockFruitSize(double? hoverY, double slotCenterY)
        {
            if (!hoverY.HasValue) return 14.0;
            double d = hoverY.Value - slotCenterY;
            double weight = Math.Exp(-(d * d) / 420.0);
            return 14.0 + 12.0 * weight;
        }

        public FrameworkElement BuildCardRootVisual(bool includeDropShadow)
        {
            _activeZipperVisual = null;
            _activeCurtainVisual = null;
            _activePillVisual = null;

            var palette = OrchardPalette.Resolve(_store.CurrentTheme);
            if (_store.DesktopStage == WorkspaceCoordinator.CardStage.EdgeRibbon)
                return BuildEdgeBreathingRibbon(palette, includeDropShadow);
            if (_store.DesktopStage == WorkspaceCoordinator.CardStage.FocusPill)
            {
                var pill = VisualSpectaclesBuilder.CreateFocusIncensePill(
                    _store.FocusRemainingSeconds,
                    _store.IsFocusLocked ? _store.ActiveFocusSessionMinutes : _store.FocusDurationMinutes,
                    _store.FocusBoundTaskTitle,
                    palette,
                    _store.CurrentTheme,
                    _store.PaperOpacity,
                    includeDropShadow,
                    onExpandBack: () =>
                    {
                        _store.ExitFocusPill();
                        SwitchStage(_store.DesktopStage);
                    },
                    onStopFocus: () =>
                    {
                        _store.ToggleFocusZipper(false);
                        SwitchStage(_store.DesktopStage);
                    },
                    onHideToTray: HideStickerToTray);
                _activePillVisual = pill as IFocusTickUpdatable;
                return pill;
            }

            return BuildMainFolioCard(palette, includeDropShadow);
        }

        private FrameworkElement BuildEdgeBreathingRibbon(OrchardPalette palette, bool includeDropShadow)
        {
            int pendingCount = _store.TodayTasks.Count(t => t.Status == TaskStatus.Pending);

            var col = new StackPanel
            {
                Orientation = Orientation.Vertical,
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center
            };

            col.Children.Add(new Ellipse
            {
                Width = 6,
                Height = 6,
                Fill = _store.IsFocusLocked ? OrchardTheme.HexBrush("#CFDC5A") : OrchardTheme.Brush(palette.Brand),
                HorizontalAlignment = HorizontalAlignment.Center,
                Margin = new Thickness(0, 0, 0, 6)
            });

            var fruitScales = new List<ScaleTransform>();
            var slotButtons = new List<FrameworkElement>();
            for (int idx = 0; idx < FruitKindExtensions.All.Length; idx++)
            {
                var fk = FruitKindExtensions.All[idx];
                var scale = new ScaleTransform(1.0, 1.0);
                fruitScales.Add(scale);

                var em = FruitVectorRenderer.CreateFruitEmblem(fk, 14, FruitVisualMode.Flat, palette, solo: true, tiny: true);
                em.RenderTransformOrigin = new Point(0.5, 0.5);
                em.RenderTransform = scale;

                var slotBtn = OrchardTheme.CreateBareButton(
                    new Border
                    {
                        Width = 24,
                        Height = 23,
                        Background = Brushes.Transparent,
                        Child = em
                    },
                    $"直达「{fk.Label()}」专属微工坊",
                    onClick: () =>
                    {
                        _store.EnterFruitAtelier(fk, expandStage: false);
                        SwitchStage(WorkspaceCoordinator.CardStage.Expanded);
                    });
                slotButtons.Add(slotBtn);
                col.Children.Add(slotBtn);
            }

            col.Children.Add(new Border
            {
                Width = 2,
                Height = 20,
                CornerRadius = new CornerRadius(1),
                Background = OrchardTheme.Brush(palette.StickCore),
                HorizontalAlignment = HorizontalAlignment.Center,
                Margin = new Thickness(0, 2, 0, 5)
            });

            col.Children.Add(new TextBlock
            {
                Text = pendingCount.ToString(CultureInfo.InvariantCulture),
                FontFamily = OrchardTheme.MonoFont,
                FontSize = 10.5,
                FontWeight = FontWeights.Bold,
                Foreground = OrchardTheme.Brush(palette.Ink),
                HorizontalAlignment = HorizontalAlignment.Center
            });

            var card = OrchardTheme.CreateXuanGlassCard(
                palette,
                _store.CurrentTheme,
                _store.PaperOpacity,
                13,
                col,
                trackHoverRim: false,
                includeDropShadow: includeDropShadow,
                visualIntensity: WorkspaceCoordinator.AmbientVisualIntensity.Subtle);
            card.Width = RibbonCardWidth;
            card.Height = RibbonCardHeight;
            card.ToolTip = "果签贴边呼吸签 · 滑过波浪放大果子，单击展开";

            if (!_headlessMode)
            {
                var ribbonCtx = new ContextMenu();
                var toCompactMi = new MenuItem { Header = "展开紧凑日签贴纸" };
                toCompactMi.Click += (_, _) => SwitchStage(WorkspaceCoordinator.CardStage.Compact);
                ribbonCtx.Items.Add(toCompactMi);

                var toExpandedMi = new MenuItem { Header = "展卷完整节气月历" };
                toExpandedMi.Click += (_, _) => SwitchStage(WorkspaceCoordinator.CardStage.Expanded);
                ribbonCtx.Items.Add(toExpandedMi);

                ribbonCtx.Items.Add(new Separator());
                var hideRibbonMi = new MenuItem { Header = "隐藏至系统托盘" };
                hideRibbonMi.Click += (_, _) => HideStickerToTray();
                ribbonCtx.Items.Add(hideRibbonMi);
                card.ContextMenu = ribbonCtx;

                card.MouseMove += (_, e) =>
                {
                    if (OrchardTheme.ReduceMotion) return;
                    double hy = e.GetPosition(card).Y;
                    for (int idx = 0; idx < fruitScales.Count; idx++)
                    {
                        double centerY = idx < slotButtons.Count && slotButtons[idx].IsLoaded
                            ? slotButtons[idx].TranslatePoint(new Point(0, slotButtons[idx].ActualHeight * 0.5), card).Y
                            : (52.0 + idx * 23.0);
                        double mag = GaussianDockFruitSize(hy, centerY) / 14.0;
                        fruitScales[idx].ScaleX = mag;
                        fruitScales[idx].ScaleY = mag;
                    }
                };
                card.MouseLeave += (_, _) =>
                {
                    foreach (var s in fruitScales)
                    {
                        s.ScaleX = 1.0;
                        s.ScaleY = 1.0;
                    }
                };
                card.MouseLeftButtonUp += (_, e) =>
                {
                    if (!e.Handled)
                        SwitchStage(WorkspaceCoordinator.CardStage.Compact);
                };
            }
            return card;
        }

        private FrameworkElement BuildMainFolioCard(OrchardPalette palette, bool includeDropShadow)
        {
            bool isExpanded = _store.DesktopStage == WorkspaceCoordinator.CardStage.Expanded;
            var displayedItems = _store.FilteredTasksForDisplay;
            int visibleDoneCount = displayedItems.Count(t => t.Status == TaskStatus.Done);
            double gap = isExpanded ? 7.5 : 7.0;

            _dragSession.ResetTargets();
            var overlayRoot = new Grid { Tag = _store };
            var ghostDragCanvas = new Canvas { IsHitTestVisible = false };
            _dragSession.AttachOverlayCanvas(ghostDragCanvas);

            var bodyGrid = new Grid { Margin = new Thickness(12, 10, 12, 10) };
            for (int r = 0; r < 8; r++)
            {
                bodyGrid.RowDefinitions.Add(new RowDefinition
                {
                    Height = r == 5 ? new GridLength(1, GridUnitType.Star) : GridLength.Auto
                });
            }

            // Row 0: 顶栏（手撕台历日牌 + 单机/联机灵动豆 + 桌面图钉/贴边/展卷/设置钮）
            var header = BuildHeaderToolbar(isExpanded, palette);
            header.Margin = new Thickness(0, 0, 0, gap);
            Grid.SetRow(header, 0);
            bodyGrid.Children.Add(header);

            // Row 1: 今日立体竹签进度串 + 到点内联提醒条 + 「吉日倒数签」置顶折角签牌带
            var topStatusCol = new StackPanel { Orientation = Orientation.Vertical };
            var skewer = FruitVectorRenderer.CreateProgressSkewer(
                _store.TodayTasks,
                _store.ArrivingKeys,
                palette,
                maxVisible: isExpanded ? 9 : 7,
                orbSize: isExpanded ? 23 : 21,
                onSelectTask: FocusAndHighlightTask,
                onTapSummaryCounter: OpenDaySummaryPosterDialog,
                cardRootForCoord: overlayRoot,
                onReportNextTailSlotNorm: (nx, ny) => _store.UpdateNextSkewerTailSlotNorm(nx, ny),
                onOpenFruitAtelier: fk =>
                {
                    _store.EnterFruitAtelier(fk, expandStage: false);
                    if (!isExpanded)
                        SwitchStage(WorkspaceCoordinator.CardStage.Expanded);
                });
            topStatusCol.Children.Add(skewer);

            if (_store.ActiveReminderAlerts.Count > 0)
            {
                var dueAlert = _store.ActiveReminderAlerts[0];
                var alertStrip = SmartFolioModulesBuilder.CreateReminderInlineStrip(
                    dueAlert,
                    palette,
                    onComplete: () => _store.CompleteFromReminder(dueAlert),
                    onSnooze10Min: () => _store.SnoozeReminder(dueAlert, 10),
                    onDismiss: () => _store.DismissReminderAlert(dueAlert.RealTaskId));
                alertStrip.Margin = new Thickness(0, 5, 0, 0);
                topStatusCol.Children.Add(alertStrip);
            }

            if (_store.PinnedCountdowns.Count > 0)
            {
                var cdRibbon = SmartFolioModulesBuilder.CreateCountdownPinnedRibbon(
                    _store.PinnedCountdowns,
                    _store.TodayYmd,
                    palette,
                    OpenCountdownCabinetDialog);
                cdRibbon.Margin = new Thickness(0, 5, 0, 0);
                topStatusCol.Children.Add(cdRibbon);
            }

            topStatusCol.Margin = new Thickness(0, 0, 0, gap);
            Grid.SetRow(topStatusCol, 1);
            bodyGrid.Children.Add(topStatusCol);

            // Row 2: 黄铜细齿拉链番茄专注舱（静息默认折入智能工具带「专注」胶囊以释放展卷纵向空间；封签中或显式展开时展示）
            if (_store.IsFocusLocked || (isExpanded && _store.IsFocusZipperExpanded))
            {
                var zipper = TactileControlsBuilder.CreateZipperFocusCapsule(
                    _store.IsFocusLocked,
                    _store.FocusRemainingSeconds,
                    _store.IsFocusLocked ? _store.ActiveFocusSessionMinutes : _store.FocusDurationMinutes,
                    palette,
                    locked => _store.ToggleFocusZipper(locked),
                    onOpenIncenseCurtain: () => _store.SetIncenseCurtainOpen(true),
                    onShrinkToPill: () =>
                    {
                        _store.EnterFocusPill();
                        SwitchStage(WorkspaceCoordinator.CardStage.FocusPill);
                    },
                    onCollapseIdleBar: !_store.IsFocusLocked ? () => _store.SetFocusZipperExpanded(false) : null);
                _activeZipperVisual = zipper as IFocusTickUpdatable;
                zipper.Margin = new Thickness(0, 0, 0, gap);
                Grid.SetRow(zipper, 2);
                bodyGrid.Children.Add(zipper);
            }

            // Row 3: 日历 / 十二时辰光轴切换区
            bool playFlip = _playMonthDominoFlipOnce;
            _playMonthDominoFlipOnce = false;

            FrameworkElement calendarSection;
            if (_store.ActiveCalendarMode == WorkspaceCoordinator.CalendarDisplayMode.DaylightTimeline)
            {
                calendarSection = VisualSpectaclesBuilder.CreateDaylightTimeline(
                    _store.SelectedDayYmd,
                    _store.SelectedDayYmd == _store.TodayYmd,
                    _store.SelectedDayTasks,
                    _store.ActiveTimeZone,
                    palette,
                    _dragSession,
                    onSwitchToCalendar: () => _store.SetCalendarDisplayMode(WorkspaceCoordinator.CalendarDisplayMode.WeekOrMonth),
                    onSelectTask: FocusAndHighlightTask,
                    isExpanded: isExpanded,
                    icsEvents: _store.SelectedDayIcsEvents,
                    onOpenSmartPlan: OpenDailySmartPlanDialog,
                    onResizeTaskDuration: (t, mins) => _store.ResizeTaskDuration(t, mins));
            }
            else if (isExpanded && !_store.IsExpandedCalendarCollapsed)
            {
                calendarSection = CalendarAndCaptureBuilder.CreateMonthCalendarFolio(
                    _store.ViewingYear,
                    _store.ViewingMonth,
                    _store.MonthGridDays,
                    _store.SelectedDayYmd,
                    _store.TodayYmd,
                    _store.MonthSummaries,
                    palette,
                    ymd => _store.SelectDay(ymd),
                    delta =>
                    {
                        _playMonthDominoFlipOnce = true;
                        _store.ShiftMonth(delta);
                    },
                    () => _store.JumpToToday(),
                    () => SwitchStage(WorkspaceCoordinator.CardStage.Compact),
                    dragSession: _dragSession,
                    onSwitchToTimeline: () => _store.SetCalendarDisplayMode(WorkspaceCoordinator.CalendarDisplayMode.DaylightTimeline),
                    playDominoFlip: playFlip,
                    icsEventsByDay: _store.MonthIcsEventsByDay,
                    onFoldMonthToWeek: () => _store.SetExpandedCalendarCollapsed(true));
            }
            else
            {
                calendarSection = CalendarAndCaptureBuilder.CreateMiniWeekRibbon(
                    _store.CurrentWeekDays,
                    _store.SelectedDayYmd,
                    _store.TodayYmd,
                    _store.ActiveTimeZone,
                    _store.MonthSummaries,
                    palette,
                    ymd => _store.SelectDay(ymd),
                    onExpandMonth: isExpanded
                        ? () => _store.SetExpandedCalendarCollapsed(false)
                        : () => SwitchStage(WorkspaceCoordinator.CardStage.Expanded),
                    dragSession: _dragSession,
                    onSwitchToTimeline: () => _store.SetCalendarDisplayMode(WorkspaceCoordinator.CalendarDisplayMode.DaylightTimeline),
                    isFoldedMonthBanner: isExpanded);
            }
            calendarSection.Margin = new Thickness(0, 0, 0, gap);
            Grid.SetRow(calendarSection, 3);
            bodyGrid.Children.Add(calendarSection);

            // Row 4: 展卷态专属磨砂果袋「悬停扇形 3D 鎏金探卡」分类栏 + 四象限/吉日/朝夕理签工具带
            if (isExpanded)
            {
                var filterStack = new StackPanel { Orientation = Orientation.Vertical };
                var pockets = TactileControlsBuilder.CreateFrostedBasketPocketBar(
                    _store.SelectedDayPendingByFruit,
                    _store.SelectedDayTotalPendingCount,
                    _store.ActiveFilter,
                    palette,
                    fk => _store.PreviewTasks(fk, 3),
                    filter => _store.SetBasketFilter(filter),
                    cardRootForCoord: overlayRoot,
                    onSelectFilterWithOrigin: (filter, nx, ny) =>
                    {
                        _store.SetBasketFilter(filter);
                        string hex = filter.Fruit?.DefaultColorHex() ?? "#C23A2E";
                        _store.TriggerInkBloom(nx, ny, hex);
                    },
                    dragSession: _dragSession);
                filterStack.Children.Add(pockets);

                var smartToolbar = SmartFolioModulesBuilder.CreateExpandedSmartToolbarRow(
                    _store.ActiveTaskListMode,
                    _store.Countdowns.Count,
                    palette,
                    nextMode =>
                    {
                        _store.SetTaskListDisplayMode(nextMode);
                        if (nextMode == WorkspaceCoordinator.TaskListDisplayMode.Stream && _store.ActiveFilter.Fruit.HasValue)
                            _store.SetFruitAtelierActive(false);
                    },
                    onOpenCountdowns: OpenCountdownCabinetDialog,
                    onOpenDailyPlan: OpenDailySmartPlanDialog,
                    onOpenEveningReview: OpenEveningReviewDialog,
                    showDailyPlanButton: _store.ActiveCalendarMode != WorkspaceCoordinator.CalendarDisplayMode.DaylightTimeline,
                    showFocusTrigger: !_store.IsFocusLocked && !_store.IsFocusZipperExpanded,
                    onExpandFocusZipper: () => _store.SetFocusZipperExpanded(true),
                    currentTheme: _store.CurrentTheme,
                    onCycleTheme: () => _store.CycleThemeWithCurtain(0.93, 0.44),
                    dragSession: _dragSession,
                    activeBasketFruit: _store.ActiveFilter.Fruit,
                    isFruitAtelierActive: _store.IsFruitAtelierActive,
                    onSelectFruitAtelier: () => _store.SetFruitAtelierActive(true));
                smartToolbar.Margin = new Thickness(0, 5.5, 0, 0);
                filterStack.Children.Add(smartToolbar);

                filterStack.Margin = new Thickness(0, 0, 0, gap);
                Grid.SetRow(filterStack, 4);
                bodyGrid.Children.Add(filterStack);
            }

            // Row 5 (*): 四果待办任务串滚动区 ↔ 四果专属微工坊舞台 ↔ 科学四象限（重要 × 紧急）2×2 宣纸宫格
            FrameworkElement taskArea;
            if (isExpanded && _store.ActiveTaskListMode == WorkspaceCoordinator.TaskListDisplayMode.QuadrantMatrix)
            {
                taskArea = SmartFolioModulesBuilder.CreateEisenhowerMatrixView(
                    displayedItems,
                    _store.SubtasksByParent,
                    _store.TodayYmd,
                    _store.ActiveTimeZone,
                    palette,
                    _dragSession,
                    overlayRoot,
                    _store,
                    onToggleComplete: (t, nx, ny) => _store.ToggleComplete(t, nx, ny),
                    onMoveToQuadrant: (t, q) => _store.MoveTaskToQuadrant(t, q),
                    onPinAsCountdown: t => _store.PinTaskAsCountdown(t),
                    onFocusTask: t =>
                    {
                        _store.ToggleFocusZipper(locked: true, taskTitle: t.Title, taskId: t.RealTaskId);
                        _store.SetIncenseCurtainOpen(true);
                    },
                    onOpenEditor: t => OpenTaskEditorDialog(t),
                    onReschedule: (t, offset) => _store.RescheduleTask(t, offset),
                    onEraseDelete: t => _store.DeleteTaskWithEraser(t));
            }
            else if (isExpanded &&
                     _store.ActiveTaskListMode == WorkspaceCoordinator.TaskListDisplayMode.Stream &&
                     _store.ActiveFilter.Fruit is FruitKind activeAtelierFruit &&
                     _store.IsFruitAtelierActive)
            {
                taskArea = FourFruitAteliersBuilder.CreateFourFruitAtelierView(
                    activeAtelierFruit,
                    _store,
                    palette,
                    FocusAndHighlightTask,
                    onOpenEditor: OpenTaskEditorDialog);
            }
            else
            {
                taskArea = BuildTaskListArea(displayedItems, palette, overlayRoot);
            }
            taskArea.Margin = new Thickness(0, 0, 0, gap);
            Grid.SetRow(taskArea, 5);
            bodyGrid.Children.Add(taskArea);

            // Row 6: 展卷态底部朱砂软胶橡皮擦一键无损收纳滑轨（保留统计与月历 ✓N）
            if (isExpanded && visibleDoneCount > 0)
            {
                var eraser = TactileControlsBuilder.CreateEraserDeletePill(
                    $"滑动橡皮擦 · 收纳本页 {visibleDoneCount} 项已完成",
                    "已收纳折叠",
                    palette,
                    26,
                    () => _store.SweepCompletedTodayWithEraser());
                eraser.Margin = new Thickness(0, 0, 0, gap);
                Grid.SetRow(eraser, 6);
                bodyGrid.Children.Add(eraser);
            }

            // Row 7: 底部水彩荧光笔实时分词一句话速记框（含灵犀拟签与 Ctrl+K 寻签令入口）
            var captureBar = CalendarAndCaptureBuilder.CreateQuickCaptureBar(
                _store.Lists,
                _store.Tags,
                _store.ActiveTimeZone,
                palette,
                raw =>
                {
                    _store.QuickAdd(raw);
                    _store.TriggerInkBloom(0.45, 0.92, "#C23A2E");
                },
                onOpenPalette: () =>
                {
                    _isCommandPaletteOpen = true;
                    RebuildCardSurface(includeDropShadow: !_headlessMode);
                },
                onOpenAiComposer: seed => OpenAiDraftComposerDialog(seed));
            Grid.SetRow(captureBar, 7);
            bodyGrid.Children.Add(captureBar);

            // 5 层动态视觉合成：水墨洇染层 + 交互舞台 + 钟摆浮卡 + 宋式焚香幕 + 3D 清酸台 + 寻签令 + 昼夜圆幕
            if (_store.InkBlooms.Count > 0)
            {
                overlayRoot.Children.Add(new InkBloomCanvasControl(_store.InkBlooms));
            }

            overlayRoot.Children.Add(bodyGrid);
            overlayRoot.Children.Add(ghostDragCanvas);

            if (_store.ActiveFlight != null)
            {
                overlayRoot.Children.Add(FruitVectorRenderer.CreateFlyingFruitOverlay(
                    _store.ActiveFlight,
                    palette,
                    key => _store.SettleArrivingKey(key)));
            }

            if (_store.CelebrationSealVisible)
            {
                overlayRoot.Children.Add(FruitVectorRenderer.CreateTodayClearedSeal(palette));
            }

            if (!string.IsNullOrEmpty(_store.ActiveSealCeremonyTitle))
            {
                overlayRoot.Children.Add(FourFruitAteliersBuilder.CreateTanghuluSealCeremonyOverlay(
                    _store.ActiveSealCeremonyTitle!,
                    palette,
                    () => _store.DismissSealCeremony()));
            }

            if (_store.IsFocusLocked && _store.IsIncenseCurtainOpen)
            {
                var curtain = VisualSpectaclesBuilder.CreateIncenseZenCurtain(
                    _store.FocusRemainingSeconds,
                    _store.IsFocusLocked ? _store.ActiveFocusSessionMinutes : _store.FocusDurationMinutes,
                    _store.FocusBoundTaskTitle,
                    palette,
                    onCollapseCurtain: () => _store.SetIncenseCurtainOpen(false),
                    onShrinkToPill: () =>
                    {
                        _store.SetIncenseCurtainOpen(false);
                        _store.EnterFocusPill();
                        SwitchStage(WorkspaceCoordinator.CardStage.FocusPill);
                    },
                    onUnlockStop: () => _store.ToggleFocusZipper(false),
                    animateLoop: !_headlessMode);
                _activeCurtainVisual = curtain as IFocusTickUpdatable;
                overlayRoot.Children.Add(curtain);
            }

            if (_store.IsOverdueTriageOpen && _store.OverdueTriageQueue.Count > 0)
            {
                overlayRoot.Children.Add(VisualSpectaclesBuilder.CreateOverdueTriageDeck(
                    _store.OverdueTriageQueue,
                    _store.TodayYmd,
                    _store.ActiveTimeZone,
                    palette,
                    onDecide: (task, decision) =>
                    {
                        _store.ApplyTriageDecision(task, decision);
                        _store.TriggerInkBloom(0.5, 0.52, FruitKind.Lemon.DefaultColorHex());
                    },
                    onClose: () => _store.SetOverdueTriageOpen(false),
                    isCompactStage: !isExpanded));
            }

            if (_isCommandPaletteOpen)
            {
                var paletteBackdrop = new Grid
                {
                    Background = OrchardTheme.Brush(Colors.Black, palette.IsDark ? 0.46 : 0.18)
                };
                var cmdCard = VisualSpectaclesBuilder.CreateCommandPaletteControl(
                    _store,
                    palette,
                    onOpenSealCabinet: OpenSealCabinetDialog,
                    onOpenDayPoster: OpenDaySummaryPosterDialog,
                    onSelectTask: FocusAndHighlightTask,
                    onClose: () =>
                    {
                        _isCommandPaletteOpen = false;
                        RebuildCardSurface(includeDropShadow: !_headlessMode);
                    },
                    onOpenAiComposer: () => OpenAiDraftComposerDialog(""),
                    onOpenCountdowns: OpenCountdownCabinetDialog,
                    onOpenDailyPlan: OpenDailySmartPlanDialog,
                    onOpenEveningReview: OpenEveningReviewDialog,
                    onEnsureExpandedStage: () =>
                    {
                        if (_store.DesktopStage != WorkspaceCoordinator.CardStage.Expanded)
                            SwitchStage(WorkspaceCoordinator.CardStage.Expanded);
                    },
                    onToggleDesktopVisibility: HideStickerToTray);
                cmdCard.VerticalAlignment = VerticalAlignment.Top;
                cmdCard.Margin = new Thickness(10, 24, 10, 10);
                paletteBackdrop.Children.Add(cmdCard);
                overlayRoot.Children.Add(paletteBackdrop);
            }

            if (_store.UndoStack.Count > 0)
            {
                overlayRoot.Children.Add(CalendarAndCaptureBuilder.CreateStackedUndoToast(
                    _store.UndoStack,
                    palette,
                    ticket => _store.PerformUndo(ticket),
                    id => _store.DismissUndo(id)));
            }

            if (_store.ActiveThemeReveal != null)
            {
                overlayRoot.Children.Add(new CircularThemeRevealControl(_store.ActiveThemeReveal, palette));
            }

            return OrchardTheme.CreateXuanGlassCard(
                palette,
                _store.CurrentTheme,
                _store.PaperOpacity,
                OrchardRadius.L,
                overlayRoot,
                trackHoverRim: !_headlessMode,
                includeDropShadow: includeDropShadow,
                visualIntensity: _store.VisualIntensity,
                particleKind: _store.CurrentAtmosphericParticle,
                timeZone: _store.ActiveTimeZone,
                animateAtmosphere: !_headlessMode);
        }

        private void FocusAndHighlightTask(TaskItem tapped)
        {
            if (TimeZoneHelper.Ymd(tapped.EffectiveIso, _store.ActiveTimeZone) is string ymd && _store.SelectedDayYmd != ymd)
                _store.SelectDay(ymd);
            else if (_store.SelectedDayYmd != _store.TodayYmd)
                _store.JumpToToday();

            if (!_store.ActiveFilter.IsAll)
                _store.SetBasketFilter(WorkspaceCoordinator.BasketFilter.All);
            if (tapped.Status == TaskStatus.Done &&
                !_store.IsShowingFoldedCompleted &&
                _store.FoldedCompletedCountForSelectedDay > 0)
            {
                _store.ToggleShowFoldedCompleted();
            }
            _highlightedTaskId = tapped.Id;
            RebuildCardSurface(includeDropShadow: !_headlessMode);
            _ = ClearHighlightLaterAsync(tapped.Id);
        }

        private FrameworkElement BuildHeaderToolbar(bool isExpanded, OrchardPalette palette)
        {
            var bar = new Grid();
            bar.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            bar.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var dayBadge = TactileControlsBuilder.CreateTearOffDayBadge(
                _store.SelectedDayYmd,
                _store.SelectedDayYmd == _store.TodayYmd,
                _store.Almanac,
                palette,
                () => _store.JumpToToday(),
                unlockedSealCount: _store.UnlockedSealCount,
                onTapSolarTerm: OpenSealCabinetDialog,
                showPhenology: isExpanded);
            Grid.SetColumn(dayBadge, 0);
            bar.Children.Add(dayBadge);

            var tools = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                VerticalAlignment = VerticalAlignment.Center
            };

            // 存在非循环积压逾期任务时浮现「清酸·N」柠檬徽标（点击掀开 3D 扑克叠卡清酸台）
            if (_store.OverdueTriageQueue.Count > 0)
            {
                var lemonRow = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
                var lemIcon = FruitVectorRenderer.CreateFruitEmblem(FruitKind.Lemon, 12, FruitVisualMode.Flat, palette, solo: true, tiny: true);
                lemIcon.Margin = new Thickness(0, 0, 3, 0);
                lemonRow.Children.Add(lemIcon);
                lemonRow.Children.Add(new TextBlock
                {
                    Text = $"清酸·{_store.OverdueTriageQueue.Count}",
                    FontFamily = OrchardTheme.MonoFont,
                    FontSize = 9.5,
                    FontWeight = FontWeights.Bold,
                    Foreground = OrchardTheme.Brush(palette.FruitCat(FruitKind.Lemon)),
                    VerticalAlignment = VerticalAlignment.Center
                });
                var triagePill = new Border
                {
                    Height = isExpanded ? 22 : 21,
                    CornerRadius = new CornerRadius(11),
                    Background = OrchardTheme.Brush(palette.FruitTone(FruitKind.Lemon)),
                    BorderBrush = OrchardTheme.Brush(palette.FruitCat(FruitKind.Lemon), 0.55),
                    BorderThickness = new Thickness(0.9),
                    Padding = new Thickness(isExpanded ? 6 : 4.8, 0, isExpanded ? 6 : 4.8, 0),
                    Margin = new Thickness(0, 0, isExpanded ? 4 : 2.5, 0),
                    Child = lemonRow
                };
                tools.Children.Add(OrchardTheme.CreateBareButton(
                    triagePill,
                    $"掀开 3D 景深扑克「清酸台」，极速分拣 {_store.OverdueTriageQueue.Count} 颗逾期柠檬",
                    onClick: () => _store.SetOverdueTriageOpen(!_store.IsOverdueTriageOpen)));
            }

            // 单机 / 联机同步状态与设置合一胶囊（合并原重复齿轮方钮，释放顶栏呼吸空间并扩大方钮触控热区）
            Color dotCol = (!string.IsNullOrEmpty(_store.SyncErrorBanner) || _store.FailedOutboxCount > 0)
                ? palette.FruitFill(FruitKind.Lemon)
                : (_store.StorageMode == StorageMode.Online ? OrchardTheme.Hex("#36B37E") : palette.StickCore);

            var modeInner = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            modeInner.Children.Add(new Ellipse
            {
                Width = 5.5,
                Height = 5.5,
                Fill = OrchardTheme.Brush(dotCol),
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(0, 0, isExpanded ? 3.8 : 3.0, 0)
            });
            modeInner.Children.Add(new TextBlock
            {
                Text = _store.StorageMode == StorageMode.Online ? (_store.IsSyncing ? "同步…" : "联机") : "单机",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = isExpanded ? 10 : 9.6,
                FontWeight = FontWeights.SemiBold,
                Foreground = OrchardTheme.Brush(palette.InkSoft),
                VerticalAlignment = VerticalAlignment.Center
            });
            if (_store.FailedOutboxCount > 0)
            {
                modeInner.Children.Add(new TextBlock
                {
                    Text = $"!{_store.FailedOutboxCount}",
                    FontFamily = OrchardTheme.MonoFont,
                    FontSize = 9,
                    FontWeight = FontWeights.Bold,
                    Foreground = OrchardTheme.Brush(palette.Brand),
                    Margin = new Thickness(2.5, 0, 0, 0),
                    VerticalAlignment = VerticalAlignment.Center
                });
            }
            else if (_store.PendingOutboxCount > 0)
            {
                modeInner.Children.Add(new TextBlock
                {
                    Text = $"↑{_store.PendingOutboxCount}",
                    FontFamily = OrchardTheme.MonoFont,
                    FontSize = 9,
                    FontWeight = FontWeights.Bold,
                    Foreground = OrchardTheme.Brush(palette.Brand),
                    Margin = new Thickness(2.5, 0, 0, 0),
                    VerticalAlignment = VerticalAlignment.Center
                });
            }
            var gearIc = OrchardTheme.CreateVectorIcon(VectorIconKind.Gear, 9.2, palette.InkFaint, 1.5);
            gearIc.Margin = new Thickness(3.2, 0, 0, 0);
            modeInner.Children.Add(gearIc);

            var modePill = new Border
            {
                Height = isExpanded ? 23.5 : 22.0,
                CornerRadius = new CornerRadius(11.5),
                Background = OrchardTheme.Brush(palette.Card, 0.86),
                BorderBrush = OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(isExpanded ? 6.5 : 5.5, 0, isExpanded ? 6.5 : 5.5, 0),
                Margin = new Thickness(0, 0, isExpanded ? 4 : 3.0, 0),
                Child = modeInner
            };
            modePill.MouseEnter += (_, _) => modePill.BorderBrush = OrchardTheme.Brush(palette.LineStrong);
            modePill.MouseLeave += (_, _) => modePill.BorderBrush = OrchardTheme.Brush(palette.Line);
            string modeTip = _store.SyncErrorBanner
                ?? (_store.StorageMode == StorageMode.Online
                    ? $"{_store.LastSyncText}（点击打开存储与外观设置 Ctrl+,）"
                    : "单机本地存储 · 点击打开存储、AI与外观设置（Ctrl+,）");
            tools.Children.Add(OrchardTheme.CreateBareButton(modePill, modeTip, onClick: OpenSettingsDialog));

            // 置顶图钉钮
            bool isTop = _store.PinMode == WorkspaceCoordinator.WindowPinMode.FloatingTop;
            tools.Children.Add(CreateToolbarSquareButton(
                isTop ? VectorIconKind.PinFilled : VectorIconKind.PinSlashed,
                isTop ? palette.Brand : palette.InkSoft,
                isTop ? "当前：全局悬浮置顶（点击切为钉在桌面壁纸层不挡窗口）" : "当前：钉在桌面壁纸层（点击切为全局悬浮置顶）",
                palette,
                () => _store.SetPinMode(isTop
                    ? WorkspaceCoordinator.WindowPinMode.DesktopWallpaper
                    : WorkspaceCoordinator.WindowPinMode.FloatingTop),
                compact: !isExpanded));

            // 磁吸贴边收合钮
            tools.Children.Add(CreateToolbarSquareButton(
                VectorIconKind.DockSidebar,
                palette.InkSoft,
                "磁吸贴边收合为 26pt 竹签呼吸条",
                palette,
                DockToNearestEdgeRibbon,
                compact: !isExpanded));

            // 隐藏桌面贴纸至系统托盘钮（保留原驻留层级，与 macOS 按钮顺序一致）
            tools.Children.Add(CreateToolbarSquareButton(
                VectorIconKind.EyeSlash,
                palette.InkSoft,
                "隐藏桌面贴纸至系统托盘（Ctrl+H / Ctrl+Alt+G 随时唤回）",
                palette,
                HideStickerToTray,
                compact: !isExpanded));

            // 展卷 / 折回月历钮
            tools.Children.Add(CreateToolbarSquareButton(
                isExpanded ? VectorIconKind.CollapseDiagonal : VectorIconKind.ExpandDiagonal,
                palette.InkSoft,
                isExpanded ? "折回紧凑日签贴纸（Ctrl+E）" : "展卷完整节气月历与四果果袋（Ctrl+E）",
                palette,
                ToggleCompactExpandedStage,
                isLast: true,
                compact: !isExpanded));

            Grid.SetColumn(tools, 1);
            bar.Children.Add(tools);
            return bar;
        }

        private static FrameworkElement CreateToolbarSquareButton(
            VectorIconKind icon,
            Color iconColor,
            string tooltip,
            OrchardPalette palette,
            Action onClick,
            bool isLast = false,
            bool compact = false)
        {
            double side = compact ? 21.0 : 23.5;
            double gap = compact ? 2.6 : 3.8;
            var box = new Border
            {
                Width = side,
                Height = side,
                CornerRadius = new CornerRadius(6),
                Background = OrchardTheme.Brush(palette.Card, 0.84),
                BorderBrush = OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(1),
                Margin = new Thickness(0, 0, isLast ? 0 : gap, 0),
                Child = OrchardTheme.CreateVectorIcon(icon, compact ? 10.6 : 11.2, iconColor)
            };
            box.MouseEnter += (_, _) =>
            {
                box.Background = OrchardTheme.Brush(palette.CardRaised, 0.96);
                box.BorderBrush = OrchardTheme.Brush(palette.LineStrong);
            };
            box.MouseLeave += (_, _) =>
            {
                box.Background = OrchardTheme.Brush(palette.Card, 0.84);
                box.BorderBrush = OrchardTheme.Brush(palette.Line);
            };
            return OrchardTheme.CreateBareButton(box, tooltip, onClick: onClick);
        }

        private FrameworkElement BuildTaskListArea(List<TaskItem> items, OrchardPalette palette, FrameworkElement dragCardRoot)
        {
            if (items.Count == 0 && _store.FoldedCompletedCountForSelectedDay == 0)
            {
                var emptyStack = new StackPanel
                {
                    Orientation = Orientation.Vertical,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center
                };
                var fruitsRow = new StackPanel
                {
                    Orientation = Orientation.Horizontal,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    Opacity = 0.86,
                    Margin = new Thickness(0, 0, 0, 6)
                };
                foreach (var fk in FruitKindExtensions.All)
                {
                    var em = FruitVectorRenderer.CreateFruitEmblem(fk, 18, FruitVisualMode.Flat, palette, solo: true);
                    em.Margin = new Thickness(4, 0, 4, 0);
                    fruitsRow.Children.Add(em);
                }
                emptyStack.Children.Add(fruitsRow);
                emptyStack.Children.Add(new TextBlock
                {
                    Text = _store.SelectedDayYmd == _store.TodayYmd
                        ? "今日诸事清朗 · 在下方串入新果子"
                        : "该日暂无安排 · 直接在下方记签即落此日",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 11,
                    FontWeight = FontWeights.Medium,
                    Foreground = OrchardTheme.Brush(palette.InkFaint),
                    HorizontalAlignment = HorizontalAlignment.Center
                });

                return new Border
                {
                    CornerRadius = new CornerRadius(OrchardRadius.M),
                    Background = OrchardTheme.Brush(palette.Card, 0.45),
                    Padding = new Thickness(12),
                    Child = emptyStack
                };
            }

            var listStack = new StackPanel { Orientation = Orientation.Vertical, Margin = new Thickness(0, 0, 5, 0) };
            foreach (var item in items)
            {
                var captured = item;
                _store.SubtasksByParent.TryGetValue(captured.Id, out var subs);
                bool subExpanded = _store.ExpandedSubtaskParentIds.Contains(captured.Id);

                listStack.Children.Add(TaskAndDialogsBuilder.CreateTaskRow(
                    captured,
                    subs ?? (IReadOnlyList<TaskItem>)Array.Empty<TaskItem>(),
                    subExpanded,
                    isHighlighted: _highlightedTaskId == captured.Id,
                    _store.TodayYmd,
                    _store.ActiveTimeZone,
                    _store.Lists,
                    palette,
                    (t, nx, ny) => _store.ToggleComplete(t, nx, ny),
                    () =>
                    {
                        if (_store.ExpandedSubtaskParentIds.Contains(captured.Id))
                            _store.ExpandedSubtaskParentIds.Remove(captured.Id);
                        else
                            _store.ExpandedSubtaskParentIds.Add(captured.Id);
                        _store.ReloadAllFromActiveRepo();
                    },
                    subTitle => _store.CreateTask(new TaskDraft
                    {
                        Title = subTitle,
                        ListId = captured.ListId,
                        ParentId = captured.Id
                    }),
                    offset => _store.RescheduleTask(captured, offset),
                    lid => _store.UpdateTask(captured, updateListId: true, listId: lid),
                    () => OpenTaskEditorDialog(captured),
                    () =>
                    {
                        _store.ToggleFocusZipper(locked: true, taskTitle: captured.Title, taskId: captured.RealTaskId);
                        _store.SetIncenseCurtainOpen(true);
                    },
                    () => _store.DeleteTaskWithEraser(captured),
                    isSubtasksRecentlyCleared: _store.RecentlyClearedSubtaskParentId == captured.Id,
                    dragSession: _dragSession,
                    dragCardRoot: dragCardRoot,
                    onPinAsCountdown: () => _store.PinTaskAsCountdown(captured),
                    isPendingSealPrompt: _store.PendingSealPromptTaskId == captured.RealTaskId,
                    isPendingServeSetup: _store.PendingServeRuleTaskId == captured.RealTaskId,
                    chainMembersProvider: () => _store.GetChainMembers(captured),
                    onSelectChainMember: FocusAndHighlightTask,
                    onAppendChainContinuation: nextTitle => _store.AppendContinuationTask(captured, nextTitle),
                    onUnlinkChain: () => _store.UnlinkTaskFromChain(captured),
                    onReorderSubtasks: orderedIds => _store.ReorderSubtasks(captured.RealTaskId, orderedIds),
                    onSealProject: () => _store.SealTanghuluProject(captured),
                    onApplyServePreset: preset => _store.ApplyTennisServePreset(captured, preset),
                    onSliceLemonIcebreaker: startFocus => _store.SliceLemonIcebreaker(captured, startFiveMinFocus: startFocus)));
            }

            if (_store.FoldedCompletedCountForSelectedDay > 0)
            {
                listStack.Children.Add(TaskAndDialogsBuilder.CreateFoldedCompletedSummaryBar(
                    _store.FoldedCompletedCountForSelectedDay,
                    _store.IsShowingFoldedCompleted,
                    palette,
                    () => _store.ToggleShowFoldedCompleted(),
                    () => _store.RestoreFoldedCompletedForSelectedDay()));
            }

            var sv = new ScrollViewer
            {
                VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
                HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
                Content = listStack
            };
            OrchardTheme.ApplySleekScrollViewerStyle(sv, palette);
            return sv;
        }

        private async Task ClearHighlightLaterAsync(int taskId)
        {
            await Task.Delay(1200);
            if (_highlightedTaskId == taskId)
            {
                _highlightedTaskId = null;
                _store.ClearHighlightedTask(taskId);
                RebuildCardSurface(includeDropShadow: !_headlessMode);
            }
        }
    }
}
