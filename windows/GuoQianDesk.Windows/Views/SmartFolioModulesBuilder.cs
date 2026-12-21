using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Threading;
using GuoQianDesk.Core.Engine;
using GuoQianDesk.Core.Models;
using GuoQianDesk.Core.Store;
using GuoQianDesk.Core.Sync;
using GuoQianDesk.Core.Time;
using GuoQianDesk.Windows.Interop;
using TaskStatus = GuoQianDesk.Core.Models.TaskStatus;

namespace GuoQianDesk.Windows.Views
{
    /// <summary>
    /// `GuoQianDesk v2.2.0`「灵犀理签」对标时光序全闭环智能日程 WPF 视图总成（与 macOS SwiftUI 1:1 同构）：
    /// 涵盖「吉日倒数签」置顶折角带与管理匣、到点内联提醒条、科学四象限（重要×紧急）2×2 宣纸宫格、「灵犀拟签台」批量生签审阅笺、
    /// 晨间「朝理辰光」智能时间盒排程窗与晚间「夕拾复盘笺」日结顺延窗。
    /// </summary>
    public static class SmartFolioModulesBuilder
    {
        // =====================================================================
        // 1. 到点提醒内联提示带 + 「吉日倒数签」置顶折角签牌带 + 展卷态智能工具带
        // =====================================================================

        public static FrameworkElement CreateReminderInlineStrip(
            TaskItem dueAlert,
            OrchardPalette palette,
            Action onComplete,
            Action onSnooze10Min,
            Action onDismiss)
        {
            var grid = new Grid();
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var bell = OrchardTheme.CreateVectorIcon(VectorIconKind.BellAlert, 10.5, palette.Brand);
            bell.Margin = new Thickness(0, 0, 5, 0);
            Grid.SetColumn(bell, 0);
            grid.Children.Add(bell);

            var titleTb = new TextBlock
            {
                Text = dueAlert.Title,
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 10.5,
                FontWeight = FontWeights.SemiBold,
                Foreground = OrchardTheme.Brush(palette.Ink),
                VerticalAlignment = VerticalAlignment.Center,
                TextTrimming = TextTrimming.CharacterEllipsis
            };
            Grid.SetColumn(titleTb, 1);
            grid.Children.Add(titleTb);

            var donePill = new Border
            {
                CornerRadius = new CornerRadius(9),
                Background = OrchardTheme.Brush(palette.Brand),
                Padding = new Thickness(6, 1.5, 6, 1.5),
                Margin = new Thickness(4, 0, 4, 0),
                Child = new TextBlock
                {
                    Text = "完成",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 9.5,
                    FontWeight = FontWeights.Bold,
                    Foreground = OrchardTheme.Brush(palette.OnBrand)
                }
            };
            var doneBtn = OrchardTheme.CreateBareButton(donePill, "立即完成此提醒待办", onClick: onComplete);
            Grid.SetColumn(doneBtn, 2);
            grid.Children.Add(doneBtn);

            var snoozePill = new Border
            {
                CornerRadius = new CornerRadius(9),
                Background = OrchardTheme.Brush(palette.BrandSoft),
                Padding = new Thickness(5.5, 1.5, 5.5, 1.5),
                Margin = new Thickness(0, 0, 5, 0),
                Child = new TextBlock
                {
                    Text = "+10m",
                    FontFamily = OrchardTheme.MonoFont,
                    FontSize = 9.5,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(palette.Brand)
                }
            };
            var snoozeBtn = OrchardTheme.CreateBareButton(snoozePill, "延后 10 分钟再提醒", onClick: onSnooze10Min);
            Grid.SetColumn(snoozeBtn, 3);
            grid.Children.Add(snoozeBtn);

            var closeBtn = OrchardTheme.CreateBareButton(
                OrchardTheme.CreateVectorIcon(VectorIconKind.CloseX, 8.5, palette.InkFaint, 1.8),
                "关闭提醒条",
                onClick: onDismiss);
            Grid.SetColumn(closeBtn, 4);
            grid.Children.Add(closeBtn);

            return new Border
            {
                CornerRadius = new CornerRadius(OrchardRadius.S),
                Background = OrchardTheme.Brush(palette.BrandSoft, 0.72),
                BorderBrush = OrchardTheme.Brush(palette.Brand, 0.48),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(8, 4, 8, 4),
                Child = grid
            };
        }

        public static FrameworkElement CreateCountdownPinnedRibbon(
            IReadOnlyList<CountdownItem> pinnedItems,
            string todayYmd,
            OrchardPalette palette,
            Action onOpenCabinet)
        {
            if (pinnedItems == null || pinnedItems.Count == 0)
                return new Grid { Visibility = Visibility.Collapsed };

            var topTwo = pinnedItems.Take(2).ToList();
            var grid = new UniformGrid
            {
                Rows = 1,
                Columns = topTwo.Count
            };

            for (int i = 0; i < topTwo.Count; i++)
            {
                var item = topTwo[i];
                int delta = item.DaysDelta(todayYmd);
                string deltaText = delta > 0
                    ? $"还有 {delta}天"
                    : (delta == 0 ? "就在今天" : $"已 {-delta}天");

                var inner = new Grid();
                inner.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                inner.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                inner.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                var emblem = FruitVectorRenderer.CreateFruitEmblem(
                    item.FruitKind,
                    13,
                    FruitVisualMode.Flat,
                    palette,
                    solo: true,
                    tiny: true);
                emblem.Margin = new Thickness(0, 0, 5, 0);
                Grid.SetColumn(emblem, 0);
                inner.Children.Add(emblem);

                var titleTb = new TextBlock
                {
                    Text = item.Title,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10.5,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(palette.Ink),
                    VerticalAlignment = VerticalAlignment.Center,
                    TextTrimming = TextTrimming.CharacterEllipsis
                };
                Grid.SetColumn(titleTb, 1);
                inner.Children.Add(titleTb);

                Color fg = delta == 0 ? palette.OnBrand : (delta > 0 ? palette.Brand : palette.FruitCat(FruitKind.Bread));
                Color bg = delta == 0 ? palette.Brand : (delta > 0 ? palette.BrandSoft : palette.FruitTone(FruitKind.Lemon));

                var numTag = new Border
                {
                    CornerRadius = new CornerRadius(4),
                    Background = OrchardTheme.Brush(bg),
                    Padding = new Thickness(5.5, 1.5, 5.5, 1.5),
                    Margin = new Thickness(4, 0, 0, 0),
                    Child = new TextBlock
                    {
                        Text = deltaText,
                        FontFamily = OrchardTheme.MonoFont,
                        FontSize = 9.5,
                        FontWeight = FontWeights.Bold,
                        Foreground = OrchardTheme.Brush(fg)
                    }
                };
                Grid.SetColumn(numTag, 2);
                inner.Children.Add(numTag);

                var card = new Border
                {
                    Height = 25,
                    CornerRadius = new CornerRadius(OrchardRadius.S),
                    Background = OrchardTheme.Brush(palette.Card, 0.90),
                    BorderBrush = OrchardTheme.Brush(delta == 0 ? palette.Brand : palette.Line, delta == 0 ? 0.65 : 1.0),
                    BorderThickness = new Thickness(1),
                    Padding = new Thickness(8, 0, 8, 0),
                    Margin = new Thickness(i == 0 ? 0 : 3, 0, i == topTwo.Count - 1 ? 0 : 3, 0),
                    Child = inner
                };

                string tip = $"{item.BadgeSummary(todayYmd)}（目标日：{item.ResolvedTargetYmd(todayYmd)}，点击打开吉日倒数匣）";
                grid.Children.Add(OrchardTheme.CreateBareButton(card, tip, onClick: onOpenCabinet));
            }

            return grid;
        }

        public static FrameworkElement CreateExpandedSmartToolbarRow(
            WorkspaceCoordinator.TaskListDisplayMode activeMode,
            int countdownCount,
            OrchardPalette palette,
            Action<WorkspaceCoordinator.TaskListDisplayMode> onSelectMode,
            Action onOpenCountdowns,
            Action onOpenDailyPlan,
            Action onOpenEveningReview,
            bool showDailyPlanButton = true,
            bool showFocusTrigger = false,
            Action? onExpandFocusZipper = null,
            WorkspaceCoordinator.ThemeStyle currentTheme = WorkspaceCoordinator.ThemeStyle.SolarPaper,
            Action? onCycleTheme = null,
            StickerDragSessionWpf? dragSession = null,
            FruitKind? activeBasketFruit = null,
            bool isFruitAtelierActive = false,
            Action? onSelectFruitAtelier = null)
        {
            var bar = new Grid();
            bar.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            bar.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            bar.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            // 左侧：[✦ 专属微工坊 | 列表 | 四象限] 胶囊切换器（选中四果袋时动态浮现对应果子的微工坊页签）
            var segRow = new StackPanel { Orientation = Orientation.Horizontal };
            if (activeBasketFruit is FruitKind fk && onSelectFruitAtelier != null)
            {
                bool atelierOn = activeMode == WorkspaceCoordinator.TaskListDisplayMode.Stream && isFruitAtelierActive;
                var aInner = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
                var aIcon = OrchardTheme.CreateVectorIcon(
                    VectorIconKind.SparkleGlass,
                    9.0,
                    atelierOn ? palette.OnBrand : palette.FruitCat(fk));
                aIcon.Margin = new Thickness(0, 0, 3.0, 0);
                aInner.Children.Add(aIcon);
                aInner.Children.Add(new TextBlock
                {
                    Text = FourFruitAteliersBuilder.AtelierBadgeTitle(fk),
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 9.5,
                    FontWeight = atelierOn ? FontWeights.Bold : FontWeights.Medium,
                    Foreground = OrchardTheme.Brush(atelierOn ? palette.OnBrand : palette.FruitCat(fk))
                });
                var aPill = new Border
                {
                    CornerRadius = new CornerRadius(9),
                    Background = atelierOn ? OrchardTheme.Brush(palette.Brand) : Brushes.Transparent,
                    Padding = new Thickness(6.5, 2.5, 6.5, 2.5),
                    Child = aInner
                };
                segRow.Children.Add(OrchardTheme.CreateBareButton(
                    aPill,
                    $"切换至{fk.Label()}专属微工坊",
                    onClick: onSelectFruitAtelier));
            }

            (WorkspaceCoordinator.TaskListDisplayMode Mode, string Label, VectorIconKind Icon)[] modes =
            {
                (WorkspaceCoordinator.TaskListDisplayMode.Stream, "列表", VectorIconKind.ListBullet),
                (WorkspaceCoordinator.TaskListDisplayMode.QuadrantMatrix, "四象限", VectorIconKind.Grid2x2)
            };

            foreach (var (m, label, icon) in modes)
            {
                var captured = m;
                bool active = activeMode == captured &&
                              !(captured == WorkspaceCoordinator.TaskListDisplayMode.Stream &&
                                activeBasketFruit.HasValue &&
                                isFruitAtelierActive);
                var inner = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
                var ic = OrchardTheme.CreateVectorIcon(icon, 9.5, active ? palette.OnBrand : palette.InkSoft);
                ic.Margin = new Thickness(0, 0, 3.5, 0);
                inner.Children.Add(ic);
                inner.Children.Add(new TextBlock
                {
                    Text = label,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 9.5,
                    FontWeight = active ? FontWeights.Bold : FontWeights.Medium,
                    Foreground = OrchardTheme.Brush(active ? palette.OnBrand : palette.InkSoft)
                });

                var segPill = new Border
                {
                    CornerRadius = new CornerRadius(9),
                    Background = active ? OrchardTheme.Brush(palette.Brand) : Brushes.Transparent,
                    Padding = new Thickness(7, 2.5, 7, 2.5),
                    Child = inner
                };
                if (!active)
                {
                    dragSession?.RegisterSpringTrigger($"mode-{captured}", segPill, () => onSelectMode(captured));
                }
                segRow.Children.Add(OrchardTheme.CreateBareButton(segPill, $"切换至{label}视图", onClick: () => onSelectMode(captured)));
            }

            var segOuter = new Border
            {
                CornerRadius = new CornerRadius(11),
                Background = OrchardTheme.Brush(palette.Card, 0.84),
                BorderBrush = OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(0.9),
                Padding = new Thickness(2),
                Child = segRow
            };
            Grid.SetColumn(segOuter, 0);
            bar.Children.Add(segOuter);

            // 右侧：[专注] [吉日] [朝排] [夕拾] [昼夜圆幕换肤]
            var rightTools = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            if (showFocusTrigger && onExpandFocusZipper != null)
            {
                var focusBtn = BuildToolbarCapsule(
                    VectorIconKind.FlameEmber,
                    "专注",
                    "展开黄铜细齿拉链番茄专注舱",
                    palette,
                    isHighlight: false,
                    onExpandFocusZipper);
                focusBtn.Margin = new Thickness(0, 0, 4.5, 0);
                rightTools.Children.Add(focusBtn);
            }

            var cdBtn = BuildToolbarCapsule(
                VectorIconKind.Hourglass,
                countdownCount > 0 ? $"吉日·{countdownCount}" : "吉日",
                "吉日倒数签与纪念日管理匣",
                palette,
                isHighlight: false,
                onOpenCountdowns);
            cdBtn.Margin = new Thickness(0, 0, 4.5, 0);
            rightTools.Children.Add(cdBtn);

            if (showDailyPlanButton)
            {
                var planBtn = BuildToolbarCapsule(
                    VectorIconKind.Sundial,
                    "朝排",
                    "朝理辰光：智能将待办排入今日空闲时间盒",
                    palette,
                    isHighlight: false,
                    onOpenDailyPlan);
                planBtn.Margin = new Thickness(0, 0, 4.5, 0);
                rightTools.Children.Add(planBtn);
            }

            var revBtn = BuildToolbarCapsule(
                VectorIconKind.MoonStars,
                "夕拾",
                "夕拾复盘笺：日结收果、未完一键顺延明日与三言手札",
                palette,
                isHighlight: false,
                onOpenEveningReview);
            rightTools.Children.Add(revBtn);

            if (onCycleTheme != null)
            {
                VectorIconKind themeIcon = currentTheme switch
                {
                    WorkspaceCoordinator.ThemeStyle.SolarPaper => VectorIconKind.SunDay,
                    WorkspaceCoordinator.ThemeStyle.EmberNight => VectorIconKind.FlameEmber,
                    _ => VectorIconKind.SparkleGlass
                };
                var themePill = new Border
                {
                    Width = 22,
                    Height = 20,
                    CornerRadius = new CornerRadius(10),
                    Background = OrchardTheme.Brush(palette.Card, 0.84),
                    BorderBrush = OrchardTheme.Brush(palette.Line),
                    BorderThickness = new Thickness(0.9),
                    Margin = new Thickness(4.5, 0, 0, 0),
                    Child = OrchardTheme.CreateVectorIcon(themeIcon, 9.5, palette.InkSoft)
                };
                themePill.MouseEnter += (_, _) => themePill.BorderBrush = OrchardTheme.Brush(palette.Brand, 0.55);
                themePill.MouseLeave += (_, _) => themePill.BorderBrush = OrchardTheme.Brush(palette.Line);
                rightTools.Children.Add(OrchardTheme.CreateBareButton(
                    themePill,
                    $"一键切换宣纸昼光 / 炉火夜读 / 晴窗琉璃（当前：{currentTheme.ThemeTitle()}）",
                    onClick: onCycleTheme));
            }

            Grid.SetColumn(rightTools, 2);
            bar.Children.Add(rightTools);
            return bar;
        }

        private static FrameworkElement BuildToolbarCapsule(
            VectorIconKind icon,
            string label,
            string tooltip,
            OrchardPalette palette,
            bool isHighlight,
            Action onClick)
        {
            var row = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            var ic = OrchardTheme.CreateVectorIcon(icon, 9.2, isHighlight ? palette.Brand : palette.InkSoft);
            ic.Margin = new Thickness(0, 0, 3, 0);
            row.Children.Add(ic);
            var tb = new TextBlock
            {
                Text = label,
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 9.5,
                FontWeight = FontWeights.SemiBold,
                Foreground = OrchardTheme.Brush(isHighlight ? palette.Brand : palette.InkSoft)
            };
            row.Children.Add(tb);

            var pill = new Border
            {
                CornerRadius = new CornerRadius(10),
                Background = isHighlight ? OrchardTheme.Brush(palette.BrandSoft, 0.86) : OrchardTheme.Brush(palette.Card, 0.84),
                BorderBrush = isHighlight ? OrchardTheme.Brush(palette.Brand, 0.38) : OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(0.9),
                Padding = new Thickness(6.5, 2.4, 6.5, 2.4),
                Child = row
            };
            if (!isHighlight)
            {
                pill.MouseEnter += (_, _) =>
                {
                    pill.BorderBrush = OrchardTheme.Brush(palette.LineStrong);
                    pill.Background = OrchardTheme.Brush(palette.CardRaised, 0.96);
                };
                pill.MouseLeave += (_, _) =>
                {
                    pill.BorderBrush = OrchardTheme.Brush(palette.Line);
                    pill.Background = OrchardTheme.Brush(palette.Card, 0.84);
                };
            }
            return OrchardTheme.CreateBareButton(pill, tooltip, onClick: onClick);
        }

        // =====================================================================
        // 2. 「科学四象限（重要 × 紧急）」2 × 2 宣纸宫格（支持跨象限拖拽调级与撤销）
        // =====================================================================

        public static FrameworkElement CreateEisenhowerMatrixView(
            IReadOnlyList<TaskItem> tasks,
            IReadOnlyDictionary<int, List<TaskItem>> subtasksByParent,
            string todayYmd,
            TimeZoneInfo timeZone,
            OrchardPalette palette,
            StickerDragSessionWpf? dragSession,
            FrameworkElement? dragCardRoot,
            WorkspaceCoordinator store,
            Action<TaskItem, double, double> onToggleComplete,
            Action<TaskItem, EisenhowerQuadrant> onMoveToQuadrant,
            Action<TaskItem> onPinAsCountdown,
            Action<TaskItem> onFocusTask,
            Action<TaskItem>? onOpenEditor = null,
            Action<TaskItem, int>? onReschedule = null,
            Action<TaskItem>? onEraseDelete = null)
        {
            var grouped = new Dictionary<EisenhowerQuadrant, List<TaskItem>>();
            foreach (var q in EisenhowerQuadrantExtensions.All)
                grouped[q] = new List<TaskItem>();

            foreach (var item in tasks)
            {
                var q = EisenhowerQuadrantExtensions.Classify(item, todayYmd, timeZone);
                grouped[q].Add(item);
            }

            var grid = new Grid();
            grid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
            grid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

            for (int idx = 0; idx < EisenhowerQuadrantExtensions.All.Length; idx++)
            {
                var quadrant = EisenhowerQuadrantExtensions.All[idx];
                int r = idx / 2;
                int c = idx % 2;

                var cell = BuildQuadrantCell(
                    quadrant,
                    grouped[quadrant],
                    subtasksByParent,
                    todayYmd,
                    timeZone,
                    palette,
                    dragSession,
                    dragCardRoot,
                    store,
                    onToggleComplete,
                    onMoveToQuadrant,
                    onPinAsCountdown,
                    onFocusTask,
                    onOpenEditor,
                    onReschedule,
                    onEraseDelete);

                cell.Margin = new Thickness(c == 0 ? 0 : 3.5, r == 0 ? 0 : 3.5, c == 0 ? 3.5 : 0, r == 0 ? 3.5 : 0);
                Grid.SetRow(cell, r);
                Grid.SetColumn(cell, c);
                grid.Children.Add(cell);
            }

            return grid;
        }

        private static Border BuildQuadrantCell(
            EisenhowerQuadrant quadrant,
            List<TaskItem> items,
            IReadOnlyDictionary<int, List<TaskItem>> subtasksByParent,
            string todayYmd,
            TimeZoneInfo timeZone,
            OrchardPalette palette,
            StickerDragSessionWpf? dragSession,
            FrameworkElement? dragCardRoot,
            WorkspaceCoordinator store,
            Action<TaskItem, double, double> onToggleComplete,
            Action<TaskItem, EisenhowerQuadrant> onMoveToQuadrant,
            Action<TaskItem> onPinAsCountdown,
            Action<TaskItem> onFocusTask,
            Action<TaskItem>? onOpenEditor,
            Action<TaskItem, int>? onReschedule,
            Action<TaskItem>? onEraseDelete)
        {
            int pendingCount = items.Count(t => t.Status == TaskStatus.Pending);
            Color accent = quadrant switch
            {
                EisenhowerQuadrant.UrgentImportant => palette.Brand,
                EisenhowerQuadrant.NotUrgentImportant => palette.FruitCat(FruitKind.Tennis),
                EisenhowerQuadrant.UrgentNotImportant => palette.FruitCat(FruitKind.Lemon),
                _ => palette.FruitCat(FruitKind.Bread)
            };

            var col = new Grid();
            col.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            col.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            col.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });

            // 表头（标签位果子一律实色 Flat，严守 AGENTS.md）
            var head = new Grid();
            head.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            head.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            head.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            head.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var fruit = FruitVectorRenderer.CreateFruitEmblem(
                quadrant.RepresentativeFruit(),
                13.5,
                FruitVisualMode.Flat,
                palette,
                solo: true,
                tiny: true);
            fruit.Margin = new Thickness(0, 0, 4.5, 0);
            Grid.SetColumn(fruit, 0);
            head.Children.Add(fruit);

            var titleTb = new TextBlock
            {
                Text = quadrant.Title(),
                FontFamily = OrchardTheme.SerifFont,
                FontSize = 11,
                FontWeight = FontWeights.Bold,
                Foreground = OrchardTheme.Brush(palette.Ink),
                VerticalAlignment = VerticalAlignment.Center
            };
            Grid.SetColumn(titleTb, 1);
            head.Children.Add(titleTb);

            var subTb = new TextBlock
            {
                Text = quadrant.Subtitle(),
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 9.0,
                Foreground = OrchardTheme.Brush(palette.InkFaint),
                Margin = new Thickness(4, 0, 2, 0),
                VerticalAlignment = VerticalAlignment.Center,
                TextTrimming = TextTrimming.CharacterEllipsis
            };
            Grid.SetColumn(subTb, 2);
            head.Children.Add(subTb);

            var cntBadge = new Border
            {
                CornerRadius = new CornerRadius(7),
                Background = pendingCount > 0 ? OrchardTheme.Brush(accent, 0.14) : OrchardTheme.Brush(palette.TrayBg),
                Padding = new Thickness(5, 1, 5, 1),
                Child = new TextBlock
                {
                    Text = pendingCount.ToString(CultureInfo.InvariantCulture),
                    FontFamily = OrchardTheme.MonoFont,
                    FontSize = 9.5,
                    FontWeight = FontWeights.Bold,
                    Foreground = OrchardTheme.Brush(pendingCount > 0 ? accent : palette.InkFaint)
                }
            };
            Grid.SetColumn(cntBadge, 3);
            head.Children.Add(cntBadge);
            Grid.SetRow(head, 0);
            col.Children.Add(head);

            var divider = new Border
            {
                Height = 1,
                Background = OrchardTheme.Brush(palette.Line, 0.78),
                Margin = new Thickness(0, 4.5, 0, 4.5)
            };
            Grid.SetRow(divider, 1);
            col.Children.Add(divider);

            if (items.Count == 0)
            {
                var empty = new StackPanel
                {
                    Orientation = Orientation.Vertical,
                    VerticalAlignment = VerticalAlignment.Center,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    Margin = new Thickness(0, 8, 0, 8)
                };
                empty.Children.Add(new TextBlock
                {
                    Text = "暂无此象限果签",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 9.5,
                    Foreground = OrchardTheme.Brush(palette.InkFaint, 0.85),
                    HorizontalAlignment = HorizontalAlignment.Center
                });
                empty.Children.Add(new TextBlock
                {
                    Text = "可拖入待办自动调级",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 8.5,
                    Foreground = OrchardTheme.Brush(palette.InkFaint, 0.65),
                    HorizontalAlignment = HorizontalAlignment.Center,
                    Margin = new Thickness(0, 2, 0, 0)
                });
                Grid.SetRow(empty, 2);
                col.Children.Add(empty);
            }
            else
            {
                var listCol = new StackPanel { Orientation = Orientation.Vertical };
                foreach (var item in items)
                {
                    subtasksByParent.TryGetValue(item.Id, out var subs);
                    listCol.Children.Add(BuildQuadrantTaskRow(
                        item,
                        subs ?? (IReadOnlyList<TaskItem>)Array.Empty<TaskItem>(),
                        quadrant,
                        todayYmd,
                        timeZone,
                        palette,
                        dragSession,
                        dragCardRoot,
                        store,
                        onToggleComplete,
                        onMoveToQuadrant,
                        onPinAsCountdown,
                        onFocusTask,
                        onOpenEditor,
                        onReschedule,
                        onEraseDelete));
                }

                var sv = new ScrollViewer
                {
                    VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
                    HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
                    Content = listCol
                };
                OrchardTheme.ApplySleekScrollViewerStyle(sv, palette);
                Grid.SetRow(sv, 2);
                col.Children.Add(sv);
            }

            var cellBorder = new Border
            {
                CornerRadius = new CornerRadius(OrchardRadius.M),
                Background = OrchardTheme.Brush(palette.Card, 0.86),
                BorderBrush = OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(7.5)
            };
            cellBorder.Child = col;

            dragSession?.RegisterQuadrant(quadrant, cellBorder, accent);
            return cellBorder;
        }

        private static FrameworkElement BuildQuadrantTaskRow(
            TaskItem task,
            IReadOnlyList<TaskItem> subtasks,
            EisenhowerQuadrant currentQuadrant,
            string todayYmd,
            TimeZoneInfo timeZone,
            OrchardPalette palette,
            StickerDragSessionWpf? dragSession,
            FrameworkElement? dragCardRoot,
            WorkspaceCoordinator store,
            Action<TaskItem, double, double> onToggleComplete,
            Action<TaskItem, EisenhowerQuadrant> onMoveToQuadrant,
            Action<TaskItem> onPinAsCountdown,
            Action<TaskItem> onFocusTask,
            Action<TaskItem>? onOpenEditor,
            Action<TaskItem, int>? onReschedule,
            Action<TaskItem>? onEraseDelete)
        {
            bool isDone = task.Status == TaskStatus.Done;
            bool blockedFutureRecurring = task.Recur != null &&
                TimeZoneHelper.Ymd(task.EffectiveIso, timeZone) is string effYmd &&
                string.CompareOrdinal(effYmd, todayYmd) > 0;

            var row = new Grid();
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            FrameworkElement checkVis = task.FruitKind is FruitKind fk
                ? FruitVectorRenderer.CreateFruitEmblem(fk, 14.5, isDone ? FruitVisualMode.Flat : FruitVisualMode.Line, palette, solo: true, tiny: true)
                : FruitVectorRenderer.CreatePlainRingOrStamp(13.5, isDone, task.List?.Color, palette);
            checkVis.Opacity = blockedFutureRecurring ? 0.45 : 1.0;

            Button? checkBtnRef = null;
            var checkBtn = OrchardTheme.CreateBareButton(
                checkVis,
                blockedFutureRecurring ? "未来循环实例不可提前勾选" : "点击完成/撤回",
                onClick: () =>
                {
                    if (blockedFutureRecurring) return;
                    double nx = 0.25, ny = 0.65;
                    if (checkBtnRef != null && dragCardRoot != null && checkBtnRef.IsLoaded &&
                        dragCardRoot.ActualWidth > 20 && dragCardRoot.ActualHeight > 20)
                    {
                        try
                        {
                            var pt = checkBtnRef.TranslatePoint(
                                new Point(checkBtnRef.ActualWidth * 0.5, checkBtnRef.ActualHeight * 0.5),
                                dragCardRoot);
                            nx = Math.Clamp(pt.X / dragCardRoot.ActualWidth, 0.05, 0.95);
                            ny = Math.Clamp(pt.Y / dragCardRoot.ActualHeight, 0.08, 0.95);
                        }
                        catch { }
                    }
                    onToggleComplete(task, nx, ny);
                });
            checkBtnRef = checkBtn;
            checkBtn.VerticalAlignment = VerticalAlignment.Top;
            checkBtn.Margin = new Thickness(0, 1, 5, 0);
            Grid.SetColumn(checkBtn, 0);
            row.Children.Add(checkBtn);

            bool dragMoved = false;
            var titleTb = new TextBlock
            {
                Tag = (!task.IsSyntheticCompletionRow && onOpenEditor != null) ? "GQ_Interactive" : null,
                Text = task.Title,
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 10.5,
                LineHeight = 14.5,
                FontWeight = isDone ? FontWeights.Normal : FontWeights.Medium,
                Foreground = OrchardTheme.Brush(isDone ? palette.InkFaint : palette.Ink),
                TextDecorations = isDone ? TextDecorations.Strikethrough : null,
                VerticalAlignment = VerticalAlignment.Center,
                TextWrapping = TextWrapping.Wrap,
                MaxHeight = 30.0,
                TextTrimming = TextTrimming.CharacterEllipsis,
                Cursor = (!task.IsSyntheticCompletionRow && onOpenEditor != null) ? Cursors.Hand : Cursors.Arrow
            };
            if (!task.IsSyntheticCompletionRow && onOpenEditor != null)
            {
                titleTb.MouseLeftButtonUp += (_, e) =>
                {
                    if (dragMoved) return;
                    e.Handled = true;
                    onOpenEditor(task);
                };
            }
            Grid.SetColumn(titleTb, 1);
            row.Children.Add(titleTb);

            string? hm = TimeZoneHelper.Hm(task.EffectiveIso, timeZone);
            if (subtasks.Count > 0)
            {
                int doneSub = subtasks.Count(s => s.Status == TaskStatus.Done);
                var subTb = new TextBlock
                {
                    Text = $"{doneSub}/{subtasks.Count}",
                    FontFamily = OrchardTheme.MonoFont,
                    FontSize = 9.0,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(palette.FruitCat(FruitKind.Tanghulu)),
                    Margin = new Thickness(4, 1, 0, 0),
                    VerticalAlignment = VerticalAlignment.Top
                };
                Grid.SetColumn(subTb, 2);
                row.Children.Add(subTb);
            }
            else if (!string.IsNullOrEmpty(hm) && hm != "00:00")
            {
                var clockTb = new TextBlock
                {
                    Text = hm,
                    FontFamily = OrchardTheme.MonoFont,
                    FontSize = 9.0,
                    Foreground = OrchardTheme.Brush(palette.InkFaint),
                    Margin = new Thickness(4, 1, 0, 0),
                    VerticalAlignment = VerticalAlignment.Top
                };
                Grid.SetColumn(clockTb, 2);
                row.Children.Add(clockTb);
            }

            var rowCard = new Border
            {
                Tag = "GQ_InteractiveRow",
                CornerRadius = new CornerRadius(5.5),
                Background = OrchardTheme.Brush(palette.CardRaised, 0.58),
                BorderBrush = OrchardTheme.Brush(palette.Line, 0.75),
                BorderThickness = new Thickness(0.8),
                Padding = new Thickness(6, 4, 5.5, 4),
                Margin = new Thickness(0, 0, 0, 3.5),
                ToolTip = (!isDone && task.Recur == null && !task.VirtualOccurrence)
                    ? $"{task.Title}（按住拖至其他象限调级，或拖入上方日历/时辰轴）"
                    : task.Title,
                Child = row
            };

            // 整行 >= 5px 位移直接起拖跨象限/跨日历排期（省去 17px 手把列宽，严守 AGENTS.md 已完成与循环任务不可拖）
            if (!isDone && !task.IsSyntheticCompletionRow && task.Recur == null && !task.VirtualOccurrence &&
                dragSession != null && dragCardRoot != null)
            {
                Point? pressPt = null;
                rowCard.PreviewMouseLeftButtonDown += (_, e) =>
                {
                    if (e.ClickCount > 1) return;
                    var cur = e.OriginalSource as DependencyObject;
                    while (cur != null && !ReferenceEquals(cur, rowCard))
                    {
                        if (cur is ButtonBase) return;
                        cur = OrchardTheme.GetSafeParent(cur);
                    }
                    pressPt = e.GetPosition(dragCardRoot);
                    dragMoved = false;
                };
                rowCard.PreviewMouseMove += (_, e) =>
                {
                    if (!pressPt.HasValue || e.LeftButton != MouseButtonState.Pressed) return;
                    Point curPt = e.GetPosition(dragCardRoot);
                    if (!dragMoved)
                    {
                        if ((curPt - pressPt.Value).Length < 5.0) return;
                        dragMoved = true;
                        rowCard.CaptureMouse();
                        dragSession.BeginDrag(task, dragCardRoot, curPt, palette);
                    }
                    else
                    {
                        e.Handled = true;
                        dragSession.UpdateDrag(dragCardRoot, curPt, palette);
                    }
                };
                rowCard.PreviewMouseLeftButtonUp += (_, e) =>
                {
                    if (!pressPt.HasValue) return;
                    pressPt = null;
                    if (dragMoved)
                    {
                        e.Handled = true;
                        if (rowCard.IsMouseCaptured)
                            rowCard.ReleaseMouseCapture();
                        dragSession.EndDrag(store, dragCardRoot, e.GetPosition(dragCardRoot));
                        rowCard.Dispatcher.BeginInvoke(new Action(() => dragMoved = false), DispatcherPriority.Input);
                    }
                };
            }

            rowCard.MouseEnter += (_, _) => rowCard.Background = OrchardTheme.Brush(palette.CardRaised, 0.96);
            rowCard.MouseLeave += (_, _) => rowCard.Background = OrchardTheme.Brush(palette.CardRaised, 0.58);

            var ctx = new ContextMenu();
            if (task.IsSyntheticCompletionRow)
            {
                var undoMi = new MenuItem { Header = "撤回此次完成打卡" };
                undoMi.Click += (_, _) => onToggleComplete(task, 0.25, 0.65);
                ctx.Items.Add(undoMi);
            }
            else
            {
                if (onOpenEditor != null)
                {
                    var editMi = new MenuItem { Header = "编辑详情…" };
                    editMi.Click += (_, _) => onOpenEditor(task);
                    ctx.Items.Add(editMi);
                    ctx.Items.Add(new Separator());
                }
                foreach (var targetQ in EisenhowerQuadrantExtensions.All.Where(q => q != currentQuadrant))
                {
                    var capturedQ = targetQ;
                    var mi = new MenuItem { Header = $"移入「{capturedQ.Title()}」（{capturedQ.Subtitle()}）" };
                    mi.Click += (_, _) => onMoveToQuadrant(task, capturedQ);
                    ctx.Items.Add(mi);
                }
                if (onReschedule != null && task.Recur == null && !task.VirtualOccurrence)
                {
                    ctx.Items.Add(new Separator());
                    var todayMi = new MenuItem { Header = "改期至今天" };
                    todayMi.Click += (_, _) => onReschedule(task, 0);
                    ctx.Items.Add(todayMi);
                    var tmrMi = new MenuItem { Header = "顺延至明天" };
                    tmrMi.Click += (_, _) => onReschedule(task, 1);
                    ctx.Items.Add(tmrMi);
                }
                ctx.Items.Add(new Separator());
                var focusMi = new MenuItem { Header = "开启宋式焚香专注" };
                focusMi.Click += (_, _) => onFocusTask(task);
                ctx.Items.Add(focusMi);

                var pinMi = new MenuItem { Header = "设为置顶吉日倒数签" };
                pinMi.Click += (_, _) => onPinAsCountdown(task);
                ctx.Items.Add(pinMi);

                if (onEraseDelete != null)
                {
                    ctx.Items.Add(new Separator());
                    var delMi = new MenuItem { Header = "抹去任务（可摘回）" };
                    delMi.Click += (_, _) => onEraseDelete(task);
                    ctx.Items.Add(delMi);
                }
            }

            rowCard.ContextMenu = ctx;
            return rowCard;
        }

        // =====================================================================
        // 3. 「灵犀拟签台」三合一自然语言段落批量提炼与审阅面板（桌面运行态与 2x 快照共用）
        // =====================================================================

        public static Border BuildVermilionOutlineCheckbox(bool isChecked, OrchardPalette palette)
        {
            // 严守 AGENTS.md：多选框选中是朱砂描边 + 朱砂勾、不填红底（避免与做完的印章混淆）
            return new Border
            {
                Width = 14,
                Height = 14,
                CornerRadius = new CornerRadius(3.5),
                Background = Brushes.Transparent,
                BorderBrush = OrchardTheme.Brush(isChecked ? palette.Brand : palette.LineStrong),
                BorderThickness = new Thickness(1.3),
                Child = isChecked
                    ? OrchardTheme.CreateVectorIcon(VectorIconKind.Checkmark, 9, palette.Brand, 2.0)
                    : null
            };
        }

        public static FrameworkElement BuildAiDraftComposerCardContent(
            WorkspaceCoordinator store,
            OrchardPalette palette,
            Action? onClose,
            string? initialText = null,
            List<ProposedTaskDraft>? initialDrafts = null,
            string? initialBadge = null)
        {
            string rawInput = initialText ?? store.AiComposerSeedText ?? "";
            List<ProposedTaskDraft> drafts = initialDrafts != null
                ? new List<ProposedTaskDraft>(initialDrafts)
                : new List<ProposedTaskDraft>();
            string? engineBadge = initialBadge;
            string? noticeText = null;
            bool isGenerating = false;

            if (drafts.Count == 0 && !string.IsNullOrWhiteSpace(rawInput))
            {
                drafts = NaturalLanguageBatchEngine.ParseBatch(rawInput, store.Lists, store.Tags, store.ActiveTimeZone);
                engineBadge = AiAssistantClient.SourceLabel(AiAssistantClient.EngineSource.OfflineRule);
            }

            var hostBorder = new Border { Width = 396 };

            void RebuildComposer()
            {
                int selectedCount = drafts.Count(d => d.Selected && !string.IsNullOrWhiteSpace(d.Title));
                var col = new StackPanel { Orientation = Orientation.Vertical, Margin = new Thickness(14) };

                // 1. 顶部标题栏
                var head = new Grid { Margin = new Thickness(0, 0, 0, 5) };
                head.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                head.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                var titleRow = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
                titleRow.Children.Add(OrchardTheme.CreateVectorIcon(VectorIconKind.SparkleGlass, 13, palette.Brand));
                titleRow.Children.Add(new TextBlock
                {
                    Text = "灵犀拟签 · 自然语言自动生签与拆解",
                    FontFamily = OrchardTheme.SerifFont,
                    FontSize = 13.5,
                    FontWeight = FontWeights.Bold,
                    Foreground = OrchardTheme.Brush(palette.Ink),
                    Margin = new Thickness(6, 0, 6, 0)
                });
                if (!string.IsNullOrEmpty(engineBadge))
                {
                    titleRow.Children.Add(new Border
                    {
                        CornerRadius = new CornerRadius(8),
                        Background = OrchardTheme.Brush(palette.BrandSoft),
                        Padding = new Thickness(6, 1.5, 6, 1.5),
                        Child = new TextBlock
                        {
                            Text = engineBadge,
                            FontFamily = OrchardTheme.PrimaryFont,
                            FontSize = 9.5,
                            FontWeight = FontWeights.SemiBold,
                            Foreground = OrchardTheme.Brush(palette.Brand)
                        }
                    });
                }
                Grid.SetColumn(titleRow, 0);
                head.Children.Add(titleRow);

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
                        "关闭",
                        onClick: onClose);
                    Grid.SetColumn(closeBtn, 1);
                    head.Children.Add(closeBtn);
                }
                col.Children.Add(head);

                col.Children.Add(new TextBlock
                {
                    Text = "粘贴会议纪要、微信通知或输入大目标（如“下周五下午3点项目答辩”），自动提炼待办、排期、提醒与子任务串",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10,
                    Foreground = OrchardTheme.Brush(palette.InkFaint),
                    TextWrapping = TextWrapping.Wrap,
                    Margin = new Thickness(0, 0, 0, 7)
                });

                // 2. 示例灵感芯片行（单行精炼三例，与 macOS 1:1 对齐不折行不切字）
                var exRow = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 0, 0, 7) };
                void AddExample(string label, string sample, bool smart)
                {
                    var chip = new Border
                    {
                        CornerRadius = new CornerRadius(9),
                        Background = OrchardTheme.Brush(palette.Card),
                        BorderBrush = OrchardTheme.Brush(palette.Line),
                        BorderThickness = new Thickness(1),
                        Padding = new Thickness(7, 2.5, 7, 2.5),
                        Margin = new Thickness(0, 0, 5, 0),
                        Child = new TextBlock
                        {
                            Text = label,
                            FontFamily = OrchardTheme.PrimaryFont,
                            FontSize = 9.5,
                            FontWeight = FontWeights.Medium,
                            Foreground = OrchardTheme.Brush(palette.InkSoft)
                        }
                    };
                    exRow.Children.Add(OrchardTheme.CreateBareButton(chip, sample, onClick: () =>
                    {
                        rawInput = sample;
                        if (smart)
                            RunSmartGenerateAsync();
                        else
                            RunOfflineParse();
                    }));
                }

                AddExample(
                    "明日三段行程",
                    "明早9点半组会汇报 提前15分钟提醒 #科研 !!；下午2点半核对第三章消融实验图表 45m，晚上8点有氧慢跑30分钟",
                    smart: false);
                AddExample(
                    "周五答辩拆解",
                    "下周五下午3点毕业开题答辩（梳理核心结论大纲、汇总实验对比图表、完成PPT排版与讲稿、计时试讲演练） 提前30分钟提醒 !!",
                    smart: true);
                AddExample(
                    "晨间循环打卡",
                    "每天早上8点晨读顶会论文一篇 30m @网球；明晚9点整理周报与报销单 @面包",
                    smart: false);
                col.Children.Add(exRow);

                // 3. 多行输入区
                var inputBox = new TextBox
                {
                    Text = rawInput,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 11.5,
                    Foreground = OrchardTheme.Brush(palette.Ink),
                    CaretBrush = OrchardTheme.Brush(palette.Brand),
                    Background = OrchardTheme.Brush(palette.CardRaised),
                    BorderBrush = OrchardTheme.Brush(palette.LineStrong),
                    BorderThickness = new Thickness(1),
                    Padding = new Thickness(8, 6, 8, 6),
                    AcceptsReturn = true,
                    TextWrapping = TextWrapping.Wrap,
                    Height = 68,
                    VerticalScrollBarVisibility = ScrollBarVisibility.Auto
                };
                inputBox.TextChanged += (_, _) => rawInput = inputBox.Text;
                col.Children.Add(new Border
                {
                    CornerRadius = new CornerRadius(OrchardRadius.S),
                    Margin = new Thickness(0, 0, 0, 7),
                    Child = inputBox
                });

                // 4. 提炼触发栏（主动作在左，次动作在右，右侧提示精炼不折行，与 macOS 1:1 对齐）
                var genRow = new Grid { Margin = new Thickness(0, 0, 0, 7) };
                genRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                genRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                genRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

                var smartPill = new Border
                {
                    CornerRadius = new CornerRadius(11),
                    Background = OrchardTheme.Brush(palette.Brand),
                    Padding = new Thickness(10, 4.5, 10, 4.5),
                    Margin = new Thickness(0, 0, 6, 0),
                    Child = new TextBlock
                    {
                        Text = isGenerating ? "灵犀推演中…" : "✦ 灵犀智能生签",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 10.5,
                        FontWeight = FontWeights.Bold,
                        Foreground = OrchardTheme.Brush(palette.OnBrand)
                    }
                };
                var smartBtn = OrchardTheme.CreateBareButton(smartPill, "优先调用联机云端/自配大模型，离线自动无感降级", onClick: RunSmartGenerateAsync);
                Grid.SetColumn(smartBtn, 0);
                genRow.Children.Add(smartBtn);

                var offlinePill = new Border
                {
                    CornerRadius = new CornerRadius(11),
                    Background = OrchardTheme.Brush(palette.Card),
                    BorderBrush = OrchardTheme.Brush(palette.LineStrong),
                    BorderThickness = new Thickness(1),
                    Padding = new Thickness(9, 4.5, 9, 4.5),
                    Child = new TextBlock
                    {
                        Text = "离线秒拆",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 10.5,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = OrchardTheme.Brush(palette.InkSoft)
                    }
                };
                var offlineBtn = OrchardTheme.CreateBareButton(offlinePill, "使用本地多句上下文继承分词引擎即时秒拆", onClick: RunOfflineParse);
                Grid.SetColumn(offlineBtn, 1);
                genRow.Children.Add(offlineBtn);

                var modeHintTb = new TextBlock
                {
                    Text = store.StorageMode == StorageMode.Online ? "已接联机灵犀" : (store.AiConfig.Enabled ? "已启自配模型" : "设置可配直连大模型"),
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 9.5,
                    FontWeight = FontWeights.Medium,
                    Foreground = OrchardTheme.Brush(palette.InkFaint),
                    HorizontalAlignment = HorizontalAlignment.Right,
                    VerticalAlignment = VerticalAlignment.Center
                };
                Grid.SetColumn(modeHintTb, 2);
                genRow.Children.Add(modeHintTb);
                col.Children.Add(genRow);

                if (!string.IsNullOrEmpty(noticeText))
                {
                    col.Children.Add(new TextBlock
                    {
                        Text = noticeText,
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 9.5,
                        Foreground = OrchardTheme.Brush(palette.FruitCat(FruitKind.Lemon)),
                        TextWrapping = TextWrapping.Wrap,
                        Margin = new Thickness(0, 0, 0, 6)
                    });
                }

                // 5. 审阅拟签列表
                if (drafts.Count > 0)
                {
                    var draftsCol = new StackPanel { Orientation = Orientation.Vertical };
                    for (int idx = 0; idx < drafts.Count; idx++)
                    {
                        var draft = drafts[idx];
                        draftsCol.Children.Add(BuildProposedDraftCard(draft, store, palette, RebuildComposer));
                    }

                    var sv = new ScrollViewer
                    {
                        MaxHeight = 250,
                        VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
                        HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
                        Content = draftsCol
                    };
                    OrchardTheme.ApplySleekScrollViewerStyle(sv, palette);

                    col.Children.Add(new Border
                    {
                        CornerRadius = new CornerRadius(OrchardRadius.M),
                        Background = OrchardTheme.Brush(palette.Card),
                        BorderBrush = OrchardTheme.Brush(palette.Line),
                        BorderThickness = new Thickness(1),
                        Padding = new Thickness(8),
                        Margin = new Thickness(0, 0, 0, 8),
                        Child = sv
                    });

                    // 6. 底部全选 / 取消 / 批量入签栏（与 macOS 1:1 对齐）
                    var foot = new Grid();
                    foot.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                    foot.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                    foot.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                    foot.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                    bool allSelected = drafts.All(d => d.Selected);
                    var toggleAllBtn = OrchardTheme.CreateBareButton(
                        new TextBlock
                        {
                            Text = allSelected ? "取消全选" : "全选",
                            FontFamily = OrchardTheme.PrimaryFont,
                            FontSize = 10.5,
                            FontWeight = FontWeights.SemiBold,
                            Foreground = OrchardTheme.Brush(palette.InkSoft),
                            VerticalAlignment = VerticalAlignment.Center
                        },
                        onClick: () =>
                        {
                            bool target = !allSelected;
                            foreach (var d in drafts) d.Selected = target;
                            RebuildComposer();
                        });
                    Grid.SetColumn(toggleAllBtn, 0);
                    foot.Children.Add(toggleAllBtn);

                    if (onClose != null)
                    {
                        var cancelPill = new Border
                        {
                            CornerRadius = new CornerRadius(12),
                            Background = OrchardTheme.Brush(palette.Card),
                            BorderBrush = OrchardTheme.Brush(palette.Line),
                            BorderThickness = new Thickness(1),
                            Padding = new Thickness(11, 5, 11, 5),
                            Margin = new Thickness(0, 0, 7, 0),
                            Child = new TextBlock
                            {
                                Text = "取消",
                                FontFamily = OrchardTheme.PrimaryFont,
                                FontSize = 11,
                                FontWeight = FontWeights.Medium,
                                Foreground = OrchardTheme.Brush(palette.InkSoft)
                            }
                        };
                        var cancelBtn = OrchardTheme.CreateBareButton(cancelPill, "关闭灵犀拟签台", onClick: onClose);
                        Grid.SetColumn(cancelBtn, 2);
                        foot.Children.Add(cancelBtn);
                    }

                    var commitPill = new Border
                    {
                        CornerRadius = new CornerRadius(13),
                        Background = OrchardTheme.Brush(selectedCount > 0 ? palette.Brand : palette.InkFaint),
                        Padding = new Thickness(14, 5.5, 14, 5.5),
                        Child = new TextBlock
                        {
                            Text = $"一并入签（{selectedCount} 项）",
                            FontFamily = OrchardTheme.PrimaryFont,
                            FontSize = 11.5,
                            FontWeight = FontWeights.Bold,
                            Foreground = OrchardTheme.Brush(palette.OnBrand)
                        }
                    };
                    var commitBtn = OrchardTheme.CreateBareButton(commitPill, "将勾选任务与子步骤批量写入清单（支持一键整批摘回）", onClick: () =>
                    {
                        if (selectedCount <= 0) return;
                        store.CommitProposedBatch(drafts);
                        onClose?.Invoke();
                    });
                    Grid.SetColumn(commitBtn, 3);
                    foot.Children.Add(commitBtn);
                    col.Children.Add(foot);
                }

                hostBorder.Child = col;
            }

            void RunOfflineParse()
            {
                if (string.IsNullOrWhiteSpace(rawInput)) return;
                drafts = NaturalLanguageBatchEngine.ParseBatch(rawInput, store.Lists, store.Tags, store.ActiveTimeZone);
                engineBadge = AiAssistantClient.SourceLabel(AiAssistantClient.EngineSource.OfflineRule);
                noticeText = null;
                RebuildComposer();
            }

            async void RunSmartGenerateAsync()
            {
                if (isGenerating || string.IsNullOrWhiteSpace(rawInput)) return;
                isGenerating = true;
                RebuildComposer();

                var onlineSess = store.StorageMode == StorageMode.Online ? store.AuthSession : null;
                var res = await store.AiClient.GenerateBatchDraftsAsync(
                    rawInput,
                    preferOfflineOnly: false,
                    onlineSession: onlineSess,
                    directConfig: store.AiConfig,
                    directApiKey: store.LoadSavedAiApiKey(),
                    lists: store.Lists,
                    tags: store.Tags,
                    todayYmd: store.TodayYmd,
                    tz: store.ActiveTimeZone);

                drafts = res.Drafts;
                engineBadge = AiAssistantClient.SourceLabel(res.Source);
                noticeText = res.FallbackNotice;
                isGenerating = false;
                RebuildComposer();
            }

            RebuildComposer();
            return hostBorder;
        }

        private static FrameworkElement BuildProposedDraftCard(
            ProposedTaskDraft draft,
            WorkspaceCoordinator store,
            OrchardPalette palette,
            Action onChanged)
        {
            var fk = draft.FruitKind ?? FruitKind.Bread;
            var tz = store.ActiveTimeZone;
            var cardCol = new StackPanel { Orientation = Orientation.Vertical };

            var head = new Grid();
            head.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            head.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            head.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            head.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var cbBtn = OrchardTheme.CreateBareButton(
                BuildVermilionOutlineCheckbox(draft.Selected, palette),
                "勾选/取消入签",
                onClick: () =>
                {
                    draft.Selected = !draft.Selected;
                    onChanged();
                });
            cbBtn.Margin = new Thickness(0, 0, 6, 0);
            Grid.SetColumn(cbBtn, 0);
            head.Children.Add(cbBtn);

            var fruitBtn = OrchardTheme.CreateBareButton(
                FruitVectorRenderer.CreateFruitEmblem(fk, 15, FruitVisualMode.Flat, palette, solo: true, tiny: true),
                $"点击切换果篮（当前：{fk.Label()}）",
                onClick: () =>
                {
                    FruitKind[] cycle = { FruitKind.Tanghulu, FruitKind.Tennis, FruitKind.Bread };
                    int idx = Array.IndexOf(cycle, fk);
                    var next = cycle[(idx + 1 + cycle.Length) % cycle.Length];
                    draft.FruitKind = next;
                    draft.ListId = store.Lists.FirstOrDefault(l => l.Kind.ToFruit() == next)?.Id;
                    onChanged();
                });
            fruitBtn.Margin = new Thickness(0, 0, 6, 0);
            Grid.SetColumn(fruitBtn, 1);
            head.Children.Add(fruitBtn);

            var titleBox = new TextBox
            {
                Text = draft.Title,
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 11.5,
                FontWeight = FontWeights.SemiBold,
                Foreground = OrchardTheme.Brush(draft.Selected ? palette.Ink : palette.InkFaint),
                CaretBrush = OrchardTheme.Brush(palette.Brand),
                Background = Brushes.Transparent,
                BorderThickness = new Thickness(0),
                VerticalContentAlignment = VerticalAlignment.Center
            };
            titleBox.TextChanged += (_, _) => draft.Title = titleBox.Text;
            Grid.SetColumn(titleBox, 2);
            head.Children.Add(titleBox);

            string pLabel = draft.Priority == 2 ? "急" : (draft.Priority == 1 ? "要紧" : "平常");
            var prioTag = new Border
            {
                CornerRadius = new CornerRadius(4),
                Background = OrchardTheme.Brush(draft.Priority > 0 ? palette.BrandSoft : palette.TrayBg),
                Padding = new Thickness(5, 1.5, 5, 1.5),
                Margin = new Thickness(5, 0, 0, 0),
                Child = new TextBlock
                {
                    Text = pLabel,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 9,
                    FontWeight = FontWeights.Bold,
                    Foreground = OrchardTheme.Brush(draft.Priority > 0 ? palette.Brand : palette.InkFaint)
                }
            };
            var prioBtn = OrchardTheme.CreateBareButton(prioTag, "点击切换优先级", onClick: () =>
            {
                draft.Priority = (draft.Priority + 1) % 3;
                onChanged();
            });
            Grid.SetColumn(prioBtn, 3);
            head.Children.Add(prioBtn);
            cardCol.Children.Add(head);

            // 元信息徽标行（排期 / 提醒 / 耗时 / 标签）
            var chips = new WrapPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(20, 3, 0, 0) };
            string? effIso = draft.DueIso ?? draft.PlanIso;
            if (TimeZoneHelper.Ymd(effIso, tz) is string ymd)
            {
                string? hm = TimeZoneHelper.Hm(effIso, tz);
                string timeTxt = (!string.IsNullOrEmpty(hm) && hm != "00:00") ? $"{ymd} {hm}" : ymd;
                chips.Children.Add(BuildDraftMetaTag(timeTxt, palette.FruitCat(FruitKind.Bread), palette.FruitTone(FruitKind.Lemon)));
            }
            if (draft.RemindOffsetMin.HasValue)
            {
                string remTxt = draft.RemindOffsetMin.Value == 0 ? "准点提醒" : $"提前{draft.RemindOffsetMin.Value}m提醒";
                chips.Children.Add(BuildDraftMetaTag(remTxt, palette.Brand, palette.BrandSoft));
            }
            else if (TimeZoneHelper.Hm(draft.ReminderIso, tz) is string remHm)
            {
                chips.Children.Add(BuildDraftMetaTag($"{remHm} 提醒", palette.Brand, palette.BrandSoft));
            }
            if (draft.DurationMin.HasValue)
            {
                chips.Children.Add(BuildDraftMetaTag($"耗时 {draft.DurationMin.Value}m", palette.InkSoft, palette.TrayBg));
            }
            foreach (var tg in draft.TagNames)
            {
                chips.Children.Add(BuildDraftMetaTag($"#{tg}", palette.FruitCat(FruitKind.Tennis), palette.FruitTone(FruitKind.Tennis)));
            }
            if (chips.Children.Count > 0)
                cardCol.Children.Add(chips);

            // 子步骤串
            if (draft.Subtasks.Count > 0)
            {
                var subStack = new StackPanel { Orientation = Orientation.Vertical, Margin = new Thickness(22, 4, 0, 0) };
                foreach (var st in draft.Subtasks)
                {
                    var sRow = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 1, 0, 1) };
                    sRow.Children.Add(new Border
                    {
                        Width = 5,
                        Height = 5,
                        CornerRadius = new CornerRadius(2.5),
                        Background = OrchardTheme.Brush(palette.FruitFill(FruitKind.Tanghulu)),
                        VerticalAlignment = VerticalAlignment.Center,
                        Margin = new Thickness(0, 0, 5, 0)
                    });
                    sRow.Children.Add(new TextBlock
                    {
                        Text = st,
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 10,
                        Foreground = OrchardTheme.Brush(palette.InkSoft),
                        TextTrimming = TextTrimming.CharacterEllipsis
                    });
                    subStack.Children.Add(sRow);
                }
                cardCol.Children.Add(subStack);
            }

            return new Border
            {
                CornerRadius = new CornerRadius(OrchardRadius.S),
                Background = OrchardTheme.Brush(palette.CardRaised, 0.80),
                BorderBrush = OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(0.9),
                Padding = new Thickness(8, 6, 8, 6),
                Margin = new Thickness(0, 0, 0, 5),
                Child = cardCol
            };
        }

        private static Border BuildDraftMetaTag(string text, Color fg, Color bg)
        {
            return new Border
            {
                CornerRadius = new CornerRadius(4),
                Background = OrchardTheme.Brush(bg),
                Padding = new Thickness(5.5, 1, 5.5, 1),
                Margin = new Thickness(0, 0, 4, 2),
                Child = new TextBlock
                {
                    Text = text,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 9,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(fg)
                }
            };
        }
    }

    // =========================================================================
    // 4. 独立悬浮窗：灵犀拟签窗、吉日倒数匣窗、朝理辰光排程窗、夕拾复盘笺窗
    // =========================================================================

    public sealed class AiDraftComposerWindow : Window
    {
        public AiDraftComposerWindow(Window owner, WorkspaceCoordinator store)
        {
            Owner = owner;
            Title = "灵犀拟签 · 自然语言自动生签与拆解";
            Width = 424;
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
            var body = SmartFolioModulesBuilder.BuildAiDraftComposerCardContent(store, palette, Close);
            var card = OrchardTheme.CreateXuanGlassCard(
                palette,
                store.CurrentTheme,
                0.97,
                OrchardRadius.L,
                body,
                trackHoverRim: false,
                includeDropShadow: true,
                visualIntensity: WorkspaceCoordinator.AmbientVisualIntensity.Subtle);
            card.Margin = new Thickness(12);
            Content = card;
        }
    }

    public sealed class CountdownCabinetWindow : Window
    {
        private readonly WorkspaceCoordinator _store;
        private string _newTitle = "";
        private string _newDateYmd;
        private CountdownRecurrence _newRecurrence = CountdownRecurrence.None;
        private FruitKind _newFruit = FruitKind.Tanghulu;
        private string? _errorBanner;

        public CountdownCabinetWindow(Window owner, WorkspaceCoordinator store)
        {
            Owner = owner;
            _store = store;
            _newDateYmd = TimeZoneHelper.ShiftYmd(store.TodayYmd, 14);

            Title = "吉日倒数匣 · 重要日子与纪念日";
            Width = 396;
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

            RebuildUi();
        }

        private void RebuildUi()
        {
            var palette = OrchardPalette.Resolve(_store.CurrentTheme);
            var col = new StackPanel { Orientation = Orientation.Vertical, Margin = new Thickness(14) };

            var head = new Grid { Margin = new Thickness(0, 0, 0, 8) };
            head.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            head.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var titleStack = new StackPanel { Orientation = Orientation.Vertical };
            titleStack.Children.Add(new TextBlock
            {
                Text = "吉日倒数匣 · 倒数日与正数纪念日",
                FontFamily = OrchardTheme.SerifFont,
                FontSize = 13.5,
                FontWeight = FontWeights.Bold,
                Foreground = OrchardTheme.Brush(palette.Ink)
            });
            titleStack.Children.Add(new TextBlock
            {
                Text = "置顶签牌会常驻于桌面贴纸竹签下方（最多展示前 2 枚，无置顶自动折叠）",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 9.5,
                Foreground = OrchardTheme.Brush(palette.InkFaint),
                Margin = new Thickness(0, 2, 0, 0)
            });
            Grid.SetColumn(titleStack, 0);
            head.Children.Add(titleStack);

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

            // 新建栏
            var formCol = new StackPanel { Orientation = Orientation.Vertical };
            var row1 = new Grid { Margin = new Thickness(0, 0, 0, 6) };
            row1.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1.4, GridUnitType.Star) });
            row1.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1.0, GridUnitType.Star) });

            var titleBox = new TextBox
            {
                Text = _newTitle,
                ToolTip = "重要日子名称（如：论文截稿 / 结婚纪念日 / 生日）",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 11,
                Foreground = OrchardTheme.Brush(palette.Ink),
                CaretBrush = OrchardTheme.Brush(palette.Brand),
                Background = OrchardTheme.Brush(palette.CardRaised),
                BorderBrush = OrchardTheme.Brush(palette.LineStrong),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(6, 4, 6, 4),
                Margin = new Thickness(0, 0, 6, 0)
            };
            titleBox.TextChanged += (_, _) => _newTitle = titleBox.Text;
            Grid.SetColumn(titleBox, 0);
            row1.Children.Add(titleBox);

            var dateBox = new TextBox
            {
                Text = _newDateYmd,
                ToolTip = "目标日期 YYYY-MM-DD（未来为倒数日，过往为正数纪念日）",
                FontFamily = OrchardTheme.MonoFont,
                FontSize = 11,
                Foreground = OrchardTheme.Brush(palette.Ink),
                CaretBrush = OrchardTheme.Brush(palette.Brand),
                Background = OrchardTheme.Brush(palette.CardRaised),
                BorderBrush = OrchardTheme.Brush(palette.LineStrong),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(6, 4, 6, 4)
            };
            dateBox.TextChanged += (_, _) => _newDateYmd = dateBox.Text;
            Grid.SetColumn(dateBox, 1);
            row1.Children.Add(dateBox);
            formCol.Children.Add(row1);

            var row2 = new Grid();
            row2.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            row2.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            row2.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            row2.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var fruitsRow = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            foreach (var fk in FruitKindExtensions.All)
            {
                var captured = fk;
                bool active = _newFruit == captured;
                var fBox = new Border
                {
                    CornerRadius = new CornerRadius(5),
                    Background = active ? OrchardTheme.Brush(palette.FruitTone(captured)) : Brushes.Transparent,
                    BorderBrush = active ? OrchardTheme.Brush(palette.FruitCat(captured)) : OrchardTheme.Brush(palette.Line),
                    BorderThickness = new Thickness(1),
                    Padding = new Thickness(5, 3, 5, 3),
                    Margin = new Thickness(0, 0, 4, 0),
                    Child = FruitVectorRenderer.CreateFruitEmblem(captured, 13, FruitVisualMode.Flat, palette, solo: true, tiny: true)
                };
                fruitsRow.Children.Add(OrchardTheme.CreateBareButton(fBox, captured.Label(), onClick: () =>
                {
                    _newFruit = captured;
                    RebuildUi();
                }));
            }
            Grid.SetColumn(fruitsRow, 0);
            row2.Children.Add(fruitsRow);

            bool yearly = _newRecurrence == CountdownRecurrence.Yearly;
            var recurPill = new Border
            {
                CornerRadius = new CornerRadius(5),
                Background = yearly ? OrchardTheme.Brush(palette.BrandSoft) : OrchardTheme.Brush(palette.TrayBg),
                BorderBrush = yearly ? OrchardTheme.Brush(palette.Brand) : OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(7, 3, 7, 3),
                Margin = new Thickness(4, 0, 0, 0),
                Child = new TextBlock
                {
                    Text = yearly ? "每年循环" : "单次日期",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 9.5,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(yearly ? palette.Brand : palette.InkSoft)
                }
            };
            var recurBtn = OrchardTheme.CreateBareButton(recurPill, "切换单次纪念日或每年循环（生日/周年自动跨年滚算）", onClick: () =>
            {
                _newRecurrence = yearly ? CountdownRecurrence.None : CountdownRecurrence.Yearly;
                RebuildUi();
            });
            Grid.SetColumn(recurBtn, 1);
            row2.Children.Add(recurBtn);

            var addPill = new Border
            {
                CornerRadius = new CornerRadius(11),
                Background = OrchardTheme.Brush(palette.Brand),
                Padding = new Thickness(11, 4, 11, 4),
                Child = new TextBlock
                {
                    Text = "+ 添入吉日",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10.5,
                    FontWeight = FontWeights.Bold,
                    Foreground = OrchardTheme.Brush(palette.OnBrand)
                }
            };
            var addBtn = OrchardTheme.CreateBareButton(addPill, "保存并置顶此吉日倒数签", onClick: () =>
            {
                if (string.IsNullOrWhiteSpace(_newTitle))
                {
                    _errorBanner = "请输入重要日子名称（例如：论文截稿 / 纪念日）";
                    RebuildUi();
                    return;
                }
                if (TimeZoneHelper.ParseYmd(_newDateYmd.Trim()) == null)
                {
                    _errorBanner = "日期格式需为 YYYY-MM-DD（例如 2027-01-15）";
                    RebuildUi();
                    return;
                }
                _errorBanner = null;
                _store.SaveCountdown(null, _newTitle.Trim(), _newDateYmd.Trim(), _newRecurrence, _newFruit, isPinned: true);
                _newTitle = "";
                RebuildUi();
            });
            Grid.SetColumn(addBtn, 3);
            row2.Children.Add(addBtn);
            formCol.Children.Add(row2);

            if (!string.IsNullOrEmpty(_errorBanner))
            {
                formCol.Children.Add(new TextBlock
                {
                    Text = _errorBanner,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 9.5,
                    Foreground = OrchardTheme.Brush(palette.Brand),
                    Margin = new Thickness(0, 5, 0, 0)
                });
            }

            col.Children.Add(new Border
            {
                CornerRadius = new CornerRadius(OrchardRadius.M),
                Background = OrchardTheme.Brush(palette.Card),
                BorderBrush = OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(9),
                Margin = new Thickness(0, 0, 0, 9),
                Child = formCol
            });

            // 已有倒数日列表
            var listStack = new StackPanel { Orientation = Orientation.Vertical };
            if (_store.Countdowns.Count == 0)
            {
                listStack.Children.Add(new TextBlock
                {
                    Text = "尚无倒数纪念日 · 在上方添入考试截稿、旅行或生日纪念吧",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10.5,
                    Foreground = OrchardTheme.Brush(palette.InkFaint),
                    HorizontalAlignment = HorizontalAlignment.Center,
                    Margin = new Thickness(0, 18, 0, 18)
                });
            }
            else
            {
                foreach (var cd in _store.Countdowns)
                {
                    var captured = cd;
                    int delta = captured.DaysDelta(_store.TodayYmd);
                    var r = new Grid();
                    r.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                    r.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                    r.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                    r.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                    r.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                    var em = FruitVectorRenderer.CreateFruitEmblem(captured.FruitKind, 15, FruitVisualMode.Flat, palette, solo: true, tiny: true);
                    em.Margin = new Thickness(0, 0, 7, 0);
                    Grid.SetColumn(em, 0);
                    r.Children.Add(em);

                    var info = new StackPanel { Orientation = Orientation.Vertical };
                    info.Children.Add(new TextBlock
                    {
                        Text = captured.Title,
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 11,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = OrchardTheme.Brush(palette.Ink),
                        TextTrimming = TextTrimming.CharacterEllipsis
                    });
                    string subInfo = captured.Recurrence == CountdownRecurrence.Yearly
                        ? $"{captured.TargetYmd} · 每年循环（下一次 {captured.ResolvedTargetYmd(_store.TodayYmd)}）"
                        : captured.TargetYmd;
                    info.Children.Add(new TextBlock
                    {
                        Text = subInfo,
                        FontFamily = OrchardTheme.MonoFont,
                        FontSize = 9,
                        Foreground = OrchardTheme.Brush(palette.InkFaint)
                    });
                    Grid.SetColumn(info, 1);
                    r.Children.Add(info);

                    string badgeTxt = delta > 0 ? $"还有 {delta}天" : (delta == 0 ? "就在今天" : $"已 {-delta}天");
                    var badge = new Border
                    {
                        CornerRadius = new CornerRadius(4),
                        Background = OrchardTheme.Brush(delta >= 0 ? palette.BrandSoft : palette.FruitTone(FruitKind.Lemon)),
                        Padding = new Thickness(6, 2, 6, 2),
                        Margin = new Thickness(6, 0, 6, 0),
                        VerticalAlignment = VerticalAlignment.Center,
                        Child = new TextBlock
                        {
                            Text = badgeTxt,
                            FontFamily = OrchardTheme.MonoFont,
                            FontSize = 9.5,
                            FontWeight = FontWeights.Bold,
                            Foreground = OrchardTheme.Brush(delta >= 0 ? palette.Brand : palette.FruitCat(FruitKind.Bread))
                        }
                    };
                    Grid.SetColumn(badge, 2);
                    r.Children.Add(badge);

                    var pinBtn = OrchardTheme.CreateBareButton(
                        OrchardTheme.CreateVectorIcon(
                            captured.IsPinned ? VectorIconKind.PinFilled : VectorIconKind.PinSlashed,
                            10.5,
                            captured.IsPinned ? palette.Brand : palette.InkFaint),
                        captured.IsPinned ? "取消顶栏置顶" : "置顶到桌面贴纸顶栏",
                        onClick: () =>
                        {
                            _store.SaveCountdown(
                                captured.Id,
                                captured.Title,
                                captured.TargetYmd,
                                captured.Recurrence,
                                captured.FruitKind,
                                !captured.IsPinned,
                                captured.Notes);
                            RebuildUi();
                        });
                    pinBtn.Margin = new Thickness(0, 0, 6, 0);
                    Grid.SetColumn(pinBtn, 3);
                    r.Children.Add(pinBtn);

                    var delBtn = OrchardTheme.CreateBareButton(
                        OrchardTheme.CreateVectorIcon(VectorIconKind.CloseX, 9.5, palette.InkFaint, 1.8),
                        "删除此倒数签",
                        onClick: () =>
                        {
                            _store.DeleteCountdown(captured.Id);
                            RebuildUi();
                        });
                    Grid.SetColumn(delBtn, 4);
                    r.Children.Add(delBtn);

                    listStack.Children.Add(new Border
                    {
                        CornerRadius = new CornerRadius(OrchardRadius.S),
                        Background = OrchardTheme.Brush(palette.CardRaised, 0.80),
                        BorderBrush = OrchardTheme.Brush(palette.Line),
                        BorderThickness = new Thickness(0.9),
                        Padding = new Thickness(8, 6, 8, 6),
                        Margin = new Thickness(0, 0, 0, 5),
                        Child = r
                    });
                }
            }

            var scroller = new ScrollViewer
            {
                MaxHeight = 220,
                VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
                HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
                Content = listStack
            };
            OrchardTheme.ApplySleekScrollViewerStyle(scroller, palette);
            col.Children.Add(scroller);

            var outer = OrchardTheme.CreateXuanGlassCard(
                palette,
                _store.CurrentTheme,
                0.97,
                OrchardRadius.L,
                col,
                trackHoverRim: false,
                includeDropShadow: true,
                visualIntensity: WorkspaceCoordinator.AmbientVisualIntensity.Subtle);
            outer.Margin = new Thickness(12);
            Content = outer;
        }
    }

    public sealed class DailySmartPlanWindow : Window
    {
        private readonly WorkspaceCoordinator _store;
        private List<DailyPlanSlot> _slots = new();
        private bool _isPlanning;
        private string? _sourceBadge;
        private string? _noticeText;

        public DailySmartPlanWindow(Window owner, WorkspaceCoordinator store)
        {
            Owner = owner;
            _store = store;

            Title = $"朝理辰光 · {store.SelectedDayYmd} 智能时间盒";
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
            OrchardTheme.AttachSubWindowWorkAreaClamp(this, owner);
            MouseLeftButtonDown += (_, e) =>
            {
                if (e.ButtonState == MouseButtonState.Pressed &&
                    !OrchardTheme.IsInteractiveElement(e.OriginalSource as DependencyObject))
                {
                    try { DragMove(); } catch { }
                }
            };

            Loaded += (_, _) => RunPlanning(preferOffline: false);
            RebuildUi();
        }

        private async void RunPlanning(bool preferOffline)
        {
            if (preferOffline)
            {
                _slots = NaturalLanguageBatchEngine.PackSmartDailySlots(
                    _store.SelectedDayYmd,
                    _store.SelectedDayTasks,
                    _store.SelectedDayIcsEvents,
                    _store.TodayYmd,
                    _store.ActiveTimeZone);
                _sourceBadge = AiAssistantClient.SourceLabel(AiAssistantClient.EngineSource.OfflineRule);
                _noticeText = null;
                RebuildUi();
                return;
            }

            _isPlanning = true;
            RebuildUi();

            var onlineSess = _store.StorageMode == StorageMode.Online ? _store.AuthSession : null;
            var res = await _store.AiClient.PlanDailyScheduleAsync(
                _store.SelectedDayYmd,
                _store.SelectedDayTasks,
                _store.SelectedDayIcsEvents,
                _store.TodayYmd,
                onlineSess,
                _store.AiConfig,
                _store.LoadSavedAiApiKey(),
                _store.ActiveTimeZone);

            _slots = res.Slots;
            _sourceBadge = AiAssistantClient.SourceLabel(res.Source);
            _noticeText = res.FallbackNotice;
            _isPlanning = false;
            RebuildUi();
        }

        private static void NudgeSlot(DailyPlanSlot slot, int deltaMinutes)
        {
            var sParts = slot.StartHm.Split(':');
            var eParts = slot.EndHm.Split(':');
            if (sParts.Length < 2 || eParts.Length < 2 ||
                !int.TryParse(sParts[0], out int sh) || !int.TryParse(sParts[1], out int sm) ||
                !int.TryParse(eParts[0], out int eh) || !int.TryParse(eParts[1], out int em))
                return;

            int sMin = sh * 60 + sm;
            int eMin = eh * 60 + em;
            int dur = Math.Max(15, eMin - sMin);
            int nextStart = Math.Clamp(sMin + deltaMinutes, 6 * 60, 23 * 60 - dur);
            int nextEnd = nextStart + dur;
            slot.StartHm = $"{nextStart / 60:D2}:{nextStart % 60:D2}";
            slot.EndHm = $"{nextEnd / 60:D2}:{nextEnd % 60:D2}";
        }

        private void RebuildUi()
        {
            var palette = OrchardPalette.Resolve(_store.CurrentTheme);
            int selectedCount = _slots.Count(s => s.Selected);
            int timedIcsCount = _store.SelectedDayIcsEvents.Count(e => !e.AllDay);

            var col = new StackPanel { Orientation = Orientation.Vertical, Margin = new Thickness(14) };

            var head = new Grid { Margin = new Thickness(0, 0, 0, 6) };
            head.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            head.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var titleRow = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            titleRow.Children.Add(OrchardTheme.CreateVectorIcon(VectorIconKind.Sundial, 13, palette.Brand));
            titleRow.Children.Add(new TextBlock
            {
                Text = $"朝理辰光 · {_store.SelectedDayYmd} 智能时间盒",
                FontFamily = OrchardTheme.SerifFont,
                FontSize = 13.5,
                FontWeight = FontWeights.Bold,
                Foreground = OrchardTheme.Brush(palette.Ink),
                Margin = new Thickness(6, 0, 6, 0)
            });
            if (!string.IsNullOrEmpty(_sourceBadge))
            {
                titleRow.Children.Add(new Border
                {
                    CornerRadius = new CornerRadius(8),
                    Background = OrchardTheme.Brush(palette.BrandSoft),
                    Padding = new Thickness(6, 1.5, 6, 1.5),
                    Child = new TextBlock
                    {
                        Text = _sourceBadge,
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 9.5,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = OrchardTheme.Brush(palette.Brand)
                    }
                });
            }
            Grid.SetColumn(titleRow, 0);
            head.Children.Add(titleRow);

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

            var subGrid = new Grid { Margin = new Thickness(0, 0, 0, 8) };
            subGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            subGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            subGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            subGrid.Children.Add(new TextBlock
            {
                Text = timedIcsCount > 0
                    ? $"已避开 {timedIcsCount} 场外部日历日程，按重要紧急度排入空闲时段"
                    : "按重要紧急度与预计耗时自动排入 09:00–21:30 空闲时段",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 9.5,
                Foreground = OrchardTheme.Brush(palette.InkFaint),
                TextWrapping = TextWrapping.Wrap,
                VerticalAlignment = VerticalAlignment.Center
            });

            var offBtn = OrchardTheme.CreateBareButton(
                new Border
                {
                    CornerRadius = new CornerRadius(10),
                    Background = OrchardTheme.Brush(palette.Card),
                    BorderBrush = OrchardTheme.Brush(palette.Line),
                    BorderThickness = new Thickness(1),
                    Padding = new Thickness(8, 3, 8, 3),
                    Margin = new Thickness(6, 0, 5, 0),
                    Child = new TextBlock
                    {
                        Text = "离线秒排",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 9.5,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = OrchardTheme.Brush(palette.InkSoft)
                    }
                },
                onClick: () => { if (!_isPlanning) RunPlanning(preferOffline: true); });
            Grid.SetColumn(offBtn, 1);
            subGrid.Children.Add(offBtn);

            var aiBtn = OrchardTheme.CreateBareButton(
                new Border
                {
                    CornerRadius = new CornerRadius(10),
                    Background = OrchardTheme.Brush(palette.BrandSoft),
                    Padding = new Thickness(8, 3, 8, 3),
                    Child = new TextBlock
                    {
                        Text = _isPlanning ? "推演中…" : "✦ 智能推演",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 9.5,
                        FontWeight = FontWeights.Bold,
                        Foreground = OrchardTheme.Brush(palette.Brand)
                    }
                },
                onClick: () => { if (!_isPlanning) RunPlanning(preferOffline: false); });
            Grid.SetColumn(aiBtn, 2);
            subGrid.Children.Add(aiBtn);
            col.Children.Add(subGrid);

            if (!string.IsNullOrEmpty(_noticeText))
            {
                col.Children.Add(new TextBlock
                {
                    Text = _noticeText,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 9.5,
                    Foreground = OrchardTheme.Brush(palette.FruitCat(FruitKind.Lemon)),
                    Margin = new Thickness(0, 0, 0, 6)
                });
            }

            var listCol = new StackPanel { Orientation = Orientation.Vertical };
            if (_slots.Count == 0 && !_isPlanning)
            {
                listCol.Children.Add(new TextBlock
                {
                    Text = "当前日期暂无可排程的未完成非循环待办",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10.5,
                    Foreground = OrchardTheme.Brush(palette.InkFaint),
                    HorizontalAlignment = HorizontalAlignment.Center,
                    Margin = new Thickness(0, 28, 0, 28)
                });
            }
            else
            {
                foreach (var slot in _slots)
                {
                    var captured = slot;
                    var r = new Grid();
                    r.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                    r.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                    r.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

                    var cb = OrchardTheme.CreateBareButton(
                        SmartFolioModulesBuilder.BuildVermilionOutlineCheckbox(captured.Selected, palette),
                        onClick: () =>
                        {
                            captured.Selected = !captured.Selected;
                            RebuildUi();
                        });
                    cb.Margin = new Thickness(0, 0, 7, 0);
                    Grid.SetColumn(cb, 0);
                    r.Children.Add(cb);

                    var timeRow = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
                    timeRow.Children.Add(OrchardTheme.CreateBareButton(
                        new TextBlock { Text = "−", FontSize = 10, FontWeight = FontWeights.Bold, Foreground = OrchardTheme.Brush(palette.InkSoft), Margin = new Thickness(2, 0, 4, 0) },
                        "提前 15 分钟",
                        onClick: () => { NudgeSlot(captured, -15); RebuildUi(); }));
                    timeRow.Children.Add(new TextBlock
                    {
                        Text = $"{captured.StartHm}–{captured.EndHm}",
                        FontFamily = OrchardTheme.MonoFont,
                        FontSize = 10,
                        FontWeight = FontWeights.Bold,
                        Foreground = OrchardTheme.Brush(captured.Selected ? palette.Brand : palette.InkFaint)
                    });
                    timeRow.Children.Add(OrchardTheme.CreateBareButton(
                        new TextBlock { Text = "+", FontSize = 10, FontWeight = FontWeights.Bold, Foreground = OrchardTheme.Brush(palette.InkSoft), Margin = new Thickness(4, 0, 2, 0) },
                        "推后 15 分钟",
                        onClick: () => { NudgeSlot(captured, 15); RebuildUi(); }));

                    var timeBox = new Border
                    {
                        CornerRadius = new CornerRadius(5),
                        Background = OrchardTheme.Brush(palette.BrandSoft, captured.Selected ? 0.85 : 0.35),
                        Padding = new Thickness(5, 2, 5, 2),
                        Margin = new Thickness(0, 0, 7, 0),
                        Child = timeRow
                    };
                    Grid.SetColumn(timeBox, 1);
                    r.Children.Add(timeBox);

                    var tCol = new StackPanel { Orientation = Orientation.Vertical };
                    tCol.Children.Add(new TextBlock
                    {
                        Text = captured.Title,
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 11,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = OrchardTheme.Brush(captured.Selected ? palette.Ink : palette.InkFaint),
                        TextTrimming = TextTrimming.CharacterEllipsis
                    });
                    if (!string.IsNullOrEmpty(captured.Reason))
                    {
                        tCol.Children.Add(new TextBlock
                        {
                            Text = captured.Reason,
                            FontFamily = OrchardTheme.PrimaryFont,
                            FontSize = 9,
                            Foreground = OrchardTheme.Brush(palette.InkFaint),
                            TextTrimming = TextTrimming.CharacterEllipsis
                        });
                    }
                    Grid.SetColumn(tCol, 2);
                    r.Children.Add(tCol);

                    listCol.Children.Add(new Border
                    {
                        CornerRadius = new CornerRadius(OrchardRadius.S),
                        Background = OrchardTheme.Brush(palette.CardRaised, 0.78),
                        BorderBrush = OrchardTheme.Brush(palette.Line),
                        BorderThickness = new Thickness(0.9),
                        Padding = new Thickness(8, 5.5, 8, 5.5),
                        Margin = new Thickness(0, 0, 0, 5),
                        Child = r
                    });
                }
            }

            var sv = new ScrollViewer
            {
                MaxHeight = 236,
                VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
                HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
                Content = listCol
            };
            OrchardTheme.ApplySleekScrollViewerStyle(sv, palette);

            col.Children.Add(new Border
            {
                CornerRadius = new CornerRadius(OrchardRadius.M),
                Background = OrchardTheme.Brush(palette.Card),
                BorderBrush = OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(8),
                Margin = new Thickness(0, 0, 0, 9),
                Child = sv
            });

            var foot = new Grid();
            foot.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            foot.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            foot.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            foot.Children.Add(new TextBlock
            {
                Text = "采纳后自动切至十二时辰光轴，可一键整批摘回",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 9.5,
                Foreground = OrchardTheme.Brush(palette.InkFaint),
                VerticalAlignment = VerticalAlignment.Center
            });

            var cancelBtn = OrchardTheme.CreateBareButton(
                new TextBlock
                {
                    Text = "取消",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10.5,
                    Foreground = OrchardTheme.Brush(palette.InkSoft),
                    Margin = new Thickness(8, 0, 10, 0),
                    VerticalAlignment = VerticalAlignment.Center
                },
                onClick: Close);
            Grid.SetColumn(cancelBtn, 1);
            foot.Children.Add(cancelBtn);

            var applyPill = new Border
            {
                CornerRadius = new CornerRadius(13),
                Background = OrchardTheme.Brush(selectedCount > 0 ? palette.Brand : palette.InkFaint),
                Padding = new Thickness(13, 5.5, 13, 5.5),
                Child = new TextBlock
                {
                    Text = $"一键采纳排布（{selectedCount} 项）",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 11,
                    FontWeight = FontWeights.Bold,
                    Foreground = OrchardTheme.Brush(palette.OnBrand)
                }
            };
            var applyBtn = OrchardTheme.CreateBareButton(applyPill, "写入勾选时段", onClick: () =>
            {
                if (selectedCount <= 0) return;
                _store.ApplyDailyPlanSlots(_slots, _store.SelectedDayYmd);
                _store.TriggerInkBloom(0.5, 0.36, "#C23A2E");
                Close();
            });
            Grid.SetColumn(applyBtn, 2);
            foot.Children.Add(applyBtn);
            col.Children.Add(foot);

            var outer = OrchardTheme.CreateXuanGlassCard(
                palette,
                _store.CurrentTheme,
                0.97,
                OrchardRadius.L,
                col,
                trackHoverRim: false,
                includeDropShadow: true,
                visualIntensity: WorkspaceCoordinator.AmbientVisualIntensity.Subtle);
            outer.Margin = new Thickness(12);
            Content = outer;
        }
    }

    public sealed class EveningReviewWindow : Window
    {
        private readonly WorkspaceCoordinator _store;
        private readonly Action _onOpenPoster;
        private string _reflectionText;
        private bool _deferRemaining = true;

        public EveningReviewWindow(Window owner, WorkspaceCoordinator store, Action onOpenPoster)
        {
            Owner = owner;
            _store = store;
            _onOpenPoster = onOpenPoster;
            _reflectionText = store.SelectedDayReview?.ReflectionText ?? "";

            Title = $"夕拾复盘笺 · {store.SelectedDayYmd}";
            Width = 404;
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

            RebuildUi();
        }

        private void RebuildUi()
        {
            var palette = OrchardPalette.Resolve(_store.CurrentTheme);
            var alm = SolarAlmanac.Compute(_store.SelectedDayYmd);
            var doneTasks = _store.SelectedDayTasks.Where(t => t.Status == TaskStatus.Done).ToList();
            var deferrable = _store.SelectedDayTasks
                .Where(t => t.Status == TaskStatus.Pending && t.ParentId == null && !t.IsSyntheticCompletionRow && t.Recur == null)
                .ToList();
            int recurringPending = _store.SelectedDayTasks
                .Count(t => t.Status == TaskStatus.Pending && t.ParentId == null && t.Recur != null);
            int focusMins = _store.SelectedDayReview?.FocusMinutes
                ?? (_store.IsFocusLocked ? Math.Max(0, _store.FocusDurationMinutes - _store.FocusRemainingSeconds / 60) : 0);

            var col = new StackPanel { Orientation = Orientation.Vertical, Margin = new Thickness(14) };

            var head = new Grid { Margin = new Thickness(0, 0, 0, 9) };
            head.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            head.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var titleStack = new StackPanel { Orientation = Orientation.Vertical };
            var tRow = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            tRow.Children.Add(OrchardTheme.CreateVectorIcon(VectorIconKind.MoonStars, 13, palette.Brand));
            tRow.Children.Add(new TextBlock
            {
                Text = $"夕拾复盘笺 · {_store.SelectedDayYmd}",
                FontFamily = OrchardTheme.SerifFont,
                FontSize = 13.5,
                FontWeight = FontWeights.Bold,
                Foreground = OrchardTheme.Brush(palette.Ink),
                Margin = new Thickness(6, 0, 0, 0)
            });
            titleStack.Children.Add(tRow);
            titleStack.Children.Add(new TextBlock
            {
                Text = alm != null
                    ? $"{alm.LunarText} · {alm.CurrentTerm}{alm.PentadOrder} · 日课归卷与明日顺延"
                    : "日课归卷与明日顺延",
                FontFamily = OrchardTheme.SerifFont,
                FontSize = 10,
                Foreground = OrchardTheme.Brush(palette.InkFaint),
                Margin = new Thickness(0, 2, 0, 0)
            });
            Grid.SetColumn(titleStack, 0);
            head.Children.Add(titleStack);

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

            // 单行句读式指标带（严守 AGENTS.md：不切四格后台仪表盘模板）
            var kpiCol = new StackPanel { Orientation = Orientation.Vertical };
            kpiCol.Children.Add(new TextBlock
            {
                Text = $"{doneTasks.Count} 项已完成  ·  {deferrable.Count} 项未完待办  ·  焚香专注 {focusMins} 分钟",
                FontFamily = OrchardTheme.SerifFont,
                FontSize = 11.5,
                FontWeight = FontWeights.SemiBold,
                Foreground = OrchardTheme.Brush(palette.Ink),
                Margin = new Thickness(0, 0, 0, 7)
            });

            var fruitsRow = new StackPanel { Orientation = Orientation.Horizontal };
            foreach (var fk in FruitKindExtensions.All)
            {
                int cnt = doneTasks.Count(t => t.FruitKind == fk);
                var fItem = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 0, 12, 0) };
                var em = FruitVectorRenderer.CreateFruitEmblem(fk, 13.5, FruitVisualMode.Flat, palette, solo: true, tiny: true);
                em.Margin = new Thickness(0, 0, 4, 0);
                fItem.Children.Add(em);
                fItem.Children.Add(new TextBlock
                {
                    Text = $"{fk.Label()} {cnt}",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10,
                    FontWeight = FontWeights.Medium,
                    Foreground = OrchardTheme.Brush(cnt > 0 ? palette.Ink : palette.InkFaint)
                });
                fruitsRow.Children.Add(fItem);
            }
            kpiCol.Children.Add(fruitsRow);

            col.Children.Add(new Border
            {
                CornerRadius = new CornerRadius(OrchardRadius.M),
                Background = OrchardTheme.Brush(palette.Card),
                BorderBrush = OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(10, 9, 10, 9),
                Margin = new Thickness(0, 0, 0, 9),
                Child = kpiCol
            });

            // 未完非循环待办一键顺延明日开关（循环任务跳过保护锚点）
            if (deferrable.Count > 0)
            {
                var dGrid = new Grid();
                dGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                dGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

                var cb = SmartFolioModulesBuilder.BuildVermilionOutlineCheckbox(_deferRemaining, palette);
                cb.Margin = new Thickness(0, 2, 8, 0);
                cb.VerticalAlignment = VerticalAlignment.Top;
                Grid.SetColumn(cb, 0);
                dGrid.Children.Add(cb);

                var dInfo = new StackPanel { Orientation = Orientation.Vertical };
                dInfo.Children.Add(new TextBlock
                {
                    Text = $"将本页未完的 {deferrable.Count} 项非循环待办一键顺延至明日（保留原时刻）",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10.5,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(palette.Ink),
                    TextWrapping = TextWrapping.Wrap
                });
                if (recurringPending > 0)
                {
                    dInfo.Children.Add(new TextBlock
                    {
                        Text = $"另有 {recurringPending} 项循环网球签将自动保留原周期锚点，不作挪动",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 9.5,
                        Foreground = OrchardTheme.Brush(palette.InkFaint),
                        Margin = new Thickness(0, 2, 0, 0)
                    });
                }
                Grid.SetColumn(dInfo, 1);
                dGrid.Children.Add(dInfo);

                var deferCard = new Border
                {
                    CornerRadius = new CornerRadius(OrchardRadius.S),
                    Background = OrchardTheme.Brush(palette.Card),
                    BorderBrush = OrchardTheme.Brush(_deferRemaining ? palette.Brand : palette.Line, _deferRemaining ? 0.45 : 1.0),
                    BorderThickness = new Thickness(1),
                    Padding = new Thickness(9, 8, 9, 8),
                    Margin = new Thickness(0, 0, 0, 9),
                    Child = dGrid
                };
                col.Children.Add(OrchardTheme.CreateBareButton(deferCard, onClick: () =>
                {
                    _deferRemaining = !_deferRemaining;
                    RebuildUi();
                }));
            }

            // 今日三言手札（联动 2x 日课海报题跋）
            var noteHead = new Grid { Margin = new Thickness(0, 0, 0, 5) };
            noteHead.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            noteHead.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            noteHead.Children.Add(new TextBlock
            {
                Text = "今日三言手札（将同步钤印于 2x 宣纸日课海报题跋）",
                FontFamily = OrchardTheme.SerifFont,
                FontSize = 10.5,
                FontWeight = FontWeights.SemiBold,
                Foreground = OrchardTheme.Brush(palette.InkSoft)
            });

            var seedBtn = OrchardTheme.CreateBareButton(
                new TextBlock
                {
                    Text = "填入题记引子",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 9.5,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(palette.Brand)
                },
                onClick: () =>
                {
                    if (string.IsNullOrWhiteSpace(_reflectionText))
                    {
                        _reflectionText = "今日所得：\n明日首务：";
                        RebuildUi();
                    }
                });
            Grid.SetColumn(seedBtn, 1);
            noteHead.Children.Add(seedBtn);
            col.Children.Add(noteHead);

            var noteBox = new TextBox
            {
                Text = _reflectionText,
                FontFamily = OrchardTheme.SerifFont,
                FontSize = 11.5,
                Foreground = OrchardTheme.Brush(palette.Ink),
                CaretBrush = OrchardTheme.Brush(palette.Brand),
                Background = OrchardTheme.Brush(palette.CardRaised),
                BorderBrush = OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(8, 6, 8, 6),
                AcceptsReturn = true,
                TextWrapping = TextWrapping.Wrap,
                Height = 82,
                VerticalScrollBarVisibility = ScrollBarVisibility.Auto
            };
            noteBox.TextChanged += (_, _) => _reflectionText = noteBox.Text;
            col.Children.Add(new Border
            {
                CornerRadius = new CornerRadius(OrchardRadius.S),
                Margin = new Thickness(0, 0, 0, 10),
                Child = noteBox
            });

            // 底栏操作
            var foot = new Grid();
            foot.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            foot.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            foot.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var posterPill = new Border
            {
                CornerRadius = new CornerRadius(13),
                Background = OrchardTheme.Brush(palette.Card),
                BorderBrush = OrchardTheme.Brush(palette.LineStrong),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(11, 5.5, 11, 5.5),
                Child = new TextBlock
                {
                    Text = "保存并预览 2x 海报",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10.5,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(palette.Ink)
                }
            };
            var posterBtn = OrchardTheme.CreateBareButton(posterPill, onClick: () =>
            {
                _store.SaveEveningReview(_store.SelectedDayYmd, _reflectionText, deferRemainingToTomorrow: false);
                Close();
                _onOpenPoster();
            });
            Grid.SetColumn(posterBtn, 0);
            foot.Children.Add(posterBtn);

            bool willDefer = _deferRemaining && deferrable.Count > 0;
            var savePill = new Border
            {
                CornerRadius = new CornerRadius(13),
                Background = OrchardTheme.Brush(palette.Brand),
                Padding = new Thickness(14, 5.5, 14, 5.5),
                Child = new TextBlock
                {
                    Text = willDefer ? $"封存复盘并顺延 {deferrable.Count} 项" : "封存今日复盘",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 11,
                    FontWeight = FontWeights.Bold,
                    Foreground = OrchardTheme.Brush(palette.OnBrand)
                }
            };
            var saveBtn = OrchardTheme.CreateBareButton(savePill, onClick: () =>
            {
                _store.SaveEveningReview(_store.SelectedDayYmd, _reflectionText, willDefer);
                _store.TriggerInkBloom(0.5, 0.5, "#C23A2E");
                Close();
            });
            Grid.SetColumn(saveBtn, 2);
            foot.Children.Add(saveBtn);
            col.Children.Add(foot);

            var outer = OrchardTheme.CreateXuanGlassCard(
                palette,
                _store.CurrentTheme,
                0.97,
                OrchardRadius.L,
                col,
                trackHoverRim: false,
                includeDropShadow: true,
                visualIntensity: WorkspaceCoordinator.AmbientVisualIntensity.Subtle);
            outer.Margin = new Thickness(12);
            Content = outer;
        }
    }
}
