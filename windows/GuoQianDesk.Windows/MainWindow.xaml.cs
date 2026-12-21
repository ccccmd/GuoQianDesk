using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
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

        public MainWindow(WorkspaceCoordinator store, bool headlessMode = false)
        {
            InitializeComponent();

            _store = store;
            _headlessMode = headlessMode;
            _lastAppliedPinMode = store.PinMode;
            _lastAppliedStage = store.DesktopStage;

            PreviewKeyDown += OnWindowPreviewKeyDown;
            MouseLeftButtonDown += OnWindowBackgroundMouseDown;

            if (!_headlessMode)
            {
                Loaded += OnMainWindowLoaded;
                Closed += OnMainWindowClosed;
                Activated += OnMainWindowActivated;
                Deactivated += OnMainWindowDeactivated;
            }

            _store.StateChanged += OnStoreStateChanged;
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
                () => Application.Current.Shutdown());
            _trayController.Initialize();
            _reminderController = new ReminderNotificationController(_store, _trayController);

            var wa = _trayController.GetActiveMonitorWorkAreaDip();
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

        private void OnMainWindowClosed(object? sender, EventArgs e)
        {
            _store.StateChanged -= OnStoreStateChanged;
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

        private void OnStoreStateChanged()
        {
            if (_suppressRebuild) return;
            if (!Dispatcher.CheckAccess())
            {
                Dispatcher.BeginInvoke(new Action(OnStoreStateChanged));
                return;
            }

            if (!_headlessMode && _trayController != null)
            {
                if (_store.PinMode != _lastAppliedPinMode)
                {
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

            // 切到空滤镜或编辑输入时：不在 TextBox 聚焦输入中打断焦点
            if (Keyboard.FocusedElement is TextBox focusedTb && IsAncestorOf(focusedTb))
                return;

            RebuildCardSurface(includeDropShadow: !_headlessMode);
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
            _suppressRebuild = true;
            _store.SetDesktopStage(nextStage);
            _lastAppliedStage = nextStage;
            _suppressRebuild = false;

            Rect wa = overrideWorkArea ?? GetCurrentMonitorWorkArea();
            ApplyStageGeometry(nextStage, wa, initialPlacement: false);
            RebuildCardSurface(includeDropShadow: !_headlessMode);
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

        private void ToggleStickerVisibility()
        {
            if (Visibility == Visibility.Visible)
            {
                if (_store.DesktopStage == WorkspaceCoordinator.CardStage.EdgeRibbon)
                {
                    SwitchStage(WorkspaceCoordinator.CardStage.Compact);
                    Activate();
                }
                else
                {
                    Hide();
                }
            }
            else
            {
                if (_store.PinMode == WorkspaceCoordinator.WindowPinMode.TrayOnly)
                    _store.SetPinMode(WorkspaceCoordinator.WindowPinMode.FloatingTop);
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
            if (Visibility != Visibility.Visible)
                Show();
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
            _activeSpotlightWindow = new SpotlightQuickCaptureWindow(_store, wa);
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
            if (Visibility != Visibility.Visible)
                Show();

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
                onPinAsCountdown: () => _store.PinTaskAsCountdown(task));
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
            }
            else if (e.Key == Key.Escape && (_isCommandPaletteOpen || _store.IsOverdueTriageOpen))
            {
                e.Handled = true;
                _isCommandPaletteOpen = false;
                _store.SetOverdueTriageOpen(false);
                RebuildCardSurface(includeDropShadow: !_headlessMode);
            }
        }

        private void OnWindowBackgroundMouseDown(object sender, MouseButtonEventArgs e)
        {
            if (e.ChangedButton != MouseButton.Left || e.ButtonState != MouseButtonState.Pressed)
                return;

            // 点击按钮、文本框或滑杆时不拦截为窗口拖拽
            if (IsInteractiveDescendant(e.OriginalSource as DependencyObject))
                return;

            try
            {
                DragMove();
                if (_store.DesktopStage != WorkspaceCoordinator.CardStage.EdgeRibbon)
                {
                    EvaluateMagneticSnapAfterDrag(GetCurrentMonitorWorkArea());
                }
                if (_store.PinMode == WorkspaceCoordinator.WindowPinMode.DesktopWallpaper)
                {
                    _trayController?.SendToDesktopBottom();
                }
            }
            catch { }
        }

        private static bool IsInteractiveDescendant(DependencyObject? source)
        {
            var cur = source;
            while (cur != null)
            {
                if (cur is ButtonBase or TextBoxBase or PasswordBox or Slider or ScrollBar)
                    return true;
                cur = VisualTreeHelper.GetParent(cur);
            }
            return false;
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
            var palette = OrchardPalette.Resolve(_store.CurrentTheme);
            if (_store.DesktopStage == WorkspaceCoordinator.CardStage.EdgeRibbon)
                return BuildEdgeBreathingRibbon(palette, includeDropShadow);
            if (_store.DesktopStage == WorkspaceCoordinator.CardStage.FocusPill)
                return VisualSpectaclesBuilder.CreateFocusIncensePill(
                    _store.FocusRemainingSeconds,
                    _store.FocusDurationMinutes,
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
                    });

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
                    $"直达「{fk.Label()}」果篮",
                    onClick: () =>
                    {
                        _store.SetBasketFilter(WorkspaceCoordinator.BasketFilter.FromFruit(fk));
                        SwitchStage(WorkspaceCoordinator.CardStage.Expanded);
                    });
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
                card.MouseMove += (_, e) =>
                {
                    if (OrchardTheme.ReduceMotion) return;
                    double hy = e.GetPosition(card).Y;
                    for (int idx = 0; idx < fruitScales.Count; idx++)
                    {
                        double centerY = 34.0 + idx * 24.0;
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
                onTapSummaryCounter: OpenDaySummaryPosterDialog);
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

            // Row 2: 黄铜细齿拉链番茄专注舱（含「守炉」焚香幕与「浮囊」迷你胶囊入口）
            if (isExpanded || _store.IsFocusLocked)
            {
                var zipper = TactileControlsBuilder.CreateZipperFocusCapsule(
                    _store.IsFocusLocked,
                    _store.FocusRemainingSeconds,
                    _store.FocusDurationMinutes,
                    palette,
                    locked => _store.ToggleFocusZipper(locked),
                    onOpenIncenseCurtain: () => _store.SetIncenseCurtainOpen(true),
                    onShrinkToPill: () =>
                    {
                        _store.EnterFocusPill();
                        SwitchStage(WorkspaceCoordinator.CardStage.FocusPill);
                    });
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
            else if (isExpanded)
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
                    icsEventsByDay: _store.MonthIcsEventsByDay);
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
                    () => SwitchStage(WorkspaceCoordinator.CardStage.Expanded),
                    dragSession: _dragSession,
                    onSwitchToTimeline: () => _store.SetCalendarDisplayMode(WorkspaceCoordinator.CalendarDisplayMode.DaylightTimeline));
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
                    filter =>
                    {
                        _store.SetBasketFilter(filter);
                        string hex = filter.Fruit?.DefaultColorHex() ?? "#C23A2E";
                        _store.TriggerInkBloom(0.5, 0.48, hex);
                    });
                filterStack.Children.Add(pockets);

                var smartToolbar = SmartFolioModulesBuilder.CreateExpandedSmartToolbarRow(
                    _store.ActiveTaskListMode,
                    _store.Countdowns.Count,
                    palette,
                    nextMode => _store.SetTaskListDisplayMode(nextMode),
                    onOpenCountdowns: OpenCountdownCabinetDialog,
                    onOpenDailyPlan: OpenDailySmartPlanDialog,
                    onOpenEveningReview: OpenEveningReviewDialog);
                smartToolbar.Margin = new Thickness(0, 5.5, 0, 0);
                filterStack.Children.Add(smartToolbar);

                filterStack.Margin = new Thickness(0, 0, 0, gap);
                Grid.SetRow(filterStack, 4);
                bodyGrid.Children.Add(filterStack);
            }

            // Row 5 (*): 四果待办任务串滚动区 ↔ 科学四象限（重要 × 紧急）2×2 宣纸宫格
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
                    onToggleComplete: t => _store.ToggleComplete(t),
                    onInkBloom: t =>
                    {
                        string hex = t.FruitKind?.DefaultColorHex() ?? t.List?.Color ?? "#1E1B17";
                        _store.TriggerInkBloom(0.48, 0.62, hex);
                    },
                    onMoveToQuadrant: (t, q) => _store.MoveTaskToQuadrant(t, q),
                    onPinAsCountdown: t => _store.PinTaskAsCountdown(t),
                    onFocusTask: t =>
                    {
                        _store.ToggleFocusZipper(locked: true, taskTitle: t.Title, taskId: t.RealTaskId);
                        _store.SetIncenseCurtainOpen(true);
                    });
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
                    30,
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

            if (_store.CelebrationSealVisible)
            {
                overlayRoot.Children.Add(FruitVectorRenderer.CreateTodayClearedSeal(palette));
            }

            if (_store.IsFocusLocked && _store.IsIncenseCurtainOpen)
            {
                overlayRoot.Children.Add(VisualSpectaclesBuilder.CreateIncenseZenCurtain(
                    _store.FocusRemainingSeconds,
                    _store.FocusDurationMinutes,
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
                    animateLoop: !_headlessMode));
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
                    onClose: () => _store.SetOverdueTriageOpen(false)));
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
                    onOpenEveningReview: OpenEveningReviewDialog);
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
                onTapSolarTerm: OpenSealCabinetDialog);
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
                    Height = 22,
                    CornerRadius = new CornerRadius(11),
                    Background = OrchardTheme.Brush(palette.FruitTone(FruitKind.Lemon)),
                    BorderBrush = OrchardTheme.Brush(palette.FruitCat(FruitKind.Lemon), 0.55),
                    BorderThickness = new Thickness(0.9),
                    Padding = new Thickness(6, 0, 6, 0),
                    Margin = new Thickness(0, 0, 4, 0),
                    Child = lemonRow
                };
                tools.Children.Add(OrchardMotionHelpers.AttachMagneticPull(
                    OrchardTheme.CreateBareButton(
                        triagePill,
                        $"掀开 3D 景深扑克「清酸台」，极速分拣 {_store.OverdueTriageQueue.Count} 颗逾期柠檬",
                        onClick: () => _store.SetOverdueTriageOpen(!_store.IsOverdueTriageOpen)),
                    0.20, 2.2));
            }

            // 单机 / 联机同步状态呼吸灵动豆
            Color dotCol = (!string.IsNullOrEmpty(_store.SyncErrorBanner) || _store.FailedOutboxCount > 0)
                ? palette.FruitFill(FruitKind.Lemon)
                : (_store.StorageMode == StorageMode.Online ? OrchardTheme.Hex("#36B37E") : palette.StickCore);

            var modeInner = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            modeInner.Children.Add(new Ellipse
            {
                Width = 6,
                Height = 6,
                Fill = OrchardTheme.Brush(dotCol),
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(0, 0, 4, 0)
            });
            modeInner.Children.Add(new TextBlock
            {
                Text = _store.StorageMode == StorageMode.Online ? (_store.IsSyncing ? "同步…" : "联机") : "单机",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 10,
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
                    Margin = new Thickness(3, 0, 0, 0),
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
                    Margin = new Thickness(3, 0, 0, 0),
                    VerticalAlignment = VerticalAlignment.Center
                });
            }

            var modePill = new Border
            {
                Height = 22,
                CornerRadius = new CornerRadius(11),
                Background = OrchardTheme.Brush(palette.Card, 0.84),
                BorderBrush = OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(7, 0, 7, 0),
                Margin = new Thickness(0, 0, 4, 0),
                Child = modeInner
            };
            string modeTip = _store.SyncErrorBanner
                ?? (_store.StorageMode == StorageMode.Online
                    ? $"{_store.LastSyncText}（点击切换单机/联机）"
                    : "单机本地存储模式（点击添加网络存储或改本地目录）");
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
                    : WorkspaceCoordinator.WindowPinMode.FloatingTop)));

            // 磁吸贴边收合钮
            tools.Children.Add(CreateToolbarSquareButton(
                VectorIconKind.DockSidebar,
                palette.InkSoft,
                "磁吸贴边收合为 26pt 竹签呼吸条",
                palette,
                DockToNearestEdgeRibbon));

            // 展卷 / 折回月历钮
            tools.Children.Add(CreateToolbarSquareButton(
                isExpanded ? VectorIconKind.CollapseDiagonal : VectorIconKind.ExpandDiagonal,
                palette.InkSoft,
                isExpanded ? "折回紧凑日签贴纸（Ctrl+E）" : "展卷完整节气月历与四果果袋（Ctrl+E）",
                palette,
                ToggleCompactExpandedStage));

            // 存储与外观设置钮
            tools.Children.Add(CreateToolbarSquareButton(
                VectorIconKind.Gear,
                palette.InkSoft,
                "存储模式、外观氛围与版本设置（Ctrl+,）",
                palette,
                OpenSettingsDialog,
                isLast: true));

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
            bool isLast = false)
        {
            var box = new Border
            {
                Width = 22,
                Height = 22,
                CornerRadius = new CornerRadius(6),
                Background = OrchardTheme.Brush(palette.Card, 0.78),
                BorderBrush = OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(1),
                Margin = new Thickness(0, 0, isLast ? 0 : 4, 0),
                Child = OrchardTheme.CreateVectorIcon(icon, 11, iconColor)
            };
            return OrchardMotionHelpers.AttachMagneticPull(
                OrchardTheme.CreateBareButton(box, tooltip, onClick: onClick),
                0.22, 2.2);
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

            var listStack = new StackPanel { Orientation = Orientation.Vertical };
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
                    t => _store.ToggleComplete(t),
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
                    onInkBloom: () =>
                    {
                        string hex = captured.FruitKind?.DefaultColorHex() ?? captured.List?.Color ?? "#1E1B17";
                        _store.TriggerInkBloom(0.12, 0.64, hex);
                    },
                    onPinAsCountdown: () => _store.PinTaskAsCountdown(captured)));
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
                RebuildCardSurface(includeDropShadow: !_headlessMode);
            }
        }
    }
}
