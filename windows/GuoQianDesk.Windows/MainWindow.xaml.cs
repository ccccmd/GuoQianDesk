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
        private bool _isDynamicIslandPopoverOpen;
        private bool _playMonthDominoFlipOnce;
        private WorkspaceCoordinator.WindowPinMode _lastAppliedPinMode;
        private WorkspaceCoordinator.CardStage _lastAppliedStage;
        private bool _suppressRebuild;
        private bool _allowExplicitClose;
        private bool _pendingRebuildAfterEdit;
        private Point? _pendingWindowDragStart;

        private IFocusTickUpdatable? _activeIslandPillVisual;
        private IFocusTickUpdatable? _activeIslandPopoverVisual;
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
            _activeIslandPillVisual?.UpdateFocusTick(_store.FocusRemainingSeconds, activeFocusMins, _store.FocusBoundTaskTitle);
            _activeIslandPopoverVisual?.UpdateFocusTick(_store.FocusRemainingSeconds, activeFocusMins, _store.FocusBoundTaskTitle);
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
                    if (_isCommandPaletteOpen || _isDynamicIslandPopoverOpen || _store.IsOverdueTriageOpen || _store.IsIncenseCurtainOpen || !string.IsNullOrEmpty(_store.ActiveSealCeremonyTitle))
                    {
                        _isCommandPaletteOpen = false;
                        _isDynamicIslandPopoverOpen = false;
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
            else if (e.Key == Key.Escape && (_isCommandPaletteOpen || _isDynamicIslandPopoverOpen || _store.IsOverdueTriageOpen || _store.IsIncenseCurtainOpen || !string.IsNullOrEmpty(_store.ActiveSealCeremonyTitle)))
            {
                e.Handled = true;
                if (!string.IsNullOrEmpty(_store.ActiveSealCeremonyTitle))
                    _store.DismissSealCeremony();
                else if (_isCommandPaletteOpen)
                    _isCommandPaletteOpen = false;
                else if (_store.IsOverdueTriageOpen)
                    _store.SetOverdueTriageOpen(false);
                else if (_isDynamicIslandPopoverOpen || _store.IsIncenseCurtainOpen)
                {
                    _isDynamicIslandPopoverOpen = false;
                    _store.SetIncenseCurtainOpen(false);
                }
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

        private readonly HashSet<int> _knownTaskIds = new();
        private bool _hasRenderedTaskListOnce;
        private string _lastAnimatedDayFilterKey = "";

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
            _activeIslandPillVisual = null;
            _activeIslandPopoverVisual = null;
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
                Width = 5.5,
                Height = 5.5,
                Fill = OrchardTheme.Brush(_store.IsFocusLocked ? palette.StatusJade : palette.InkSoft),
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

                var em = FruitVectorRenderer.CreateFruitEmblem(fk, 13, FruitVisualMode.Flat, palette, solo: true, tiny: true);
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
                    $"查看「{fk.RoleTag()}」清单",
                    onClick: () =>
                    {
                        _store.SetBasketFilter(WorkspaceCoordinator.BasketFilter.FromFruit(fk));
                        _store.SetFruitAtelierActive(false);
                        SwitchStage(WorkspaceCoordinator.CardStage.Expanded);
                    });
                slotButtons.Add(slotBtn);
                col.Children.Add(slotBtn);
            }

            col.Children.Add(new Border
            {
                Width = 12,
                Height = 1,
                Background = OrchardTheme.Brush(palette.Line),
                HorizontalAlignment = HorizontalAlignment.Center,
                Margin = new Thickness(0, 5, 0, 6)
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

            var bodyGrid = new Grid { Margin = new Thickness(13, 10, 13, 10) };
            for (int r = 0; r < 6; r++)
            {
                bodyGrid.RowDefinitions.Add(new RowDefinition
                {
                    Height = r == 4 ? new GridLength(1, GridUnitType.Star) : GridLength.Auto
                });
            }

            // Row 0: 三段式极简顶栏（左日期锚点 · 中央灵动岛流光胶囊 · 右侧展开与菜单）
            var header = BuildHeaderToolbar(isExpanded, palette);
            header.Margin = new Thickness(0, 0, 0, gap);
            Grid.SetRow(header, 0);
            bodyGrid.Children.Add(header);

            // Row 1: 准点提醒 / 置顶倒数日轻量条（仅存在时展示）
            if (_store.ActiveReminderAlerts.Count > 0 || _store.PinnedCountdowns.Count > 0)
            {
                var topStatusCol = new StackPanel { Orientation = Orientation.Vertical };
                if (_store.ActiveReminderAlerts.Count > 0)
                {
                    var dueAlert = _store.ActiveReminderAlerts[0];
                    var alertStrip = SmartFolioModulesBuilder.CreateReminderInlineStrip(
                        dueAlert,
                        palette,
                        onComplete: () => _store.CompleteFromReminder(dueAlert),
                        onSnooze10Min: () => _store.SnoozeReminder(dueAlert, 10),
                        onDismiss: () => _store.DismissReminderAlert(dueAlert.RealTaskId));
                    topStatusCol.Children.Add(alertStrip);
                }

                if (_store.PinnedCountdowns.Count > 0)
                {
                    var cdRibbon = SmartFolioModulesBuilder.CreateCountdownPinnedRibbon(
                        _store.PinnedCountdowns,
                        _store.TodayYmd,
                        palette,
                        OpenCountdownCabinetDialog);
                    if (_store.ActiveReminderAlerts.Count > 0)
                        cdRibbon.Margin = new Thickness(0, 5, 0, 0);
                    topStatusCol.Children.Add(cdRibbon);
                }

                topStatusCol.Margin = new Thickness(0, 0, 0, gap);
                Grid.SetRow(topStatusCol, 1);
                bodyGrid.Children.Add(topStatusCol);
            }

            // Row 2: 无外框极简周历 / 月历 / 时间轴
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
            Grid.SetRow(calendarSection, 2);
            bodyGrid.Children.Add(calendarSection);

            // Row 3: 展开态单行极简分类胶囊条 + 视图切换带
            if (isExpanded)
            {
                var filterBar = BuildMinimalExpandedFilterBar(palette);
                filterBar.Margin = new Thickness(0, 0, 0, gap);
                Grid.SetRow(filterBar, 3);
                bodyGrid.Children.Add(filterBar);
            }

            // Row 4 (*): 扁平任务列表 ↔ 四象限 ↔ 四果分类专题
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
                    onFocusTask: t => _store.ToggleFocusZipper(locked: true, taskTitle: t.Title, taskId: t.RealTaskId),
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
                taskArea = BuildTaskListArea(displayedItems, visibleDoneCount, palette, overlayRoot);
            }
            taskArea.Margin = new Thickness(0, 0, 0, gap);
            Grid.SetRow(taskArea, 4);
            bodyGrid.Children.Add(taskArea);

            // Row 5: 底部单层极简快记框
            var captureBar = CalendarAndCaptureBuilder.CreateQuickCaptureBar(
                _store.Lists,
                _store.Tags,
                _store.ActiveTimeZone,
                palette,
                raw => _store.QuickAdd(raw),
                onOpenPalette: () =>
                {
                    _isCommandPaletteOpen = true;
                    RebuildCardSurface(includeDropShadow: !_headlessMode);
                },
                onOpenAiComposer: seed => OpenAiDraftComposerDialog(seed));
            Grid.SetRow(captureBar, 5);
            bodyGrid.Children.Add(captureBar);

            overlayRoot.Children.Add(bodyGrid);
            overlayRoot.Children.Add(ghostDragCanvas);

            // 灵动岛同源浮瓷/曜石四段分类进度与专注悬浮控制卡
            if (_isDynamicIslandPopoverOpen || _store.IsIncenseCurtainOpen)
            {
                var islandBackdrop = new Grid
                {
                    Background = OrchardTheme.Brush(palette.Ink, palette.IsDark ? 0.36 : 0.06),
                    Margin = new Thickness(0, 0, 0, 48)
                };
                islandBackdrop.MouseLeftButtonDown += (_, e) =>
                {
                    if (ReferenceEquals(e.OriginalSource, islandBackdrop))
                    {
                        e.Handled = true;
                        _isDynamicIslandPopoverOpen = false;
                        _store.SetIncenseCurtainOpen(false);
                        RebuildCardSurface(includeDropShadow: !_headlessMode);
                    }
                };

                int activeFocusMins = _store.IsFocusLocked ? _store.ActiveFocusSessionMinutes : _store.FocusDurationMinutes;
                var islandPopover = TactileControlsBuilder.CreateDynamicIslandPopoverCard(
                    _store.TodayTasks,
                    _store.OverdueTriageQueue.Count,
                    _store.IsFocusLocked,
                    _store.FocusRemainingSeconds,
                    _store.FocusDurationMinutes,
                    activeFocusMins,
                    _store.FocusBoundTaskTitle,
                    _store.FocusBoundTaskId,
                    _store.ActiveTimeZone,
                    palette,
                    onSelectCategory: fk =>
                    {
                        if (!isExpanded)
                            SwitchStage(WorkspaceCoordinator.CardStage.Expanded);
                        _store.SetBasketFilter(WorkspaceCoordinator.BasketFilter.FromFruit(fk));
                        _store.SetFruitAtelierActive(fk == FruitKind.Lemon && _store.OverdueTriageQueue.Count > 0);
                    },
                    onStartFocus: suggested =>
                    {
                        _store.ToggleFocusZipper(
                            locked: true,
                            taskTitle: suggested?.Title,
                            taskId: suggested?.RealTaskId);
                    },
                    onStopFocus: () =>
                    {
                        _store.ToggleFocusZipper(false);
                        _store.SetIncenseCurtainOpen(false);
                    },
                    onChangeFocusMinutes: mins =>
                    {
                        _store.SetFocusDurationMinutes(mins);
                        RebuildCardSurface(includeDropShadow: !_headlessMode);
                    },
                    onCompleteBoundTask: bound =>
                    {
                        _store.ToggleComplete(bound);
                        _store.ToggleFocusZipper(false);
                        _store.SetIncenseCurtainOpen(false);
                    },
                    onShrinkToMiniPill: () =>
                    {
                        _store.SetIncenseCurtainOpen(false);
                        _store.EnterFocusPill();
                        SwitchStage(WorkspaceCoordinator.CardStage.FocusPill);
                    },
                    onOpenDailySummary: OpenDaySummaryPosterDialog,
                    onClose: () =>
                    {
                        _isDynamicIslandPopoverOpen = false;
                        _store.SetIncenseCurtainOpen(false);
                        RebuildCardSurface(includeDropShadow: !_headlessMode);
                    });
                _activeIslandPopoverVisual = islandPopover as IFocusTickUpdatable;
                islandPopover.Margin = new Thickness(0, 42, 0, 0);
                if (!_headlessMode && !OrchardTheme.ReduceMotion)
                {
                    var popTg = new TransformGroup();
                    var popScale = new ScaleTransform(0.95, 0.95);
                    var popSlide = new TranslateTransform(0, -6);
                    popTg.Children.Add(popScale);
                    popTg.Children.Add(popSlide);
                    islandPopover.RenderTransformOrigin = new Point(0.5, 0.0);
                    islandPopover.RenderTransform = popTg;
                    var popEase = new CubicEase { EasingMode = EasingMode.EaseOut };
                    islandPopover.BeginAnimation(UIElement.OpacityProperty, new DoubleAnimation(0.0, 1.0, TimeSpan.FromMilliseconds(165)) { EasingFunction = popEase });
                    popScale.BeginAnimation(ScaleTransform.ScaleXProperty, new DoubleAnimation(0.95, 1.0, TimeSpan.FromMilliseconds(175)) { EasingFunction = popEase });
                    popScale.BeginAnimation(ScaleTransform.ScaleYProperty, new DoubleAnimation(0.95, 1.0, TimeSpan.FromMilliseconds(175)) { EasingFunction = popEase });
                    popSlide.BeginAnimation(TranslateTransform.YProperty, new DoubleAnimation(-6.0, 0.0, TimeSpan.FromMilliseconds(175)) { EasingFunction = popEase });
                }
                islandBackdrop.Children.Add(islandPopover);
                overlayRoot.Children.Add(islandBackdrop);
            }

            if (_store.IsOverdueTriageOpen && _store.OverdueTriageQueue.Count > 0)
            {
                overlayRoot.Children.Add(VisualSpectaclesBuilder.CreateOverdueTriageDeck(
                    _store.OverdueTriageQueue,
                    _store.TodayYmd,
                    _store.ActiveTimeZone,
                    palette,
                    onDecide: (task, decision) => _store.ApplyTriageDecision(task, decision),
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
                trackHoverRim: false,
                includeDropShadow: includeDropShadow,
                visualIntensity: WorkspaceCoordinator.AmbientVisualIntensity.Subtle,
                particleKind: _store.CurrentAtmosphericParticle,
                timeZone: _store.ActiveTimeZone,
                animateAtmosphere: false);
        }

        private FrameworkElement BuildMinimalExpandedFilterBar(OrchardPalette palette)
        {
            var bar = new Grid();
            bar.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            bar.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var pillsRow = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };

            bool allSel = _store.ActiveFilter.IsAll;
            var allPill = new Border
            {
                CornerRadius = new CornerRadius(11),
                Background = allSel ? OrchardTheme.Brush(palette.BrandSoft) : OrchardTheme.Brush(palette.TrayBg),
                BorderBrush = allSel ? OrchardTheme.Brush(palette.Brand, 0.42) : Brushes.Transparent,
                BorderThickness = new Thickness(1),
                Padding = new Thickness(8.5, 3.5, 8.5, 3.5),
                Margin = new Thickness(0, 0, 4, 0),
                Child = new TextBlock
                {
                    Text = _store.SelectedDayTotalPendingCount > 0 ? $"全部 {_store.SelectedDayTotalPendingCount}" : "全部",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10,
                    FontWeight = allSel ? FontWeights.SemiBold : FontWeights.Medium,
                    Foreground = OrchardTheme.Brush(allSel ? (palette.IsDark ? palette.Ink : palette.BrandDeep) : palette.InkSoft)
                }
            };
            pillsRow.Children.Add(OrchardTheme.CreateBareButton(allPill, "查看今日全部待办", onClick: () =>
            {
                _store.SetBasketFilter(WorkspaceCoordinator.BasketFilter.All);
                _store.SetFruitAtelierActive(false);
            }));

            foreach (var fk in FruitKindExtensions.All)
            {
                var capturedFk = fk;
                bool sel = _store.ActiveFilter.Fruit == capturedFk;
                _store.SelectedDayPendingByFruit.TryGetValue(capturedFk, out int cnt);
                if (capturedFk == FruitKind.Lemon)
                    cnt = Math.Max(cnt, _store.OverdueTriageQueue.Count);

                var inner = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
                var em = FruitVectorRenderer.CreateFruitEmblem(capturedFk, 10.5, FruitVisualMode.Flat, palette, solo: true, tiny: true);
                em.Margin = new Thickness(0, 0, 3.5, 0);
                inner.Children.Add(em);
                inner.Children.Add(new TextBlock
                {
                    Text = cnt > 0 ? $"{capturedFk.RoleTag()} {cnt}" : capturedFk.RoleTag(),
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10,
                    FontWeight = sel ? FontWeights.SemiBold : FontWeights.Medium,
                    Foreground = OrchardTheme.Brush(sel ? palette.Ink : palette.InkSoft)
                });

                var fkPill = new Border
                {
                    CornerRadius = new CornerRadius(11),
                    Background = sel ? OrchardTheme.Brush(palette.FruitTone(capturedFk)) : OrchardTheme.Brush(palette.TrayBg),
                    BorderBrush = sel ? OrchardTheme.Brush(palette.FruitCat(capturedFk), 0.55) : Brushes.Transparent,
                    BorderThickness = new Thickness(1),
                    Padding = new Thickness(7.5, 3.5, 7.5, 3.5),
                    Margin = new Thickness(0, 0, 4, 0),
                    Child = inner
                };
                _dragSession.RegisterBasketPocket(capturedFk, fkPill, palette.FruitCat(capturedFk));
                pillsRow.Children.Add(OrchardTheme.CreateBareButton(fkPill, $"筛选「{capturedFk.RoleTag()}」", onClick: () =>
                {
                    _store.SetBasketFilter(WorkspaceCoordinator.BasketFilter.FromFruit(capturedFk));
                    _store.SetFruitAtelierActive(false);
                }));
            }

            var scroller = new ScrollViewer
            {
                HorizontalScrollBarVisibility = ScrollBarVisibility.Hidden,
                VerticalScrollBarVisibility = ScrollBarVisibility.Disabled,
                Content = pillsRow
            };
            Grid.SetColumn(scroller, 0);
            bar.Children.Add(scroller);

            // 右侧简洁视图切换胶囊（列表 / 四象限，选中四果时附加「专题」切换）
            var rightTools = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(6, 0, 0, 0) };
            if (_store.ActiveFilter.Fruit.HasValue)
            {
                bool atelierOn = _store.IsFruitAtelierActive;
                var atChip = new Border
                {
                    CornerRadius = new CornerRadius(10),
                    Background = atelierOn ? OrchardTheme.Brush(palette.Brand) : OrchardTheme.Brush(palette.TrayBg),
                    Padding = new Thickness(7, 3, 7, 3),
                    Margin = new Thickness(0, 0, 4, 0),
                    Child = new TextBlock
                    {
                        Text = atelierOn ? "列表" : "专题",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 9.8,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = OrchardTheme.Brush(atelierOn ? palette.OnBrand : palette.InkSoft)
                    }
                };
                rightTools.Children.Add(OrchardTheme.CreateBareButton(atChip, "切换常规列表与分类专题视图", onClick: () =>
                {
                    _store.SetFruitAtelierActive(!atelierOn);
                }));
            }

            bool isQuad = _store.ActiveTaskListMode == WorkspaceCoordinator.TaskListDisplayMode.QuadrantMatrix;
            var viewToggleBox = new Border
            {
                Width = 23,
                Height = 23,
                CornerRadius = new CornerRadius(6),
                Background = isQuad ? OrchardTheme.Brush(palette.BrandSoft) : OrchardTheme.Brush(palette.TrayBg),
                Child = OrchardTheme.CreateVectorIcon(
                    isQuad ? VectorIconKind.ListBullet : VectorIconKind.Grid2x2,
                    11,
                    isQuad ? palette.Brand : palette.InkSoft)
            };
            rightTools.Children.Add(OrchardTheme.CreateBareButton(
                viewToggleBox,
                isQuad ? "切回常规列表视图" : "切换至重要×紧急四象限视图",
                onClick: () =>
                {
                    _store.SetTaskListDisplayMode(isQuad
                        ? WorkspaceCoordinator.TaskListDisplayMode.Stream
                        : WorkspaceCoordinator.TaskListDisplayMode.QuadrantMatrix);
                }));

            Grid.SetColumn(rightTools, 1);
            bar.Children.Add(rightTools);
            return bar;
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
            var parsed = TimeZoneHelper.ParseYmd(_store.SelectedDayYmd) ?? (2026, 12, 24);
            int dow = TimeZoneHelper.Weekday0Sun(_store.SelectedDayYmd);
            string[] cnWeeks = { "周日", "周一", "周二", "周三", "周四", "周五", "周六" };
            string weekdayText = cnWeeks[Math.Clamp(dow, 0, 6)];
            bool isToday = _store.SelectedDayYmd == _store.TodayYmd;
            bool hasSyncDot = _store.StorageMode == StorageMode.Online ||
                              !string.IsNullOrEmpty(_store.SyncErrorBanner) ||
                              _store.FailedOutboxCount > 0;

            var bar = new Grid { Height = 30 };
            bar.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            bar.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            bar.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            // 1. 左侧温润同色系日期锚点（告别死黑/纯白刺眼块）
            var dateRow = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            dateRow.Children.Add(new Border
            {
                Width = 23,
                Height = 23,
                CornerRadius = new CornerRadius(6.5),
                Background = isToday ? OrchardTheme.Brush(palette.BrandSoft) : OrchardTheme.Brush(palette.TrayBg),
                BorderBrush = isToday ? OrchardTheme.Brush(palette.Brand, palette.IsDark ? 0.45 : 0.30) : OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(0.9),
                Margin = new Thickness(0, 0, 6, 0),
                Child = new TextBlock
                {
                    Text = parsed.Day.ToString(CultureInfo.InvariantCulture),
                    FontFamily = OrchardTheme.MonoFont,
                    FontSize = 11.5,
                    FontWeight = FontWeights.Bold,
                    Foreground = isToday ? OrchardTheme.Brush(palette.BrandDeep) : OrchardTheme.Brush(palette.InkSoft),
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center
                }
            });

            var dateTextCol = new StackPanel { Orientation = Orientation.Vertical, VerticalAlignment = VerticalAlignment.Center };
            dateTextCol.Children.Add(new TextBlock
            {
                Text = weekdayText,
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 11,
                FontWeight = FontWeights.SemiBold,
                Foreground = OrchardTheme.Brush(palette.Ink)
            });
            if (!isToday)
            {
                dateTextCol.Children.Add(new TextBlock
                {
                    Text = $"{parsed.Month}月 · 回今天",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 8.8,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(palette.Brand)
                });
            }
            dateRow.Children.Add(dateTextCol);

            var dateBtn = OrchardTheme.CreateBareButton(
                dateRow,
                isToday ? $"{_store.SelectedDayYmd} {weekdayText}" : $"点击回到今天（{_store.TodayYmd}）",
                onClick: () => _store.JumpToToday());
            Grid.SetColumn(dateBtn, 0);
            bar.Children.Add(dateBtn);

            // 2. 中央「灵动岛」流光状态胶囊
            int activeFocusMins = _store.IsFocusLocked ? _store.ActiveFocusSessionMinutes : _store.FocusDurationMinutes;
            var islandPill = TactileControlsBuilder.CreateDynamicIslandStatusPill(
                _store.TodayTasks,
                _store.OverdueTriageQueue.Count,
                _store.IsFocusLocked,
                _store.FocusRemainingSeconds,
                activeFocusMins,
                _store.FocusBoundTaskTitle,
                _isDynamicIslandPopoverOpen || _store.IsIncenseCurtainOpen,
                palette,
                () =>
                {
                    if (_isDynamicIslandPopoverOpen || _store.IsIncenseCurtainOpen)
                    {
                        _isDynamicIslandPopoverOpen = false;
                        _store.SetIncenseCurtainOpen(false);
                    }
                    else
                    {
                        _isDynamicIslandPopoverOpen = true;
                    }
                    RebuildCardSurface(includeDropShadow: !_headlessMode);
                });
            _activeIslandPillVisual = islandPill as IFocusTickUpdatable;
            islandPill.HorizontalAlignment = HorizontalAlignment.Center;
            islandPill.VerticalAlignment = VerticalAlignment.Center;
            Grid.SetColumn(islandPill, 1);
            bar.Children.Add(islandPill);

            // 3. 右侧两个安静的无框极简图标钮（展开/收起 + 更多菜单）
            var rightTools = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };

            var stageBox = new Border
            {
                Width = 24,
                Height = 24,
                CornerRadius = new CornerRadius(6),
                Background = OrchardTheme.Brush(palette.TrayBg),
                Margin = new Thickness(0, 0, 3.5, 0),
                Child = OrchardTheme.CreateVectorIcon(
                    isExpanded ? VectorIconKind.CollapseDiagonal : VectorIconKind.ExpandDiagonal,
                    10.5,
                    palette.InkSoft)
            };
            rightTools.Children.Add(OrchardTheme.CreateBareButton(
                stageBox,
                isExpanded ? "收起为简洁视图（Ctrl+E）" : "展开完整视图（Ctrl+E）",
                onClick: ToggleCompactExpandedStage));

            var menuLayers = new Grid { Width = 24, Height = 24 };
            menuLayers.Children.Add(new Border
            {
                CornerRadius = new CornerRadius(6),
                Background = OrchardTheme.Brush(palette.TrayBg),
                Child = OrchardTheme.CreateVectorIcon(VectorIconKind.Ellipsis, 11, palette.InkSoft)
            });
            if (hasSyncDot)
            {
                menuLayers.Children.Add(new Ellipse
                {
                    Width = 5,
                    Height = 5,
                    Fill = OrchardTheme.Brush(
                        !string.IsNullOrEmpty(_store.SyncErrorBanner) || _store.FailedOutboxCount > 0
                            ? palette.FruitFill(FruitKind.Lemon)
                            : palette.StatusJade),
                    HorizontalAlignment = HorizontalAlignment.Right,
                    VerticalAlignment = VerticalAlignment.Top,
                    Margin = new Thickness(0, 2, 2, 0)
                });
            }

            var quickMenu = BuildMinimalQuickContextMenu();
            var menuBtn = OrchardTheme.CreateBareButton(
                menuLayers,
                "菜单：外观主题、窗口置顶、日历工具与同步设置（Ctrl+,）",
                onClick: () =>
                {
                    quickMenu.PlacementTarget = menuLayers;
                    quickMenu.Placement = PlacementMode.Bottom;
                    quickMenu.IsOpen = true;
                });
            rightTools.Children.Add(menuBtn);

            Grid.SetColumn(rightTools, 2);
            bar.Children.Add(rightTools);
            return bar;
        }

        private ContextMenu BuildMinimalQuickContextMenu()
        {
            var menu = new ContextMenu();

            var themeHeader = new MenuItem { Header = $"切换主题（当前：{_store.CurrentTheme.ThemeTitle()}）" };
            foreach (WorkspaceCoordinator.ThemeStyle st in Enum.GetValues(typeof(WorkspaceCoordinator.ThemeStyle)))
            {
                var captured = st;
                var mi = new MenuItem
                {
                    Header = captured.ThemeTitle(),
                    IsChecked = _store.CurrentTheme == captured
                };
                mi.Click += (_, _) => _store.SwitchThemeWithCurtain(captured, 0.90, 0.08);
                themeHeader.Items.Add(mi);
            }
            menu.Items.Add(themeHeader);

            bool isTop = _store.PinMode == WorkspaceCoordinator.WindowPinMode.FloatingTop;
            var pinMi = new MenuItem
            {
                Header = isTop ? "切换为固定在桌面（不挡窗口）" : "切换为始终置顶"
            };
            pinMi.Click += (_, _) => _store.SetPinMode(isTop
                ? WorkspaceCoordinator.WindowPinMode.DesktopWallpaper
                : WorkspaceCoordinator.WindowPinMode.FloatingTop);
            menu.Items.Add(pinMi);

            var dockMi = new MenuItem { Header = "收起为屏幕边缘侧边栏" };
            dockMi.Click += (_, _) => DockToNearestEdgeRibbon();
            menu.Items.Add(dockMi);

            var hideMi = new MenuItem { Header = "隐藏到系统托盘（Ctrl+H）" };
            hideMi.Click += (_, _) => HideStickerToTray();
            menu.Items.Add(hideMi);

            menu.Items.Add(new Separator());

            var reviewMi = new MenuItem { Header = "今日小结…" };
            reviewMi.Click += (_, _) => OpenEveningReviewDialog();
            menu.Items.Add(reviewMi);

            var posterMi = new MenuItem { Header = "今日完成分享卡…" };
            posterMi.Click += (_, _) => OpenDaySummaryPosterDialog();
            menu.Items.Add(posterMi);

            var cdMi = new MenuItem { Header = $"倒数日与纪念日（{_store.Countdowns.Count}）…" };
            cdMi.Click += (_, _) => OpenCountdownCabinetDialog();
            menu.Items.Add(cdMi);

            var planMi = new MenuItem { Header = "自动安排今日时间…" };
            planMi.Click += (_, _) => OpenDailySmartPlanDialog();
            menu.Items.Add(planMi);

            var sealMi = new MenuItem { Header = $"节气纪念徽章（{_store.UnlockedSealCount}/24）…" };
            sealMi.Click += (_, _) => OpenSealCabinetDialog();
            menu.Items.Add(sealMi);

            if (_store.OverdueTriageQueue.Count > 0)
            {
                var ovMi = new MenuItem { Header = $"整理逾期任务（{_store.OverdueTriageQueue.Count}）…" };
                ovMi.Click += (_, _) => _store.SetOverdueTriageOpen(true);
                menu.Items.Add(ovMi);
            }

            menu.Items.Add(new Separator());

            var settingsMi = new MenuItem { Header = "设置与云同步…（Ctrl+,）" };
            settingsMi.Click += (_, _) => OpenSettingsDialog();
            menu.Items.Add(settingsMi);

            return menu;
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

        private FrameworkElement BuildTaskListArea(List<TaskItem> items, int visibleDoneCount, OrchardPalette palette, FrameworkElement dragCardRoot)
        {
            if (items.Count == 0 && _store.FoldedCompletedCountForSelectedDay == 0)
            {
                var emptyOuter = new DockPanel { LastChildFill = true };
                if (_store.UndoStack.Count > 0 && !(_isDynamicIslandPopoverOpen || _store.IsIncenseCurtainOpen))
                {
                    var inlineToast = CalendarAndCaptureBuilder.CreateStackedUndoToast(
                        _store.UndoStack,
                        palette,
                        ticket => _store.PerformUndo(ticket),
                        id => _store.DismissUndo(id));
                    inlineToast.Margin = new Thickness(0, 0, 4, 6);
                    DockPanel.SetDock(inlineToast, Dock.Top);
                    emptyOuter.Children.Add(inlineToast);
                }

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
                    Opacity = 0.88,
                    Margin = new Thickness(0, 0, 0, 6)
                };
                foreach (var fk in FruitKindExtensions.All)
                {
                    var em = FruitVectorRenderer.CreateFruitEmblem(fk, 16, FruitVisualMode.Flat, palette, solo: true);
                    em.Margin = new Thickness(4, 0, 4, 0);
                    fruitsRow.Children.Add(em);
                }
                emptyStack.Children.Add(fruitsRow);
                emptyStack.Children.Add(new TextBlock
                {
                    Text = _store.SelectedDayYmd == _store.TodayYmd
                        ? "今天暂无待办 · 在下方输入即可创建"
                        : "这一天暂无安排 · 在下方输入即可添加",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 11,
                    FontWeight = FontWeights.Normal,
                    Foreground = OrchardTheme.Brush(palette.InkFaint),
                    HorizontalAlignment = HorizontalAlignment.Center
                });

                emptyOuter.Children.Add(new Border
                {
                    Padding = new Thickness(12),
                    Child = emptyStack
                });
                return emptyOuter;
            }

            var listStack = new StackPanel { Orientation = Orientation.Vertical, Margin = new Thickness(0, 0, 4, 0) };
            if (_store.UndoStack.Count > 0 && !(_isDynamicIslandPopoverOpen || _store.IsIncenseCurtainOpen))
            {
                var inlineToast = CalendarAndCaptureBuilder.CreateStackedUndoToast(
                    _store.UndoStack,
                    palette,
                    ticket => _store.PerformUndo(ticket),
                    id => _store.DismissUndo(id));
                inlineToast.Margin = new Thickness(0, 0, 0, 5);
                listStack.Children.Add(inlineToast);
            }
            string currentDayFilterKey = $"{_store.SelectedDayYmd}|{_store.ActiveFilter.IsAll}|{_store.ActiveFilter.Fruit}|{_store.ActiveFilter.CustomListId}";
            bool isDayOrFilterSwitch = _hasRenderedTaskListOnce && !string.Equals(_lastAnimatedDayFilterKey, currentDayFilterKey, StringComparison.Ordinal);
            bool animateRows = !_headlessMode && !OrchardTheme.ReduceMotion && _hasRenderedTaskListOnce;

            foreach (var item in items)
            {
                var captured = item;
                _store.SubtasksByParent.TryGetValue(captured.Id, out var subs);
                bool subExpanded = _store.ExpandedSubtaskParentIds.Contains(captured.Id);

                var rowEl = TaskAndDialogsBuilder.CreateTaskRow(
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
                    () => _store.ToggleFocusZipper(locked: true, taskTitle: captured.Title, taskId: captured.RealTaskId),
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
                    onSliceLemonIcebreaker: startFocus => _store.SliceLemonIcebreaker(captured, startFiveMinFocus: startFocus));

                if (animateRows && !isDayOrFilterSwitch && !_knownTaskIds.Contains(captured.Id))
                {
                    var rowSlide = new TranslateTransform(0, 7.0);
                    rowEl.RenderTransform = rowSlide;
                    var rowEase = new QuarticEase { EasingMode = EasingMode.EaseOut };
                    rowEl.BeginAnimation(UIElement.OpacityProperty, new DoubleAnimation(0.0, 1.0, TimeSpan.FromMilliseconds(155)) { EasingFunction = rowEase });
                    rowSlide.BeginAnimation(TranslateTransform.YProperty, new DoubleAnimation(7.0, 0.0, TimeSpan.FromMilliseconds(175)) { EasingFunction = rowEase });
                }

                listStack.Children.Add(rowEl);
            }

            if (animateRows && isDayOrFilterSwitch)
            {
                var switchSlide = new TranslateTransform(0, 4.5);
                listStack.RenderTransform = switchSlide;
                var switchEase = new QuarticEase { EasingMode = EasingMode.EaseOut };
                listStack.BeginAnimation(UIElement.OpacityProperty, new DoubleAnimation(0.45, 1.0, TimeSpan.FromMilliseconds(145)) { EasingFunction = switchEase });
                switchSlide.BeginAnimation(TranslateTransform.YProperty, new DoubleAnimation(4.5, 0.0, TimeSpan.FromMilliseconds(155)) { EasingFunction = switchEase });
            }

            _knownTaskIds.Clear();
            foreach (var it in items)
                _knownTaskIds.Add(it.Id);
            _lastAnimatedDayFilterKey = currentDayFilterKey;
            _hasRenderedTaskListOnce = true;

            if (_store.FoldedCompletedCountForSelectedDay > 0)
            {
                listStack.Children.Add(TaskAndDialogsBuilder.CreateFoldedCompletedSummaryBar(
                    _store.FoldedCompletedCountForSelectedDay,
                    _store.IsShowingFoldedCompleted,
                    palette,
                    () => _store.ToggleShowFoldedCompleted(),
                    () => _store.RestoreFoldedCompletedForSelectedDay()));
            }
            else if (visibleDoneCount > 0)
            {
                var foldRow = new Grid();
                foldRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                foldRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                foldRow.Children.Add(new TextBlock
                {
                    Text = $"▾ 已完成 {visibleDoneCount} 项",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10.5,
                    FontWeight = FontWeights.Medium,
                    Foreground = OrchardTheme.Brush(palette.InkFaint),
                    VerticalAlignment = VerticalAlignment.Center
                });

                var sweepBtn = OrchardTheme.CreateBareButton(
                    new TextBlock
                    {
                        Text = "收起",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 10,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = OrchardTheme.Brush(palette.InkSoft)
                    },
                    "收起已完成事项",
                    onClick: () => _store.SweepCompletedTodayWithEraser());
                Grid.SetColumn(sweepBtn, 1);
                foldRow.Children.Add(sweepBtn);

                listStack.Children.Add(new Border
                {
                    Padding = new Thickness(6, 7, 6, 7),
                    Child = foldRow
                });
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
