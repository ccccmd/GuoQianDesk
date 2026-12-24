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
        // 1. 紧凑态对称 7 日全宽迷你周历带（零第 8 列挤压 + 四果圆点 vs 非果小方点 + 底部中央细长拉柄）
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

            var topGrid = new UniformGrid { Rows = 1, Columns = 7 };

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
                    FontWeight = isSelected ? FontWeights.SemiBold : FontWeights.Medium,
                    Foreground = isSelected
                        ? OrchardTheme.Brush(palette.IsDark ? palette.BrandDeep : palette.Brand)
                        : OrchardTheme.Brush(idx >= 5 ? palette.Brand : palette.InkFaint, idx >= 5 ? 0.85 : 1.0)
                });
                if (badge.HasValue)
                {
                    wkRow.Children.Add(new TextBlock
                    {
                        Text = badge.Value.BadgeText(),
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 7.8,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = isSelected
                            ? OrchardTheme.Brush(palette.IsDark ? palette.BrandDeep : palette.Brand)
                            : OrchardTheme.Brush(badge.Value == CnHolidayCalendar.DayBadge.Rest ? palette.StatusJade : palette.InkFaint),
                        Margin = new Thickness(1.5, 0, 0, 0)
                    });
                }
                cellStack.Children.Add(wkRow);

                cellStack.Children.Add(new TextBlock
                {
                    Text = dayNum.ToString(CultureInfo.InvariantCulture),
                    FontFamily = OrchardTheme.MonoFont,
                    FontSize = 12,
                    FontWeight = (isSelected || isToday) ? FontWeights.Bold : FontWeights.Medium,
                    Foreground = isSelected
                        ? OrchardTheme.Brush(palette.IsDark ? palette.Ink : palette.BrandDeep)
                        : OrchardTheme.Brush(isToday ? palette.Brand : palette.Ink),
                    HorizontalAlignment = HorizontalAlignment.Center,
                    Margin = new Thickness(0, 1.5, 0, 2)
                });

                // 严守 AGENTS.md 形状区分归属：四果用圆点（线稿淡底描边 / 实色满不透明），收集箱与自建用圆角小方块
                var dotsRow = new StackPanel
                {
                    Orientation = Orientation.Horizontal,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    Height = 6.5
                };
                var dots = summary?.Dots.Take(3).ToList() ?? new List<LocalTaskRepository.CalendarCellDot>();
                foreach (var dot in dots)
                {
                    var dEl = FruitVectorRenderer.CreateCalendarFruitDot(dot.ListKind, dot.ColorHex, dot.IsDone, 5.6, palette);
                    dEl.Margin = new Thickness(1.0, 0, 1.0, 0);
                    dotsRow.Children.Add(dEl);
                }
                cellStack.Children.Add(dotsRow);

                var normalBg = isSelected
                    ? OrchardTheme.Brush(palette.BrandSoft)
                    : (isToday ? OrchardTheme.Brush(palette.WellBg) : Brushes.Transparent);
                var normalBorder = isSelected
                    ? OrchardTheme.Brush(palette.Brand, palette.IsDark ? 0.55 : 0.38)
                    : (isToday ? OrchardTheme.Brush(palette.Line) : Brushes.Transparent);

                var cellBorder = new Border
                {
                    CornerRadius = new CornerRadius(8.5),
                    Background = normalBg,
                    BorderBrush = normalBorder,
                    BorderThickness = new Thickness(1),
                    Padding = new Thickness(0, 4, 0, 4),
                    Margin = new Thickness(1.2, 0, 1.2, 0),
                    Child = cellStack
                };
                cellBorder.MouseEnter += (_, _) =>
                {
                    if (!isSelected)
                    {
                        cellBorder.Background = OrchardTheme.Brush(palette.CardRaised, 0.85);
                        cellBorder.BorderBrush = OrchardTheme.Brush(palette.Line);
                    }
                };
                cellBorder.MouseLeave += (_, _) =>
                {
                    cellBorder.Background = normalBg;
                    cellBorder.BorderBrush = normalBorder;
                };

                dragSession?.RegisterDayCell(ymd, cellBorder);
                topGrid.Children.Add(OrchardTheme.CreateBareButton(cellBorder, ymd, onClick: () => onSelectDay(ymd)));
            }

            outerCol.Children.Add(topGrid);

            // 底部对称细线 + 中央微缩展历胶囊拉柄（不抢占第 8 列横向空间）
            var bottomRuleGrid = new Grid { Margin = new Thickness(0, 4, 0, 0), Height = 12 };
            bottomRuleGrid.Children.Add(new Border
            {
                Height = 1,
                Background = OrchardTheme.Brush(palette.Line, 0.75),
                VerticalAlignment = VerticalAlignment.Center
            });

            var pullContent = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center
            };
            pullContent.Children.Add(new Border
            {
                Width = 14,
                Height = 2.2,
                CornerRadius = new CornerRadius(1.1),
                Background = OrchardTheme.Brush(palette.LineStrong),
                Margin = new Thickness(0, 0, 3, 0)
            });
            pullContent.Children.Add(OrchardTheme.CreateVectorIcon(VectorIconKind.ChevronDown, 7.5, palette.InkFaint, 1.8));

            var pullPill = new Border
            {
                CornerRadius = new CornerRadius(6),
                Background = OrchardTheme.Brush(palette.Bg),
                BorderBrush = OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(0.85),
                Padding = new Thickness(7, 1, 6, 1),
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center,
                Child = pullContent
            };
            pullPill.MouseEnter += (_, _) =>
            {
                pullPill.Background = OrchardTheme.Brush(palette.CardRaised);
                pullPill.BorderBrush = OrchardTheme.Brush(palette.Brand, 0.45);
            };
            pullPill.MouseLeave += (_, _) =>
            {
                pullPill.Background = OrchardTheme.Brush(palette.Bg);
                pullPill.BorderBrush = OrchardTheme.Brush(palette.Line);
            };
            dragSession?.RegisterSpringTrigger("week-to-month", pullPill, onExpandMonth);
            bottomRuleGrid.Children.Add(OrchardTheme.CreateBareButton(
                pullPill,
                isFoldedMonthBanner ? "展开 6×7 月历" : "展开完整日程与月历（Ctrl+E）",
                onClick: onExpandMonth));

            outerCol.Children.Add(bottomRuleGrid);

            return outerCol;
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
                    Text = "时间轴",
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
                navLeft.Children.Add(OrchardTheme.CreateBareButton(tlChip, "切换到全天时间轴视图（拖拽任务悬停可自动切换）", onClick: onSwitchToTimeline));
            }

            Grid.SetColumn(navLeft, 0);
            headerGrid.Children.Add(navLeft);

            var rightGroup = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            rightGroup.Children.Add(new TextBlock
            {
                Text = "浅色待办 · 亮色完成",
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
                    Text = "收起月历",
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
                    "收起 6×7 月历为单行周历带",
                    onClick: onFoldMonthToWeek));
            }
            else
            {
                rightGroup.Children.Add(CreateMiniHeaderIconButton(
                    VectorIconKind.ChevronUp,
                    "收起为简洁视图（Ctrl+E）",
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
                    // 使用 PrimaryFont 避免 Cascadia Mono 将 U+2713 渲染成根号 √1
                    var doneRow = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
                    var ck = OrchardTheme.CreateVectorIcon(VectorIconKind.Checkmark, 7.5, palette.InkFaint, 1.9);
                    ck.Margin = new Thickness(0, 0, 0.8, 0);
                    doneRow.Children.Add(ck);
                    doneRow.Children.Add(new TextBlock
                    {
                        Text = doneCount.ToString(CultureInfo.InvariantCulture),
                        FontFamily = OrchardTheme.MonoFont,
                        FontSize = 8.8,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = OrchardTheme.Brush(palette.InkFaint),
                        VerticalAlignment = VerticalAlignment.Center
                    });
                    Grid.SetColumn(doneRow, 1);
                    topLine.Children.Add(doneRow);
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
                        ? OrchardTheme.Brush(palette.TrayBg)
                        : Brushes.Transparent);

                Brush cellBorderBrush = isSelected
                    ? OrchardTheme.Brush(palette.Brand, palette.IsDark ? 0.52 : 0.36)
                    : (isToday ? OrchardTheme.Brush(palette.Line) : Brushes.Transparent);

                dayNumTb.Foreground = isSelected
                    ? OrchardTheme.Brush(palette.IsDark ? palette.Ink : palette.BrandDeep)
                    : OrchardTheme.Brush(isToday ? palette.Brand : palette.Ink);

                var cellCard = new Border
                {
                    MinHeight = 32,
                    CornerRadius = new CornerRadius(7),
                    Background = cellBg,
                    BorderBrush = cellBorderBrush,
                    BorderThickness = new Thickness(1),
                    Padding = new Thickness(4, 2, 4, 2),
                    Margin = new Thickness(1),
                    Opacity = isCurrentMonth ? 1.0 : 0.38,
                    Child = cellCol
                };

                dragSession?.RegisterDayCell(capturedYmd, cellCard);

                monthGrid.Children.Add(OrchardTheme.CreateBareButton(cellCard, capturedYmd, onClick: () =>
                {
                    if (!isCurrentMonth)
                    {
                        int monthDiff = (parsed.Year - year) * 12 + (parsed.Month - month);
                        if (monthDiff != 0)
                            onShiftMonth(monthDiff > 0 ? 1 : -1);
                    }
                    onSelectDay(capturedYmd);
                }));
            }
            folioStack.Children.Add(monthGrid);
            folioStack.Children.Add(new Border
            {
                Height = 1,
                Background = OrchardTheme.Brush(palette.Line, 0.72),
                Margin = new Thickness(0, 4, 0, 0)
            });

            return folioStack;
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
                Text = "检测到多条事项描述 · 点此批量识别成多条待办",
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
                "打开 AI 批量添加待办",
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

            var inputGrid = new Grid { Height = 35 };
            inputGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            inputGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            inputGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var plusBadge = new Border
            {
                Width = 21,
                Height = 21,
                CornerRadius = new CornerRadius(6),
                Background = OrchardTheme.Brush(palette.BrandSoft),
                Margin = new Thickness(0, 0, 7, 0),
                VerticalAlignment = VerticalAlignment.Center,
                Child = OrchardTheme.CreateVectorIcon(VectorIconKind.PlusCircle, 11.5, palette.Brand)
            };
            Grid.SetColumn(plusBadge, 0);
            inputGrid.Children.Add(plusBadge);

            var textHostGrid = new Grid { VerticalAlignment = VerticalAlignment.Center, Background = Brushes.Transparent };
            var placeholderTb = new TextBlock
            {
                Text = "添加待办…",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 11.8,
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

            FrameworkElement? paletteBtnEl = null;
            if (onOpenPalette != null)
            {
                var palChip = new Border
                {
                    Height = 22,
                    CornerRadius = new CornerRadius(5.5),
                    Background = OrchardTheme.Brush(palette.WellBg),
                    BorderBrush = OrchardTheme.Brush(palette.Line),
                    BorderThickness = new Thickness(0.85),
                    Padding = new Thickness(5.5, 0, 5.5, 0),
                    Margin = new Thickness(4, 0, 0, 0),
                    Child = new TextBlock
                    {
                        Text = "Ctrl+K",
                        FontFamily = OrchardTheme.MonoFont,
                        FontSize = 8.8,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = OrchardTheme.Brush(palette.InkFaint),
                        VerticalAlignment = VerticalAlignment.Center
                    }
                };
                palChip.MouseEnter += (_, _) =>
                {
                    palChip.Background = OrchardTheme.Brush(palette.CardRaised);
                    palChip.BorderBrush = OrchardTheme.Brush(palette.LineStrong);
                };
                palChip.MouseLeave += (_, _) =>
                {
                    palChip.Background = OrchardTheme.Brush(palette.WellBg);
                    palChip.BorderBrush = OrchardTheme.Brush(palette.Line);
                };
                paletteBtnEl = OrchardTheme.CreateBareButton(
                    palChip,
                    "打开搜索与命令面板（Ctrl+K）",
                    onClick: onOpenPalette);
                rightActionHost.Children.Add(paletteBtnEl);
            }

            FrameworkElement? aiBtnEl = null;
            if (onOpenAiComposer != null)
            {
                var aiChip = new Border
                {
                    Width = 24,
                    Height = 24,
                    CornerRadius = new CornerRadius(6),
                    Background = Brushes.Transparent,
                    Margin = new Thickness(4, 0, 0, 0),
                    Child = OrchardTheme.CreateVectorIcon(VectorIconKind.SparkleGlass, 11, palette.InkFaint)
                };
                aiChip.MouseEnter += (_, _) =>
                {
                    aiChip.Background = OrchardTheme.Brush(palette.BrandSoft);
                    aiChip.Child = OrchardTheme.CreateVectorIcon(VectorIconKind.SparkleGlass, 11, palette.Brand);
                };
                aiChip.MouseLeave += (_, _) =>
                {
                    aiChip.Background = Brushes.Transparent;
                    aiChip.Child = OrchardTheme.CreateVectorIcon(VectorIconKind.SparkleGlass, 11, palette.InkFaint);
                };
                aiBtnEl = OrchardTheme.CreateBareButton(
                    aiChip,
                    "打开「AI 批量添加待办」：粘贴多行消息或计划自动拆成多条待办",
                    onClick: () => onOpenAiComposer(""));
                rightActionHost.Children.Add(aiBtnEl);
            }

            var submitCard = new Border
            {
                Height = 23,
                CornerRadius = new CornerRadius(6),
                Background = OrchardTheme.Brush(palette.Brand),
                Padding = new Thickness(10, 0, 10, 0),
                Margin = new Thickness(6, 0, 0, 0),
                Visibility = Visibility.Collapsed,
                Child = new TextBlock
                {
                    Text = "添加",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10.5,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(palette.OnBrand),
                    VerticalAlignment = VerticalAlignment.Center
                }
            };

            void CommitNow()
            {
                string trimmed = inputBox.Text.Trim();
                if (string.IsNullOrEmpty(trimmed)) return;
                inputBox.Text = "";
                onSubmitText(trimmed);
            }

            var submitBtn = OrchardTheme.CreateBareButton(submitCard, "添加这条待办（回车）", onClick: CommitNow);
            rightActionHost.Children.Add(submitBtn);
            Grid.SetColumn(rightActionHost, 2);
            inputGrid.Children.Add(rightActionHost);

            var barBorder = new Border
            {
                Tag = "GQ_Interactive",
                CornerRadius = new CornerRadius(10),
                Background = OrchardTheme.Brush(palette.Card),
                BorderBrush = OrchardTheme.Brush(palette.LineStrong, 0.85),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(9, 0, 8, 0),
                Cursor = Cursors.IBeam,
                Child = inputGrid
            };
            barBorder.MouseLeftButtonDown += (_, e) =>
            {
                if (!inputBox.IsKeyboardFocusWithin)
                {
                    inputBox.Focus();
                    Keyboard.Focus(inputBox);
                    e.Handled = true;
                }
            };

            inputBox.GotFocus += (_, _) =>
            {
                barBorder.Background = OrchardTheme.Brush(palette.CardRaised);
                barBorder.BorderBrush = OrchardTheme.Brush(palette.Brand, 0.52);
                placeholderTb.Text = "输入待办内容，如：明早 9 点项目周会…";
            };
            inputBox.LostFocus += (_, _) =>
            {
                barBorder.Background = OrchardTheme.Brush(palette.Card);
                barBorder.BorderBrush = OrchardTheme.Brush(palette.LineStrong, 0.85);
                placeholderTb.Text = "添加待办…";
            };

            inputBox.TextChanged += (_, _) =>
            {
                string raw = inputBox.Text;
                bool hasText = !string.IsNullOrEmpty(raw);
                placeholderTb.Visibility = hasText ? Visibility.Collapsed : Visibility.Visible;
                bool canSubmit = !string.IsNullOrWhiteSpace(raw);
                submitCard.Visibility = canSubmit ? Visibility.Visible : Visibility.Collapsed;
                if (aiBtnEl != null)
                    aiBtnEl.Visibility = canSubmit ? Visibility.Collapsed : Visibility.Visible;
                if (paletteBtnEl != null)
                    paletteBtnEl.Visibility = canSubmit ? Visibility.Collapsed : Visibility.Visible;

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
                else if (e.Key == Key.Escape && e.ImeProcessedKey == Key.None)
                {
                    e.Handled = true;
                    if (onCancelEscape != null)
                        onCancelEscape();
                    else
                        Keyboard.ClearFocus();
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
                VerticalAlignment = VerticalAlignment.Top,
                Margin = new Thickness(0, 0, 0, 0)
            };

            var topThree = tickets.Take(1).ToList();
            for (int idx = topThree.Count - 1; idx >= 0; idx--)
            {
                var item = topThree[idx];
                double scale = 1.0;
                double offsetY = 0.0;
                double opacity = 1.0;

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
                        Text = "撤销",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 11,
                        FontWeight = FontWeights.SemiBold,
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
