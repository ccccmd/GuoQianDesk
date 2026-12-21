using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Threading;
using GuoQianDesk.Core.Models;
using GuoQianDesk.Core.Store;
using GuoQianDesk.Core.Time;
using GuoQianDesk.Windows.Views;

namespace GuoQianDesk.Windows.Interop
{
    /// <summary>
    /// Windows 双通道准点桌面提醒守护器（与 macOS `ReminderNotificationController.swift` 1:1 对应）：
    /// 1. 每 15 秒轮询本地 SQLite 到点未投递提醒；
    /// 2. 到点同步弹出右上角无焦点宣纸朱砂提醒浮签（支持 [✓ 完成] [+10分钟] [+1小时] [明早9点]）并投递系统托盘气泡通知。
    /// </summary>
    public sealed class ReminderNotificationController : IDisposable
    {
        private readonly WorkspaceCoordinator _store;
        private readonly TrayAndWin32Controller? _trayController;
        private readonly DispatcherTimer _pollTimer;
        private readonly System.Collections.Generic.List<(TaskItem Task, string Hm)> _pendingQueue = new();
        private FloatingReminderBannerWindow? _bannerWindow;

        public ReminderNotificationController(WorkspaceCoordinator store, TrayAndWin32Controller? trayController)
        {
            _store = store;
            _trayController = trayController;
            _store.ReminderFired += OnReminderFired;

            _pollTimer = new DispatcherTimer
            {
                Interval = TimeSpan.FromSeconds(15)
            };
            _pollTimer.Tick += (_, _) => _store.CheckDueRemindersNow();
            _pollTimer.Start();

            _store.CheckDueRemindersNow();
        }

        private void OnReminderFired(TaskItem task)
        {
            if (Application.Current == null) return;
            Application.Current.Dispatcher.BeginInvoke(new Action(() =>
            {
                string hm = TimeZoneHelper.Hm(task.ReminderAt ?? task.EffectiveIso, _store.ActiveTimeZone) ?? "准点";
                _trayController?.ShowReminderBalloonToast(
                    $"果签提醒 · {task.Title}",
                    $"时刻 {hm} · 可在右上角提醒浮签一键划毕或延后提醒");

                EnqueueOrShowFloatingBanner(task, hm);
            }));
        }

        private void EnqueueOrShowFloatingBanner(TaskItem task, string hm)
        {
            if (_bannerWindow != null && _bannerWindow.IsVisible)
            {
                if (_bannerWindow.ActiveRealTaskId == task.RealTaskId)
                    return;
                int existingIdx = _pendingQueue.FindIndex(q => q.Task.RealTaskId == task.RealTaskId);
                if (existingIdx >= 0)
                    _pendingQueue[existingIdx] = (task, hm);
                else
                    _pendingQueue.Add((task, hm));
                _bannerWindow.UpdateQueuedCount(_pendingQueue.Count);
                return;
            }

            PresentBannerNow(task, hm);
        }

        private void PresentBannerNow(TaskItem task, string hm)
        {
            var wa = _trayController?.GetActiveMonitorWorkAreaDip() ?? SystemParameters.WorkArea;
            _bannerWindow = new FloatingReminderBannerWindow(_store, task, hm, wa, _pendingQueue.Count);
            _bannerWindow.Closed += (_, _) =>
            {
                _bannerWindow = null;
                if (_pendingQueue.Count > 0)
                {
                    var next = _pendingQueue[0];
                    _pendingQueue.RemoveAt(0);
                    PresentBannerNow(next.Task, next.Hm);
                }
            };
            _bannerWindow.Show();
        }

        public void Dispose()
        {
            _pollTimer.Stop();
            _store.ReminderFired -= OnReminderFired;
            _pendingQueue.Clear();
            var active = _bannerWindow;
            _bannerWindow = null;
            active?.Close();
        }
    }

    internal sealed class FloatingReminderBannerWindow : Window
    {
        private readonly DispatcherTimer _autoCloseTimer;
        private readonly TextBlock _queueBadgeTb;
        private readonly Border _queueBadgePill;

        public int ActiveRealTaskId { get; }

        public FloatingReminderBannerWindow(
            WorkspaceCoordinator store,
            TaskItem task,
            string clockText,
            Rect workArea,
            int queuedMoreCount = 0)
        {
            ActiveRealTaskId = task.RealTaskId;
            Title = "果签准点提醒";
            Width = 346;
            SizeToContent = SizeToContent.Height;
            WindowStyle = WindowStyle.None;
            AllowsTransparency = true;
            Background = Brushes.Transparent;
            ResizeMode = ResizeMode.NoResize;
            ShowInTaskbar = false;
            ShowActivated = false;
            Topmost = true;
            WindowStartupLocation = WindowStartupLocation.Manual;

            Left = Math.Max(workArea.Left + 12, workArea.Right - Width - 16);
            Top = workArea.Top + 16;

            SourceInitialized += (_, _) =>
            {
                var hwnd = new WindowInteropHelper(this).Handle;
                TrayAndWin32Controller.HideFromAltTab(hwnd);
            };

            MouseLeftButtonDown += (_, e) =>
            {
                if (e.ButtonState == MouseButtonState.Pressed &&
                    !OrchardTheme.IsInteractiveElement(e.OriginalSource as DependencyObject))
                {
                    try { DragMove(); } catch { }
                }
            };

            _autoCloseTimer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(45) };
            _autoCloseTimer.Tick += (_, _) =>
            {
                _autoCloseTimer.Stop();
                Close();
            };
            _autoCloseTimer.Start();
            Closed += (_, _) => _autoCloseTimer.Stop();

            var palette = OrchardPalette.Resolve(store.CurrentTheme);
            var col = new StackPanel { Orientation = Orientation.Vertical, Margin = new Thickness(12, 10, 12, 10) };

            // 顶行：提醒标签 + 钟点 + 队列徽标 + 关闭
            var head = new Grid { Margin = new Thickness(0, 0, 0, 5) };
            head.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            head.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            head.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var badgeRow = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            badgeRow.Children.Add(OrchardTheme.CreateVectorIcon(VectorIconKind.BellAlert, 11, palette.Brand));
            badgeRow.Children.Add(new TextBlock
            {
                Text = $"果签准点提醒 · {clockText}",
                FontFamily = OrchardTheme.SerifFont,
                FontSize = 10.5,
                FontWeight = FontWeights.Bold,
                Foreground = OrchardTheme.Brush(palette.Brand),
                Margin = new Thickness(4, 0, 0, 0)
            });

            _queueBadgeTb = new TextBlock
            {
                FontFamily = OrchardTheme.MonoFont,
                FontSize = 9,
                FontWeight = FontWeights.Bold,
                Foreground = OrchardTheme.Brush(palette.OnBrand)
            };
            _queueBadgePill = new Border
            {
                CornerRadius = new CornerRadius(7),
                Background = OrchardTheme.Brush(palette.Brand),
                Padding = new Thickness(5, 1, 5, 1),
                Margin = new Thickness(6, 0, 0, 0),
                Child = _queueBadgeTb
            };
            UpdateQueuedCount(queuedMoreCount);
            badgeRow.Children.Add(_queueBadgePill);

            Grid.SetColumn(badgeRow, 0);
            head.Children.Add(badgeRow);

            var closeBtn = OrchardTheme.CreateBareButton(
                OrchardTheme.CreateVectorIcon(VectorIconKind.CloseX, 9.5, palette.InkFaint, 1.8),
                "关闭浮签",
                onClick: () =>
                {
                    store.DismissReminderAlert(task.RealTaskId);
                    Close();
                });
            Grid.SetColumn(closeBtn, 2);
            head.Children.Add(closeBtn);
            col.Children.Add(head);

            // 中行：果子徽章 + 待办标题
            var titleRow = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(0, 0, 0, 8)
            };
            FrameworkElement emblem = task.FruitKind is FruitKind fk
                ? FruitVectorRenderer.CreateFruitEmblem(fk, 16, FruitVisualMode.Flat, palette, solo: true, tiny: true)
                : FruitVectorRenderer.CreatePlainRingOrStamp(14, false, task.List?.Color, palette);
            emblem.Margin = new Thickness(0, 0, 6, 0);
            titleRow.Children.Add(emblem);
            titleRow.Children.Add(new TextBlock
            {
                Text = task.Title,
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 12,
                FontWeight = FontWeights.SemiBold,
                Foreground = OrchardTheme.Brush(palette.Ink),
                MaxWidth = 285,
                TextTrimming = TextTrimming.CharacterEllipsis
            });
            col.Children.Add(titleRow);

            // 底行：[✓ 完成] [+10分钟] [+1小时] [明早9点]
            var actions = new StackPanel { Orientation = Orientation.Horizontal };
            actions.Children.Add(CreateReminderActionPill("✓ 完成", palette, isPrimary: true, () =>
            {
                store.CompleteFromReminder(task);
                Close();
            }));
            actions.Children.Add(CreateReminderActionPill("+10分钟", palette, isPrimary: false, () =>
            {
                store.SnoozeReminder(task, 10);
                Close();
            }));
            actions.Children.Add(CreateReminderActionPill("+1小时", palette, isPrimary: false, () =>
            {
                store.SnoozeReminder(task, 60);
                Close();
            }));
            actions.Children.Add(CreateReminderActionPill("明早9点", palette, isPrimary: false, () =>
            {
                store.SnoozeReminderTomorrowMorning(task);
                Close();
            }));
            col.Children.Add(actions);

            var card = OrchardTheme.CreateXuanGlassCard(
                palette,
                store.CurrentTheme,
                0.97,
                OrchardRadius.M,
                col,
                trackHoverRim: false,
                includeDropShadow: true,
                visualIntensity: WorkspaceCoordinator.AmbientVisualIntensity.Subtle);
            card.BorderBrush = OrchardTheme.Brush(palette.Brand, 0.65);
            card.Margin = new Thickness(8);
            Content = card;
        }

        public void UpdateQueuedCount(int count)
        {
            if (count > 0)
            {
                _queueBadgeTb.Text = $"+{count} 待阅";
                _queueBadgePill.Visibility = Visibility.Visible;
            }
            else
            {
                _queueBadgePill.Visibility = Visibility.Collapsed;
            }
        }

        private static FrameworkElement CreateReminderActionPill(string text, OrchardPalette palette, bool isPrimary, Action onClick)
        {
            var pill = new Border
            {
                CornerRadius = new CornerRadius(10),
                Background = OrchardTheme.Brush(isPrimary ? palette.Brand : palette.CardRaised),
                BorderBrush = OrchardTheme.Brush(isPrimary ? palette.Brand : palette.LineStrong),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(8, 3, 8, 3),
                Margin = new Thickness(0, 0, 5, 0),
                Child = new TextBlock
                {
                    Text = text,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10,
                    FontWeight = isPrimary ? FontWeights.Bold : FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(isPrimary ? palette.OnBrand : palette.InkSoft)
                }
            };
            return OrchardTheme.CreateBareButton(pill, text, onClick: onClick);
        }
    }
}
