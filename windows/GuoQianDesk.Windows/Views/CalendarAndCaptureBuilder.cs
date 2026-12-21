using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Media.Effects;
using System.Windows.Shapes;
using System.Windows.Threading;
using GuoQianDesk.Core.Engine;
using GuoQianDesk.Core.Models;
using GuoQianDesk.Core.Storage;
using GuoQianDesk.Core.Store;
using GuoQianDesk.Core.Time;

namespace GuoQianDesk.Windows.Views
{
    /// <summary>
    /// 紧凑态 7 日迷你折页周历带、展卷态 `6 × 7` 拟物翻页节气月历、水彩荧光笔速记框与层叠弹簧撤销小笺。
    /// </summary>
    public static class CalendarAndCaptureBuilder
    {
        private static readonly string[] WeekLabels = { "一", "二", "三", "四", "五", "六", "日" };

        // =====================================================================
        // 1. 紧凑态 7 日迷你周历带 + 工作区时区辰光流逝金线
        // =====================================================================
        public static FrameworkElement CreateMiniWeekRibbon(
            IReadOnlyList<string> weekDays,
            string selectedDayYmd,
            string todayYmd,
            TimeZoneInfo timeZone,
            IReadOnlyDictionary<string, LocalTaskRepository.DaySummary> summaries,
            OrchardPalette palette,
            Action<string> onSelectDay,
            Action onExpandMonth,
            StickerDragSessionWpf? dragSession = null,
            Action? onSwitchToTimeline = null,
            bool isFoldedMonthBanner = false)
        {
            var outerCol = new StackPanel { Orientation = Orientation.Vertical };

            var topGrid = new Grid();
            for (int i = 0; i < 7; i++)
                topGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            topGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            for (int idx = 0; idx < Math.Min(7, weekDays.Count); idx++)
            {
                string ymd = weekDays[idx];
                bool isSelected = ymd == selectedDayYmd;
                bool isToday = ymd == todayYmd;
                int dayNum = TimeZoneHelper.ParseYmd(ymd)?.Day ?? 1;
                summaries.TryGetValue(ymd, out var summary);
                var badge = CnHolidayCalendar.GetBadge(ymd);

                var cellStack = new StackPanel
                {
                    Orientation = Orientation.Vertical,
                    HorizontalAlignment = HorizontalAlignment.Center
                };

                var wkRow = new StackPanel
                {
                    Orientation = Orientation.Horizontal,
                    HorizontalAlignment = HorizontalAlignment.Center
                };
                wkRow.Children.Add(new TextBlock
                {
                    Text = WeekLabels[idx],
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 9.5,
                    FontWeight = FontWeights.Medium,
                    Foreground = OrchardTheme.Brush(isSelected ? palette.Brand : palette.InkFaint)
                });
                if (badge.HasValue)
                {
                    wkRow.Children.Add(new TextBlock
                    {
                        Text = badge.Value.BadgeText(),
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 8.8,
                        FontWeight = FontWeights.Bold,
                        Foreground = OrchardTheme.Brush(
                            badge.Value == CnHolidayCalendar.DayBadge.Rest ? palette.Brand : palette.InkSoft),
                        Margin = new Thickness(1.5, 0, 0, 0)
                    });
                }
                cellStack.Children.Add(wkRow);

                cellStack.Children.Add(new TextBlock
                {
                    Text = dayNum.ToString(CultureInfo.InvariantCulture),
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 12,
                    FontWeight = (isSelected || isToday) ? FontWeights.Bold : FontWeights.Medium,
                    Foreground = OrchardTheme.Brush((isSelected || isToday) ? palette.Brand : palette.Ink),
                    HorizontalAlignment = HorizontalAlignment.Center,
                    Margin = new Thickness(0, 1, 0, 1.5)
                });

                // 最多展示 3 颗满不透明度微缩四果点
                var dotsRow = new StackPanel
                {
                    Orientation = Orientation.Horizontal,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    Height = 10
                };
                var dots = summary?.Dots.Take(3).ToList() ?? new List<LocalTaskRepository.CalendarCellDot>();
                foreach (var dot in dots)
                {
                    var dEl = FruitVectorRenderer.CreateCalendarFruitDot(dot.ListKind, dot.ColorHex, dot.IsDone, 9.5, palette);
                    dEl.Margin = new Thickness(0.75, 0, 0.75, 0);
                    dotsRow.Children.Add(dEl);
                }
                cellStack.Children.Add(dotsRow);

                var cellBorder = new Border
                {
                    CornerRadius = new CornerRadius(OrchardRadius.S),
                    Background = isSelected ? OrchardTheme.Brush(palette.BrandSoft) : Brushes.Transparent,
                    BorderBrush = isSelected
                        ? OrchardTheme.Brush(palette.Brand, 0.55)
                        : (isToday ? OrchardTheme.Brush(palette.Brand, 0.32) : Brushes.Transparent),
                    BorderThickness = new Thickness(1),
                    Padding = new Thickness(0, 3.5, 0, 3.5),
                    Margin = new Thickness(0, 0, 2.5, 0),
                    RenderTransformOrigin = new Point(0.5, 0.5),
                    Child = cellStack
                };

                if (isSelected && !OrchardTheme.ReduceMotion)
                {
                    var scale = new ScaleTransform(1.0, 1.0);
                    cellBorder.RenderTransform = scale;
                    cellBorder.Loaded += (_, _) =>
                    {
                        var cubic = new CubicEase { EasingMode = EasingMode.EaseOut };
                        scale.BeginAnimation(ScaleTransform.ScaleXProperty, new DoubleAnimation(1.05, 1.0, TimeSpan.FromMilliseconds(180)) { EasingFunction = cubic });
                        scale.BeginAnimation(ScaleTransform.ScaleYProperty, new DoubleAnimation(0.96, 1.0, TimeSpan.FromMilliseconds(180)) { EasingFunction = cubic });
                    };
                }

                dragSession?.RegisterDayCell(ymd, cellBorder);

                var dayBtn = OrchardTheme.CreateBareButton(cellBorder, ymd, onClick: () => onSelectDay(ymd));
                Grid.SetColumn(dayBtn, idx);
                topGrid.Children.Add(dayBtn);
            }

            // 右缘「十二时辰光轴」与「展卷完整月历」双操作柱
            var rightActionCol = new StackPanel
            {
                Orientation = Orientation.Vertical,
                VerticalAlignment = VerticalAlignment.Center
            };

            if (onSwitchToTimeline != null)
            {
                var sundialCard = new Border
                {
                    Width = 24,
                    Height = 19,
                    CornerRadius = new CornerRadius(6),
                    Background = OrchardTheme.Brush(palette.Card, 0.80),
                    BorderBrush = OrchardTheme.Brush(palette.Line),
                    BorderThickness = new Thickness(1),
                    Margin = new Thickness(0, 0, 0, 3),
                    Child = OrchardTheme.CreateVectorIcon(VectorIconKind.Sundial, 10.5, palette.InkSoft)
                };
                var sundialBtn = OrchardTheme.CreateBareButton(
                    sundialCard,
                    "切换至 08:00–22:00 十二时辰刻度光轴（拖拽任务悬停 380ms 自动展开）",
                    onClick: onSwitchToTimeline);
                dragSession?.RegisterSpringTrigger("week-to-timeline", sundialCard, onSwitchToTimeline);
                rightActionCol.Children.Add(sundialBtn);
            }

            var expandCard = new Border
            {
                Width = 24,
                Height = onSwitchToTimeline != null ? 20 : 42,
                CornerRadius = new CornerRadius(6),
                Background = OrchardTheme.Brush(palette.Card, 0.80),
                BorderBrush = OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(1),
                Child = OrchardTheme.CreateVectorIcon(VectorIconKind.CalendarGrid, 10.5, palette.InkSoft)
            };
            var expandBtn = OrchardTheme.CreateBareButton(
                expandCard,
                isFoldedMonthBanner ? "展开 6×7 节气月历" : "展卷完整 6×7 节气月历（Ctrl+E）",
                onClick: onExpandMonth);
            dragSession?.RegisterSpringTrigger("week-to-month", expandCard, onExpandMonth);
            rightActionCol.Children.Add(expandBtn);

            Grid.SetColumn(rightActionCol, 7);
            topGrid.Children.Add(rightActionCol);

            outerCol.Children.Add(topGrid);

            // 底部「今日辰光流逝金线」（严格按工作区/账号时区计算 00:00 -> 24:00 比例，使用 Star 列确保首帧即精确成形）
            var wp = TimeZoneHelper.GetWallParts(DateTimeOffset.UtcNow, timeZone);
            double ratio = Math.Clamp((wp.Hour * 60.0 + wp.Minute) / 1440.0, 0.04, 1.0);

            var progressGrid = new Grid
            {
                Height = 2.0,
                Margin = new Thickness(1, 3.5, 1, 0),
                ToolTip = $"今日辰光流逝进度（时区：{timeZone.Id}）"
            };
            progressGrid.Children.Add(new Border
            {
                CornerRadius = new CornerRadius(1),
                Background = OrchardTheme.Brush(palette.Line, 0.58)
            });

            var fillSplit = new Grid();
            fillSplit.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(ratio, GridUnitType.Star) });
            fillSplit.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(Math.Max(0.001, 1.0 - ratio), GridUnitType.Star) });

            var goldBar = new Border
            {
                CornerRadius = new CornerRadius(1),
                Background = new LinearGradientBrush(
                    palette.FruitFill(FruitKind.Lemon),
                    palette.Brand,
                    new Point(0, 0),
                    new Point(1, 0))
            };
            Grid.SetColumn(goldBar, 0);
            fillSplit.Children.Add(goldBar);
            progressGrid.Children.Add(fillSplit);

            outerCol.Children.Add(progressGrid);

            return new Border
            {
                CornerRadius = new CornerRadius(OrchardRadius.M),
                Background = OrchardTheme.Brush(palette.Card, 0.78),
                BorderBrush = OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(6, 5, 6, 5),
                Child = outerCol
            };
        }

        // =====================================================================
        // 2. 展卷态 6 × 7 拟物翻页节气月历（严守 AGENTS.md 月视图全部规矩）
        // =====================================================================
        public static FrameworkElement CreateMonthCalendarFolio(
            int year,
            int month,
            IReadOnlyList<string> gridDays,
            string selectedDayYmd,
            string todayYmd,
            IReadOnlyDictionary<string, LocalTaskRepository.DaySummary> summaries,
            OrchardPalette palette,
            Action<string> onSelectDay,
            Action<int> onShiftMonth,
            Action onJumpToday,
            Action onCollapse,
            StickerDragSessionWpf? dragSession = null,
            Action? onSwitchToTimeline = null,
            bool playDominoFlip = false,
            IReadOnlyDictionary<string, List<SubscribedCalendarEvent>>? icsEventsByDay = null,
            Action? onFoldMonthToWeek = null)
        {
            var folioStack = new StackPanel { Orientation = Orientation.Vertical };

            // 1. 顶部切月导航 + 「淡果未做 · 亮果已成」图例 + 折回按钮
            var headerGrid = new Grid();
            headerGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            headerGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            headerGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var navLeft = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            navLeft.Children.Add(CreateMiniHeaderIconButton(VectorIconKind.ChevronLeft, "上个月", palette, () => onShiftMonth(-1)));
            navLeft.Children.Add(new TextBlock
            {
                Text = $"{year:D4}年{month}月",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 12.5,
                FontWeight = FontWeights.SemiBold,
                Foreground = OrchardTheme.Brush(palette.Ink),
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(5, 0, 5, 0)
            });
            navLeft.Children.Add(CreateMiniHeaderIconButton(VectorIconKind.ChevronRight, "下个月", palette, () => onShiftMonth(1)));

            var todayChip = new Border
            {
                CornerRadius = new CornerRadius(5),
                Background = OrchardTheme.Brush(palette.BrandSoft),
                Padding = new Thickness(6, 2, 6, 2),
                Margin = new Thickness(6, 0, 0, 0),
                Child = new TextBlock
                {
                    Text = "今",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10.5,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(palette.Brand)
                }
            };
            navLeft.Children.Add(OrchardTheme.CreateBareButton(todayChip, "回到今天", onClick: onJumpToday));

            if (onSwitchToTimeline != null)
            {
                var tlInner = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
                var tlIc = OrchardTheme.CreateVectorIcon(VectorIconKind.Sundial, 9.5, palette.InkSoft);
                tlIc.Margin = new Thickness(0, 0, 3, 0);
                tlInner.Children.Add(tlIc);
                tlInner.Children.Add(new TextBlock
                {
                    Text = "辰光",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(palette.InkSoft)
                });
                var tlChip = new Border
                {
                    CornerRadius = new CornerRadius(5),
                    Background = OrchardTheme.Brush(palette.Card, 0.85),
                    BorderBrush = OrchardTheme.Brush(palette.Line),
                    BorderThickness = new Thickness(0.9),
                    Padding = new Thickness(6, 2, 6, 2),
                    Margin = new Thickness(5, 0, 0, 0),
                    Child = tlInner
                };
                dragSession?.RegisterSpringTrigger("month-to-timeline", tlChip, onSwitchToTimeline);
                navLeft.Children.Add(OrchardTheme.CreateBareButton(tlChip, "切换至十二时辰刻度光轴（拖拽任务悬停 380ms 自动展开）", onClick: onSwitchToTimeline));
            }

            Grid.SetColumn(navLeft, 0);
            headerGrid.Children.Add(navLeft);

            var rightGroup = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            rightGroup.Children.Add(new TextBlock
            {
                Text = "淡未做 · 亮已成",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 9.2,
                FontWeight = FontWeights.Medium,
                Foreground = OrchardTheme.Brush(palette.InkFaint),
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(0, 0, 5, 0)
            });
            if (onFoldMonthToWeek != null)
            {
                var foldInner = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
                var fIc = OrchardTheme.CreateVectorIcon(VectorIconKind.ChevronUp, 9, palette.InkSoft, 1.8);
                fIc.Margin = new Thickness(0, 0, 2.5, 0);
                foldInner.Children.Add(fIc);
                foldInner.Children.Add(new TextBlock
                {
                    Text = "收历",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 9.5,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(palette.InkSoft)
                });
                var foldChip = new Border
                {
                    CornerRadius = new CornerRadius(5),
                    Background = OrchardTheme.Brush(palette.Card, 0.85),
                    BorderBrush = OrchardTheme.Brush(palette.Line),
                    BorderThickness = new Thickness(0.9),
                    Padding = new Thickness(5.5, 2, 5.5, 2),
                    Child = foldInner
                };
                rightGroup.Children.Add(OrchardTheme.CreateBareButton(
                    foldChip,
                    "收起 6×7 月历为单行周历带，为下方任务流或四象限腾出纵深空间",
                    onClick: onFoldMonthToWeek));
            }
            else
            {
                rightGroup.Children.Add(CreateMiniHeaderIconButton(
                    VectorIconKind.ChevronUp,
                    "折回紧凑周历贴纸（Ctrl+E）",
                    palette,
                    onCollapse));
            }
            Grid.SetColumn(rightGroup, 2);
            headerGrid.Children.Add(rightGroup);

            folioStack.Children.Add(headerGrid);

            // 2. 星期表头（独立紧凑行，不参与月格等分拉伸）
            var weekRow = new UniformGrid { Columns = 7, Margin = new Thickness(0, 4, 0, 3) };
            for (int i = 0; i < 7; i++)
            {
                weekRow.Children.Add(new TextBlock
                {
                    Text = WeekLabels[i],
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10,
                    FontWeight = FontWeights.Medium,
                    Foreground = OrchardTheme.Brush(i >= 5 ? palette.Brand : palette.InkFaint, i >= 5 ? 0.85 : 1.0),
                    HorizontalAlignment = HorizontalAlignment.Center
                });
            }
            folioStack.Children.Add(weekRow);

            // 3. 6 × 7 月格矩阵（支持切月对角多米诺波浪翻牌与物理钟摆拖拽落点注册）
            var monthGrid = new UniformGrid { Columns = 7 };
            for (int cellIdx = 0; cellIdx < gridDays.Count; cellIdx++)
            {
                string ymd = gridDays[cellIdx];
                int row = cellIdx / 7;
                int col = cellIdx % 7;
                string capturedYmd = ymd;
                var parsed = TimeZoneHelper.ParseYmd(capturedYmd) ?? (year, month, 1);
                bool isCurrentMonth = parsed.Year == year && parsed.Month == month;
                bool isSelected = capturedYmd == selectedDayYmd;
                bool isToday = capturedYmd == todayYmd;
                summaries.TryGetValue(capturedYmd, out var summary);

                var sub = SolarAlmanac.CalendarSubLabel(capturedYmd);
                var hb = CnHolidayCalendar.GetBadge(capturedYmd);
                var dots = summary?.Dots.Take(5).ToList() ?? new List<LocalTaskRepository.CalendarCellDot>();
                int doneCount = summary?.DoneCount ?? 0;

                var cellCol = new StackPanel { Orientation = Orientation.Vertical };

                // 第一行：公历日 + 右上角 ✓N 或休/班（走文档流不叠字）
                var topLine = new Grid();
                topLine.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                topLine.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                var dayNumTb = new TextBlock
                {
                    Text = parsed.Day.ToString(CultureInfo.InvariantCulture),
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10.5,
                    FontWeight = (isToday || isSelected) ? FontWeights.Bold : FontWeights.Medium,
                    Foreground = OrchardTheme.Brush(isToday ? palette.Brand : palette.Ink)
                };
                Grid.SetColumn(dayNumTb, 0);
                topLine.Children.Add(dayNumTb);

                if (doneCount > 0)
                {
                    var doneTb = new TextBlock
                    {
                        Text = $"✓{doneCount}",
                        FontFamily = OrchardTheme.MonoFont,
                        FontSize = 9.0,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = OrchardTheme.Brush(palette.InkFaint),
                        VerticalAlignment = VerticalAlignment.Center
                    };
                    Grid.SetColumn(doneTb, 1);
                    topLine.Children.Add(doneTb);
                }
                else if (hb.HasValue)
                {
                    var hbTb = new TextBlock
                    {
                        Text = hb.Value.BadgeText(),
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 8.8,
                        FontWeight = FontWeights.Bold,
                        Foreground = OrchardTheme.Brush(
                            hb.Value == CnHolidayCalendar.DayBadge.Rest ? palette.Brand : palette.InkSoft),
                        VerticalAlignment = VerticalAlignment.Center
                    };
                    Grid.SetColumn(hbTb, 1);
                    topLine.Children.Add(hbTb);
                }
                cellCol.Children.Add(topLine);

                // 第二行：节气 / 节日 / 农历日
                cellCol.Children.Add(new TextBlock
                {
                    Text = sub.Text,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 9.2,
                    FontWeight = sub.IsSolarTermOrFestival ? FontWeights.SemiBold : FontWeights.Medium,
                    Foreground = OrchardTheme.Brush(sub.IsSolarTermOrFestival ? palette.Brand : palette.InkFaint),
                    TextTrimming = TextTrimming.CharacterEllipsis,
                    Margin = new Thickness(0, 0.5, 0, 1)
                });

                // 第三行：最多 5 颗果子小点（满不透明度）+ 外部 ICS 订阅日历微横标
                var dotsRow = new Grid { Height = 10.5 };
                dotsRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                dotsRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                var dotsLeft = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
                foreach (var dot in dots)
                {
                    var dEl = FruitVectorRenderer.CreateCalendarFruitDot(dot.ListKind, dot.ColorHex, dot.IsDone, 9.4, palette);
                    dEl.Margin = new Thickness(0, 0, 1.4, 0);
                    dotsLeft.Children.Add(dEl);
                }
                Grid.SetColumn(dotsLeft, 0);
                dotsRow.Children.Add(dotsLeft);

                if (icsEventsByDay != null &&
                    icsEventsByDay.TryGetValue(capturedYmd, out var cellIcs) &&
                    cellIcs != null && cellIcs.Count > 0)
                {
                    var icsBar = new Border
                    {
                        Width = 6,
                        Height = 2.5,
                        CornerRadius = new CornerRadius(1.2),
                        Background = OrchardTheme.HexBrush(cellIcs[0].Color),
                        VerticalAlignment = VerticalAlignment.Center
                    };
                    Grid.SetColumn(icsBar, 1);
                    dotsRow.Children.Add(icsBar);
                }
                cellCol.Children.Add(dotsRow);

                Brush cellBg = isSelected
                    ? OrchardTheme.Brush(palette.BrandSoft)
                    : (isToday
                        ? OrchardTheme.Brush(palette.BrandSoft, 0.42)
                        : OrchardTheme.Brush(palette.CardRaised, isCurrentMonth ? 0.58 : 0.22));

                Brush cellBorderBrush = isSelected
                    ? OrchardTheme.Brush(palette.Brand)
                    : (isToday
                        ? OrchardTheme.Brush(palette.Brand, 0.45)
                        : OrchardTheme.Brush(palette.Line, isCurrentMonth ? 0.65 : 0.28));

                var cellCard = new Border
                {
                    MinHeight = 36,
                    CornerRadius = new CornerRadius(6),
                    Background = cellBg,
                    BorderBrush = cellBorderBrush,
                    BorderThickness = new Thickness(isSelected ? 1.2 : 0.8),
                    Padding = new Thickness(4, 2, 4, 2),
                    Margin = new Thickness(1.2),
                    Opacity = isCurrentMonth ? 1.0 : 0.44,
                    RenderTransformOrigin = new Point(0.5, 0.5),
                    Child = cellCol
                };

                if (playDominoFlip && !OrchardTheme.ReduceMotion)
                {
                    var flipScale = new ScaleTransform(1.0, 1.0);
                    cellCard.RenderTransform = flipScale;
                    int delayMs = (row + col) * 14;
                    cellCard.Loaded += (_, _) =>
                    {
                        var animY = new DoubleAnimation(0.22, 1.0, TimeSpan.FromMilliseconds(220))
                        {
                            BeginTime = TimeSpan.FromMilliseconds(delayMs),
                            EasingFunction = new BackEase { Amplitude = 0.25, EasingMode = EasingMode.EaseOut }
                        };
                        flipScale.BeginAnimation(ScaleTransform.ScaleYProperty, animY);
                    };
                }

                dragSession?.RegisterDayCell(capturedYmd, cellCard);

                monthGrid.Children.Add(OrchardTheme.CreateBareButton(cellCard, capturedYmd, onClick: () => onSelectDay(capturedYmd)));
            }
            folioStack.Children.Add(monthGrid);

            return new Border
            {
                CornerRadius = new CornerRadius(OrchardRadius.M),
                Background = OrchardTheme.Brush(palette.Card, 0.85),
                BorderBrush = OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(7, 6, 7, 6),
                Child = folioStack
            };
        }

        private static FrameworkElement CreateMiniHeaderIconButton(
            VectorIconKind icon,
            string tooltip,
            OrchardPalette palette,
            Action onClick)
        {
            var box = new Border
            {
                Width = 22,
                Height = 22,
                CornerRadius = new CornerRadius(6),
                Background = OrchardTheme.Brush(palette.TrayBg),
                Child = OrchardTheme.CreateVectorIcon(icon, 10.5, palette.InkSoft, 1.8)
            };
            return OrchardTheme.CreateBareButton(box, tooltip, onClick: onClick);
        }

        // =====================================================================
        // 3. 水彩荧光笔实时分词一句话速记框
        // =====================================================================
        public static FrameworkElement CreateQuickCaptureBar(
            IReadOnlyList<TaskList> lists,
            IReadOnlyList<TaskTag> tags,
            TimeZoneInfo timeZone,
            OrchardPalette palette,
            Action<string> onSubmitText,
            bool autoFocus = false,
            Action? onCancelEscape = null,
            Action? onOpenPalette = null,
            Action<string>? onOpenAiComposer = null)
        {
            var rootStack = new StackPanel { Orientation = Orientation.Vertical };

            TextBox? inputBoxRef = null;

            // 长段多句文本自动浮现「转入灵犀批量拆签」柔性提示带
            var multiClauseRow = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            var spIcon = OrchardTheme.CreateVectorIcon(VectorIconKind.SparkleGlass, 10, palette.Brand);
            spIcon.Margin = new Thickness(0, 0, 4, 0);
            multiClauseRow.Children.Add(spIcon);
            multiClauseRow.Children.Add(new TextBlock
            {
                Text = "检测到多段日程描述 · 点此用「灵犀拟签」自动拆成多条待办",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 10,
                FontWeight = FontWeights.SemiBold,
                Foreground = OrchardTheme.Brush(palette.Brand),
                TextTrimming = TextTrimming.CharacterEllipsis
            });
            var multiClauseBanner = new Border
            {
                CornerRadius = new CornerRadius(5),
                Background = OrchardTheme.Brush(palette.BrandSoft, 0.86),
                BorderBrush = OrchardTheme.Brush(palette.Brand, 0.38),
                BorderThickness = new Thickness(0.9),
                Padding = new Thickness(8, 3.5, 8, 3.5),
                Margin = new Thickness(0, 0, 0, 4),
                Visibility = Visibility.Collapsed,
                Child = multiClauseRow
            };
            var multiClauseBtn = OrchardTheme.CreateBareButton(
                multiClauseBanner,
                "转入灵犀拟签台批量提炼多条待办",
                onClick: () =>
                {
                    if (onOpenAiComposer == null || inputBoxRef == null) return;
                    string seed = inputBoxRef.Text;
                    inputBoxRef.Text = "";
                    onOpenAiComposer(seed);
                });
            rootStack.Children.Add(multiClauseBtn);

            var chipsScroller = new ScrollViewer
            {
                HorizontalScrollBarVisibility = ScrollBarVisibility.Hidden,
                VerticalScrollBarVisibility = ScrollBarVisibility.Disabled,
                Visibility = Visibility.Collapsed,
                Margin = new Thickness(0, 0, 0, 4)
            };
            var chipsRow = new StackPanel { Orientation = Orientation.Horizontal };
            chipsScroller.Content = chipsRow;
            rootStack.Children.Add(chipsScroller);

            var inputGrid = new Grid { Height = 32 };
            inputGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            inputGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            inputGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var pencilHolder = new Border
            {
                Margin = new Thickness(0, 0, 7, 0),
                VerticalAlignment = VerticalAlignment.Center,
                Child = OrchardTheme.CreateVectorIcon(VectorIconKind.PencilTip, 12, palette.InkFaint)
            };
            Grid.SetColumn(pencilHolder, 0);
            inputGrid.Children.Add(pencilHolder);

            var textHostGrid = new Grid { VerticalAlignment = VerticalAlignment.Center };
            var placeholderTb = new TextBlock
            {
                Text = "记一笔：明早9点组会 @糖葫芦 !!",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 11.5,
                Foreground = OrchardTheme.Brush(palette.InkFaint),
                VerticalAlignment = VerticalAlignment.Center,
                IsHitTestVisible = false,
                TextTrimming = TextTrimming.CharacterEllipsis
            };
            textHostGrid.Children.Add(placeholderTb);

                var inputBox = new TextBox
            {
                Tag = "GQ_QuickCaptureInput",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 12,
                Foreground = OrchardTheme.Brush(palette.Ink),
                CaretBrush = OrchardTheme.Brush(palette.Brand),
                Background = Brushes.Transparent,
                BorderThickness = new Thickness(0),
                VerticalContentAlignment = VerticalAlignment.Center,
                Padding = new Thickness(0)
            };
            inputBoxRef = inputBox;
            textHostGrid.Children.Add(inputBox);
            Grid.SetColumn(textHostGrid, 1);
            inputGrid.Children.Add(textHostGrid);

            var rightActionHost = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };

            if (onOpenAiComposer != null)
            {
                var aiInner = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
                var aiIc = OrchardTheme.CreateVectorIcon(VectorIconKind.SparkleGlass, 9, palette.InkSoft);
                aiIc.Margin = new Thickness(0, 0, 2.5, 0);
                aiInner.Children.Add(aiIc);
                var aiLabelTb = new TextBlock
                {
                    Text = "灵犀",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 9.5,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(palette.InkSoft)
                };
                aiInner.Children.Add(aiLabelTb);

                var aiChip = new Border
                {
                    CornerRadius = new CornerRadius(5),
                    Background = OrchardTheme.Brush(palette.Card, 0.88),
                    BorderBrush = OrchardTheme.Brush(palette.Line),
                    BorderThickness = new Thickness(0.9),
                    Padding = new Thickness(6, 2, 6, 2),
                    Margin = new Thickness(5, 0, 0, 0),
                    Child = aiInner
                };
                aiChip.MouseEnter += (_, _) =>
                {
                    aiChip.Background = OrchardTheme.Brush(palette.BrandSoft, 0.85);
                    aiChip.BorderBrush = OrchardTheme.Brush(palette.Brand, 0.55);
                    aiLabelTb.Foreground = OrchardTheme.Brush(palette.Brand);
                };
                aiChip.MouseLeave += (_, _) =>
                {
                    aiChip.Background = OrchardTheme.Brush(palette.Card, 0.88);
                    aiChip.BorderBrush = OrchardTheme.Brush(palette.Line);
                    aiLabelTb.Foreground = OrchardTheme.Brush(palette.InkSoft);
                };
                rightActionHost.Children.Add(OrchardTheme.CreateBareButton(
                    aiChip,
                    "打开「灵犀拟签台」：自然语言段落批量提炼 Todo 或拆解大目标",
                    onClick: () =>
                    {
                        string seed = inputBox.Text;
                        inputBox.Text = "";
                        onOpenAiComposer(seed);
                    }));
            }

            var paletteChip = new Border
            {
                CornerRadius = new CornerRadius(4.5),
                Background = OrchardTheme.Brush(palette.TrayBg),
                Padding = new Thickness(5.5, 2, 5.5, 2),
                Margin = new Thickness(6, 0, 0, 0),
                Visibility = onOpenPalette != null ? Visibility.Visible : Visibility.Collapsed,
                Child = new TextBlock
                {
                    Text = "Ctrl+K",
                    FontFamily = OrchardTheme.MonoFont,
                    FontSize = 9,
                    FontWeight = FontWeights.Bold,
                    Foreground = OrchardTheme.Brush(palette.InkFaint)
                }
            };
            var paletteBtn = OrchardTheme.CreateBareButton(
                paletteChip,
                "唤出「寻签令」双栖搜签与命令面板（Ctrl+K）",
                onClick: () => onOpenPalette?.Invoke());
            rightActionHost.Children.Add(paletteBtn);

            var submitCard = new Border
            {
                Width = 22,
                Height = 20,
                CornerRadius = new CornerRadius(5),
                Background = OrchardTheme.Brush(palette.Brand),
                Margin = new Thickness(6, 0, 0, 0),
                Visibility = Visibility.Collapsed,
                Child = OrchardTheme.CreateVectorIcon(VectorIconKind.ReturnEnter, 11, palette.OnBrand, 1.8)
            };

            void CommitNow()
            {
                string trimmed = inputBox.Text.Trim();
                if (string.IsNullOrEmpty(trimmed)) return;
                inputBox.Text = "";
                onSubmitText(trimmed);
            }

            var submitBtn = OrchardTheme.CreateBareButton(submitCard, "回车入签", onClick: CommitNow);
            rightActionHost.Children.Add(submitBtn);
            Grid.SetColumn(rightActionHost, 2);
            inputGrid.Children.Add(rightActionHost);

            var barBorder = new Border
            {
                CornerRadius = new CornerRadius(OrchardRadius.S),
                Background = OrchardTheme.Brush(palette.CardRaised, 0.94),
                BorderBrush = OrchardTheme.Brush(palette.LineStrong, 0.78),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(9, 0, 8, 0),
                Child = inputGrid
            };

            inputBox.GotFocus += (_, _) =>
            {
                barBorder.BorderBrush = OrchardTheme.Brush(palette.Brand, 0.78);
                pencilHolder.Child = OrchardTheme.CreateVectorIcon(VectorIconKind.PencilTip, 12, palette.Brand);
            };
            inputBox.LostFocus += (_, _) =>
            {
                barBorder.BorderBrush = OrchardTheme.Brush(palette.LineStrong, 0.78);
                pencilHolder.Child = OrchardTheme.CreateVectorIcon(VectorIconKind.PencilTip, 12, palette.InkFaint);
            };

            inputBox.TextChanged += (_, _) =>
            {
                string raw = inputBox.Text;
                bool hasText = !string.IsNullOrEmpty(raw);
                placeholderTb.Visibility = hasText ? Visibility.Collapsed : Visibility.Visible;
                bool canSubmit = !string.IsNullOrWhiteSpace(raw);
                submitCard.Visibility = canSubmit ? Visibility.Visible : Visibility.Collapsed;
                paletteChip.Visibility = (!canSubmit && onOpenPalette != null) ? Visibility.Visible : Visibility.Collapsed;

                chipsRow.Children.Clear();
                string trimmed = raw.Trim();
                bool isMultiClause = onOpenAiComposer != null &&
                    (trimmed.Contains('\n') || trimmed.Contains('；') || trimmed.Contains(';') ||
                     (trimmed.Length >= 26 && (trimmed.Contains('，') || trimmed.Contains(',') || trimmed.Contains('。'))));
                multiClauseBanner.Visibility = isMultiClause ? Visibility.Visible : Visibility.Collapsed;

                if (!string.IsNullOrEmpty(trimmed))
                {
                    var parsed = QuickCaptureParser.Parse(trimmed, lists, tags, timeZone);
                    foreach (var chip in parsed.Chips)
                        chipsRow.Children.Add(BuildHighlighterChip(chip, palette));
                }
                chipsScroller.Visibility = chipsRow.Children.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
            };

            inputBox.PreviewKeyDown += (_, e) =>
            {
                if (e.Key == Key.Enter && e.ImeProcessedKey == Key.None)
                {
                    e.Handled = true;
                    CommitNow();
                }
                else if (e.Key == Key.Escape && onCancelEscape != null)
                {
                    e.Handled = true;
                    onCancelEscape();
                }
            };

            if (autoFocus)
            {
                inputBox.Loaded += (_, _) =>
                {
                    inputBox.Focus();
                    Keyboard.Focus(inputBox);
                };
            }

            rootStack.Children.Add(barBorder);
            return rootStack;
        }

        private static FrameworkElement BuildHighlighterChip(QuickCaptureParser.CaptureChip chip, OrchardPalette palette)
        {
            Color strokeTint = chip.FruitKind is FruitKind fk
                ? palette.FruitCat(fk)
                : chip.Kind switch
                {
                    QuickCaptureParser.ChipKind.Priority or QuickCaptureParser.ChipKind.Deadline or QuickCaptureParser.ChipKind.Reminder => palette.Brand,
                    QuickCaptureParser.ChipKind.Recur => palette.FruitCat(FruitKind.Tennis),
                    QuickCaptureParser.ChipKind.Date or QuickCaptureParser.ChipKind.Duration => palette.FruitCat(FruitKind.Bread),
                    _ => palette.InkSoft
                };

            Color washTint = chip.FruitKind is FruitKind fk2
                ? palette.FruitTone(fk2)
                : chip.Kind switch
                {
                    QuickCaptureParser.ChipKind.Priority or QuickCaptureParser.ChipKind.Deadline or QuickCaptureParser.ChipKind.Reminder => palette.BrandSoft,
                    QuickCaptureParser.ChipKind.Recur => palette.FruitTone(FruitKind.Tennis),
                    QuickCaptureParser.ChipKind.Date or QuickCaptureParser.ChipKind.Duration => palette.FruitTone(FruitKind.Lemon),
                    _ => palette.TrayBg
                };

            var row = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            if (chip.FruitKind is FruitKind fruit)
            {
                var emblem = FruitVectorRenderer.CreateFruitEmblem(fruit, 12, FruitVisualMode.Flat, palette, solo: true, tiny: true);
                emblem.Margin = new Thickness(0, 0, 3.5, 0);
                row.Children.Add(emblem);
            }
            row.Children.Add(new TextBlock
            {
                Text = chip.Text,
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 10.5,
                FontWeight = FontWeights.SemiBold,
                Foreground = OrchardTheme.Brush(strokeTint),
                VerticalAlignment = VerticalAlignment.Center
            });

            return new Border
            {
                CornerRadius = new CornerRadius(5),
                Background = OrchardTheme.Brush(washTint),
                BorderBrush = OrchardTheme.Brush(strokeTint, 0.35),
                BorderThickness = new Thickness(0.8),
                Padding = new Thickness(7, 2, 7, 2),
                Margin = new Thickness(0, 0, 5, 0),
                Child = row
            };
        }

        // =====================================================================
        // 4. Sonner 风层叠弹簧撤销小笺（最多叠放 3 层，支持一键「摘回」）
        // =====================================================================
        public static FrameworkElement CreateStackedUndoToast(
            IReadOnlyList<WorkspaceCoordinator.UndoTicket> tickets,
            OrchardPalette palette,
            Action<WorkspaceCoordinator.UndoTicket> onUndo,
            Action<string> onDismiss)
        {
            if (tickets.Count == 0)
                return new Grid { Visibility = Visibility.Collapsed };

            var host = new Grid
            {
                VerticalAlignment = VerticalAlignment.Bottom,
                Margin = new Thickness(14, 0, 14, 46)
            };

            var topThree = tickets.Take(3).ToList();
            for (int idx = topThree.Count - 1; idx >= 0; idx--)
            {
                var item = topThree[idx];
                double scale = 1.0 - idx * 0.045;
                double offsetY = -idx * 5.0;
                double opacity = idx == 0 ? 1.0 : Math.Max(0.38, 0.85 - idx * 0.24);

                var rowGrid = new Grid();
                rowGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                rowGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                rowGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                var msgTb = new TextBlock
                {
                    Text = item.Message,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 11,
                    FontWeight = FontWeights.Medium,
                    Foreground = OrchardTheme.Brush(palette.Ink),
                    VerticalAlignment = VerticalAlignment.Center,
                    TextTrimming = TextTrimming.CharacterEllipsis
                };
                Grid.SetColumn(msgTb, 0);
                rowGrid.Children.Add(msgTb);

                var undoChip = new Border
                {
                    CornerRadius = new CornerRadius(10),
                    Background = OrchardTheme.Brush(palette.BrandSoft),
                    Padding = new Thickness(7, 2, 7, 2),
                    Margin = new Thickness(6, 0, 6, 0),
                    Child = new TextBlock
                    {
                        Text = "摘回",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 11,
                        FontWeight = FontWeights.Bold,
                        Foreground = OrchardTheme.Brush(palette.Brand)
                    }
                };
                var undoBtn = OrchardTheme.CreateBareButton(undoChip, "撤销刚才的操作", onClick: () => onUndo(item));
                Grid.SetColumn(undoBtn, 1);
                rowGrid.Children.Add(undoBtn);

                var closeBtn = OrchardTheme.CreateBareButton(
                    OrchardTheme.CreateVectorIcon(VectorIconKind.CloseX, 9.5, palette.InkFaint, 1.8),
                    "关闭提示",
                    onClick: () => onDismiss(item.Id));
                Grid.SetColumn(closeBtn, 2);
                rowGrid.Children.Add(closeBtn);

                var tg = new TransformGroup();
                tg.Children.Add(new ScaleTransform(scale, scale));
                tg.Children.Add(new TranslateTransform(0, offsetY));

                var pill = new Border
                {
                    Height = 30,
                    CornerRadius = new CornerRadius(15),
                    Background = OrchardTheme.Brush(palette.CardRaised),
                    BorderBrush = OrchardTheme.Brush(palette.LineStrong),
                    BorderThickness = new Thickness(1),
                    Padding = new Thickness(10, 0, 10, 0),
                    Opacity = opacity,
                    RenderTransformOrigin = new Point(0.5, 1.0),
                    RenderTransform = tg,
                    Effect = new DropShadowEffect
                    {
                        Color = Colors.Black,
                        Opacity = palette.IsDark ? 0.45 : 0.14,
                        BlurRadius = 8,
                        ShadowDepth = 2.5
                    },
                    Child = rowGrid
                };

                host.Children.Add(pill);
            }

            return host;
        }
    }
}
