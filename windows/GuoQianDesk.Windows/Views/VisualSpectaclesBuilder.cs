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
        private readonly List<(EisenhowerQuadrant Quadrant, Border CellBorder, Brush NormalBorder, Thickness NormalThickness, Color Accent)> _quadrantTargets = new();
        private readonly List<(FruitKind Fruit, Border PocketBorder, Brush NormalBorder, Thickness NormalThickness, Color Accent)> _basketTargets = new();
        private readonly List<(string Key, FrameworkElement Target, Action Trigger)> _springTargets = new();
        private string? _activeSpringKey;
        private DateTime _activeSpringEnteredUtc;
        private string? _firedSpringKey;
        private FrameworkElement? _timelineViewport;
        private FrameworkElement? _timelineCanvas;
        private bool _timelineIsVertical;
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
        public EisenhowerQuadrant? HoveredQuadrant { get; private set; }
        public FruitKind? HoveredBasketFruit { get; private set; }

        public void ResetTargets()
        {
            _dayTargets.Clear();
            _quadrantTargets.Clear();
            _basketTargets.Clear();
            _springTargets.Clear();
            _activeSpringKey = null;
            _firedSpringKey = null;
            _timelineViewport = null;
            _timelineCanvas = null;
            _timelineOuterCard = null;
            _timelineLiveHint = null;
        }

        public void RegisterSpringTrigger(string key, FrameworkElement target, Action trigger)
        {
            _springTargets.RemoveAll(s => string.Equals(s.Key, key, StringComparison.Ordinal));
            _springTargets.Add((key, target, trigger));
        }

        public void AttachOverlayCanvas(Canvas canvas)
        {
            _ghostOverlayCanvas = canvas;
        }

        public void RegisterDayCell(string ymd, Border cellBorder)
        {
            _dayTargets.Add((ymd, cellBorder, cellBorder.BorderBrush, cellBorder.BorderThickness));
        }

        public void RegisterQuadrant(EisenhowerQuadrant quadrant, Border cellBorder, Color accent)
        {
            _quadrantTargets.Add((quadrant, cellBorder, cellBorder.BorderBrush, cellBorder.BorderThickness, accent));
        }

        public void RegisterBasketPocket(FruitKind fruit, Border pocketBorder, Color accent)
        {
            _basketTargets.Add((fruit, pocketBorder, pocketBorder.BorderBrush, pocketBorder.BorderThickness, accent));
        }

        public void RegisterTimeline(string dayYmd, FrameworkElement hitBox, Border outerCard, TextBlock liveHint)
        {
            _timelineDayYmd = dayYmd;
            _timelineViewport = hitBox;
            _timelineCanvas = hitBox;
            _timelineIsVertical = false;
            _timelineOuterCard = outerCard;
            _timelineLiveHint = liveHint;
        }

        public void RegisterVerticalTimeline(string dayYmd, FrameworkElement viewport, FrameworkElement canvas, Border outerCard, TextBlock liveHint)
        {
            _timelineDayYmd = dayYmd;
            _timelineViewport = viewport;
            _timelineCanvas = canvas;
            _timelineIsVertical = true;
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
            return SlotFromRatio(ratio, dayYmd, startHour, endHour);
        }

        public static TimelineClockSlot ComputeVerticalClockSlot(
            double localY,
            double totalHeight,
            string dayYmd,
            int startHour = 8,
            int endHour = 22)
        {
            double usableH = Math.Max(1.0, totalHeight);
            double ratio = Math.Clamp(localY / usableH, 0.0, 1.0);
            return SlotFromRatio(ratio, dayYmd, startHour, endHour);
        }

        private static TimelineClockSlot SlotFromRatio(double ratio, string dayYmd, int startHour, int endHour)
        {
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
            // 严守 AGENTS.md：已完成的任务块不可拖（防误移循环锚点或完成快照）
            if (task.Status == TaskStatus.Done || task.IsSyntheticCompletionRow) return;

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
                Text = "拖入上方日历格或时间轴安排日期",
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

            // 0. 检测弹簧悬停自动掀页（Spring-Loaded Tabs，悬停 >= 380ms 自动切换辰光/月历/四象限）
            string? hitSpringKey = null;
            Action? hitSpringAction = null;
            foreach (var (sKey, sTarget, sAct) in _springTargets)
            {
                if (!sTarget.IsLoaded || sTarget.ActualWidth <= 2) continue;
                try
                {
                    var spOrigin = sTarget.TranslatePoint(new Point(0, 0), cardRoot);
                    var spRect = new Rect(spOrigin.X - 3, spOrigin.Y - 3, sTarget.ActualWidth + 6, sTarget.ActualHeight + 6);
                    if (spRect.Contains(ptInCard))
                    {
                        hitSpringKey = sKey;
                        hitSpringAction = sAct;
                        break;
                    }
                }
                catch { }
            }
            if (hitSpringKey != null)
            {
                if (!string.Equals(_activeSpringKey, hitSpringKey, StringComparison.Ordinal))
                {
                    _activeSpringKey = hitSpringKey;
                    _activeSpringEnteredUtc = now;
                }
                else if (!string.Equals(_firedSpringKey, hitSpringKey, StringComparison.Ordinal) &&
                         (now - _activeSpringEnteredUtc).TotalMilliseconds >= 380.0)
                {
                    _firedSpringKey = hitSpringKey;
                    hitSpringAction?.Invoke();
                    return;
                }
            }
            else
            {
                _activeSpringKey = null;
            }

            // 0b. 优先检测四大磨砂果袋落点（「拖入果袋即赋性」：转串拆果 / 一键定循环发球 / 入早午晚炉 / 切 5m 破冰）
            FruitKind? hitBasket = null;
            if (DraggingTask.Recur == null && DraggingTask.Status == TaskStatus.Pending)
            {
                foreach (var (fk, border, normalBrush, normalThick, accent) in _basketTargets)
                {
                    if (!border.IsLoaded || border.ActualWidth <= 8) continue;
                    var cellOrigin = border.TranslatePoint(new Point(0, 0), cardRoot);
                    var rect = new Rect(cellOrigin.X - 2, cellOrigin.Y - 3, border.ActualWidth + 4, border.ActualHeight + 6);
                    if (hitBasket == null && rect.Contains(ptInCard))
                    {
                        hitBasket = fk;
                        border.BorderBrush = OrchardTheme.Brush(accent);
                        border.BorderThickness = new Thickness(1.8);
                    }
                    else
                    {
                        border.BorderBrush = normalBrush;
                        border.BorderThickness = normalThick;
                    }
                }
            }
            else
            {
                ClearBasketPocketHighlights();
            }

            HoveredBasketFruit = hitBasket;
            if (hitBasket.HasValue)
            {
                HoveredClockSlot = null;
                HoveredDayYmd = null;
                HoveredQuadrant = null;
                ClearDayCellHighlights();
                ClearQuadrantHighlights();
                if (_ghostSubHint != null)
                {
                    _ghostSubHint.Text = hitBasket.Value switch
                    {
                        FruitKind.Tanghulu => "移入项目 · 拆分子任务一步步推进",
                        FruitKind.Tennis => "移入习惯 · 一键设定循环重复周期",
                        FruitKind.Bread => "移入日常 · 归为早/午/晚日常事项",
                        _ => "移入逾期 · 拆出 5 分钟轻松第一步"
                    };
                    _ghostSubHint.Foreground = OrchardTheme.Brush(palette.FruitCat(hitBasket.Value));
                }
                return;
            }
            else if (_ghostSubHint != null)
            {
                _ghostSubHint.Foreground = OrchardTheme.Brush(palette.Brand);
            }

            // 1. 检测十二时辰刻度轴命中
            HoveredClockSlot = null;
            if (_timelineViewport != null && _timelineCanvas != null &&
                _timelineViewport.IsLoaded && _timelineViewport.ActualWidth > 20 && _timelineViewport.ActualHeight > 20)
            {
                var vpTopLeft = _timelineViewport.TranslatePoint(new Point(0, 0), cardRoot);
                var vpRect = new Rect(vpTopLeft.X - 4, vpTopLeft.Y - 4, _timelineViewport.ActualWidth + 8, _timelineViewport.ActualHeight + 8);
                if (vpRect.Contains(ptInCard))
                {
                    var cvTopLeft = _timelineCanvas.TranslatePoint(new Point(0, 0), cardRoot);
                    var slot = _timelineIsVertical
                        ? ComputeVerticalClockSlot(ptInCard.Y - cvTopLeft.Y, _timelineCanvas.ActualHeight, _timelineDayYmd)
                        : ComputeClockSlot(ptInCard.X - cvTopLeft.X, _timelineCanvas.ActualWidth, _timelineDayYmd);
                    HoveredClockSlot = slot;
                    if (_timelineOuterCard != null)
                        _timelineOuterCard.BorderBrush = OrchardTheme.Brush(palette.Brand);
                    if (_timelineLiveHint != null)
                    {
                        _timelineLiveHint.Text = $"磁吸落点 {slot.FormattedClock}";
                        _timelineLiveHint.Foreground = OrchardTheme.Brush(palette.Brand);
                    }
                    if (_ghostSubHint != null)
                        _ghostSubHint.Text = $"安排在 {slot.FormattedClock}（15 分钟对齐）";
                    ClearDayCellHighlights();
                    ClearQuadrantHighlights();
                    HoveredDayYmd = null;
                    HoveredQuadrant = null;
                    return;
                }
            }

            if (_timelineOuterCard != null)
                _timelineOuterCard.BorderBrush = OrchardTheme.Brush(palette.Line);
            if (_timelineLiveHint != null)
            {
                _timelineLiveHint.Text = "真实时长块 · 底缘可拖调耗时";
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
            if (hitYmd != null)
            {
                ClearQuadrantHighlights();
                HoveredQuadrant = null;
                if (_ghostSubHint != null)
                    _ghostSubHint.Text = $"改期至 {hitYmd}";
                return;
            }

            // 3. 检测科学四象限宫格命中
            EisenhowerQuadrant? hitQuad = null;
            foreach (var (q, border, normalBrush, normalThick, accent) in _quadrantTargets)
            {
                if (!border.IsLoaded || border.ActualWidth <= 10) continue;
                var cellOrigin = border.TranslatePoint(new Point(0, 0), cardRoot);
                var rect = new Rect(cellOrigin.X, cellOrigin.Y, border.ActualWidth, border.ActualHeight);
                if (hitQuad == null && rect.Contains(ptInCard))
                {
                    hitQuad = q;
                    border.BorderBrush = OrchardTheme.Brush(accent);
                    border.BorderThickness = new Thickness(1.5);
                }
                else
                {
                    border.BorderBrush = normalBrush;
                    border.BorderThickness = normalThick;
                }
            }

            HoveredQuadrant = hitQuad;
            if (_ghostSubHint != null)
            {
                _ghostSubHint.Text = hitQuad.HasValue
                    ? $"移入四象限 · {hitQuad.Value.Title()}（{hitQuad.Value.Subtitle()}）"
                    : "拖入果袋赋性，或拖至日历/时辰/四象限调排";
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

        private void ClearQuadrantHighlights()
        {
            foreach (var (_, border, normalBrush, normalThick, _) in _quadrantTargets)
            {
                border.BorderBrush = normalBrush;
                border.BorderThickness = normalThick;
            }
        }

        private void ClearBasketPocketHighlights()
        {
            foreach (var (_, border, normalBrush, normalThick, _) in _basketTargets)
            {
                border.BorderBrush = normalBrush;
                border.BorderThickness = normalThick;
            }
        }

        public void EndDrag(WorkspaceCoordinator store, FrameworkElement cardRoot, Point ptInCard)
        {
            var task = DraggingTask;
            var basket = HoveredBasketFruit;
            var slot = HoveredClockSlot;
            var day = HoveredDayYmd;
            var quad = HoveredQuadrant;

            DraggingTask = null;
            HoveredBasketFruit = null;
            HoveredClockSlot = null;
            HoveredDayYmd = null;
            HoveredQuadrant = null;
            _activeSpringKey = null;
            _firedSpringKey = null;
            ClearDayCellHighlights();
            ClearQuadrantHighlights();
            ClearBasketPocketHighlights();
            _ghostOverlayCanvas?.Children.Clear();

            if (task == null) return;
            double normX = ptInCard.X / Math.Max(1.0, cardRoot.ActualWidth);
            double normY = ptInCard.Y / Math.Max(1.0, cardRoot.ActualHeight);
            string colorHex = task.FruitKind?.DefaultColorHex() ?? task.List?.Color ?? "#C23A2E";

            if (basket.HasValue)
            {
                if (store.EndowTaskIntoFruitPocket(task, basket.Value))
                    store.TriggerInkBloom(normX, normY, basket.Value.DefaultColorHex());
            }
            else if (slot.HasValue)
            {
                if (store.ScheduleTaskAtClock(task, slot.Value.DayYmd, slot.Value.Hour, slot.Value.QuarterMinute))
                    store.TriggerInkBloom(normX, normY, colorHex);
            }
            else if (!string.IsNullOrEmpty(day))
            {
                if (store.ScheduleTaskOnDate(task, day))
                    store.TriggerInkBloom(normX, normY, colorHex);
            }
            else if (quad.HasValue)
            {
                if (store.MoveTaskToQuadrant(task, quad.Value))
                    store.TriggerInkBloom(normX, normY, colorHex);
            }
        }
    }

    /// <summary>
    /// `GuoQianDesk v2.2.0` Windows WPF 高燃视觉奇观与空间交互组件总成（与 macOS SwiftUI 1:1 同构）。
    /// </summary>
    public static class VisualSpectaclesBuilder
    {
        // =====================================================================
        // 1. 08:00–22:00 十二时辰真实时长块 + 外部 .ics 日历同屏双车道光轴
        // =====================================================================
        public static FrameworkElement CreateDaylightTimeline(
            string dayYmd,
            bool isToday,
            IReadOnlyList<TaskItem> tasks,
            TimeZoneInfo timeZone,
            OrchardPalette palette,
            StickerDragSessionWpf? dragSession,
            Action onSwitchToCalendar,
            Action<TaskItem> onSelectTask,
            bool isExpanded = false,
            IReadOnlyList<SubscribedCalendarEvent>? icsEvents = null,
            Action? onOpenSmartPlan = null,
            Action<TaskItem, int>? onResizeTaskDuration = null)
        {
            const int startHour = 8;
            const int endHour = 22;
            const double hourHeight = 42.0;
            const double gutterWidth = 40.0;

            var safeIcs = icsEvents ?? Array.Empty<SubscribedCalendarEvent>();
            var allDayIcs = safeIcs.Where(e => e.AllDay).ToList();

            var col = new StackPanel { Orientation = Orientation.Vertical };

            // 顶栏
            var topGrid = new Grid { Margin = new Thickness(0, 0, 0, 4) };
            topGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            topGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            topGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            topGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var titleStack = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            titleStack.Children.Add(OrchardTheme.CreateVectorIcon(VectorIconKind.Sundial, 11, palette.Brand));
            titleStack.Children.Add(new TextBlock
            {
                Text = "今日时间轴",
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
                Text = "按时长显示 · 拖动底边可调整时长",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 9.5,
                FontWeight = FontWeights.Medium,
                Foreground = OrchardTheme.Brush(palette.InkFaint),
                VerticalAlignment = VerticalAlignment.Center,
                TextTrimming = TextTrimming.CharacterEllipsis
            };
            Grid.SetColumn(liveHintTb, 1);
            topGrid.Children.Add(liveHintTb);

            if (onOpenSmartPlan != null)
            {
                var planInner = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
                var spIcon = OrchardTheme.CreateVectorIcon(VectorIconKind.SparkleGlass, 9, palette.InkSoft);
                spIcon.Margin = new Thickness(0, 0, 3, 0);
                planInner.Children.Add(spIcon);
                var planTb = new TextBlock
                {
                    Text = "自动排时间",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 9.5,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(palette.InkSoft)
                };
                planInner.Children.Add(planTb);
                var planPill = new Border
                {
                    CornerRadius = new CornerRadius(9),
                    Background = OrchardTheme.Brush(palette.Card, 0.88),
                    BorderBrush = OrchardTheme.Brush(palette.Line),
                    BorderThickness = new Thickness(0.9),
                    Padding = new Thickness(6.5, 2, 6.5, 2),
                    Margin = new Thickness(4, 0, 4, 0),
                    Child = planInner
                };
                planPill.MouseEnter += (_, _) =>
                {
                    planPill.BorderBrush = OrchardTheme.Brush(palette.Brand, 0.55);
                    planTb.Foreground = OrchardTheme.Brush(palette.Brand);
                };
                planPill.MouseLeave += (_, _) =>
                {
                    planPill.BorderBrush = OrchardTheme.Brush(palette.Line);
                    planTb.Foreground = OrchardTheme.Brush(palette.InkSoft);
                };
                var planBtn = OrchardTheme.CreateBareButton(planPill, "自动避开日程冲突，将待办排入今日空闲时段", onClick: onOpenSmartPlan);
                Grid.SetColumn(planBtn, 2);
                topGrid.Children.Add(planBtn);
            }

            var backInner = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            var backIc = OrchardTheme.CreateVectorIcon(VectorIconKind.CalendarGrid, 9, palette.InkSoft);
            backIc.Margin = new Thickness(0, 0, 3, 0);
            backInner.Children.Add(backIc);
            backInner.Children.Add(new TextBlock
            {
                Text = isExpanded ? "月历" : "周历",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 9.5,
                FontWeight = FontWeights.SemiBold,
                Foreground = OrchardTheme.Brush(palette.InkSoft)
            });
            var backPill = new Border
            {
                CornerRadius = new CornerRadius(9),
                Background = OrchardTheme.Brush(palette.Card, 0.88),
                BorderBrush = OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(6.5, 2, 6.5, 2),
                Child = backInner
            };
            dragSession?.RegisterSpringTrigger("timeline-to-cal", backPill, onSwitchToCalendar);
            var backBtn = OrchardTheme.CreateBareButton(backPill, "切回折页日历视图（拖拽任务悬停 380ms 自动展开）", onClick: onSwitchToCalendar);
            Grid.SetColumn(backBtn, 3);
            topGrid.Children.Add(backBtn);
            col.Children.Add(topGrid);

            // 全天外部 ICS 日程带
            if (allDayIcs.Count > 0)
            {
                var adRow = new StackPanel { Orientation = Orientation.Horizontal };
                adRow.Children.Add(new Border
                {
                    CornerRadius = new CornerRadius(3.5),
                    Background = OrchardTheme.Brush(palette.TrayBg),
                    Padding = new Thickness(4.5, 1.5, 4.5, 1.5),
                    Margin = new Thickness(0, 0, 5, 0),
                    Child = new TextBlock
                    {
                        Text = "全天",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 8.5,
                        FontWeight = FontWeights.Bold,
                        Foreground = OrchardTheme.Brush(palette.InkFaint)
                    }
                });
                foreach (var ev in allDayIcs)
                {
                    Color c = OrchardTheme.Hex(ev.Color);
                    var evStack = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
                    evStack.Children.Add(new Ellipse
                    {
                        Width = 5.5,
                        Height = 5.5,
                        Fill = OrchardTheme.Brush(c),
                        Margin = new Thickness(0, 0, 4, 0)
                    });
                    evStack.Children.Add(new TextBlock
                    {
                        Text = $"[{ev.SourceName}] {ev.Summary}",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 9.5,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = OrchardTheme.Brush(palette.Ink),
                        MaxWidth = 220,
                        TextTrimming = TextTrimming.CharacterEllipsis
                    });
                    adRow.Children.Add(new Border
                    {
                        CornerRadius = new CornerRadius(9),
                        Background = OrchardTheme.Brush(c, palette.IsDark ? 0.22 : 0.12),
                        BorderBrush = OrchardTheme.Brush(c, 0.45),
                        BorderThickness = new Thickness(0.8),
                        Padding = new Thickness(6.5, 2, 6.5, 2),
                        Margin = new Thickness(0, 0, 5, 0),
                        Child = evStack
                    });
                }
                col.Children.Add(new ScrollViewer
                {
                    HorizontalScrollBarVisibility = ScrollBarVisibility.Hidden,
                    VerticalScrollBarVisibility = ScrollBarVisibility.Disabled,
                    Margin = new Thickness(0, 0, 0, 4),
                    Content = adRow
                });
            }

            // 纵向真实比例双车道时间轴画布
            var scaleHost = new VerticalTwoLaneTimelineCanvas(
                dayYmd,
                isToday,
                tasks,
                safeIcs,
                timeZone,
                palette,
                startHour,
                endHour,
                hourHeight,
                gutterWidth,
                liveHintTb,
                onSelectTask,
                onResizeTaskDuration)
            {
                Height = (endHour - startHour) * hourHeight
            };

            var scroller = new ScrollViewer
            {
                Height = isExpanded ? 176 : 92,
                VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
                HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
                Content = scaleHost
            };
            OrchardTheme.ApplySleekScrollViewerStyle(scroller, palette);
            scroller.Loaded += (_, _) =>
            {
                double initOffset = Math.Max(0, (scaleHost.PreferredAnchorHour - startHour) * hourHeight);
                scroller.ScrollToVerticalOffset(initOffset);
            };
            col.Children.Add(scroller);

            var outer = new Border
            {
                CornerRadius = new CornerRadius(OrchardRadius.M),
                Background = OrchardTheme.Brush(palette.Card, 0.84),
                BorderBrush = OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(8, 6, 8, 6),
                Child = col
            };

            dragSession?.RegisterVerticalTimeline(dayYmd, scroller, scaleHost, outer, liveHintTb);
            return outer;
        }

        private sealed class VerticalTwoLaneTimelineCanvas : Canvas
        {
            private static readonly Dictionary<int, string> BranchByHour = new()
            {
                [8] = "辰", [10] = "巳", [12] = "午", [14] = "未",
                [16] = "申", [18] = "酉", [20] = "戌", [22] = "亥"
            };

            private readonly string _dayYmd;
            private readonly bool _isToday;
            private readonly IReadOnlyList<TaskItem> _tasks;
            private readonly IReadOnlyList<SubscribedCalendarEvent> _icsEvents;
            private readonly TimeZoneInfo _tz;
            private readonly OrchardPalette _palette;
            private readonly int _startHour;
            private readonly int _endHour;
            private readonly double _hourHeight;
            private readonly double _gutterWidth;
            private readonly TextBlock _hintTb;
            private readonly Action<TaskItem> _onSelectTask;
            private readonly Action<TaskItem, int>? _onResizeTaskDuration;
            private readonly Dictionary<int, int> _previewDurationByTaskId = new();
            private bool _expandAllLanes;

            public int PreferredAnchorHour { get; private set; } = 9;

            private sealed record TimedEntry(
                double StartMin,
                double EndMin,
                string TimeLabel,
                TaskItem? Task,
                SubscribedCalendarEvent? IcsEvent);

            public VerticalTwoLaneTimelineCanvas(
                string dayYmd,
                bool isToday,
                IReadOnlyList<TaskItem> tasks,
                IReadOnlyList<SubscribedCalendarEvent> icsEvents,
                TimeZoneInfo tz,
                OrchardPalette palette,
                int startHour,
                int endHour,
                double hourHeight,
                double gutterWidth,
                TextBlock hintTb,
                Action<TaskItem> onSelectTask,
                Action<TaskItem, int>? onResizeTaskDuration)
            {
                _dayYmd = dayYmd;
                _isToday = isToday;
                _tasks = tasks;
                _icsEvents = icsEvents;
                _tz = tz;
                _palette = palette;
                _startHour = startHour;
                _endHour = endHour;
                _hourHeight = hourHeight;
                _gutterWidth = gutterWidth;
                _hintTb = hintTb;
                _onSelectTask = onSelectTask;
                _onResizeTaskDuration = onResizeTaskDuration;
                Background = Brushes.Transparent;

                ComputePreferredAnchor();
                SizeChanged += (_, _) => RebuildChildren();
            }

            private List<TimedEntry> CollectEntries()
            {
                var list = new List<TimedEntry>();
                double minWin = _startHour * 60.0;
                double maxWin = _endHour * 60.0;

                foreach (var task in _tasks)
                {
                    if (TimeZoneHelper.ParseIso(task.EffectiveIso, _tz) is not DateTimeOffset dt) continue;
                    var wp = TimeZoneHelper.GetWallParts(dt, _tz);
                    if (wp.Hour == 0 && wp.Minute == 0) continue; // 00:00 视作未定钟点的全天待办
                    double startM = wp.Hour * 60.0 + wp.Minute;
                    int dur = _previewDurationByTaskId.TryGetValue(task.Id, out int pDur) ? pDur : (task.DurationMin ?? 30);
                    double endM = startM + Math.Max(15, dur);
                    if (endM <= minWin || startM >= maxWin) continue;
                    int eTot = (int)Math.Round(endM);
                    string label = $"{wp.Hour:D2}:{wp.Minute:D2}–{Math.Min(23, eTot / 60):D2}:{eTot % 60:D2}";
                    list.Add(new TimedEntry(Math.Max(minWin, startM), Math.Min(maxWin, Math.Max(startM + 15, endM)), label, task, null));
                }

                foreach (var ev in _icsEvents.Where(e => !e.AllDay))
                {
                    if (TimeZoneHelper.ParseIso(ev.StartIso, _tz) is not DateTimeOffset sDt ||
                        TimeZoneHelper.ParseIso(ev.EndIso, _tz) is not DateTimeOffset eDt) continue;
                    var sWp = TimeZoneHelper.GetWallParts(sDt, _tz);
                    var eWp = TimeZoneHelper.GetWallParts(eDt, _tz);
                    double startM = string.CompareOrdinal(sWp.Ymd, _dayYmd) < 0 ? minWin : (sWp.Hour * 60.0 + sWp.Minute);
                    double endM = string.CompareOrdinal(eWp.Ymd, _dayYmd) > 0 ? maxWin : Math.Max(startM + 15, eWp.Hour * 60.0 + eWp.Minute);
                    if (endM <= minWin || startM >= maxWin) continue;
                    int sTot = (int)Math.Round(startM);
                    int eTot = (int)Math.Round(endM);
                    string label = $"{sTot / 60:D2}:{sTot % 60:D2}–{Math.Min(23, eTot / 60):D2}:{eTot % 60:D2}";
                    list.Add(new TimedEntry(Math.Max(minWin, startM), Math.Min(maxWin, Math.Max(startM + 15, endM)), label, null, ev));
                }

                return list;
            }

            private void ComputePreferredAnchor()
            {
                var entries = CollectEntries();
                if (entries.Count > 0)
                {
                    int minHr = (int)Math.Floor(entries.Min(e => e.StartMin) / 60.0);
                    PreferredAnchorHour = Math.Clamp(minHr, _startHour, _endHour - 3);
                }
                else if (_isToday)
                {
                    int nowHr = TimeZoneHelper.GetWallParts(DateTimeOffset.UtcNow, _tz).Hour;
                    PreferredAnchorHour = Math.Clamp(nowHr - 1, _startHour, _endHour - 3);
                }
                else
                {
                    PreferredAnchorHour = 9;
                }
            }

            private void RebuildChildren()
            {
                Children.Clear();
                double w = ActualWidth;
                if (w <= 60) return;

                double laneTotalW = Math.Max(60.0, w - _gutterWidth - 6.0);
                double totalH = (_endHour - _startHour) * _hourHeight;

                // 1. 整点水平标尺线与支辰标签
                for (int hr = _startHour; hr <= _endHour; hr++)
                {
                    double y = (hr - _startHour) * _hourHeight;
                    string lbl = BranchByHour.TryGetValue(hr, out var br) ? $"{hr:D2}{br}" : $"{hr:D2}";

                    var tb = new TextBlock
                    {
                        Text = lbl,
                        FontFamily = OrchardTheme.MonoFont,
                        FontSize = 8.5,
                        Foreground = OrchardTheme.Brush(_palette.InkFaint),
                        Width = _gutterWidth - 5,
                        TextAlignment = TextAlignment.Right
                    };
                    SetLeft(tb, 0);
                    SetTop(tb, Math.Clamp(y - 6, 0, totalH - 12));
                    Children.Add(tb);

                    var line = new Rectangle
                    {
                        Width = laneTotalW + 4,
                        Height = 0.8,
                        Fill = OrchardTheme.Brush(_palette.Line, 0.68),
                        IsHitTestVisible = false
                    };
                    SetLeft(line, _gutterWidth);
                    SetTop(line, y);
                    Children.Add(line);
                }

                // 2. 当前时刻朱砂日晷线（严守 AGENTS.md：画在事件块底层！）
                var wpNow = TimeZoneHelper.GetWallParts(DateTimeOffset.UtcNow, _tz);
                double nowMins = wpNow.Hour * 60.0 + wpNow.Minute;
                if (_isToday && nowMins >= _startHour * 60 && nowMins <= _endHour * 60)
                {
                    double ny = (nowMins - _startHour * 60.0) / 60.0 * _hourHeight;
                    var dot = new Ellipse
                    {
                        Width = 6,
                        Height = 6,
                        Fill = OrchardTheme.Brush(_palette.Brand),
                        IsHitTestVisible = false
                    };
                    SetLeft(dot, _gutterWidth - 2);
                    SetTop(dot, ny - 3);
                    Children.Add(dot);

                    var nLine = new Rectangle
                    {
                        Width = laneTotalW + 2,
                        Height = 1.2,
                        Fill = OrchardTheme.Brush(_palette.Brand, 0.82),
                        IsHitTestVisible = false
                    };
                    SetLeft(nLine, _gutterWidth + 2);
                    SetTop(nLine, ny - 0.6);
                    Children.Add(nLine);
                }

                // 3. 双车道真实时长块排布（待办 + 外部 ICS）
                var entries = CollectEntries();
                var inputBlocks = entries
                    .Select(e => new IcsAndTimelineLayoutEngine.TimelineInputBlock(e.StartMin, e.EndMin))
                    .ToList();
                var layout = IcsAndTimelineLayoutEngine.LayoutColumnBlocks(inputBlocks, _expandAllLanes ? 4 : 2);

                // 仅在未完成待办与外部有效 ICS 日程之间判定真实撞期（已完成任务不触发虚假红色「撞期」警报）
                var activeIndices = Enumerable.Range(0, entries.Count)
                    .Where(i => entries[i].Task?.Status != TaskStatus.Done)
                    .ToList();
                var activeLayout = IcsAndTimelineLayoutEngine.LayoutColumnBlocks(
                    activeIndices.Select(i => inputBlocks[i]).ToList(),
                    _expandAllLanes ? 4 : 2);
                var activeConflictIndices = new HashSet<int>();
                for (int ai = 0; ai < activeIndices.Count && ai < activeLayout.Placements.Count; ai++)
                {
                    if (activeLayout.Placements[ai].HasConflict)
                        activeConflictIndices.Add(activeIndices[ai]);
                }
                int conflictCount = activeConflictIndices.Count;
                if (conflictCount > 0 && !_previewDurationByTaskId.Any())
                {
                    _hintTb.Text = $"撞期 {conflictCount} 项 · 已双车道并排";
                    _hintTb.Foreground = OrchardTheme.Brush(_palette.Brand);
                }

                for (int idx = 0; idx < entries.Count; idx++)
                {
                    var entry = entries[idx];
                    var placement = idx < layout.Placements.Count
                        ? layout.Placements[idx]
                        : new IcsAndTimelineLayoutEngine.TimelineBlockPlacement(0, 1, false, false);
                    if (placement.Folded) continue;

                    const double gap = 4.0;
                    int cols = Math.Max(1, placement.TotalLanes);
                    double blockW = Math.Max(48.0, (laneTotalW - gap * (cols - 1)) / cols);
                    double blockX = _gutterWidth + 2.0 + placement.Lane * (blockW + gap);
                    double blockY = (entry.StartMin - _startHour * 60.0) / 60.0 * _hourHeight;
                    double rawH = (entry.EndMin - entry.StartMin) / 60.0 * _hourHeight;
                    double blockH = Math.Max(21.0, rawH - 2.0); // 首尾相接留 2px 呼吸缝
                    bool hasActiveConflict = activeConflictIndices.Contains(idx);

                    var blockEl = entry.Task != null
                        ? BuildTaskTimeBlock(entry.Task, entry.TimeLabel, hasActiveConflict, blockW, blockH)
                        : BuildIcsTimeBlock(entry.IcsEvent!, entry.TimeLabel, hasActiveConflict, blockW, blockH);

                    SetLeft(blockEl, blockX);
                    SetTop(blockEl, blockY);
                    Children.Add(blockEl);
                }

                // 4. 超出 2 车道的折叠簇 `+N` 胶囊（点击整列摊开）
                foreach (var cluster in layout.MoreClusters)
                {
                    const double gap = 4.0;
                    int cols = Math.Max(1, cluster.TotalLanes);
                    double blockW = Math.Max(48.0, (laneTotalW - gap * (cols - 1)) / cols);
                    double blockX = _gutterWidth + 2.0 + cluster.Lane * (blockW + gap);
                    double blockY = (cluster.StartMinute - _startHour * 60.0) / 60.0 * _hourHeight;

                    var morePill = new Border
                    {
                        Width = blockW,
                        Height = 21,
                        CornerRadius = new CornerRadius(5),
                        Background = OrchardTheme.Brush(_palette.BrandSoft),
                        BorderBrush = OrchardTheme.Brush(_palette.Brand, 0.65),
                        BorderThickness = new Thickness(1),
                        Child = new TextBlock
                        {
                            Text = $"+{cluster.Count} 项重叠 · 点此摊开",
                            FontFamily = OrchardTheme.PrimaryFont,
                            FontSize = 9,
                            FontWeight = FontWeights.Bold,
                            Foreground = OrchardTheme.Brush(_palette.Brand),
                            HorizontalAlignment = HorizontalAlignment.Center,
                            VerticalAlignment = VerticalAlignment.Center
                        }
                    };
                    var moreBtn = OrchardTheme.CreateBareButton(morePill, "点击摊开全部重叠车道", onClick: () =>
                    {
                        _expandAllLanes = true;
                        RebuildChildren();
                    });
                    SetLeft(moreBtn, blockX);
                    SetTop(moreBtn, blockY);
                    Children.Add(moreBtn);
                }
            }

            private FrameworkElement BuildTaskTimeBlock(
                TaskItem task,
                string timeLabel,
                bool hasActiveConflict,
                double width,
                double height)
            {
                bool isDone = task.Status == TaskStatus.Done;
                Color accent = task.FruitKind is FruitKind af ? _palette.FruitCat(af) : _palette.Brand;
                Color tone = task.FruitKind is FruitKind tf ? _palette.FruitTone(tf) : _palette.CardRaised;
                bool canResize = !isDone && !task.IsSyntheticCompletionRow && _onResizeTaskDuration != null;

                var head = new Grid();
                head.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                head.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                head.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                FrameworkElement icon = task.FruitKind is FruitKind fk
                    ? FruitVectorRenderer.CreateFruitEmblem(fk, 12.5, isDone ? FruitVisualMode.Flat : FruitVisualMode.Line, _palette, solo: true, tiny: true)
                    : FruitVectorRenderer.CreatePlainRingOrStamp(11.5, isDone, task.List?.Color, _palette);
                icon.Margin = new Thickness(0, 0, 4, 0);
                Grid.SetColumn(icon, 0);
                head.Children.Add(icon);

                var titleTb = new TextBlock
                {
                    Text = task.Title,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10,
                    FontWeight = isDone ? FontWeights.Normal : FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(isDone ? _palette.InkFaint : _palette.Ink),
                    TextDecorations = isDone ? TextDecorations.Strikethrough : null,
                    TextTrimming = TextTrimming.CharacterEllipsis,
                    VerticalAlignment = VerticalAlignment.Center
                };
                Grid.SetColumn(titleTb, 1);
                head.Children.Add(titleTb);

                if (hasActiveConflict && !isDone)
                {
                    var conflictBadge = new Border
                    {
                        CornerRadius = new CornerRadius(3),
                        Background = OrchardTheme.Brush(_palette.Brand),
                        Padding = new Thickness(4, 0.5, 4, 0.5),
                        Margin = new Thickness(3, 0, 0, 0),
                        Child = new TextBlock
                        {
                            Text = "撞期",
                            FontFamily = OrchardTheme.PrimaryFont,
                            FontSize = 8,
                            FontWeight = FontWeights.Bold,
                            Foreground = OrchardTheme.Brush(_palette.OnBrand)
                        }
                    };
                    Grid.SetColumn(conflictBadge, 2);
                    head.Children.Add(conflictBadge);
                }

                var contentCol = new StackPanel { Orientation = Orientation.Vertical };
                contentCol.Children.Add(head);
                if (height >= 32)
                {
                    contentCol.Children.Add(new TextBlock
                    {
                        Text = timeLabel,
                        FontFamily = OrchardTheme.MonoFont,
                        FontSize = 8.5,
                        Foreground = OrchardTheme.Brush(_palette.InkFaint),
                        Margin = new Thickness(0, 1, 0, 0)
                    });
                }

                var bodyBtn = OrchardTheme.CreateBareButton(
                    new Border
                    {
                        Padding = new Thickness(5.5, 2.5, 5.5, canResize ? 5 : 2),
                        Child = contentCol
                    },
                    $"{timeLabel} · {task.Title}",
                    onClick: () => _onSelectTask(task));

                bodyBtn.MouseEnter += (_, _) =>
                {
                    _hintTb.Text = $"{timeLabel} · {task.Title}";
                    _hintTb.Foreground = OrchardTheme.Brush(_palette.InkSoft);
                };

                var hostGrid = new Grid { Width = width, Height = height };
                hostGrid.Children.Add(bodyBtn);

                var outerBlockBorder = new Border
                {
                    Width = width,
                    Height = height,
                    CornerRadius = new CornerRadius(5),
                    Background = isDone
                        ? OrchardTheme.Brush(_palette.TrayBg, 0.85)
                        : OrchardTheme.Brush(tone, _palette.IsDark ? 0.88 : 0.92),
                    BorderBrush = hasActiveConflict && !isDone
                        ? OrchardTheme.Brush(_palette.Brand)
                        : OrchardTheme.Brush(accent, isDone ? 0.32 : 0.62),
                    BorderThickness = new Thickness(hasActiveConflict && !isDone ? 1.2 : 0.9),
                    Child = hostGrid
                };

                // 底缘 15m 步进时长拉伸手把（拖拽中实时弹性更新块高，不销毁手把捕鼠）
                if (canResize)
                {
                    var handle = new Border
                    {
                        Height = 7,
                        VerticalAlignment = VerticalAlignment.Bottom,
                        Background = Brushes.Transparent,
                        Cursor = Cursors.SizeNS,
                        ToolTip = "上下拖拽底缘，按 15 分钟步进调整预计耗时",
                        Child = new Border
                        {
                            Width = Math.Min(26, width * 0.35),
                            Height = 2.5,
                            CornerRadius = new CornerRadius(1.2),
                            Background = OrchardTheme.Brush(accent, 0.45),
                            HorizontalAlignment = HorizontalAlignment.Center,
                            VerticalAlignment = VerticalAlignment.Bottom,
                            Margin = new Thickness(0, 0, 0, 1.5)
                        }
                    };

                    bool resizing = false;
                    Point startPt = default;
                    int baseDur = task.DurationMin ?? 30;

                    handle.MouseLeftButtonDown += (_, e) =>
                    {
                        e.Handled = true;
                        resizing = true;
                        startPt = e.GetPosition(this);
                        baseDur = task.DurationMin ?? 30;
                        handle.CaptureMouse();
                    };
                    handle.MouseMove += (_, e) =>
                    {
                        if (!resizing) return;
                        double dy = e.GetPosition(this).Y - startPt.Y;
                        int deltaMins = (int)Math.Round(dy / _hourHeight * 60.0);
                        int snapped = Math.Clamp(((baseDur + deltaMins + 7) / 15) * 15, 15, 360);
                        if (!_previewDurationByTaskId.TryGetValue(task.Id, out int cur) || cur != snapped)
                        {
                            _previewDurationByTaskId[task.Id] = snapped;
                            double previewH = Math.Max(21.0, (snapped / 60.0 * _hourHeight) - 2.0);
                            hostGrid.Height = previewH;
                            outerBlockBorder.Height = previewH;
                            _hintTb.Text = $"调整耗时：{snapped} 分钟 · {task.Title}";
                            _hintTb.Foreground = OrchardTheme.Brush(_palette.Brand);
                        }
                    };
                    handle.MouseLeftButtonUp += (_, e) =>
                    {
                        if (!resizing) return;
                        e.Handled = true;
                        resizing = false;
                        handle.ReleaseMouseCapture();
                        if (_previewDurationByTaskId.TryGetValue(task.Id, out int finalDur))
                        {
                            _previewDurationByTaskId.Remove(task.Id);
                            _onResizeTaskDuration?.Invoke(task, finalDur);
                        }
                        RebuildChildren();
                    };
                    hostGrid.Children.Add(handle);
                }

                return outerBlockBorder;
            }

            private FrameworkElement BuildIcsTimeBlock(
                SubscribedCalendarEvent ev,
                string timeLabel,
                bool hasActiveConflict,
                double width,
                double height)
            {
                Color c = OrchardTheme.Hex(ev.Color);
                var row = new Grid();
                row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(3) });
                row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

                row.Children.Add(new Border
                {
                    Background = OrchardTheme.Brush(c),
                    CornerRadius = new CornerRadius(4, 0, 0, 4)
                });

                var col = new StackPanel { Orientation = Orientation.Vertical, Margin = new Thickness(5, 2.5, 5, 2.5) };
                var head = new Grid();
                head.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                head.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                var titleTb = new TextBlock
                {
                    Text = $"[{ev.SourceName}] {ev.Summary}",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 9.5,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(_palette.Ink),
                    TextWrapping = height >= 46 ? TextWrapping.Wrap : TextWrapping.NoWrap,
                    TextTrimming = TextTrimming.CharacterEllipsis,
                    MaxHeight = height >= 46 ? 28 : 15
                };
                Grid.SetColumn(titleTb, 0);
                head.Children.Add(titleTb);

                if (hasActiveConflict)
                {
                    var cb = new Border
                    {
                        CornerRadius = new CornerRadius(3),
                        Background = OrchardTheme.Brush(_palette.BrandSoft),
                        Padding = new Thickness(3.5, 0.5, 3.5, 0.5),
                        Margin = new Thickness(3, 0, 0, 0),
                        VerticalAlignment = VerticalAlignment.Top,
                        Child = new TextBlock
                        {
                            Text = "撞期",
                            FontFamily = OrchardTheme.PrimaryFont,
                            FontSize = 8,
                            FontWeight = FontWeights.Bold,
                            Foreground = OrchardTheme.Brush(_palette.Brand)
                        }
                    };
                    Grid.SetColumn(cb, 1);
                    head.Children.Add(cb);
                }
                col.Children.Add(head);

                if (height >= 32)
                {
                    col.Children.Add(new TextBlock
                    {
                        Text = timeLabel,
                        FontFamily = OrchardTheme.MonoFont,
                        FontSize = 8.5,
                        Foreground = OrchardTheme.Brush(_palette.InkSoft),
                        Margin = new Thickness(0, 1, 0, 0)
                    });
                }

                Grid.SetColumn(col, 1);
                row.Children.Add(col);

                var card = new Border
                {
                    Width = width,
                    Height = height,
                    CornerRadius = new CornerRadius(5),
                    Background = OrchardTheme.Brush(c, _palette.IsDark ? 0.22 : 0.13),
                    BorderBrush = OrchardTheme.Brush(c, 0.50),
                    BorderThickness = new Thickness(0.9),
                    ToolTip = $"外部日历 [{ev.SourceName}] {timeLabel} · {ev.Summary}",
                    Child = row
                };
                card.MouseEnter += (_, _) =>
                {
                    _hintTb.Text = $"[{ev.SourceName}] {timeLabel} · {ev.Summary}";
                    _hintTb.Foreground = OrchardTheme.Brush(_palette.InkSoft);
                };
                return card;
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

        private sealed class IncenseZenCurtainControl : Border, IFocusTickUpdatable
        {
            private readonly IncenseSmokeSurface _smokeSurface;
            private readonly TextBlock _countdownTb;
            private readonly TextBlock _boundTitleTb;
            private readonly TextBlock _captionTb;
            private readonly OrchardPalette _palette;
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
                _palette = palette;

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

                var collapsePill = BuildCurtainPill("收幕看签", VectorIconKind.ChevronDown, palette.InkSoft, palette.Card, palette.Line);
                var collapseBtn = OrchardTheme.CreateBareButton(collapsePill, "收起焚香幕返回列表", onClick: onCollapseCurtain);
                Grid.SetColumn(collapseBtn, 0);
                topBar.Children.Add(collapseBtn);

                if (onShrinkToPill != null)
                {
                    var shrinkPill = BuildCurtainPill("缩为浮囊", VectorIconKind.CollapseDiagonal, palette.Brand, palette.BrandSoft, OrchardTheme.WithAlpha(palette.Brand, 0.45));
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

                _boundTitleTb = new TextBlock
                {
                    Text = !string.IsNullOrWhiteSpace(boundTaskTitle) ? $"正在专注 · {boundTaskTitle}" : "安心专注 · 做好眼前这一件事",
                    FontFamily = OrchardTheme.SerifFont,
                    FontSize = 12,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(!string.IsNullOrWhiteSpace(boundTaskTitle) ? palette.Brand : palette.InkSoft),
                    HorizontalAlignment = HorizontalAlignment.Center,
                    TextTrimming = TextTrimming.CharacterEllipsis,
                    MaxWidth = 310,
                    Margin = new Thickness(0, 3, 0, 2)
                };
                titleCol.Children.Add(_boundTitleTb);

                _captionTb = new TextBlock
                {
                    Text = $"已完成 {(int)Math.Round((1.0 - burnRatio) * 100)}% · 鼠标轻划可拨动烟雾",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 9.5,
                    FontWeight = FontWeights.Medium,
                    Foreground = OrchardTheme.Brush(palette.InkFaint),
                    HorizontalAlignment = HorizontalAlignment.Center
                };
                titleCol.Children.Add(_captionTb);
                Grid.SetRow(titleCol, 1);
                uiGrid.Children.Add(titleCol);

                // 底部结束专注按钮
                var stopPill = BuildCurtainPill("结束专注", null, palette.InkSoft, palette.Card, palette.Line);
                var stopBtn = OrchardTheme.CreateBareButton(stopPill, "结束本次专注计时", onClick: onUnlockStop);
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
                        _captionTb.Text = "安心专注 · 不急不躁";
                    }
                };
                MouseLeave += (_, _) => _smokeSurface.UpdateCursor(null);
            }

            public void UpdateFocusTick(int remainingSeconds, int durationMinutes, string? boundTaskTitle)
            {
                double totalSec = Math.Max(60.0, durationMinutes * 60.0);
                double burnRatio = Math.Clamp(remainingSeconds / totalSec, 0.04, 1.0);
                _countdownTb.Text = $"{remainingSeconds / 60:D2}:{remainingSeconds % 60:D2}";
                _boundTitleTb.Text = !string.IsNullOrWhiteSpace(boundTaskTitle) ? $"正在专注 · {boundTaskTitle}" : "安心专注 · 做好眼前这一件事";
                _boundTitleTb.Foreground = OrchardTheme.Brush(!string.IsNullOrWhiteSpace(boundTaskTitle) ? _palette.Brand : _palette.InkSoft);
                if (!_hasSwept)
                {
                    _captionTb.Text = $"已完成 {(int)Math.Round((1.0 - burnRatio) * 100)}% · 鼠标轻划可拨动烟雾";
                }
                _smokeSurface.SetBurnRatio(burnRatio);
            }

            private static Border BuildCurtainPill(string text, VectorIconKind? icon, Color fg, Color bg, Color border)
            {
                var row = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
                if (icon.HasValue)
                {
                    var ic = OrchardTheme.CreateVectorIcon(icon.Value, 9.5, fg, 1.8);
                    ic.Margin = new Thickness(0, 0, 3.5, 0);
                    row.Children.Add(ic);
                }
                row.Children.Add(new TextBlock
                {
                    Text = text,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10.5,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(fg)
                });
                return new Border
                {
                    CornerRadius = new CornerRadius(11),
                    Background = OrchardTheme.Brush(bg, 0.90),
                    BorderBrush = OrchardTheme.Brush(border),
                    BorderThickness = new Thickness(1),
                    Padding = new Thickness(9, 3.5, 9, 3.5),
                    Child = row
                };
            }
        }

        private sealed class IncenseSmokeSurface : FrameworkElement
        {
            private const int NodeCount = 26;
            private const int RibbonCount = 3;

            private readonly double[,] _dx = new double[RibbonCount, NodeCount];
            private readonly double[,] _vx = new double[RibbonCount, NodeCount];
            private double _burnRatio;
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

            public void SetBurnRatio(double burnRatio)
            {
                _burnRatio = Math.Clamp(burnRatio, 0.04, 1.0);
                if (!_animateLoop)
                    InvalidateVisual();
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
                bool isCompactCurtain = h < 430.0;
                double censerBaseY = h - (isCompactCurtain ? 46.0 : 52.0);
                double stickBottomY = censerBaseY - 20.0;
                double maxStickH = isCompactCurtain ? Math.Min(68.0, h * 0.20) : Math.Min(108.0, h * 0.25);
                double curStickH = Math.Max(16.0, maxStickH * _burnRatio);
                var emberTip = new Point(cx, stickBottomY - curStickH);
                double smokeTopY = isCompactCurtain ? 124.0 : 88.0;
                double spanH = Math.Max(36.0, emberTip.Y - smokeTopY);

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
            Action onStopFocus,
            Action? onHideToTray = null)
        {
            return new FocusIncensePillControl(
                remainingSeconds,
                durationMinutes,
                boundTaskTitle,
                palette,
                themeStyle,
                paperOpacity,
                includeDropShadow,
                onExpandBack,
                onStopFocus,
                onHideToTray);
        }

        private sealed class FocusIncensePillControl : Grid, IFocusTickUpdatable
        {
            private readonly TextBlock _titleTb;
            private readonly TextBlock _timeTb;
            private readonly GradientStop _stopMid;
            private readonly GradientStop _stopEdge;
            private readonly GradientStop _stopFade;

            public FocusIncensePillControl(
                int remainingSeconds,
                int durationMinutes,
                string? boundTaskTitle,
                OrchardPalette palette,
                WorkspaceCoordinator.ThemeStyle themeStyle,
                double paperOpacity,
                bool includeDropShadow,
                Action onExpandBack,
                Action onStopFocus,
                Action? onHideToTray)
            {
                double totalSecs = Math.Max(60.0, durationMinutes * 60.0);
                double elapsedRatio = Math.Clamp((totalSecs - Math.Max(0, remainingSeconds)) / totalSecs, 0.06, 1.0);
                string countdown = $"{Math.Max(0, remainingSeconds) / 60:D2}:{Math.Max(0, remainingSeconds) % 60:D2}";

                var pillShell = new Border
                {
                    Width = 186,
                    Height = 38,
                    CornerRadius = new CornerRadius(19),
                    Background = OrchardTheme.Brush(palette.IslandBg),
                    BorderBrush = OrchardTheme.Brush(palette.IslandRim),
                    BorderThickness = new Thickness(1),
                    ClipToBounds = true
                };
                if (includeDropShadow)
                {
                    pillShell.Effect = new DropShadowEffect
                    {
                        Color = Colors.Black,
                        Opacity = 0.34,
                        BlurRadius = 12,
                        ShadowDepth = 3
                    };
                }

                var layers = new Grid();

                double clampedR = Math.Clamp(elapsedRatio, 0.04, 0.98);
                _stopMid = new GradientStop(OrchardTheme.WithAlpha(palette.IslandGlowEnd, 0.46), Math.Max(0.01, clampedR * 0.80));
                _stopEdge = new GradientStop(OrchardTheme.WithAlpha(palette.IslandGlowEnd, 0.20), clampedR);
                _stopFade = new GradientStop(OrchardTheme.WithAlpha(palette.IslandGlowEnd, 0.0), Math.Min(1.0, clampedR + 0.18));

                var glowBar = new Border
                {
                    CornerRadius = new CornerRadius(19),
                    Background = new LinearGradientBrush(
                        new GradientStopCollection
                        {
                            new GradientStop(OrchardTheme.WithAlpha(palette.IslandGlowStart, 0.38), 0.0),
                            _stopMid,
                            _stopEdge,
                            _stopFade
                        },
                        new Point(0, 0.5),
                        new Point(1, 0.5))
                };
                layers.Children.Add(glowBar);

                var topRow = new Grid { Margin = new Thickness(12, 0, 12, 0), VerticalAlignment = VerticalAlignment.Center };
                topRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                topRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                topRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                var emberDot = new Ellipse
                {
                    Width = 6.5,
                    Height = 6.5,
                    Fill = OrchardTheme.Brush(palette.IslandGlowEnd),
                    VerticalAlignment = VerticalAlignment.Center,
                    Margin = new Thickness(0, 0, 6, 0)
                };
                Grid.SetColumn(emberDot, 0);
                topRow.Children.Add(emberDot);

                _titleTb = new TextBlock
                {
                    Text = !string.IsNullOrWhiteSpace(boundTaskTitle) ? boundTaskTitle! : "专注中",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 11,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(palette.IslandInk),
                    TextTrimming = TextTrimming.CharacterEllipsis,
                    VerticalAlignment = VerticalAlignment.Center
                };
                Grid.SetColumn(_titleTb, 1);
                topRow.Children.Add(_titleTb);

                var rightSlot = new Grid { VerticalAlignment = VerticalAlignment.Center };
                _timeTb = new TextBlock
                {
                    Text = countdown,
                    FontFamily = OrchardTheme.MonoFont,
                    FontSize = 11.5,
                    FontWeight = FontWeights.Bold,
                    Foreground = OrchardTheme.Brush(palette.IslandGlowEnd),
                    Margin = new Thickness(6, 0, 0, 0)
                };

                var hoverActions = new StackPanel
                {
                    Orientation = Orientation.Horizontal,
                    Visibility = Visibility.Collapsed
                };
                var expandChip = new Border
                {
                    CornerRadius = new CornerRadius(9),
                    Background = OrchardTheme.Brush(palette.IslandInk),
                    Padding = new Thickness(6.5, 2, 6.5, 2),
                    Margin = new Thickness(4, 0, 4, 0),
                    Child = new TextBlock
                    {
                        Text = "展开",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 9.5,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = OrchardTheme.HexBrush("#111312")
                    }
                };
                hoverActions.Children.Add(OrchardTheme.CreateBareButton(expandChip, "回到主面板", onClick: onExpandBack));
                hoverActions.Children.Add(OrchardTheme.CreateBareButton(
                    OrchardTheme.CreateVectorIcon(VectorIconKind.CloseX, 9.5, palette.IslandMuted, 1.8),
                    "结束专注",
                    onClick: onStopFocus));

                rightSlot.Children.Add(_timeTb);
                rightSlot.Children.Add(hoverActions);
                Grid.SetColumn(rightSlot, 2);
                topRow.Children.Add(rightSlot);

                layers.Children.Add(topRow);
                pillShell.Child = layers;

                pillShell.MouseEnter += (_, _) =>
                {
                    _timeTb.Visibility = Visibility.Collapsed;
                    hoverActions.Visibility = Visibility.Visible;
                };
                pillShell.MouseLeave += (_, _) =>
                {
                    hoverActions.Visibility = Visibility.Collapsed;
                    _timeTb.Visibility = Visibility.Visible;
                };
                pillShell.MouseLeftButtonDown += (_, e) =>
                {
                    if (e.ClickCount == 2)
                    {
                        e.Handled = true;
                        onExpandBack();
                    }
                };

                var ctx = new ContextMenu();
                var expandMi = new MenuItem { Header = "展开主面板" };
                expandMi.Click += (_, _) => onExpandBack();
                ctx.Items.Add(expandMi);

                var stopMi = new MenuItem { Header = "结束本次专注" };
                stopMi.Click += (_, _) => onStopFocus();
                ctx.Items.Add(stopMi);

                if (onHideToTray != null)
                {
                    ctx.Items.Add(new Separator());
                    var hideMi = new MenuItem { Header = "隐藏到系统托盘" };
                    hideMi.Click += (_, _) => onHideToTray();
                    ctx.Items.Add(hideMi);
                }
                pillShell.ContextMenu = ctx;
                Children.Add(pillShell);
            }

            public void UpdateFocusTick(int remainingSeconds, int durationMinutes, string? boundTaskTitle)
            {
                double totalSecs = Math.Max(60.0, durationMinutes * 60.0);
                double elapsedRatio = Math.Clamp((totalSecs - Math.Max(0, remainingSeconds)) / totalSecs, 0.06, 1.0);
                _timeTb.Text = $"{Math.Max(0, remainingSeconds) / 60:D2}:{Math.Max(0, remainingSeconds) % 60:D2}";
                _titleTb.Text = !string.IsNullOrWhiteSpace(boundTaskTitle) ? boundTaskTitle! : "专注中";
                double clampedR = Math.Clamp(elapsedRatio, 0.04, 0.98);
                _stopMid.Offset = Math.Max(0.01, clampedR * 0.80);
                _stopEdge.Offset = clampedR;
                _stopFade.Offset = Math.Min(1.0, clampedR + 0.18);
            }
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
            Action onClose,
            bool isCompactStage = false)
        {
            var backdrop = new Grid
            {
                Background = OrchardTheme.Brush(Colors.Black, palette.IsDark ? 0.48 : 0.18),
                Focusable = true
            };
            backdrop.Loaded += (_, _) =>
            {
                backdrop.Focus();
                Keyboard.Focus(backdrop);
            };
            backdrop.PreviewKeyDown += (_, e) =>
            {
                if (e.Key == Key.Escape)
                {
                    e.Handled = true;
                    onClose();
                }
                else if (queue.Count > 0)
                {
                    if (e.Key == Key.Left)
                    {
                        e.Handled = true;
                        onDecide(queue[0], WorkspaceCoordinator.TriageDecision.DeferTomorrow);
                    }
                    else if (e.Key == Key.Right)
                    {
                        e.Handled = true;
                        onDecide(queue[0], WorkspaceCoordinator.TriageDecision.DoToday);
                    }
                    else if (e.Key == Key.Enter || e.Key == Key.Return)
                    {
                        e.Handled = true;
                        onDecide(queue[0], WorkspaceCoordinator.TriageDecision.DoToday);
                    }
                }
            };

            var deckCard = new Border
            {
                CornerRadius = new CornerRadius(OrchardRadius.M),
                Background = OrchardTheme.Brush(palette.CardRaised, 0.98),
                BorderBrush = OrchardTheme.Brush(palette.FruitCat(FruitKind.Lemon), 0.58),
                BorderThickness = new Thickness(1.2),
                Padding = new Thickness(isCompactStage ? 10 : 12),
                Margin = new Thickness(isCompactStage ? 9 : 12, 0, isCompactStage ? 9 : 12, 0),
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
                Text = "逾期任务快速整理",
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
                    Text = $"待处理 {queue.Count}",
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
                "关闭逾期整理",
                onClick: onClose);
            Grid.SetColumn(closeBtn, 1);
            head.Children.Add(closeBtn);
            col.Children.Add(head);

            if (queue.Count > 0)
            {
                var topTask = queue[0];
                var stackArena = new Grid
                {
                    Height = isCompactStage ? 106 : 122,
                    Margin = new Thickness(0, 0, 0, isCompactStage ? 4 : 6)
                };

                var shown = queue.Take(3).ToList();
                for (int idx = shown.Count - 1; idx >= 0; idx--)
                {
                    var item = shown[idx];
                    bool isTop = idx == 0;
                    int ovDays = TimeZoneHelper.DueBadgeText(item.EffectiveIso, todayYmd, timeZone)?.OverdueDays ?? 1;

                    var card = BuildSingleTriagePokerCard(item, ovDays, isTop, palette, decision => onDecide(item, decision), isCompactStage);
                    double depthScale = 1.0 - idx * 0.055;
                    double depthY = idx * (isCompactStage ? 7.5 : 9.5);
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
                    Text = "← 左键/左滑改到明天  ·  右键/右滑或回车今天做",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 9.2,
                    FontWeight = FontWeights.Medium,
                    Foreground = OrchardTheme.Brush(palette.InkFaint),
                    HorizontalAlignment = HorizontalAlignment.Center,
                    Margin = new Thickness(0, 0, 0, isCompactStage ? 5 : 8)
                });

                var btnGrid = new UniformGrid { Columns = 4 };
                btnGrid.Children.Add(BuildTriageButton("改到明天", palette.FruitCat(FruitKind.Bread), palette.FruitTone(FruitKind.Bread),
                    () => onDecide(topTask, WorkspaceCoordinator.TriageDecision.DeferTomorrow)));
                bool isTopRecurring = topTask.Recur != null;
                var somedayBtn = BuildTriageButton(
                    "放进待定",
                    isTopRecurring ? OrchardTheme.WithAlpha(palette.InkFaint, 0.45) : palette.InkSoft,
                    palette.TrayBg,
                    () => { if (!isTopRecurring) onDecide(topTask, WorkspaceCoordinator.TriageDecision.MoveToSomeday); });
                if (isTopRecurring)
                {
                    somedayBtn.IsEnabled = false;
                    somedayBtn.ToolTip = "循环任务请改期或直接完成，不支持放进待定";
                }
                btnGrid.Children.Add(somedayBtn);
                btnGrid.Children.Add(BuildTriageButton("今天做", palette.OnBrand, palette.Brand,
                    () => onDecide(topTask, WorkspaceCoordinator.TriageDecision.DoToday)));
                btnGrid.Children.Add(BuildTriageButton("直接完成", palette.FruitCat(FruitKind.Tennis), palette.FruitTone(FruitKind.Tennis),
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
            Action<WorkspaceCoordinator.TriageDecision> onFlingDecision,
            bool isCompactStage = false)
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
                Height = isCompactStage ? 88 : 102,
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
                        stampText.Text = right ? "今天做" : "改到明天";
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
                Text = "节气徽章",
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
                    Text = $"已点亮 {unlockedCount}/24",
                    FontFamily = OrchardTheme.MonoFont,
                    FontSize = 10,
                    FontWeight = FontWeights.Bold,
                    Foreground = OrchardTheme.Brush(palette.OnBrand)
                }
            });
            headStack.Children.Add(titleRow);
            headStack.Children.Add(new TextBlock
            {
                Text = "在每个节气期间完成任意待办，即可点亮对应的节气徽章",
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
                    "关闭节气徽章",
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
                    Text = $"{info.Season}季 · {info.Name}（{info.RangeLabel}） · {(info.Unlocked ? "已点亮" : "未点亮")}",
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

                string sampleSuffix = "";
                if (!string.IsNullOrEmpty(info.SampleTitle))
                {
                    string trimmedTitle = info.SampleTitle!.Length > 6
                        ? info.SampleTitle.Substring(0, 6) + "…"
                        : info.SampleTitle;
                    sampleSuffix = $" · 「{trimmedTitle}」";
                }
                string subLine = info.Unlocked
                    ? $"首次点亮 {info.FirstDay} · 完成 {info.Count} 项{sampleSuffix}"
                    : $"未点亮 · 在 {info.RangeLabel} 期间完成任意待办即可点亮";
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

                // 斜向鎏金印泥扫光叠层（静息不画静态白条，仅在悬停掠过时实时折射游走，与 macOS SealStoneTileView 一致）
                var foilStopMid = new GradientStop(
                    OrchardTheme.Hex("#FFE7A3", 0.0),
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

                stoneBorder.MouseEnter += (_, _) =>
                {
                    if (!captured.Unlocked) return;
                    foilStopMid.Color = OrchardTheme.Hex("#FFE7A3", captured.IsIntaglio ? 0.36 : 0.28);
                };
                stoneBorder.MouseMove += (_, e) =>
                {
                    if (!captured.Unlocked || stoneBorder.ActualWidth <= 1) return;
                    double hx = Math.Clamp(e.GetPosition(stoneBorder).X / stoneBorder.ActualWidth, 0.05, 0.95);
                    foilStopMid.Color = OrchardTheme.Hex("#FFE7A3", captured.IsIntaglio ? 0.36 : 0.28);
                    foilBrush.GradientStops[0].Offset = Math.Max(0, hx - 0.26);
                    foilStopMid.Offset = hx;
                    foilBrush.GradientStops[2].Offset = Math.Min(1, hx + 0.26);
                };
                stoneBorder.MouseLeave += (_, _) =>
                {
                    foilStopMid.Color = OrchardTheme.Hex("#FFE7A3", 0.0);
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
            OrchardPalette palette,
            string? reflectionText = null)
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
                    Text = "今日暂无待办 · 享受轻松的一天",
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
                        Text = done ? "已完成" : "待办",
                        FontFamily = OrchardTheme.SerifFont,
                        FontSize = 9.5,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = OrchardTheme.Brush(done ? palette.StatusJade : palette.InkFaint),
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

            // 3b. 夕拾复盘三言手札题跋（若已填写则钤印于日课海报底部）
            string cleanReflection = (reflectionText ?? "").Trim();
            if (!string.IsNullOrEmpty(cleanReflection))
            {
                var noteCol = new StackPanel { Orientation = Orientation.Vertical };
                noteCol.Children.Add(new TextBlock
                {
                    Text = "今日小结",
                    FontFamily = OrchardTheme.SerifFont,
                    FontSize = 9,
                    FontWeight = FontWeights.Bold,
                    Foreground = OrchardTheme.Brush(palette.Brand),
                    Margin = new Thickness(0, 0, 0, 3)
                });
                noteCol.Children.Add(new TextBlock
                {
                    Text = cleanReflection,
                    FontFamily = OrchardTheme.SerifFont,
                    FontSize = 10.5,
                    Foreground = OrchardTheme.Brush(palette.InkSoft),
                    TextWrapping = TextWrapping.Wrap,
                    MaxHeight = 46,
                    TextTrimming = TextTrimming.CharacterEllipsis
                });

                col.Children.Add(new Border
                {
                    CornerRadius = new CornerRadius(OrchardRadius.S),
                    Background = OrchardTheme.Brush(palette.BrandSoft, 0.48),
                    BorderBrush = OrchardTheme.Brush(palette.Brand, 0.30),
                    BorderThickness = new Thickness(0.8),
                    Padding = new Thickness(10, 7, 10, 7),
                    Margin = new Thickness(0, 0, 0, 11),
                    Child = noteCol
                });
            }

            // 4. 落款与朱砂方印
            var footGrid = new Grid();
            footGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            footGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var footLeft = new StackPanel { Orientation = Orientation.Vertical, VerticalAlignment = VerticalAlignment.Bottom };
            footLeft.Children.Add(new TextBlock
            {
                Text = unlockedSealCount > 0
                    ? $"今日完成 {doneTasks.Count} / {tasks.Count} 项  ·  已点亮 {unlockedSealCount} 枚节气章"
                    : $"今日完成 {doneTasks.Count} / {tasks.Count} 项",
                FontFamily = OrchardTheme.SerifFont,
                FontSize = 9.5,
                FontWeight = FontWeights.SemiBold,
                Foreground = OrchardTheme.Brush(palette.InkSoft)
            });
            footLeft.Children.Add(new TextBlock
            {
                Text = "果签 · 今日完成记录",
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
                    Text = "果签\n今日",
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
            Action onClose,
            Action? onOpenAiComposer = null,
            Action? onOpenCountdowns = null,
            Action? onOpenDailyPlan = null,
            Action? onOpenEveningReview = null,
            Action? onEnsureExpandedStage = null,
            Action? onToggleDesktopVisibility = null)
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
                Text = "搜索待办或直接输入新任务：如 明早9点开周会 @项目",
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
            var escBtn = OrchardTheme.CreateBareButton(escChip, "关闭搜索与快记", onClick: onClose);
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

            var actions = new List<(string Title, string Sub, Action Run, FruitKind? Fruit, bool IsDone, bool UseFlatEmblem)>();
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
                            $"新建待办：「{cleanCreate}」",
                            "按回车即可直接创建（支持日期 / @清单 / #标签 / !!）",
                            () =>
                            {
                                store.QuickAdd(cleanCreate);
                                onClose();
                            },
                            FruitKind.Tanghulu,
                            false,
                            true));
                    }
                }

                if (store.OverdueTriageQueue.Count > 0 &&
                    (string.IsNullOrEmpty(trimmed) || "逾期整理快速处理柠檬".Contains(trimmed, StringComparison.OrdinalIgnoreCase)))
                {
                    actions.Add((
                        $"快速整理逾期任务（{store.OverdueTriageQueue.Count} 项）",
                        "逐条选择今天做、改到明天或放进待定",
                        () =>
                        {
                            store.SetOverdueTriageOpen(true);
                            onClose();
                        },
                        FruitKind.Lemon,
                        false,
                        true));
                }

                var cmds = new List<(string Title, string Sub, Action Run)>
                {
                    ("AI 批量添加待办与拆分子任务", "粘贴聊天消息或工作目标，自动识别多条待办", () =>
                    {
                        onClose();
                        if (onOpenAiComposer != null) onOpenAiComposer();
                        else store.OpenAiComposer("");
                    }),
                    ("自动安排今日空闲时间", "避开日历日程，按重要程度自动排入空闲时段", () =>
                    {
                        onClose();
                        if (onOpenDailyPlan != null) onOpenDailyPlan();
                        else store.SetDailyPlanOpen(true);
                    }),
                    ("打开「今日小结」与未完移到明天", "回顾今日完成情况、未完事项一键移到明天", () =>
                    {
                        onClose();
                        if (onOpenEveningReview != null) onOpenEveningReview();
                        else store.SetDailyReviewOpen(true);
                    }),
                    (store.ActiveTaskListMode == WorkspaceCoordinator.TaskListDisplayMode.QuadrantMatrix
                        ? "切回经典待办列表流视图"
                        : "切换至「科学四象限（重要 × 紧急）」宫格",
                        "支持跨象限拖拽自动调优先级与排期", () =>
                        {
                            var nextMode = store.ActiveTaskListMode == WorkspaceCoordinator.TaskListDisplayMode.QuadrantMatrix
                                ? WorkspaceCoordinator.TaskListDisplayMode.Stream
                                : WorkspaceCoordinator.TaskListDisplayMode.QuadrantMatrix;
                            store.SetTaskListDisplayMode(nextMode);
                            if (nextMode == WorkspaceCoordinator.TaskListDisplayMode.QuadrantMatrix)
                            {
                                if (onEnsureExpandedStage != null) onEnsureExpandedStage();
                                else store.SetDesktopStage(WorkspaceCoordinator.CardStage.Expanded);
                            }
                            onClose();
                        }),
                    ("管理倒数日与纪念日", $"查看和添加生日、纪念日与截止日（当前 {store.Countdowns.Count} 项）", () =>
                    {
                        onClose();
                        if (onOpenCountdowns != null) onOpenCountdowns();
                        else store.SetCountdownCabinetOpen(true);
                    }),
                    ("查看二十四节气徽章", $"已点亮 {store.UnlockedSealCount}/24 枚节气徽章", () => { onClose(); onOpenSealCabinet(); }),
                    ("生成今日分享卡", "一键复制高清图片或保存 PNG", () => { onClose(); onOpenDayPoster(); }),
                    (store.IsFocusLocked ? "打开全屏专注界面" : "开始专注计时", $"默认 {store.FocusDurationMinutes} 分钟", () =>
                    {
                        if (!store.IsFocusLocked) store.ToggleFocusZipper(true);
                        store.SetIncenseCurtainOpen(true);
                        onClose();
                    }),
                    (store.ActiveCalendarMode == WorkspaceCoordinator.CalendarDisplayMode.DaylightTimeline ? "切回日历视图" : "切换到全天时间轴视图",
                        "按小时查看全天日程，支持拖拽调整时间", () =>
                        {
                            store.SetCalendarDisplayMode(store.ActiveCalendarMode == WorkspaceCoordinator.CalendarDisplayMode.DaylightTimeline
                                ? WorkspaceCoordinator.CalendarDisplayMode.WeekOrMonth
                                : WorkspaceCoordinator.CalendarDisplayMode.DaylightTimeline);
                            onClose();
                        }),
                    ($"切换外观主题（当前：{store.CurrentTheme.ThemeTitle()}）", "在浅色与深色护眼主题之间切换", () =>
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

                if (onToggleDesktopVisibility != null)
                {
                    cmds.Add((
                        store.PinMode == WorkspaceCoordinator.WindowPinMode.TrayOnly
                            ? "显示桌面窗口"
                            : "隐藏桌面窗口到系统托盘（Ctrl+H）",
                        "可随时用 Ctrl+Alt+G 或点击系统托盘图标打开",
                        () =>
                        {
                            onClose();
                            onToggleDesktopVisibility();
                        }));
                }

                foreach (var c in cmds)
                {
                    if (string.IsNullOrEmpty(trimmed) ||
                        c.Title.Contains(trimmed, StringComparison.OrdinalIgnoreCase) ||
                        c.Sub.Contains(trimmed, StringComparison.OrdinalIgnoreCase))
                    {
                        actions.Add((c.Title, c.Sub, c.Run, null, false, true));
                    }
                }

                foreach (var t in store.SearchTasks(trimmed, string.IsNullOrEmpty(trimmed) ? 4 : 8))
                {
                    var capturedTask = t;
                    bool done = capturedTask.Status == TaskStatus.Done;
                    actions.Add((
                        capturedTask.Title,
                        $"{capturedTask.List?.ShortName ?? "收集箱"} · {(done ? "已完成" : "待办（回车定位）")}",
                        () => { onClose(); onSelectTask(capturedTask); },
                        capturedTask.FruitKind,
                        done,
                        done));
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
                            entry.UseFlatEmblem ? FruitVisualMode.Flat : FruitVisualMode.Line,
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
                        Tag = "GQ_Interactive",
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
                else if (e.Key == Key.Enter && e.ImeProcessedKey == Key.None && actions.Count > 0)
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
            Title = "节气纪念章";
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
            OrchardTheme.AttachSubWindowWorkAreaClamp(this, owner);

            PreviewKeyDown += (_, e) =>
            {
                if (e.Key == Key.Escape) { e.Handled = true; Close(); }
            };

            MouseLeftButtonDown += (_, e) =>
            {
                if (e.ButtonState == MouseButtonState.Pressed &&
                    !OrchardTheme.IsInteractiveElement(e.OriginalSource as DependencyObject))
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
        public DaySummaryPosterWindow(Window owner, WorkspaceCoordinator store, Action? onOpenEveningReview = null)
        {
            Owner = owner;
            Title = "今日完成卡";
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
            OrchardTheme.AttachSubWindowWorkAreaClamp(this, owner);

            PreviewKeyDown += (_, e) =>
            {
                if (e.Key == Key.Escape) { e.Handled = true; Close(); }
            };

            MouseLeftButtonDown += (_, e) =>
            {
                if (e.ButtonState == MouseButtonState.Pressed &&
                    !OrchardTheme.IsInteractiveElement(e.OriginalSource as DependencyObject))
                {
                    try { DragMove(); } catch { }
                }
            };

            var palette = OrchardPalette.Resolve(store.CurrentTheme);
            string targetDay = store.SelectedDayYmd;
            var targetTasks = store.SelectedDayTasks;
            string? reflection = store.SelectedDayReview?.ReflectionText;
            var almanac = SolarAlmanac.Compute(targetDay);

            var col = new StackPanel { Orientation = Orientation.Vertical, Margin = new Thickness(14) };

            var head = new Grid { Margin = new Thickness(0, 0, 0, 10) };
            head.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            head.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            head.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            head.Children.Add(new TextBlock
            {
                Text = "今日完成卡",
                FontFamily = OrchardTheme.SerifFont,
                FontSize = 13,
                FontWeight = FontWeights.Bold,
                Foreground = OrchardTheme.Brush(palette.Ink),
                VerticalAlignment = VerticalAlignment.Center
            });

            if (onOpenEveningReview != null)
            {
                var revPill = new Border
                {
                    CornerRadius = new CornerRadius(10),
                    Background = OrchardTheme.Brush(palette.BrandSoft),
                    Padding = new Thickness(7, 2.5, 7, 2.5),
                    Margin = new Thickness(0, 0, 6, 0),
                    Child = new TextBlock
                    {
                        Text = "今日小结",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 10,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = OrchardTheme.Brush(palette.Brand)
                    }
                };
                var revBtn = OrchardTheme.CreateBareButton(revPill, "打开今日小结", onClick: () =>
                {
                    Close();
                    onOpenEveningReview();
                });
                Grid.SetColumn(revBtn, 1);
                head.Children.Add(revBtn);
            }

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
            Grid.SetColumn(closeBtn, 2);
            head.Children.Add(closeBtn);
            col.Children.Add(head);

            var posterVisual = VisualSpectaclesBuilder.BuildDaySummaryPosterCardContent(
                targetDay,
                almanac,
                targetTasks,
                store.UnlockedSealCount,
                palette,
                reflection);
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
                    targetDay, almanac, targetTasks, store.UnlockedSealCount, palette, reflection);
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
                    Title = "保存今日分享卡",
                    Filter = "PNG 图像 (*.png)|*.png",
                    FileName = $"果签今日分享卡-{targetDay}.png"
                };
                if (dlg.ShowDialog(this) == true)
                {
                    var freshPoster = VisualSpectaclesBuilder.BuildDaySummaryPosterCardContent(
                        targetDay, almanac, targetTasks, store.UnlockedSealCount, palette, reflection);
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
