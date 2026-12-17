using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Effects;
using System.Windows.Media.Imaging;
using System.Windows.Shapes;
using System.Windows.Threading;
using GuoQianDesk.Core.Models;
using GuoQianDesk.Core.Store;
using GuoQianDesk.Core.Time;
using GuoQianDesk.Windows.Interop;
using Microsoft.Win32;
using IoPath = System.IO.Path;
using ShapesPath = System.Windows.Shapes.Path;
using TaskStatus = GuoQianDesk.Core.Models.TaskStatus;

namespace GuoQianDesk.Windows.Views
{
    /// <summary>
    /// 跨区物理钟摆拖拽排期会话：
    /// 实时解算拖拽水平瞬时速度对应的钟摆倾角（-14° ~ +14°），并检测周历/月历日期格与十二时辰光轴 15m 磁吸落点。
    /// </summary>
    public sealed class StickerDragSessionWpf
    {
        public readonly record struct TimelineClockSlot(string DayYmd, int Hour, int QuarterMinute)
        {
            public string FormattedClock => $"{Hour:D2}:{QuarterMinute:D2}";
        }

        private readonly List<(string Ymd, Border CellBorder, Brush NormalBorder, Thickness NormalThickness)> _dayTargets = new();
        private FrameworkElement? _timelineHitBox;
        private Border? _timelineOuterCard;
        private TextBlock? _timelineLiveHint;
        private string _timelineDayYmd = "";

        private Canvas? _ghostOverlayCanvas;
        private Border? _ghostCard;
        private RotateTransform? _ghostRotate;
        private TextBlock? _ghostSubHint;

        private Point _lastPt;
        private DateTime _lastSampleUtc;
        private double _pendulumDeg;

        public TaskItem? DraggingTask { get; private set; }
        public string? HoveredDayYmd { get; private set; }
        public TimelineClockSlot? HoveredClockSlot { get; private set; }

        public void ResetTargets()
        {
            _dayTargets.Clear();
            _timelineHitBox = null;
            _timelineOuterCard = null;
            _timelineLiveHint = null;
        }

        public void AttachOverlayCanvas(Canvas canvas)
        {
            _ghostOverlayCanvas = canvas;
        }

        public void RegisterDayCell(string ymd, Border cellBorder)
        {
            _dayTargets.Add((ymd, cellBorder, cellBorder.BorderBrush, cellBorder.BorderThickness));
        }

        public void RegisterTimeline(string dayYmd, FrameworkElement hitBox, Border outerCard, TextBlock liveHint)
        {
            _timelineDayYmd = dayYmd;
            _timelineHitBox = hitBox;
            _timelineOuterCard = outerCard;
            _timelineLiveHint = liveHint;
        }

        public static TimelineClockSlot ComputeClockSlot(
            double localX,
            double totalWidth,
            string dayYmd,
            int startHour = 8,
            int endHour = 22)
        {
            double usableLeft = 10.0;
            double usableW = Math.Max(1.0, totalWidth - 20.0);
            double ratio = Math.Clamp((localX - usableLeft) / usableW, 0.0, 1.0);
            double spanMins = (endHour - startHour) * 60.0;
            int rawOffset = (int)Math.Round(ratio * spanMins);
            int snappedOffset = ((rawOffset + 7) / 15) * 15;
            int totalMins = Math.Clamp(startHour * 60 + snappedOffset, startHour * 60, endHour * 60);
            int h = Math.Min(23, totalMins / 60);
            int q = ((totalMins % 60) / 15) * 15;
            return new TimelineClockSlot(dayYmd, h, q);
        }

        public void BeginDrag(TaskItem task, FrameworkElement cardRoot, Point ptInCard, OrchardPalette palette)
        {
            DraggingTask = task;
            _lastPt = ptInCard;
            _lastSampleUtc = DateTime.UtcNow;
            _pendulumDeg = 0;

            if (_ghostOverlayCanvas == null) return;
            _ghostOverlayCanvas.Children.Clear();

            var row = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            FrameworkElement icon = task.FruitKind is FruitKind fk
                ? FruitVectorRenderer.CreateFruitEmblem(fk, 15, FruitVisualMode.Flat, palette, solo: true, tiny: true)
                : FruitVectorRenderer.CreatePlainRingOrStamp(14, false, task.List?.Color, palette);
            icon.Margin = new Thickness(0, 0, 5, 0);
            row.Children.Add(icon);
            row.Children.Add(new TextBlock
            {
                Text = task.Title,
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 11.5,
                FontWeight = FontWeights.SemiBold,
                Foreground = OrchardTheme.Brush(palette.Ink),
                MaxWidth = 165,
                TextTrimming = TextTrimming.CharacterEllipsis
            });

            _ghostSubHint = new TextBlock
            {
                Text = "拖入上方日历格或辰光轴排期",
                FontFamily = OrchardTheme.MonoFont,
                FontSize = 9.5,
                FontWeight = FontWeights.Bold,
                Foreground = OrchardTheme.Brush(palette.Brand),
                Margin = new Thickness(0, 2, 0, 0)
            };

            var col = new StackPanel { Orientation = Orientation.Vertical };
            col.Children.Add(row);
            col.Children.Add(_ghostSubHint);

            _ghostRotate = new RotateTransform(0);
            Color accent = task.FruitKind is FruitKind af ? palette.FruitCat(af) : palette.Brand;
            _ghostCard = new Border
            {
                CornerRadius = new CornerRadius(OrchardRadius.S),
                Background = OrchardTheme.Brush(palette.CardRaised, 0.96),
                BorderBrush = OrchardTheme.Brush(accent),
                BorderThickness = new Thickness(1.4),
                Padding = new Thickness(9, 6, 9, 6),
                RenderTransformOrigin = new Point(0.5, 0.0),
                RenderTransform = _ghostRotate,
                IsHitTestVisible = false,
                Effect = new DropShadowEffect
                {
                    Color = Colors.Black,
                    Opacity = palette.IsDark ? 0.48 : 0.20,
                    BlurRadius = 12,
                    ShadowDepth = 4
                },
                Child = col
            };

            _ghostOverlayCanvas.Children.Add(_ghostCard);
            UpdateDrag(cardRoot, ptInCard, palette);
        }

        public void UpdateDrag(FrameworkElement cardRoot, Point ptInCard, OrchardPalette palette)
        {
            if (DraggingTask == null || _ghostCard == null) return;

            var now = DateTime.UtcNow;
            double dt = Math.Max(0.008, (now - _lastSampleUtc).TotalSeconds);
            double vx = (ptInCard.X - _lastPt.X) / dt;
            double targetDeg = Math.Clamp(-vx * 0.022, -14.0, 14.0);
            _pendulumDeg = _pendulumDeg * 0.62 + targetDeg * 0.38;
            if (_ghostRotate != null && !OrchardTheme.ReduceMotion)
                _ghostRotate.Angle = _pendulumDeg;

            _lastPt = ptInCard;
            _lastSampleUtc = now;

            Canvas.SetLeft(_ghostCard, Math.Max(4, ptInCard.X - 75));
            Canvas.SetTop(_ghostCard, Math.Max(4, ptInCard.Y - 26));

            // 1. 检测十二时辰刻度轴命中
            HoveredClockSlot = null;
            if (_timelineHitBox != null && _timelineHitBox.IsLoaded && _timelineHitBox.ActualWidth > 20)
            {
                var tlTopLeft = _timelineHitBox.TranslatePoint(new Point(0, 0), cardRoot);
                var tlRect = new Rect(tlTopLeft.X - 4, tlTopLeft.Y - 6, _timelineHitBox.ActualWidth + 8, _timelineHitBox.ActualHeight + 12);
                if (tlRect.Contains(ptInCard))
                {
                    var slot = ComputeClockSlot(ptInCard.X - tlTopLeft.X, _timelineHitBox.ActualWidth, _timelineDayYmd);
                    HoveredClockSlot = slot;
                    if (_timelineOuterCard != null)
                        _timelineOuterCard.BorderBrush = OrchardTheme.Brush(palette.Brand);
                    if (_timelineLiveHint != null)
                    {
                        _timelineLiveHint.Text = $"磁吸落点 {slot.FormattedClock}";
                        _timelineLiveHint.Foreground = OrchardTheme.Brush(palette.Brand);
                    }
                    if (_ghostSubHint != null)
                        _ghostSubHint.Text = $"落入辰光 {slot.FormattedClock}（15m 磁吸）";
                    ClearDayCellHighlights();
                    HoveredDayYmd = null;
                    return;
                }
            }

            if (_timelineOuterCard != null)
                _timelineOuterCard.BorderBrush = OrchardTheme.Brush(palette.Line);
            if (_timelineLiveHint != null)
            {
                _timelineLiveHint.Text = "拖入果签按 15m 排钟点";
                _timelineLiveHint.Foreground = OrchardTheme.Brush(palette.InkFaint);
            }

            // 2. 检测日历日期格命中
            string? hitYmd = null;
            foreach (var (ymd, border, normalBrush, normalThick) in _dayTargets)
            {
                if (!border.IsLoaded || border.ActualWidth <= 2) continue;
                var cellOrigin = border.TranslatePoint(new Point(0, 0), cardRoot);
                var rect = new Rect(cellOrigin.X, cellOrigin.Y, border.ActualWidth, border.ActualHeight);
                if (hitYmd == null && rect.Contains(ptInCard))
                {
                    hitYmd = ymd;
                    border.BorderBrush = OrchardTheme.Brush(palette.Brand);
                    border.BorderThickness = new Thickness(1.6);
                }
                else
                {
                    border.BorderBrush = normalBrush;
                    border.BorderThickness = normalThick;
                }
            }

            HoveredDayYmd = hitYmd;
            if (_ghostSubHint != null)
            {
                _ghostSubHint.Text = hitYmd != null
                    ? $"改期至 {hitYmd}"
                    : "拖入上方日历格或辰光轴排期";
            }
        }

        private void ClearDayCellHighlights()
        {
            foreach (var (_, border, normalBrush, normalThick) in _dayTargets)
            {
                border.BorderBrush = normalBrush;
                border.BorderThickness = normalThick;
            }
        }

        public void EndDrag(WorkspaceCoordinator store, FrameworkElement cardRoot, Point ptInCard)
        {
            var task = DraggingTask;
            var slot = HoveredClockSlot;
            var day = HoveredDayYmd;

            DraggingTask = null;
            HoveredClockSlot = null;
            HoveredDayYmd = null;
            ClearDayCellHighlights();
            _ghostOverlayCanvas?.Children.Clear();

            if (task == null) return;
            double normX = ptInCard.X / Math.Max(1.0, cardRoot.ActualWidth);
            double normY = ptInCard.Y / Math.Max(1.0, cardRoot.ActualHeight);
            string colorHex = task.FruitKind?.DefaultColorHex() ?? task.List?.Color ?? "#C23A2E";

            if (slot.HasValue)
            {
                if (store.ScheduleTaskAtClock(task, slot.Value.DayYmd, slot.Value.Hour, slot.Value.QuarterMinute))
                    store.TriggerInkBloom(normX, normY, colorHex);
            }
            else if (!string.IsNullOrEmpty(day))
            {
                if (store.ScheduleTaskOnDate(task, day))
                    store.TriggerInkBloom(normX, normY, colorHex);
            }
        }
    }

    /// <summary>
    /// `GuoQianDesk v2.1.0` Windows WPF 高燃视觉奇观与空间交互组件总成（与 macOS SwiftUI 1:1 同构）。
    /// </summary>
    public static class VisualSpectaclesBuilder
    {
        // =====================================================================
        // 1. 08:00–22:00 十二时辰刻度光轴（Daylight Timeline）
        // =====================================================================
        public static FrameworkElement CreateDaylightTimeline(
            string dayYmd,
            bool isToday,
            IReadOnlyList<TaskItem> tasks,
            TimeZoneInfo timeZone,
            OrchardPalette palette,
            StickerDragSessionWpf? dragSession,
            Action onSwitchToCalendar,
            Action<TaskItem> onSelectTask)
        {
            const int startHour = 8;
            const int endHour = 22;
            (int Hour, string Branch)[] ticks =
            {
                (8, "辰"), (10, "巳"), (12, "午"), (14, "未"), (16, "申"), (18, "酉"), (20, "戌"), (22, "亥")
            };

            var col = new StackPanel { Orientation = Orientation.Vertical };

            // 顶栏
            var topGrid = new Grid { Margin = new Thickness(0, 0, 0, 4) };
            topGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            topGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            topGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var titleStack = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            titleStack.Children.Add(OrchardTheme.CreateVectorIcon(VectorIconKind.SunDay, 11, palette.Brand));
            titleStack.Children.Add(new TextBlock
            {
                Text = "十二时辰光轴",
                FontFamily = OrchardTheme.SerifFont,
                FontSize = 11,
                FontWeight = FontWeights.Bold,
                Foreground = OrchardTheme.Brush(palette.Ink),
                Margin = new Thickness(4, 0, 6, 0),
                VerticalAlignment = VerticalAlignment.Center
            });
            Grid.SetColumn(titleStack, 0);
            topGrid.Children.Add(titleStack);

            var liveHintTb = new TextBlock
            {
                Text = "拖入果签按 15m 排钟点",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 9.5,
                FontWeight = FontWeights.Medium,
                Foreground = OrchardTheme.Brush(palette.InkFaint),
                VerticalAlignment = VerticalAlignment.Center,
                TextTrimming = TextTrimming.CharacterEllipsis
            };
            Grid.SetColumn(liveHintTb, 1);
            topGrid.Children.Add(liveHintTb);

            var backPill = new Border
            {
                CornerRadius = new CornerRadius(9),
                Background = OrchardTheme.Brush(palette.TrayBg),
                BorderBrush = OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(6.5, 2, 6.5, 2),
                Child = new TextBlock
                {
                    Text = "周历",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 9.5,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(palette.InkSoft)
                }
            };
            var backBtn = OrchardTheme.CreateBareButton(backPill, "切回折页日历视图", onClick: onSwitchToCalendar);
            Grid.SetColumn(backBtn, 2);
            topGrid.Children.Add(backBtn);
            col.Children.Add(topGrid);

            // 刻度舞台画布（自适应宽度）
            var scaleHost = new TimelineScaleCanvas(dayYmd, isToday, tasks, timeZone, palette, ticks, startHour, endHour, liveHintTb, onSelectTask)
            {
                Height = 40
            };
            col.Children.Add(scaleHost);

            var outer = new Border
            {
                CornerRadius = new CornerRadius(OrchardRadius.M),
                Background = OrchardTheme.Brush(palette.Card, 0.82),
                BorderBrush = OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(8, 6, 8, 6),
                Child = col
            };

            dragSession?.RegisterTimeline(dayYmd, scaleHost, outer, liveHintTb);
            return outer;
        }

        private sealed class TimelineScaleCanvas : Canvas
        {
            private readonly string _dayYmd;
            private readonly bool _isToday;
            private readonly IReadOnlyList<TaskItem> _tasks;
            private readonly TimeZoneInfo _tz;
            private readonly OrchardPalette _palette;
            private readonly (int Hour, string Branch)[] _ticks;
            private readonly int _startHour;
            private readonly int _endHour;
            private readonly TextBlock _hintTb;
            private readonly Action<TaskItem> _onSelectTask;

            public TimelineScaleCanvas(
                string dayYmd,
                bool isToday,
                IReadOnlyList<TaskItem> tasks,
                TimeZoneInfo tz,
                OrchardPalette palette,
                (int Hour, string Branch)[] ticks,
                int startHour,
                int endHour,
                TextBlock hintTb,
                Action<TaskItem> onSelectTask)
            {
                _dayYmd = dayYmd;
                _isToday = isToday;
                _tasks = tasks;
                _tz = tz;
                _palette = palette;
                _ticks = ticks;
                _startHour = startHour;
                _endHour = endHour;
                _hintTb = hintTb;
                _onSelectTask = onSelectTask;
                Background = Brushes.Transparent;
                SizeChanged += (_, _) => RebuildChildren();
            }

            private void RebuildChildren()
            {
                Children.Clear();
                double w = ActualWidth;
                if (w <= 30) return;

                double leftPad = 10.0;
                double usableW = Math.Max(1.0, w - 20.0);

                // 1. 昼夜冷暖渐变底轨
                var trackGrad = new LinearGradientBrush
                {
                    StartPoint = new Point(0, 0.5),
                    EndPoint = new Point(1, 0.5),
                    GradientStops = new GradientStopCollection
                    {
                        new GradientStop(OrchardTheme.WithAlpha(_palette.FruitFill(FruitKind.Lemon), 0.25), 0.0),
                        new GradientStop(OrchardTheme.WithAlpha(_palette.Brand, 0.22), 0.55),
                        new GradientStop(OrchardTheme.WithAlpha(_palette.InkFaint, 0.24), 1.0)
                    }
                };
                var track = new Border
                {
                    Width = usableW,
                    Height = 3,
                    CornerRadius = new CornerRadius(1.5),
                    Background = trackGrad
                };
                SetLeft(track, leftPad);
                SetTop(track, 15.5);
                Children.Add(track);

                // 2. 时辰刻度与汉字支辰
                foreach (var (hr, branch) in _ticks)
                {
                    double frac = (hr - _startHour) / (double)(_endHour - _startHour);
                    double tx = leftPad + usableW * frac;

                    var tickLine = new Rectangle
                    {
                        Width = 1,
                        Height = 6,
                        Fill = OrchardTheme.Brush(_palette.LineStrong)
                    };
                    SetLeft(tickLine, tx - 0.5);
                    SetTop(tickLine, 14);
                    Children.Add(tickLine);

                    var numTb = new TextBlock
                    {
                        Text = $"{hr:D2}·{branch}",
                        FontFamily = OrchardTheme.MonoFont,
                        FontSize = 8.2,
                        Foreground = OrchardTheme.Brush(_palette.InkFaint)
                    };
                    SetLeft(numTb, tx - 11);
                    SetTop(numTb, 23);
                    Children.Add(numTb);
                }

                // 3. 当前时刻朱砂日晷光针
                var wpNow = TimeZoneHelper.GetWallParts(DateTimeOffset.UtcNow, _tz);
                int nowMins = wpNow.Hour * 60 + wpNow.Minute;
                if (_isToday && nowMins >= _startHour * 60 && nowMins <= _endHour * 60)
                {
                    double nowFrac = (nowMins - _startHour * 60) / (double)((_endHour - _startHour) * 60);
                    double nx = leftPad + usableW * nowFrac;

                    var halo = new Ellipse
                    {
                        Width = 11,
                        Height = 11,
                        Fill = OrchardTheme.Brush(_palette.Brand, 0.22),
                        IsHitTestVisible = false
                    };
                    SetLeft(halo, nx - 5.5);
                    SetTop(halo, 2.5);
                    Children.Add(halo);

                    var needle = new Rectangle
                    {
                        Width = 1.5,
                        Height = 20,
                        Fill = OrchardTheme.Brush(_palette.Brand),
                        IsHitTestVisible = false
                    };
                    SetLeft(needle, nx - 0.75);
                    SetTop(needle, 5);
                    Children.Add(needle);

                    var head = new Ellipse
                    {
                        Width = 5,
                        Height = 5,
                        Fill = OrchardTheme.Brush(_palette.Brand),
                        IsHitTestVisible = false
                    };
                    SetLeft(head, nx - 2.5);
                    SetTop(head, 5.5);
                    Children.Add(head);
                }

                // 4. 当日带钟点果签珠
                var timed = new List<(TaskItem Task, int Mins, string Label)>();
                foreach (var t in _tasks)
                {
                    if (TimeZoneHelper.ParseIso(t.EffectiveIso, _tz) is not DateTimeOffset dt) continue;
                    var p = TimeZoneHelper.GetWallParts(dt, _tz);
                    if (p.Hour == 0 && p.Minute == 0) continue;
                    timed.Add((t, p.Hour * 60 + p.Minute, $"{p.Hour:D2}:{p.Minute:D2}"));
                }
                timed.Sort((a, b) => a.Mins.CompareTo(b.Mins));

                double[] lastFracByLane = { -1.0, -1.0 };
                double spanMins = (_endHour - _startHour) * 60.0;
                foreach (var item in timed)
                {
                    int clamped = Math.Clamp(item.Mins, _startHour * 60, _endHour * 60);
                    double frac = (clamped - _startHour * 60) / spanMins;
                    int lane = (frac - lastFracByLane[0] < 0.075 && frac - lastFracByLane[1] >= 0.075) ? 1 : 0;
                    lastFracByLane[lane] = frac;

                    bool done = item.Task.Status == TaskStatus.Done;
                    FrameworkElement beadVisual = item.Task.FruitKind is FruitKind fk
                        ? FruitVectorRenderer.CreateFruitEmblem(fk, 13.5, done ? FruitVisualMode.Flat : FruitVisualMode.Line, _palette, solo: true, tiny: true)
                        : FruitVectorRenderer.CreatePlainRingOrStamp(12, done, item.Task.List?.Color, _palette);

                    var captured = item.Task;
                    string label = $"{item.Label} · {captured.Title}";
                    var btn = OrchardTheme.CreateBareButton(beadVisual, label, onClick: () => _onSelectTask(captured));
                    btn.MouseEnter += (_, _) =>
                    {
                        _hintTb.Text = label;
                        _hintTb.Foreground = OrchardTheme.Brush(_palette.InkSoft);
                    };
                    btn.MouseLeave += (_, _) =>
                    {
                        _hintTb.Text = "拖入果签按 15m 排钟点";
                        _hintTb.Foreground = OrchardTheme.Brush(_palette.InkFaint);
                    };

                    SetLeft(btn, leftPad + usableW * frac - 6.8);
                    SetTop(btn, lane == 0 ? 4.0 : 13.0);
                    Children.Add(btn);
                }
            }
        }

        // =====================================================================
        // 2. 「宋式焚香」26 节点可破风拨烟流体专注幕 & `186×38` 迷你燃香浮囊
        // =====================================================================
        public static FrameworkElement CreateIncenseZenCurtain(
            int remainingSeconds,
            int durationMinutes,
            string? boundTaskTitle,
            OrchardPalette palette,
            Action onCollapseCurtain,
            Action? onShrinkToPill,
            Action onUnlockStop,
            bool animateLoop = true)
        {
            return new IncenseZenCurtainControl(
                remainingSeconds,
                durationMinutes,
                boundTaskTitle,
                palette,
                onCollapseCurtain,
                onShrinkToPill,
                onUnlockStop,
                animateLoop);
        }

        private sealed class IncenseZenCurtainControl : Border
        {
            private readonly IncenseSmokeSurface _smokeSurface;
            private readonly TextBlock _countdownTb;
            private readonly TextBlock _captionTb;
            private bool _hasSwept;

            public IncenseZenCurtainControl(
                int remainingSeconds,
                int durationMinutes,
                string? boundTaskTitle,
                OrchardPalette palette,
                Action onCollapseCurtain,
                Action? onShrinkToPill,
                Action onUnlockStop,
                bool animateLoop)
            {
                CornerRadius = new CornerRadius(OrchardRadius.L);
                Background = OrchardTheme.Brush(palette.Bg, 0.96);
                BorderBrush = OrchardTheme.Brush(palette.LineStrong);
                BorderThickness = new Thickness(1);
                Margin = new Thickness(6);

                double totalSec = Math.Max(60.0, durationMinutes * 60.0);
                double burnRatio = Math.Clamp(remainingSeconds / totalSec, 0.04, 1.0);

                var rootGrid = new Grid();
                _smokeSurface = new IncenseSmokeSurface(burnRatio, palette, animateLoop);
                rootGrid.Children.Add(_smokeSurface);

                var uiGrid = new Grid { Margin = new Thickness(14) };
                uiGrid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
                uiGrid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
                uiGrid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
                uiGrid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });

                // 顶部控制栏
                var topBar = new Grid();
                topBar.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                topBar.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                topBar.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                var collapsePill = BuildCurtainPill("收幕看签", palette.InkSoft, palette.Card, palette.Line);
                var collapseBtn = OrchardTheme.CreateBareButton(collapsePill, "收起焚香幕返回列表", onClick: onCollapseCurtain);
                Grid.SetColumn(collapseBtn, 0);
                topBar.Children.Add(collapseBtn);

                if (onShrinkToPill != null)
                {
                    var shrinkPill = BuildCurtainPill("缩为浮囊", palette.Brand, palette.BrandSoft, OrchardTheme.WithAlpha(palette.Brand, 0.45));
                    var shrinkBtn = OrchardTheme.CreateBareButton(shrinkPill, "收缩为 186×38 迷你燃香悬浮胶囊", onClick: onShrinkToPill);
                    Grid.SetColumn(shrinkBtn, 2);
                    topBar.Children.Add(shrinkBtn);
                }
                Grid.SetRow(topBar, 0);
                uiGrid.Children.Add(topBar);

                // 倒计时与守炉题款
                var titleCol = new StackPanel
                {
                    Orientation = Orientation.Vertical,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    Margin = new Thickness(0, 8, 0, 0),
                    IsHitTestVisible = false
                };
                _countdownTb = new TextBlock
                {
                    Text = $"{remainingSeconds / 60:D2}:{remainingSeconds % 60:D2}",
                    FontFamily = OrchardTheme.MonoFont,
                    FontSize = 28,
                    FontWeight = FontWeights.Bold,
                    Foreground = OrchardTheme.Brush(palette.Ink),
                    HorizontalAlignment = HorizontalAlignment.Center
                };
                titleCol.Children.Add(_countdownTb);

                titleCol.Children.Add(new TextBlock
                {
                    Text = !string.IsNullOrWhiteSpace(boundTaskTitle) ? $"守炉一事 · {boundTaskTitle}" : "一炷清香 · 敛思守常",
                    FontFamily = OrchardTheme.SerifFont,
                    FontSize = 12,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(!string.IsNullOrWhiteSpace(boundTaskTitle) ? palette.Brand : palette.InkSoft),
                    HorizontalAlignment = HorizontalAlignment.Center,
                    TextTrimming = TextTrimming.CharacterEllipsis,
                    MaxWidth = 310,
                    Margin = new Thickness(0, 3, 0, 2)
                });

                _captionTb = new TextBlock
                {
                    Text = $"移过青烟可拂风拨云 · 已燃 {(int)Math.Round((1.0 - burnRatio) * 100)}%",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 9.5,
                    FontWeight = FontWeights.Medium,
                    Foreground = OrchardTheme.Brush(palette.InkFaint),
                    HorizontalAlignment = HorizontalAlignment.Center
                };
                titleCol.Children.Add(_captionTb);
                Grid.SetRow(titleCol, 1);
                uiGrid.Children.Add(titleCol);

                // 底部熄香按钮
                var stopPill = BuildCurtainPill("熄香结束专注", palette.InkSoft, palette.Card, palette.Line);
                var stopBtn = OrchardTheme.CreateBareButton(stopPill, "结束本轮专注计时", onClick: onUnlockStop);
                stopBtn.HorizontalAlignment = HorizontalAlignment.Center;
                Grid.SetRow(stopBtn, 3);
                uiGrid.Children.Add(stopBtn);

                rootGrid.Children.Add(uiGrid);
                Child = rootGrid;

                MouseMove += (_, e) =>
                {
                    _smokeSurface.UpdateCursor(e.GetPosition(_smokeSurface));
                    if (!_hasSwept)
                    {
                        _hasSwept = true;
                        _captionTb.Text = "清风拂烟 · 万虑澄明";
                    }
                };
                MouseLeave += (_, _) => _smokeSurface.UpdateCursor(null);
            }

            private static Border BuildCurtainPill(string text, Color fg, Color bg, Color border)
            {
                return new Border
                {
                    CornerRadius = new CornerRadius(11),
                    Background = OrchardTheme.Brush(bg, 0.90),
                    BorderBrush = OrchardTheme.Brush(border),
                    BorderThickness = new Thickness(1),
                    Padding = new Thickness(9, 3.5, 9, 3.5),
                    Child = new TextBlock
                    {
                        Text = text,
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 10.5,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = OrchardTheme.Brush(fg)
                    }
                };
            }
        }

        private sealed class IncenseSmokeSurface : FrameworkElement
        {
            private const int NodeCount = 26;
            private const int RibbonCount = 3;

            private readonly double[,] _dx = new double[RibbonCount, NodeCount];
            private readonly double[,] _vx = new double[RibbonCount, NodeCount];
            private readonly double _burnRatio;
            private readonly OrchardPalette _palette;
            private readonly bool _animateLoop;

            private DispatcherTimer? _timer;
            private double _simTime = 1.6;
            private Point? _cursorPos;
            private double _cursorVelX;
            private DateTime _lastCursorUtc;

            public IncenseSmokeSurface(double burnRatio, OrchardPalette palette, bool animateLoop)
            {
                _burnRatio = burnRatio;
                _palette = palette;
                _animateLoop = animateLoop && !OrchardTheme.ReduceMotion;
                ClipToBounds = true;

                // 预热 22 步流体对流，确保首帧及 2x 离屏渲染即呈现优美袅袅三缕青烟
                for (int step = 0; step < 22; step++)
                {
                    _simTime += 0.035;
                    StepPhysics(0.035, 200.0, 260.0);
                }

                if (_animateLoop)
                {
                    Loaded += (_, _) =>
                    {
                        _timer = new DispatcherTimer(DispatcherPriority.Render) { Interval = TimeSpan.FromMilliseconds(28) };
                        _timer.Tick += (_, _) =>
                        {
                            _simTime += 0.028;
                            InvalidateVisual();
                        };
                        _timer.Start();
                    };
                    Unloaded += (_, _) => _timer?.Stop();
                }
            }

            public void UpdateCursor(Point? pt)
            {
                var now = DateTime.UtcNow;
                if (pt.HasValue)
                {
                    if (_cursorPos.HasValue)
                    {
                        double dt = Math.Max(0.008, (now - _lastCursorUtc).TotalSeconds);
                        double rawVx = (pt.Value.X - _cursorPos.Value.X) / dt;
                        _cursorVelX = _cursorVelX * 0.55 + Math.Clamp(rawVx, -900.0, 900.0) * 0.45;
                    }
                    _cursorPos = pt;
                    _lastCursorUtc = now;
                }
                else
                {
                    _cursorPos = null;
                    _cursorVelX = 0;
                }
            }

            private void StepPhysics(double dt, double originX, double spanH)
            {
                if ((DateTime.UtcNow - _lastCursorUtc).TotalSeconds > 0.09)
                    _cursorVelX *= 0.82;

                double emberY = spanH + 72.0;

                for (int r = 0; r < RibbonCount; r++)
                {
                    double phase = r * 1.45;
                    double ribbonSpread = (r - 1) * 5.5;
                    _dx[r, 0] = 0;
                    _vx[r, 0] = 0;

                    for (int i = 1; i < NodeCount; i++)
                    {
                        double frac = i / (double)(NodeCount - 1);
                        double nodeY = emberY - spanH * frac;

                        double naturalSway = (Math.Sin(_simTime * 1.35 - frac * 5.2 + phase) * 14.0
                            + Math.Cos(_simTime * 0.88 - frac * 3.4 - phase * 0.7) * 7.5) * Math.Pow(frac, 0.85)
                            + ribbonSpread * frac;

                        double advectedTarget = naturalSway * 0.62 + _dx[r, i - 1] * 0.38;
                        double force = (advectedTarget - _dx[r, i]) * 11.5;

                        if (_cursorPos is Point cPt)
                        {
                            double curX = originX + _dx[r, i];
                            double distX = curX - cPt.X;
                            double distY = nodeY - cPt.Y;
                            double dist = Math.Sqrt(distX * distX + distY * distY);
                            const double windRadius = 76.0;
                            if (dist < windRadius)
                            {
                                double falloff = Math.Pow(1.0 - dist / windRadius, 1.8);
                                double radialSign = distX >= 0 ? 1.0 : -1.0;
                                double radialPush = radialSign * 420.0 * falloff;
                                double windSweep = _cursorVelX * 1.35 * falloff;
                                double swirl = (distY / windRadius) * 210.0 * falloff * (r == 1 ? -1.0 : 1.0);
                                force += radialPush + windSweep + swirl;
                            }
                        }

                        _vx[r, i] = (_vx[r, i] + force * dt) * Math.Pow(0.14, dt);
                        _dx[r, i] = Math.Clamp(_dx[r, i] + _vx[r, i] * dt, -135.0, 135.0);
                    }
                }
            }

            protected override void OnRender(DrawingContext dc)
            {
                double w = ActualWidth;
                double h = ActualHeight;
                if (w <= 40 || h <= 120) return;

                double cx = w * 0.5;
                double censerBaseY = h - 52.0;
                double stickBottomY = censerBaseY - 20.0;
                double maxStickH = Math.Min(108.0, h * 0.25);
                double curStickH = Math.Max(16.0, maxStickH * _burnRatio);
                var emberTip = new Point(cx, stickBottomY - curStickH);
                double smokeTopY = 74.0;
                double spanH = Math.Max(40.0, emberTip.Y - smokeTopY);

                if (_animateLoop)
                    StepPhysics(0.028, cx, spanH);

                // A. 三缕二次贝塞尔水墨青烟
                double[] widths = { 2.4, 5.4, 3.4 };
                double[] alphas = _palette.IsDark ? new[] { 0.30, 0.17, 0.23 } : new[] { 0.25, 0.14, 0.20 };
                Color smokeBaseCol = _palette.IsDark ? OrchardTheme.Hex("#DFD5C5") : OrchardTheme.Hex("#585248");

                for (int r = 0; r < RibbonCount; r++)
                {
                    var pts = new Point[NodeCount];
                    for (int i = 0; i < NodeCount; i++)
                    {
                        double frac = i / (double)(NodeCount - 1);
                        pts[i] = new Point(cx + _dx[r, i], emberTip.Y - spanH * frac);
                    }

                    var sg = new StreamGeometry();
                    using (var ctx = sg.Open())
                    {
                        ctx.BeginFigure(pts[0], isFilled: false, isClosed: false);
                        for (int i = 1; i < NodeCount - 1; i++)
                        {
                            var mid = new Point((pts[i].X + pts[i + 1].X) * 0.5, (pts[i].Y + pts[i + 1].Y) * 0.5);
                            ctx.QuadraticBezierTo(pts[i], mid, isStroked: true, isSmoothJoin: true);
                        }
                        ctx.LineTo(pts[NodeCount - 1], isStroked: true, isSmoothJoin: true);
                    }
                    sg.Freeze();

                    var smokeGrad = new LinearGradientBrush(
                        OrchardTheme.WithAlpha(smokeBaseCol, alphas[r] * 1.15),
                        OrchardTheme.WithAlpha(smokeBaseCol, 0.01),
                        new Point(0.5, 1.0),
                        new Point(0.5, 0.0));
                    smokeGrad.Freeze();

                    var pen = new Pen(smokeGrad, widths[r])
                    {
                        StartLineCap = PenLineCap.Round,
                        EndLineCap = PenLineCap.Round,
                        LineJoin = PenLineJoin.Round
                    };
                    pen.Freeze();
                    dc.DrawGeometry(null, pen, sg);
                }

                // B. 檀香木柱、白灰小帽与呼吸火星
                var stickPen = new Pen(OrchardTheme.HexBrush("#8F6743"), 2.8)
                {
                    StartLineCap = PenLineCap.Round,
                    EndLineCap = PenLineCap.Round
                };
                dc.DrawLine(stickPen, new Point(cx, stickBottomY), emberTip);

                var ashPen = new Pen(OrchardTheme.HexBrush("#D5CEC2"), 2.6)
                {
                    StartLineCap = PenLineCap.Round,
                    EndLineCap = PenLineCap.Round
                };
                dc.DrawLine(ashPen, emberTip, new Point(emberTip.X, emberTip.Y - 3.2));

                double pulse = 0.65 + 0.35 * Math.Sin(_simTime * 3.1);
                double glowR = 9.0 + pulse * 4.5;
                var emberGlow = new RadialGradientBrush
                {
                    Center = new Point(0.5, 0.5),
                    GradientOrigin = new Point(0.5, 0.5),
                    GradientStops = new GradientStopCollection
                    {
                        new GradientStop(OrchardTheme.Hex("#FF6A3D", 0.52 * pulse), 0.0),
                        new GradientStop(OrchardTheme.Hex("#F6C85A", 0.16 * pulse), 0.55),
                        new GradientStop(Colors.Transparent, 1.0)
                    }
                };
                dc.DrawEllipse(emberGlow, null, emberTip, glowR, glowR);
                dc.DrawEllipse(OrchardTheme.HexBrush("#FFB85C"), null, emberTip, 2.2, 2.2);

                // C. 宋式三足双耳铜炉
                DrawSongBronzeCenser(dc, cx, censerBaseY, _palette.IsDark);
            }

            private static void DrawSongBronzeCenser(DrawingContext dc, double cx, double baseY, bool isDark)
            {
                Color bronzeLight = OrchardTheme.Hex(isDark ? "#B5955F" : "#9F7E49");
                Color bronzeDeep = OrchardTheme.Hex(isDark ? "#5A472B" : "#5E492B");
                Color rimGold = OrchardTheme.Hex("#DFC084");

                var legPen = new Pen(OrchardTheme.Brush(bronzeDeep), 3.4)
                {
                    StartLineCap = PenLineCap.Round,
                    EndLineCap = PenLineCap.Round
                };
                foreach (double legOff in new[] { -16.0, 0.0, 16.0 })
                {
                    dc.DrawLine(legPen, new Point(cx + legOff * 0.82, baseY - 4), new Point(cx + legOff, baseY + 9));
                }

                var earPen = new Pen(OrchardTheme.Brush(bronzeLight), 2.2)
                {
                    StartLineCap = PenLineCap.Round,
                    EndLineCap = PenLineCap.Round
                };
                foreach (double sign in new[] { -1.0, 1.0 })
                {
                    var ear = new StreamGeometry();
                    using (var ctx = ear.Open())
                    {
                        ctx.BeginFigure(new Point(cx + sign * 25, baseY - 19), false, false);
                        ctx.QuadraticBezierTo(new Point(cx + sign * 35, baseY - 16), new Point(cx + sign * 22, baseY - 9), true, true);
                    }
                    ear.Freeze();
                    dc.DrawGeometry(null, earPen, ear);
                }

                var bowl = new StreamGeometry();
                using (var ctx = bowl.Open())
                {
                    ctx.BeginFigure(new Point(cx - 26, baseY - 22), true, true);
                    ctx.QuadraticBezierTo(new Point(cx - 23, baseY - 3), new Point(cx, baseY - 3), true, true);
                    ctx.QuadraticBezierTo(new Point(cx + 23, baseY - 3), new Point(cx + 26, baseY - 22), true, true);
                }
                bowl.Freeze();

                var bowlGrad = new LinearGradientBrush(bronzeLight, bronzeDeep, new Point(0.5, 0), new Point(0.5, 1));
                dc.DrawGeometry(bowlGrad, new Pen(OrchardTheme.Brush(rimGold, 0.65), 1.0), bowl);

                dc.DrawEllipse(OrchardTheme.HexBrush("#CFC7B8"), new Pen(OrchardTheme.Brush(rimGold), 1.2), new Point(cx, baseY - 22), 27, 2.8);
            }
        }

        /// <summary>
        /// Stage 3 (`186 × 38`) 迷你燃香灵动浮囊卡片。
        /// </summary>
        public static FrameworkElement CreateFocusIncensePill(
            int remainingSeconds,
            int durationMinutes,
            string? boundTaskTitle,
            OrchardPalette palette,
            WorkspaceCoordinator.ThemeStyle themeStyle,
            double paperOpacity,
            bool includeDropShadow,
            Action onExpandBack,
            Action onStopFocus)
        {
            double ratio = Math.Clamp(remainingSeconds / Math.Max(60.0, durationMinutes * 60.0), 0.04, 1.0);
            string countdown = $"{remainingSeconds / 60:D2}:{remainingSeconds % 60:D2}";

            var outerStack = new StackPanel
            {
                Orientation = Orientation.Vertical,
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(11, 4, 11, 4)
            };

            var topRow = new Grid();
            topRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            topRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            topRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var emberDot = new Ellipse
            {
                Width = 6,
                Height = 6,
                Fill = OrchardTheme.HexBrush("#FF6A3D"),
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(0, 0, 6, 0)
            };
            Grid.SetColumn(emberDot, 0);
            topRow.Children.Add(emberDot);

            var titleTb = new TextBlock
            {
                Text = !string.IsNullOrWhiteSpace(boundTaskTitle) ? boundTaskTitle! : "焚香专注",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 11,
                FontWeight = FontWeights.SemiBold,
                Foreground = OrchardTheme.Brush(palette.Ink),
                TextTrimming = TextTrimming.CharacterEllipsis,
                VerticalAlignment = VerticalAlignment.Center
            };
            Grid.SetColumn(titleTb, 1);
            topRow.Children.Add(titleTb);

            var rightSlot = new Grid { VerticalAlignment = VerticalAlignment.Center };
            var timeTb = new TextBlock
            {
                Text = countdown,
                FontFamily = OrchardTheme.MonoFont,
                FontSize = 12,
                FontWeight = FontWeights.Bold,
                Foreground = OrchardTheme.Brush(palette.Brand),
                Margin = new Thickness(6, 0, 0, 0)
            };

            var hoverActions = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                Visibility = Visibility.Collapsed
            };
            var expandChip = new Border
            {
                CornerRadius = new CornerRadius(8),
                Background = OrchardTheme.Brush(palette.Brand),
                Padding = new Thickness(6, 1.5, 6, 1.5),
                Margin = new Thickness(4, 0, 4, 0),
                Child = new TextBlock
                {
                    Text = "展笺",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 9.5,
                    FontWeight = FontWeights.Bold,
                    Foreground = OrchardTheme.Brush(palette.OnBrand)
                }
            };
            hoverActions.Children.Add(OrchardTheme.CreateBareButton(expandChip, "还原完整果签卡片", onClick: onExpandBack));
            hoverActions.Children.Add(OrchardTheme.CreateBareButton(
                OrchardTheme.CreateVectorIcon(VectorIconKind.CloseX, 9.5, palette.InkSoft, 1.8),
                "结束专注",
                onClick: onStopFocus));

            rightSlot.Children.Add(timeTb);
            rightSlot.Children.Add(hoverActions);
            Grid.SetColumn(rightSlot, 2);
            topRow.Children.Add(rightSlot);
            outerStack.Children.Add(topRow);

            // 横卧发光檀香进度丝 + 火星燃烧点
            var stickBar = new Grid { Height = 5, Margin = new Thickness(0, 3, 0, 0) };
            stickBar.Children.Add(new Border
            {
                Height = 2.2,
                CornerRadius = new CornerRadius(1.1),
                Background = OrchardTheme.Brush(palette.Line, 0.55),
                VerticalAlignment = VerticalAlignment.Center
            });

            var splitGrid = new Grid();
            splitGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(ratio, GridUnitType.Star) });
            splitGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(Math.Max(0.001, 1.0 - ratio), GridUnitType.Star) });

            var litStick = new Grid();
            litStick.Children.Add(new Border
            {
                Height = 2.4,
                CornerRadius = new CornerRadius(1.2),
                VerticalAlignment = VerticalAlignment.Center,
                Background = new LinearGradientBrush(
                    OrchardTheme.Hex("#8F6743"),
                    OrchardTheme.Hex("#FF6A3D"),
                    new Point(0, 0.5),
                    new Point(1, 0.5))
            });
            litStick.Children.Add(new Ellipse
            {
                Width = 5,
                Height = 5,
                Fill = OrchardTheme.HexBrush("#FFB85C"),
                HorizontalAlignment = HorizontalAlignment.Right,
                VerticalAlignment = VerticalAlignment.Center
            });
            Grid.SetColumn(litStick, 0);
            splitGrid.Children.Add(litStick);
            stickBar.Children.Add(splitGrid);
            outerStack.Children.Add(stickBar);

            var card = OrchardTheme.CreateXuanGlassCard(
                palette,
                themeStyle,
                Math.Max(0.90, paperOpacity),
                19,
                outerStack,
                trackHoverRim: true,
                includeDropShadow: includeDropShadow,
                visualIntensity: WorkspaceCoordinator.AmbientVisualIntensity.Subtle);
            card.Width = 186;
            card.Height = 38;
            card.MouseEnter += (_, _) =>
            {
                timeTb.Visibility = Visibility.Collapsed;
                hoverActions.Visibility = Visibility.Visible;
            };
            card.MouseLeave += (_, _) =>
            {
                hoverActions.Visibility = Visibility.Collapsed;
                timeTb.Visibility = Visibility.Visible;
            };
            card.MouseLeftButtonDown += (_, e) =>
            {
                if (e.ClickCount == 2)
                {
                    e.Handled = true;
                    onExpandBack();
                }
            };
            return card;
        }

        // =====================================================================
        // 3. 3D 景深扑克甩卡「清酸台」（Overdue Triage Deck）
        // =====================================================================
        public static FrameworkElement CreateOverdueTriageDeck(
            IReadOnlyList<TaskItem> queue,
            string todayYmd,
            TimeZoneInfo timeZone,
            OrchardPalette palette,
            Action<TaskItem, WorkspaceCoordinator.TriageDecision> onDecide,
            Action onClose)
        {
            var backdrop = new Grid
            {
                Background = OrchardTheme.Brush(Colors.Black, palette.IsDark ? 0.48 : 0.18)
            };

            var deckCard = new Border
            {
                CornerRadius = new CornerRadius(OrchardRadius.M),
                Background = OrchardTheme.Brush(palette.CardRaised, 0.98),
                BorderBrush = OrchardTheme.Brush(palette.FruitCat(FruitKind.Lemon), 0.58),
                BorderThickness = new Thickness(1.2),
                Padding = new Thickness(12),
                Margin = new Thickness(12, 0, 12, 0),
                VerticalAlignment = VerticalAlignment.Center,
                Effect = new DropShadowEffect
                {
                    Color = Colors.Black,
                    Opacity = palette.IsDark ? 0.52 : 0.18,
                    BlurRadius = 16,
                    ShadowDepth = 5
                }
            };

            var col = new StackPanel { Orientation = Orientation.Vertical };

            // 顶栏
            var head = new Grid { Margin = new Thickness(0, 0, 0, 10) };
            head.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            head.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var headLeft = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            headLeft.Children.Add(FruitVectorRenderer.CreateFruitEmblem(FruitKind.Lemon, 17, FruitVisualMode.Flat, palette, solo: true));
            headLeft.Children.Add(new TextBlock
            {
                Text = "清酸台 · 积压柠檬分拣",
                FontFamily = OrchardTheme.SerifFont,
                FontSize = 12.5,
                FontWeight = FontWeights.Bold,
                Foreground = OrchardTheme.Brush(palette.Ink),
                Margin = new Thickness(5, 0, 6, 0),
                VerticalAlignment = VerticalAlignment.Center
            });
            headLeft.Children.Add(new Border
            {
                CornerRadius = new CornerRadius(8),
                Background = OrchardTheme.Brush(palette.FruitTone(FruitKind.Lemon)),
                Padding = new Thickness(6, 1.5, 6, 1.5),
                Child = new TextBlock
                {
                    Text = $"剩 {queue.Count} 颗",
                    FontFamily = OrchardTheme.MonoFont,
                    FontSize = 10,
                    FontWeight = FontWeights.Bold,
                    Foreground = OrchardTheme.Brush(palette.FruitCat(FruitKind.Lemon))
                }
            });
            Grid.SetColumn(headLeft, 0);
            head.Children.Add(headLeft);

            var closeBtn = OrchardTheme.CreateBareButton(
                new Border
                {
                    Width = 20,
                    Height = 20,
                    CornerRadius = new CornerRadius(10),
                    Background = OrchardTheme.Brush(palette.TrayBg),
                    Child = OrchardTheme.CreateVectorIcon(VectorIconKind.CloseX, 9.5, palette.InkFaint, 1.8)
                },
                "关闭清酸台",
                onClick: onClose);
            Grid.SetColumn(closeBtn, 1);
            head.Children.Add(closeBtn);
            col.Children.Add(head);

            if (queue.Count > 0)
            {
                var topTask = queue[0];
                var stackArena = new Grid { Height = 124, Margin = new Thickness(0, 0, 0, 6) };

                var shown = queue.Take(3).ToList();
                for (int idx = shown.Count - 1; idx >= 0; idx--)
                {
                    var item = shown[idx];
                    bool isTop = idx == 0;
                    int ovDays = TimeZoneHelper.DueBadgeText(item.EffectiveIso, todayYmd, timeZone)?.OverdueDays ?? 1;

                    var card = BuildSingleTriagePokerCard(item, ovDays, isTop, palette, decision => onDecide(item, decision));
                    double depthScale = 1.0 - idx * 0.055;
                    double depthY = idx * 9.5;
                    if (!isTop)
                    {
                        var tg = new TransformGroup();
                        tg.Children.Add(new ScaleTransform(depthScale, depthScale));
                        tg.Children.Add(new TranslateTransform(0, depthY));
                        card.RenderTransformOrigin = new Point(0.5, 1.0);
                        card.RenderTransform = tg;
                        card.Opacity = 1.0 - idx * 0.16;
                    }
                    stackArena.Children.Add(card);
                }
                col.Children.Add(stackArena);

                col.Children.Add(new TextBlock
                {
                    Text = "← 按住顶卡左甩顺延明日  ·  右甩今日立办 →",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 9.5,
                    FontWeight = FontWeights.Medium,
                    Foreground = OrchardTheme.Brush(palette.InkFaint),
                    HorizontalAlignment = HorizontalAlignment.Center,
                    Margin = new Thickness(0, 0, 0, 8)
                });

                var btnGrid = new UniformGrid { Columns = 4 };
                btnGrid.Children.Add(BuildTriageButton("顺延明日", palette.FruitCat(FruitKind.Bread), palette.FruitTone(FruitKind.Bread),
                    () => onDecide(topTask, WorkspaceCoordinator.TriageDecision.DeferTomorrow)));
                btnGrid.Children.Add(BuildTriageButton("暂缓搁置", palette.InkSoft, palette.TrayBg,
                    () => onDecide(topTask, WorkspaceCoordinator.TriageDecision.MoveToSomeday)));
                btnGrid.Children.Add(BuildTriageButton("今日立办", palette.OnBrand, palette.Brand,
                    () => onDecide(topTask, WorkspaceCoordinator.TriageDecision.DoToday)));
                btnGrid.Children.Add(BuildTriageButton("当场划毕", palette.FruitCat(FruitKind.Tennis), palette.FruitTone(FruitKind.Tennis),
                    () => onDecide(topTask, WorkspaceCoordinator.TriageDecision.CompleteNow)));
                col.Children.Add(btnGrid);
            }

            deckCard.Child = col;
            backdrop.Children.Add(deckCard);
            return backdrop;
        }

        private static Border BuildSingleTriagePokerCard(
            TaskItem task,
            int overdueDays,
            bool isTop,
            OrchardPalette palette,
            Action<WorkspaceCoordinator.TriageDecision> onFlingDecision)
        {
            var rootGrid = new Grid();
            var contentCol = new StackPanel { Orientation = Orientation.Vertical };

            var metaRow = new Grid { Margin = new Thickness(0, 0, 0, 6) };
            metaRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            metaRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var leftMeta = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            FruitKind? origFruit = task.List?.Kind.ToFruit();
            FrameworkElement icon = origFruit.HasValue
                ? FruitVectorRenderer.CreateFruitEmblem(origFruit.Value, 15, FruitVisualMode.Flat, palette, solo: true, tiny: true)
                : FruitVectorRenderer.CreatePlainRingOrStamp(14, false, task.List?.Color, palette);
            icon.Margin = new Thickness(0, 0, 5, 0);
            leftMeta.Children.Add(icon);
            leftMeta.Children.Add(new TextBlock
            {
                Text = task.List?.ShortName ?? "收集箱",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 10,
                FontWeight = FontWeights.SemiBold,
                Foreground = OrchardTheme.Brush(palette.InkSoft)
            });
            Grid.SetColumn(leftMeta, 0);
            metaRow.Children.Add(leftMeta);

            var rightMeta = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            var acidDots = FruitVectorRenderer.CreateLemonAcidityDots(overdueDays, palette);
            acidDots.Margin = new Thickness(0, 0, 5, 0);
            rightMeta.Children.Add(acidDots);
            rightMeta.Children.Add(new Border
            {
                CornerRadius = new CornerRadius(8),
                Background = OrchardTheme.Brush(palette.FruitTone(FruitKind.Lemon)),
                Padding = new Thickness(6, 1.5, 6, 1.5),
                Child = new TextBlock
                {
                    Text = $"积压 {overdueDays} 天",
                    FontFamily = OrchardTheme.MonoFont,
                    FontSize = 10,
                    FontWeight = FontWeights.Bold,
                    Foreground = OrchardTheme.Brush(palette.FruitCat(FruitKind.Lemon))
                }
            });
            Grid.SetColumn(rightMeta, 1);
            metaRow.Children.Add(rightMeta);
            contentCol.Children.Add(metaRow);

            contentCol.Children.Add(new TextBlock
            {
                Text = task.Title,
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 13.5,
                FontWeight = FontWeights.Bold,
                Foreground = OrchardTheme.Brush(palette.Ink),
                TextWrapping = TextWrapping.Wrap,
                MaxHeight = 40
            });

            if (!string.IsNullOrWhiteSpace(task.Notes))
            {
                contentCol.Children.Add(new TextBlock
                {
                    Text = task.Notes,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10.5,
                    Foreground = OrchardTheme.Brush(palette.InkFaint),
                    TextTrimming = TextTrimming.CharacterEllipsis,
                    Margin = new Thickness(0, 4, 0, 0)
                });
            }
            rootGrid.Children.Add(contentCol);

            // 左右甩卡动态盖印标记
            var stampText = new TextBlock
            {
                FontFamily = OrchardTheme.SerifFont,
                FontSize = 13,
                FontWeight = FontWeights.Bold
            };
            var stampOverlay = new Border
            {
                CornerRadius = new CornerRadius(5),
                Background = OrchardTheme.Brush(palette.Card, 0.94),
                BorderThickness = new Thickness(1.8),
                Padding = new Thickness(8, 3.5, 8, 3.5),
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center,
                Opacity = 0,
                IsHitTestVisible = false,
                Child = stampText
            };
            rootGrid.Children.Add(stampOverlay);

            var card = new Border
            {
                Height = 102,
                VerticalAlignment = VerticalAlignment.Top,
                CornerRadius = new CornerRadius(OrchardRadius.M),
                Background = new LinearGradientBrush(
                    OrchardTheme.WithAlpha(palette.FruitFill(FruitKind.Lemon), 0.14),
                    palette.Card,
                    new Point(0, 0),
                    new Point(0.85, 1.0)),
                BorderBrush = OrchardTheme.Brush(palette.LineStrong),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(11),
                Cursor = isTop ? Cursors.Hand : Cursors.Arrow,
                RenderTransformOrigin = new Point(0.5, 1.0),
                Child = rootGrid
            };

            if (isTop)
            {
                var translate = new TranslateTransform(0, 0);
                var rotate = new RotateTransform(0);
                var tg = new TransformGroup();
                tg.Children.Add(rotate);
                tg.Children.Add(translate);
                card.RenderTransform = tg;

                bool dragging = false;
                Point startPt = default;

                card.MouseLeftButtonDown += (_, e) =>
                {
                    dragging = true;
                    startPt = e.GetPosition(card.Parent as UIElement ?? card);
                    card.CaptureMouse();
                    e.Handled = true;
                };
                card.MouseMove += (_, e) =>
                {
                    if (!dragging) return;
                    var cur = e.GetPosition(card.Parent as UIElement ?? card);
                    double dx = cur.X - startPt.X;
                    double dy = (cur.Y - startPt.Y) * 0.30;
                    translate.X = dx;
                    translate.Y = dy;
                    rotate.Angle = dx / 11.0;

                    if (Math.Abs(dx) > 20)
                    {
                        bool right = dx > 0;
                        stampText.Text = right ? "今日立办" : "顺延明日";
                        Color col = right ? palette.Brand : palette.FruitCat(FruitKind.Bread);
                        stampText.Foreground = OrchardTheme.Brush(col);
                        stampOverlay.BorderBrush = OrchardTheme.Brush(col);
                        stampOverlay.RenderTransform = new RotateTransform(right ? -12 : 12);
                        stampOverlay.Opacity = Math.Clamp((Math.Abs(dx) - 18.0) / 42.0, 0.0, 1.0);
                    }
                    else
                    {
                        stampOverlay.Opacity = 0;
                    }
                };
                card.MouseLeftButtonUp += (_, e) =>
                {
                    if (!dragging) return;
                    dragging = false;
                    card.ReleaseMouseCapture();
                    e.Handled = true;

                    var cur = e.GetPosition(card.Parent as UIElement ?? card);
                    double dx = cur.X - startPt.X;
                    if (dx > 56)
                    {
                        onFlingDecision(WorkspaceCoordinator.TriageDecision.DoToday);
                    }
                    else if (dx < -56)
                    {
                        onFlingDecision(WorkspaceCoordinator.TriageDecision.DeferTomorrow);
                    }
                    else
                    {
                        translate.X = 0;
                        translate.Y = 0;
                        rotate.Angle = 0;
                        stampOverlay.Opacity = 0;
                    }
                };
            }

            return card;
        }

        private static FrameworkElement BuildTriageButton(string text, Color fg, Color bg, Action onClick)
        {
            var pill = new Border
            {
                CornerRadius = new CornerRadius(6),
                Background = OrchardTheme.Brush(bg),
                Padding = new Thickness(0, 5.5, 0, 5.5),
                Margin = new Thickness(2.5, 0, 2.5, 0),
                Child = new TextBlock
                {
                    Text = text,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(fg),
                    HorizontalAlignment = HorizontalAlignment.Center
                }
            };
            return OrchardTheme.CreateBareButton(pill, text, onClick: onClick);
        }

        // =====================================================================
        // 4. 「鎏金扫光」二十四节气阴阳藏印匣（4×6 金石印谱）
        // =====================================================================
        public static FrameworkElement BuildSealCabinetCardContent(
            IReadOnlyList<SeasonalSealEngine.StampedTermInfo> seals,
            string? currentTermName,
            OrchardPalette palette,
            WorkspaceCoordinator.ThemeStyle themeStyle,
            Action? onClose = null)
        {
            int unlockedCount = seals.Count(s => s.Unlocked);
            var selectedSeal = seals.FirstOrDefault(s => s.Name == currentTermName)
                ?? seals.FirstOrDefault(s => s.Unlocked)
                ?? seals.FirstOrDefault();

            var col = new StackPanel { Orientation = Orientation.Vertical, Margin = new Thickness(14) };

            // 顶栏
            var head = new Grid { Margin = new Thickness(0, 0, 0, 10) };
            head.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            head.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var headStack = new StackPanel { Orientation = Orientation.Vertical };
            var titleRow = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            titleRow.Children.Add(new TextBlock
            {
                Text = "四时印谱 · 二十四节气藏印匣",
                FontFamily = OrchardTheme.SerifFont,
                FontSize = 13.5,
                FontWeight = FontWeights.Bold,
                Foreground = OrchardTheme.Brush(palette.Ink)
            });
            titleRow.Children.Add(new Border
            {
                CornerRadius = new CornerRadius(8),
                Background = OrchardTheme.Brush(palette.Brand),
                Padding = new Thickness(6.5, 1.5, 6.5, 1.5),
                Margin = new Thickness(6, 0, 0, 0),
                Child = new TextBlock
                {
                    Text = $"已钤 {unlockedCount}/24",
                    FontFamily = OrchardTheme.MonoFont,
                    FontSize = 10,
                    FontWeight = FontWeights.Bold,
                    Foreground = OrchardTheme.Brush(palette.OnBrand)
                }
            });
            headStack.Children.Add(titleRow);
            headStack.Children.Add(new TextBlock
            {
                Text = "于任一节气时段内点亮果签，即镌刻该节气专属阴阳金石方印",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 10,
                Foreground = OrchardTheme.Brush(palette.InkFaint),
                Margin = new Thickness(0, 2, 0, 0)
            });
            Grid.SetColumn(headStack, 0);
            head.Children.Add(headStack);

            if (onClose != null)
            {
                var closeBtn = OrchardTheme.CreateBareButton(
                    new Border
                    {
                        Width = 22,
                        Height = 22,
                        CornerRadius = new CornerRadius(11),
                        Background = OrchardTheme.Brush(palette.TrayBg),
                        Child = OrchardTheme.CreateVectorIcon(VectorIconKind.CloseX, 10, palette.InkFaint, 1.8)
                    },
                    "关闭藏印匣",
                    onClick: onClose);
                Grid.SetColumn(closeBtn, 1);
                head.Children.Add(closeBtn);
            }
            col.Children.Add(head);

            // 底部题跋详情槽（点击任意印石动态更新）
            var detailHost = new Border
            {
                CornerRadius = new CornerRadius(OrchardRadius.M),
                Background = OrchardTheme.Brush(palette.Card),
                BorderBrush = OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(10)
            };

            void RenderColophon(SeasonalSealEngine.StampedTermInfo? info)
            {
                if (info == null) return;
                detailHost.BorderBrush = OrchardTheme.Brush(info.Unlocked ? OrchardTheme.WithAlpha(palette.Brand, 0.45) : palette.Line);

                var dGrid = new Grid();
                dGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                dGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

                var sampleStone = new Border
                {
                    Width = 46,
                    Height = 46,
                    CornerRadius = new CornerRadius(6),
                    Background = info.Unlocked
                        ? OrchardTheme.Brush(info.IsIntaglio ? palette.Brand : palette.CardRaised)
                        : Brushes.Transparent,
                    BorderBrush = OrchardTheme.Brush(info.Unlocked ? palette.Brand : palette.LineStrong),
                    BorderThickness = new Thickness(info.Unlocked ? (info.IsIntaglio ? 0 : 2.0) : 1.0),
                    Margin = new Thickness(0, 0, 10, 0),
                    Child = new TextBlock
                    {
                        Text = info.Name,
                        FontFamily = OrchardTheme.SerifFont,
                        FontSize = 14.5,
                        FontWeight = FontWeights.Bold,
                        Foreground = info.Unlocked
                            ? (info.IsIntaglio ? OrchardTheme.HexBrush("#FFF9EE") : OrchardTheme.Brush(palette.Brand))
                            : OrchardTheme.Brush(palette.InkFaint, 0.55),
                        HorizontalAlignment = HorizontalAlignment.Center,
                        VerticalAlignment = VerticalAlignment.Center
                    }
                };
                Grid.SetColumn(sampleStone, 0);
                dGrid.Children.Add(sampleStone);

                var textCol = new StackPanel { Orientation = Orientation.Vertical, VerticalAlignment = VerticalAlignment.Center };
                textCol.Children.Add(new TextBlock
                {
                    Text = $"{info.Season}季 · {info.Name}（{info.RangeLabel}） · {(info.IsIntaglio ? "阴文朱印" : "阳文朱印")}",
                    FontFamily = OrchardTheme.SerifFont,
                    FontSize = 11.5,
                    FontWeight = FontWeights.Bold,
                    Foreground = OrchardTheme.Brush(palette.Ink)
                });
                textCol.Children.Add(new TextBlock
                {
                    Text = $"「{info.Motto}」",
                    FontFamily = OrchardTheme.SerifFont,
                    FontSize = 10.5,
                    Foreground = OrchardTheme.Brush(palette.InkSoft),
                    Margin = new Thickness(0, 2, 0, 2)
                });

                string subLine = info.Unlocked
                    ? $"初钤于 {info.FirstDay} · 累计收果 {info.Count} 颗" + (string.IsNullOrEmpty(info.SampleTitle) ? "" : $" · 代表果签「{info.SampleTitle}」")
                    : $"尚待落印 · 在 {info.RangeLabel} 期间完成任意果签即可解锁";
                textCol.Children.Add(new TextBlock
                {
                    Text = subLine,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 9.5,
                    FontWeight = FontWeights.Medium,
                    Foreground = OrchardTheme.Brush(info.Unlocked ? palette.Brand : palette.InkFaint),
                    TextTrimming = TextTrimming.CharacterEllipsis
                });

                Grid.SetColumn(textCol, 1);
                dGrid.Children.Add(textCol);
                detailHost.Child = dGrid;
            }

            // 4 × 6 二十四节气金石方印阵列
            var matrix = new UniformGrid { Columns = 6 };
            foreach (var seal in seals)
            {
                var captured = seal;
                bool isCurrent = captured.Name == currentTermName;
                string c1 = captured.Name.Length > 0 ? captured.Name.Substring(0, 1) : "";
                string c2 = captured.Name.Length > 1 ? captured.Name.Substring(1, 1) : "";

                var tileGrid = new Grid { Height = 46 };
                var charStack = new StackPanel
                {
                    Orientation = Orientation.Vertical,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center
                };
                Color charColor = captured.Unlocked
                    ? (captured.IsIntaglio ? OrchardTheme.Hex("#FFF9EE") : palette.Brand)
                    : OrchardTheme.WithAlpha(palette.InkFaint, 0.46);

                charStack.Children.Add(new TextBlock
                {
                    Text = c1,
                    FontFamily = OrchardTheme.SerifFont,
                    FontSize = 11.5,
                    FontWeight = captured.Unlocked ? FontWeights.Bold : FontWeights.Medium,
                    Foreground = OrchardTheme.Brush(charColor),
                    HorizontalAlignment = HorizontalAlignment.Center,
                    Margin = new Thickness(0, -1, 0, -2)
                });
                charStack.Children.Add(new TextBlock
                {
                    Text = c2,
                    FontFamily = OrchardTheme.SerifFont,
                    FontSize = 11.5,
                    FontWeight = captured.Unlocked ? FontWeights.Bold : FontWeights.Medium,
                    Foreground = OrchardTheme.Brush(charColor),
                    HorizontalAlignment = HorizontalAlignment.Center
                });
                tileGrid.Children.Add(charStack);

                // 斜向鎏金印泥扫光叠层（解锁印章常驻一抹微金光泽，鼠标掠过时实时折射游走）
                var foilStopMid = new GradientStop(
                    OrchardTheme.Hex("#FFE7A3", captured.Unlocked ? (captured.IsIntaglio ? 0.36 : 0.28) : 0.0),
                    0.38);
                var foilBrush = new LinearGradientBrush
                {
                    StartPoint = new Point(0, 0),
                    EndPoint = new Point(1, 1),
                    GradientStops = new GradientStopCollection
                    {
                        new GradientStop(Colors.Transparent, 0.12),
                        foilStopMid,
                        new GradientStop(Colors.Transparent, 0.68)
                    }
                };
                var foilLayer = new Border
                {
                    CornerRadius = new CornerRadius(5.5),
                    Background = foilBrush,
                    IsHitTestVisible = false
                };
                tileGrid.Children.Add(foilLayer);

                if (isCurrent)
                {
                    tileGrid.Children.Add(new Ellipse
                    {
                        Width = 5,
                        Height = 5,
                        Fill = OrchardTheme.HexBrush("#F6C85A"),
                        HorizontalAlignment = HorizontalAlignment.Right,
                        VerticalAlignment = VerticalAlignment.Top,
                        Margin = new Thickness(0, 3, 3, 0)
                    });
                }

                var stoneBorder = new Border
                {
                    CornerRadius = new CornerRadius(6),
                    Background = captured.Unlocked
                        ? OrchardTheme.Brush(captured.IsIntaglio ? palette.Brand : palette.CardRaised)
                        : OrchardTheme.Brush(palette.TrayBg, 0.65),
                    BorderBrush = OrchardTheme.Brush(captured.Unlocked ? palette.Brand : palette.Line),
                    BorderThickness = new Thickness(captured.Unlocked ? (captured.IsIntaglio ? 0 : 1.7) : 0.9),
                    Margin = new Thickness(3),
                    RenderTransformOrigin = new Point(0.5, 0.5),
                    RenderTransform = captured.Unlocked
                        ? new RotateTransform(captured.Index % 3 == 0 ? -1.4 : 1.1)
                        : Transform.Identity,
                    Child = tileGrid
                };

                stoneBorder.MouseMove += (_, e) =>
                {
                    if (!captured.Unlocked || stoneBorder.ActualWidth <= 1) return;
                    double hx = Math.Clamp(e.GetPosition(stoneBorder).X / stoneBorder.ActualWidth, 0.05, 0.95);
                    foilBrush.GradientStops[0].Offset = Math.Max(0, hx - 0.26);
                    foilStopMid.Offset = hx;
                    foilBrush.GradientStops[2].Offset = Math.Min(1, hx + 0.26);
                };

                var btn = OrchardTheme.CreateBareButton(stoneBorder, $"{captured.Name}（{captured.RangeLabel}）", onClick: () =>
                {
                    RenderColophon(captured);
                });
                matrix.Children.Add(btn);
            }

            col.Children.Add(new Border
            {
                CornerRadius = new CornerRadius(OrchardRadius.M),
                Background = OrchardTheme.Brush(palette.Card),
                BorderBrush = OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(7),
                Margin = new Thickness(0, 0, 0, 10),
                Child = matrix
            });

            RenderColophon(selectedSeal);
            col.Children.Add(detailHost);

            return OrchardTheme.CreateXuanGlassCard(
                palette,
                themeStyle,
                0.97,
                OrchardRadius.L,
                col,
                trackHoverRim: true,
                includeDropShadow: onClose != null,
                visualIntensity: WorkspaceCoordinator.AmbientVisualIntensity.Subtle);
        }

        // =====================================================================
        // 5. 一键 2x Retina 杂志感宣纸日课微海报（Day Summary Poster）
        // =====================================================================
        public static FrameworkElement BuildDaySummaryPosterCardContent(
            string dayYmd,
            SolarAlmanac.AlmanacSnapshot? almanac,
            IReadOnlyList<TaskItem> tasks,
            int unlockedSealCount,
            OrchardPalette palette)
        {
            var doneTasks = tasks.Where(t => t.Status == TaskStatus.Done).ToList();
            var pendingTasks = tasks.Where(t => t.Status == TaskStatus.Pending).ToList();
            var displayList = doneTasks.Concat(pendingTasks).Take(6).ToList();

            var col = new StackPanel { Orientation = Orientation.Vertical };

            // 1. 报头：公历大字 + 竖排节气花签
            var headGrid = new Grid { Margin = new Thickness(0, 0, 0, 11) };
            headGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            headGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var dateStack = new StackPanel { Orientation = Orientation.Vertical };
            dateStack.Children.Add(new TextBlock
            {
                Text = dayYmd.Replace("-", " . "),
                FontFamily = OrchardTheme.SerifFont,
                FontSize = 19,
                FontWeight = FontWeights.Bold,
                Foreground = OrchardTheme.Brush(palette.Ink)
            });
            if (almanac != null)
            {
                dateStack.Children.Add(new TextBlock
                {
                    Text = $"{almanac.LunarText} · {almanac.CurrentTerm}{almanac.PentadOrder} · {almanac.Phenology}",
                    FontFamily = OrchardTheme.SerifFont,
                    FontSize = 10,
                    Foreground = OrchardTheme.Brush(palette.InkSoft),
                    Margin = new Thickness(0, 3, 0, 0)
                });
            }
            Grid.SetColumn(dateStack, 0);
            headGrid.Children.Add(dateStack);

            if (almanac != null)
            {
                var termChars = new StackPanel { Orientation = Orientation.Vertical };
                foreach (char ch in almanac.CurrentTerm)
                {
                    termChars.Children.Add(new TextBlock
                    {
                        Text = ch.ToString(),
                        FontFamily = OrchardTheme.SerifFont,
                        FontSize = 11,
                        FontWeight = FontWeights.Bold,
                        Foreground = OrchardTheme.HexBrush("#FFF9EE"),
                        HorizontalAlignment = HorizontalAlignment.Center
                    });
                }
                var termTag = new Border
                {
                    CornerRadius = new CornerRadius(4),
                    Background = OrchardTheme.Brush(palette.Brand),
                    Padding = new Thickness(6, 4, 6, 4),
                    Child = termChars
                };
                Grid.SetColumn(termTag, 1);
                headGrid.Children.Add(termTag);
            }
            col.Children.Add(headGrid);

            // 2. 今日竹签成果浓缩串
            var skewerBox = new Border
            {
                CornerRadius = new CornerRadius(OrchardRadius.S),
                Background = OrchardTheme.Brush(palette.CardRaised, 0.84),
                BorderBrush = OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(0.9),
                Padding = new Thickness(6, 4, 6, 4),
                Margin = new Thickness(0, 0, 0, 11),
                Child = FruitVectorRenderer.CreateProgressSkewer(
                    tasks,
                    new HashSet<string>(),
                    palette,
                    maxVisible: 8,
                    orbSize: 20,
                    onSelectTask: null)
            };
            col.Children.Add(skewerBox);

            // 3. 日课清单摘录
            var listCol = new StackPanel { Orientation = Orientation.Vertical };
            if (displayList.Count == 0)
            {
                listCol.Children.Add(new TextBlock
                {
                    Text = "今日素笺留白 · 静候新果入签",
                    FontFamily = OrchardTheme.SerifFont,
                    FontSize = 11,
                    Foreground = OrchardTheme.Brush(palette.InkFaint),
                    Margin = new Thickness(0, 12, 0, 12)
                });
            }
            else
            {
                foreach (var item in displayList)
                {
                    bool done = item.Status == TaskStatus.Done;
                    var row = new Grid { Margin = new Thickness(0, 2.5, 0, 2.5) };
                    row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                    row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                    row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                    FrameworkElement icon = item.FruitKind is FruitKind fk
                        ? FruitVectorRenderer.CreateFruitEmblem(fk, 15, done ? FruitVisualMode.Flat : FruitVisualMode.Line, palette, solo: true, tiny: true)
                        : FruitVectorRenderer.CreatePlainRingOrStamp(14, done, item.List?.Color, palette);
                    icon.Margin = new Thickness(0, 0, 7, 0);
                    Grid.SetColumn(icon, 0);
                    row.Children.Add(icon);

                    var tb = new TextBlock
                    {
                        Text = item.Title,
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 11.5,
                        FontWeight = done ? FontWeights.SemiBold : FontWeights.Normal,
                        Foreground = OrchardTheme.Brush(done ? palette.Ink : palette.InkSoft),
                        TextTrimming = TextTrimming.CharacterEllipsis,
                        VerticalAlignment = VerticalAlignment.Center
                    };
                    Grid.SetColumn(tb, 1);
                    row.Children.Add(tb);

                    var stateTb = new TextBlock
                    {
                        Text = done ? "已成" : "待办",
                        FontFamily = OrchardTheme.SerifFont,
                        FontSize = 9.5,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = OrchardTheme.Brush(done ? palette.Brand : palette.InkFaint),
                        Margin = new Thickness(6, 0, 0, 0),
                        VerticalAlignment = VerticalAlignment.Center
                    };
                    Grid.SetColumn(stateTb, 2);
                    row.Children.Add(stateTb);

                    listCol.Children.Add(row);
                }
            }

            col.Children.Add(new Border
            {
                CornerRadius = new CornerRadius(OrchardRadius.S),
                Background = OrchardTheme.Brush(palette.CardRaised, 0.70),
                BorderBrush = OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(0.8),
                Padding = new Thickness(10, 8, 10, 8),
                Margin = new Thickness(0, 0, 0, 12),
                Child = listCol
            });

            // 4. 落款与朱砂方印
            var footGrid = new Grid();
            footGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            footGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var footLeft = new StackPanel { Orientation = Orientation.Vertical, VerticalAlignment = VerticalAlignment.Bottom };
            footLeft.Children.Add(new TextBlock
            {
                Text = $"今日收果 {doneTasks.Count} / {tasks.Count} 颗  ·  四时藏印 {unlockedSealCount} 枚",
                FontFamily = OrchardTheme.SerifFont,
                FontSize = 9.5,
                FontWeight = FontWeights.SemiBold,
                Foreground = OrchardTheme.Brush(palette.InkSoft)
            });
            footLeft.Children.Add(new TextBlock
            {
                Text = "四果铺 · 宣纸琉璃日课笺",
                FontFamily = OrchardTheme.SerifFont,
                FontSize = 9,
                Foreground = OrchardTheme.Brush(palette.InkFaint),
                Margin = new Thickness(0, 2, 0, 0)
            });
            Grid.SetColumn(footLeft, 0);
            footGrid.Children.Add(footLeft);

            var sealStamp = new Border
            {
                CornerRadius = new CornerRadius(3.5),
                BorderBrush = OrchardTheme.Brush(palette.Brand),
                BorderThickness = new Thickness(1.5),
                Padding = new Thickness(6, 3.5, 6, 3.5),
                RenderTransformOrigin = new Point(0.5, 0.5),
                RenderTransform = new RotateTransform(-6),
                Child = new TextBlock
                {
                    Text = "果签\n日课",
                    FontFamily = OrchardTheme.SerifFont,
                    FontSize = 9.5,
                    FontWeight = FontWeights.Bold,
                    Foreground = OrchardTheme.Brush(palette.Brand),
                    TextAlignment = TextAlignment.Center
                }
            };
            Grid.SetColumn(sealStamp, 1);
            footGrid.Children.Add(sealStamp);
            col.Children.Add(footGrid);

            return new Border
            {
                Width = 312,
                CornerRadius = new CornerRadius(OrchardRadius.M),
                Background = new LinearGradientBrush(
                    palette.Bg,
                    palette.Card,
                    new Point(0, 0),
                    new Point(1, 1)),
                BorderBrush = OrchardTheme.Brush(palette.LineStrong),
                BorderThickness = new Thickness(1.1),
                Padding = new Thickness(16),
                Child = col
            };
        }

        public static RenderTargetBitmap RenderElementAt2xRetina(FrameworkElement element, double widthDip)
        {
            element.Measure(new Size(widthDip, double.PositiveInfinity));
            double heightDip = Math.Max(120, element.DesiredSize.Height);
            element.Arrange(new Rect(0, 0, widthDip, heightDip));
            element.UpdateLayout();

            int pxW = (int)Math.Round(widthDip * 2.0);
            int pxH = (int)Math.Round(heightDip * 2.0);
            var rtb = new RenderTargetBitmap(pxW, pxH, 192.0, 192.0, PixelFormats.Pbgra32);
            rtb.Render(element);
            return rtb;
        }

        // =====================================================================
        // 6. 「寻签令」双栖搜签与命令面板（带左侧细竹签与弹簧朱砂游珠）
        // =====================================================================
        public static FrameworkElement CreateCommandPaletteControl(
            WorkspaceCoordinator store,
            OrchardPalette palette,
            Action onOpenSealCabinet,
            Action onOpenDayPoster,
            Action<TaskItem> onSelectTask,
            Action onClose)
        {
            var outerCol = new StackPanel { Orientation = Orientation.Vertical };

            var searchGrid = new Grid { Height = 34 };
            searchGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            searchGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            searchGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var icon = OrchardTheme.CreateVectorIcon(VectorIconKind.SparkleGlass, 13, palette.Brand);
            icon.Margin = new Thickness(0, 0, 8, 0);
            Grid.SetColumn(icon, 0);
            searchGrid.Children.Add(icon);

            var inputHost = new Grid { VerticalAlignment = VerticalAlignment.Center };
            var promptTb = new TextBlock
            {
                Text = "寻签或立签：搜任务 / 切节气印谱 / + 明早9点组会 @糖葫芦",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 11.5,
                Foreground = OrchardTheme.Brush(palette.InkFaint),
                IsHitTestVisible = false,
                TextTrimming = TextTrimming.CharacterEllipsis
            };
            inputHost.Children.Add(promptTb);

            var inputBox = new TextBox
            {
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 12,
                FontWeight = FontWeights.Medium,
                Foreground = OrchardTheme.Brush(palette.Ink),
                CaretBrush = OrchardTheme.Brush(palette.Brand),
                Background = Brushes.Transparent,
                BorderThickness = new Thickness(0)
            };
            inputHost.Children.Add(inputBox);
            Grid.SetColumn(inputHost, 1);
            searchGrid.Children.Add(inputHost);

            var escChip = new Border
            {
                CornerRadius = new CornerRadius(4),
                Background = OrchardTheme.Brush(palette.TrayBg),
                Padding = new Thickness(5, 2, 5, 2),
                Margin = new Thickness(6, 0, 0, 0),
                Child = new TextBlock
                {
                    Text = "ESC",
                    FontFamily = OrchardTheme.MonoFont,
                    FontSize = 9,
                    FontWeight = FontWeights.Bold,
                    Foreground = OrchardTheme.Brush(palette.InkFaint)
                }
            };
            var escBtn = OrchardTheme.CreateBareButton(escChip, "关闭寻签令", onClick: onClose);
            Grid.SetColumn(escBtn, 2);
            searchGrid.Children.Add(escBtn);

            outerCol.Children.Add(new Border
            {
                CornerRadius = new CornerRadius(OrchardRadius.S),
                Background = OrchardTheme.Brush(palette.CardRaised),
                BorderBrush = OrchardTheme.Brush(palette.Brand, 0.68),
                BorderThickness = new Thickness(1.1),
                Padding = new Thickness(10, 0, 8, 0),
                Margin = new Thickness(0, 0, 0, 8),
                Child = searchGrid
            });

            // 左侧竹签导轨 + 弹簧惯性跟随朱砂游珠 + 结果行栈
            var listArena = new Grid();
            listArena.Children.Add(new Border
            {
                Width = 2.2,
                CornerRadius = new CornerRadius(1.1),
                Background = OrchardTheme.Brush(palette.StickCore, 0.68),
                HorizontalAlignment = HorizontalAlignment.Left,
                Margin = new Thickness(8, 6, 0, 6)
            });

            var beadTranslate = new TranslateTransform(0, 11);
            var vermilionBead = new Ellipse
            {
                Width = 9.5,
                Height = 9.5,
                Fill = OrchardTheme.Brush(palette.Brand),
                Stroke = OrchardTheme.HexBrush("#FFE7A3"),
                StrokeThickness = 1.1,
                HorizontalAlignment = HorizontalAlignment.Left,
                VerticalAlignment = VerticalAlignment.Top,
                Margin = new Thickness(4.3, 0, 0, 0),
                RenderTransform = beadTranslate,
                IsHitTestVisible = false,
                Effect = new DropShadowEffect
                {
                    Color = palette.Brand,
                    Opacity = 0.55,
                    BlurRadius = 6,
                    ShadowDepth = 0
                }
            };

            var rowsStack = new StackPanel { Orientation = Orientation.Vertical };
            listArena.Children.Add(rowsStack);
            listArena.Children.Add(vermilionBead);

            var scroller = new ScrollViewer
            {
                MaxHeight = 216,
                VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
                HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
                Content = listArena
            };
            OrchardTheme.ApplySleekScrollViewerStyle(scroller, palette);
            outerCol.Children.Add(scroller);

            var actions = new List<(string Title, string Sub, Action Run, FruitKind? Fruit, bool IsDone)>();
            int selectedIdx = 0;
            var rowBorders = new List<Border>();

            void MoveBeadToSelected(bool animate)
            {
                if (selectedIdx < 0 || selectedIdx >= rowBorders.Count) return;
                for (int i = 0; i < rowBorders.Count; i++)
                {
                    rowBorders[i].Background = i == selectedIdx
                        ? OrchardTheme.Brush(palette.BrandSoft, 0.88)
                        : Brushes.Transparent;
                }

                double targetY = selectedIdx * 36.0 + 13.0;
                if (animate && !OrchardTheme.ReduceMotion)
                {
                    var anim = new DoubleAnimation(targetY, TimeSpan.FromMilliseconds(180))
                    {
                        EasingFunction = new BackEase { Amplitude = 0.32, EasingMode = EasingMode.EaseOut }
                    };
                    beadTranslate.BeginAnimation(TranslateTransform.YProperty, anim);
                }
                else
                {
                    beadTranslate.BeginAnimation(TranslateTransform.YProperty, null);
                    beadTranslate.Y = targetY;
                }
            }

            void RebuildEntries()
            {
                actions.Clear();
                rowBorders.Clear();
                rowsStack.Children.Clear();

                string trimmed = inputBox.Text.Trim();
                promptTb.Visibility = string.IsNullOrEmpty(inputBox.Text) ? Visibility.Visible : Visibility.Collapsed;

                if (!string.IsNullOrEmpty(trimmed))
                {
                    string cleanCreate = trimmed.StartsWith("+", StringComparison.Ordinal)
                        ? trimmed.Substring(1).Trim()
                        : trimmed;
                    if (!string.IsNullOrEmpty(cleanCreate))
                    {
                        actions.Add((
                            $"立即串入新果签：「{cleanCreate}」",
                            "自动解析日期 / @清单 / #标签 / !! 优先级",
                            () =>
                            {
                                store.QuickAdd(cleanCreate);
                                onClose();
                            },
                            FruitKind.Tanghulu,
                            false));
                    }
                }

                if (store.OverdueTriageQueue.Count > 0 &&
                    (string.IsNullOrEmpty(trimmed) || "清酸柠檬逾期".Contains(trimmed, StringComparison.OrdinalIgnoreCase)))
                {
                    actions.Add((
                        $"掀开 3D 扑克「清酸台」（{store.OverdueTriageQueue.Count} 颗酸柠檬）",
                        "左右甩卡极速分拣积压任务",
                        () =>
                        {
                            store.SetOverdueTriageOpen(true);
                            onClose();
                        },
                        FruitKind.Lemon,
                        false));
                }

                (string Title, string Sub, Action Run)[] cmds =
                {
                    ("掀开「二十四节气藏印匣」", $"已解锁 {store.UnlockedSealCount}/24 枚金石方印", () => { onClose(); onOpenSealCabinet(); }),
                    ("生成「今日宣纸日课 2x 海报」", "一键复制高清图入剪贴板或保存 PNG", () => { onClose(); onOpenDayPoster(); }),
                    (store.IsFocusLocked ? "展开「宋式焚香」破风青烟幕" : "拉上封签 · 开启宋式焚香专注", $"{store.FocusDurationMinutes} 分钟一炷香", () =>
                    {
                        if (!store.IsFocusLocked) store.ToggleFocusZipper(true);
                        store.SetIncenseCurtainOpen(true);
                        onClose();
                    }),
                    (store.ActiveCalendarMode == WorkspaceCoordinator.CalendarDisplayMode.DaylightTimeline ? "切回折页周历 / 月历" : "切换至 08:00–22:00 十二时辰光轴",
                        "支持 15m 磁吸拖拽排期", () =>
                        {
                            store.SetCalendarDisplayMode(store.ActiveCalendarMode == WorkspaceCoordinator.CalendarDisplayMode.DaylightTimeline
                                ? WorkspaceCoordinator.CalendarDisplayMode.WeekOrMonth
                                : WorkspaceCoordinator.CalendarDisplayMode.DaylightTimeline);
                            onClose();
                        }),
                    ($"切换昼夜主题（当前：{store.CurrentTheme.ThemeTitle()}）", "圆形破晓帷幕过渡", () =>
                    {
                        var next = store.CurrentTheme switch
                        {
                            WorkspaceCoordinator.ThemeStyle.SolarPaper => WorkspaceCoordinator.ThemeStyle.EmberNight,
                            WorkspaceCoordinator.ThemeStyle.EmberNight => WorkspaceCoordinator.ThemeStyle.MorningGlass,
                            _ => WorkspaceCoordinator.ThemeStyle.SolarPaper
                        };
                        store.SwitchThemeWithCurtain(next, 0.5, 0.14);
                        onClose();
                    })
                };

                foreach (var c in cmds)
                {
                    if (string.IsNullOrEmpty(trimmed) ||
                        c.Title.Contains(trimmed, StringComparison.OrdinalIgnoreCase) ||
                        c.Sub.Contains(trimmed, StringComparison.OrdinalIgnoreCase))
                    {
                        actions.Add((c.Title, c.Sub, c.Run, null, false));
                    }
                }

                foreach (var t in store.SearchTasks(trimmed, string.IsNullOrEmpty(trimmed) ? 4 : 8))
                {
                    var capturedTask = t;
                    actions.Add((
                        capturedTask.Title,
                        $"{capturedTask.List?.ShortName ?? "收集箱"} · {(capturedTask.Status == TaskStatus.Done ? "已完成" : "待办（回车定位）")}",
                        () => { onClose(); onSelectTask(capturedTask); },
                        capturedTask.FruitKind,
                        capturedTask.Status == TaskStatus.Done));
                }

                selectedIdx = Math.Clamp(selectedIdx, 0, Math.Max(0, actions.Count - 1));

                for (int i = 0; i < actions.Count; i++)
                {
                    int rowIdx = i;
                    var entry = actions[i];

                    var rGrid = new Grid { Height = 32 };
                    rGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(18) });
                    rGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                    rGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

                    if (entry.Fruit.HasValue)
                    {
                        var em = FruitVectorRenderer.CreateFruitEmblem(
                            entry.Fruit.Value,
                            14,
                            entry.IsDone ? FruitVisualMode.Flat : FruitVisualMode.Flat,
                            palette,
                            solo: true,
                            tiny: true);
                        em.Margin = new Thickness(0, 0, 6, 0);
                        Grid.SetColumn(em, 1);
                        rGrid.Children.Add(em);
                    }

                    var tStack = new StackPanel { Orientation = Orientation.Vertical, VerticalAlignment = VerticalAlignment.Center };
                    tStack.Children.Add(new TextBlock
                    {
                        Text = entry.Title,
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 11.5,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = OrchardTheme.Brush(entry.IsDone ? palette.InkFaint : palette.Ink),
                        TextTrimming = TextTrimming.CharacterEllipsis
                    });
                    tStack.Children.Add(new TextBlock
                    {
                        Text = entry.Sub,
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 9.5,
                        Foreground = OrchardTheme.Brush(palette.InkFaint),
                        TextTrimming = TextTrimming.CharacterEllipsis
                    });
                    Grid.SetColumn(tStack, 2);
                    rGrid.Children.Add(tStack);

                    var rowBorder = new Border
                    {
                        Height = 36,
                        CornerRadius = new CornerRadius(7),
                        Padding = new Thickness(4, 2, 6, 2),
                        Cursor = Cursors.Hand,
                        Child = rGrid
                    };
                    rowBorder.MouseEnter += (_, _) =>
                    {
                        if (selectedIdx != rowIdx)
                        {
                            selectedIdx = rowIdx;
                            MoveBeadToSelected(animate: true);
                        }
                    };
                    rowBorder.MouseLeftButtonUp += (_, e) =>
                    {
                        e.Handled = true;
                        entry.Run();
                    };

                    rowBorders.Add(rowBorder);
                    rowsStack.Children.Add(rowBorder);
                }

                vermilionBead.Visibility = actions.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
                MoveBeadToSelected(animate: false);
            }

            inputBox.TextChanged += (_, _) =>
            {
                selectedIdx = 0;
                RebuildEntries();
            };

            inputBox.PreviewKeyDown += (_, e) =>
            {
                if (e.Key == Key.Down && actions.Count > 0)
                {
                    e.Handled = true;
                    selectedIdx = (selectedIdx + 1) % actions.Count;
                    MoveBeadToSelected(animate: true);
                }
                else if (e.Key == Key.Up && actions.Count > 0)
                {
                    e.Handled = true;
                    selectedIdx = (selectedIdx - 1 + actions.Count) % actions.Count;
                    MoveBeadToSelected(animate: true);
                }
                else if (e.Key == Key.Enter && actions.Count > 0)
                {
                    e.Handled = true;
                    actions[Math.Clamp(selectedIdx, 0, actions.Count - 1)].Run();
                }
                else if (e.Key == Key.Escape)
                {
                    e.Handled = true;
                    onClose();
                }
            };

            inputBox.Loaded += (_, _) =>
            {
                inputBox.Focus();
                Keyboard.Focus(inputBox);
            };

            RebuildEntries();

            return new Border
            {
                CornerRadius = new CornerRadius(OrchardRadius.M),
                Background = OrchardTheme.Brush(palette.Card, 0.98),
                BorderBrush = OrchardTheme.Brush(palette.LineStrong),
                BorderThickness = new Thickness(1.1),
                Padding = new Thickness(11),
                Effect = new DropShadowEffect
                {
                    Color = Colors.Black,
                    Opacity = palette.IsDark ? 0.52 : 0.20,
                    BlurRadius = 18,
                    ShadowDepth = 6
                },
                Child = outerCol
            };
        }
    }

    // =========================================================================
    // 独立悬浮窗口：二十四节气鎏金藏印匣窗 & 2x 宣纸日课海报导出窗
    // =========================================================================

    public sealed class SeasonalSealCabinetWindow : Window
    {
        public SeasonalSealCabinetWindow(Window owner, WorkspaceCoordinator store)
        {
            Owner = owner;
            Title = "四时印谱 · 二十四节气藏印匣";
            Width = 408;
            SizeToContent = SizeToContent.Height;
            WindowStyle = WindowStyle.None;
            AllowsTransparency = true;
            Background = Brushes.Transparent;
            ResizeMode = ResizeMode.NoResize;
            ShowInTaskbar = false;
            Topmost = true;
            WindowStartupLocation = WindowStartupLocation.CenterOwner;

            SourceInitialized += (_, _) =>
            {
                var hwnd = new WindowInteropHelper(this).Handle;
                TrayAndWin32Controller.HideFromAltTab(hwnd);
            };

            PreviewKeyDown += (_, e) =>
            {
                if (e.Key == Key.Escape) { e.Handled = true; Close(); }
            };

            MouseLeftButtonDown += (_, e) =>
            {
                if (e.ButtonState == MouseButtonState.Pressed && e.OriginalSource is not ButtonBase)
                {
                    try { DragMove(); } catch { }
                }
            };

            var palette = OrchardPalette.Resolve(store.CurrentTheme);
            var card = VisualSpectaclesBuilder.BuildSealCabinetCardContent(
                store.SeasonalSeals,
                store.Almanac?.CurrentTerm,
                palette,
                store.CurrentTheme,
                Close);
            card.Margin = new Thickness(14);
            Content = card;
        }
    }

    public sealed class DaySummaryPosterWindow : Window
    {
        public DaySummaryPosterWindow(Window owner, WorkspaceCoordinator store)
        {
            Owner = owner;
            Title = "今日宣纸日课海报 · 2x 高清制笺";
            Width = 372;
            SizeToContent = SizeToContent.Height;
            WindowStyle = WindowStyle.None;
            AllowsTransparency = true;
            Background = Brushes.Transparent;
            ResizeMode = ResizeMode.NoResize;
            ShowInTaskbar = false;
            Topmost = true;
            WindowStartupLocation = WindowStartupLocation.CenterOwner;

            SourceInitialized += (_, _) =>
            {
                var hwnd = new WindowInteropHelper(this).Handle;
                TrayAndWin32Controller.HideFromAltTab(hwnd);
            };

            PreviewKeyDown += (_, e) =>
            {
                if (e.Key == Key.Escape) { e.Handled = true; Close(); }
            };

            MouseLeftButtonDown += (_, e) =>
            {
                if (e.ButtonState == MouseButtonState.Pressed && e.OriginalSource is not ButtonBase)
                {
                    try { DragMove(); } catch { }
                }
            };

            var palette = OrchardPalette.Resolve(store.CurrentTheme);
            var almanac = SolarAlmanac.Compute(store.TodayYmd);

            var col = new StackPanel { Orientation = Orientation.Vertical, Margin = new Thickness(14) };

            var head = new Grid { Margin = new Thickness(0, 0, 0, 10) };
            head.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            head.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            head.Children.Add(new TextBlock
            {
                Text = "今日宣纸日课海报 · 2x 高清制笺",
                FontFamily = OrchardTheme.SerifFont,
                FontSize = 13,
                FontWeight = FontWeights.Bold,
                Foreground = OrchardTheme.Brush(palette.Ink),
                VerticalAlignment = VerticalAlignment.Center
            });
            var closeBtn = OrchardTheme.CreateBareButton(
                new Border
                {
                    Width = 22,
                    Height = 22,
                    CornerRadius = new CornerRadius(11),
                    Background = OrchardTheme.Brush(palette.TrayBg),
                    Child = OrchardTheme.CreateVectorIcon(VectorIconKind.CloseX, 10, palette.InkFaint, 1.8)
                },
                "关闭",
                onClick: Close);
            Grid.SetColumn(closeBtn, 1);
            head.Children.Add(closeBtn);
            col.Children.Add(head);

            var posterVisual = VisualSpectaclesBuilder.BuildDaySummaryPosterCardContent(
                store.TodayYmd,
                almanac,
                store.TodayTasks,
                store.UnlockedSealCount,
                palette);
            posterVisual.HorizontalAlignment = HorizontalAlignment.Center;
            col.Children.Add(posterVisual);

            var statusTb = new TextBlock
            {
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 10.5,
                FontWeight = FontWeights.SemiBold,
                Foreground = OrchardTheme.Brush(palette.FruitCat(FruitKind.Tennis)),
                HorizontalAlignment = HorizontalAlignment.Center,
                Margin = new Thickness(0, 8, 0, 0),
                Visibility = Visibility.Collapsed
            };
            col.Children.Add(statusTb);

            var btnRow = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                HorizontalAlignment = HorizontalAlignment.Center,
                Margin = new Thickness(0, 10, 0, 2)
            };

            var copyPill = new Border
            {
                CornerRadius = new CornerRadius(14),
                Background = OrchardTheme.Brush(palette.Brand),
                Padding = new Thickness(14, 6.5, 14, 6.5),
                Margin = new Thickness(0, 0, 10, 0),
                Child = new TextBlock
                {
                    Text = "复制 2x 高清海报图",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 11.5,
                    FontWeight = FontWeights.Bold,
                    Foreground = OrchardTheme.Brush(palette.OnBrand)
                }
            };
            btnRow.Children.Add(OrchardTheme.CreateBareButton(copyPill, "复制 2x 宣纸海报至系统剪贴板", onClick: () =>
            {
                var freshPoster = VisualSpectaclesBuilder.BuildDaySummaryPosterCardContent(
                    store.TodayYmd, almanac, store.TodayTasks, store.UnlockedSealCount, palette);
                var rtb = VisualSpectaclesBuilder.RenderElementAt2xRetina(freshPoster, 312);
                Clipboard.SetImage(rtb);
                statusTb.Text = "✓ 已复制 2x Retina 宣纸海报至系统剪贴板";
                statusTb.Visibility = Visibility.Visible;
            }));

            var savePill = new Border
            {
                CornerRadius = new CornerRadius(14),
                Background = OrchardTheme.Brush(palette.Card),
                BorderBrush = OrchardTheme.Brush(palette.LineStrong),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(13, 6.5, 13, 6.5),
                Child = new TextBlock
                {
                    Text = "保存 PNG…",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 11.5,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(palette.Ink)
                }
            };
            btnRow.Children.Add(OrchardTheme.CreateBareButton(savePill, "另存为 2x 高清 PNG 文件", onClick: () =>
            {
                var dlg = new SaveFileDialog
                {
                    Title = "保存 2x 宣纸日课海报",
                    Filter = "PNG 图像 (*.png)|*.png",
                    FileName = $"果签日课-{store.TodayYmd}.png"
                };
                if (dlg.ShowDialog(this) == true)
                {
                    var freshPoster = VisualSpectaclesBuilder.BuildDaySummaryPosterCardContent(
                        store.TodayYmd, almanac, store.TodayTasks, store.UnlockedSealCount, palette);
                    var rtb = VisualSpectaclesBuilder.RenderElementAt2xRetina(freshPoster, 312);
                    var enc = new PngBitmapEncoder();
                    enc.Frames.Add(BitmapFrame.Create(rtb));
                    using var fs = new FileStream(dlg.FileName, FileMode.Create, FileAccess.Write);
                    enc.Save(fs);
                    statusTb.Text = $"✓ 已保存至 {IoPath.GetFileName(dlg.FileName)}";
                    statusTb.Visibility = Visibility.Visible;
                }
            }));

            col.Children.Add(btnRow);

            var card = OrchardTheme.CreateXuanGlassCard(
                palette,
                store.CurrentTheme,
                0.97,
                OrchardRadius.L,
                col,
                trackHoverRim: false,
                includeDropShadow: true,
                visualIntensity: WorkspaceCoordinator.AmbientVisualIntensity.Subtle);
            card.Margin = new Thickness(14);
            Content = card;
        }
    }
}
