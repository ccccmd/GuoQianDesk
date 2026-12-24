using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Effects;
using System.Windows.Shapes;
using System.Windows.Threading;
using GuoQianDesk.Core.Models;
using GuoQianDesk.Core.Store;
using GuoQianDesk.Core.Time;

namespace GuoQianDesk.Windows.Views
{
    /// <summary>
    /// 七大拟物触感交互组件集（1:1 复刻 macOS `TactileComponents/*`，同时支持跟手拖拽、单击快捷触发、无障碍名称与无头截图首帧精确排版）。
    /// </summary>
    public static class TactileControlsBuilder
    {
        public static string ThemeTitle(this WorkspaceCoordinator.ThemeStyle style) => style switch
        {
            WorkspaceCoordinator.ThemeStyle.SolarPaper => "温润瓷白",
            WorkspaceCoordinator.ThemeStyle.MorningGlass => "雾透冰青",
            WorkspaceCoordinator.ThemeStyle.BambooGrove => "茗烟苔青",
            WorkspaceCoordinator.ThemeStyle.FestiveGilded => "暖砂琥珀",
            WorkspaceCoordinator.ThemeStyle.EmberNight => "灯下曜石",
            WorkspaceCoordinator.ThemeStyle.IndigoStarlight => "星夜黛蓝",
            _ => "温润瓷白"
        };

        // =====================================================================
        // 00. 现代极简顶栏中央「灵动岛」流光胶囊 & 黑曜石四段进度下拉悬浮卡
        // =====================================================================
        public static FrameworkElement CreateDynamicIslandStatusPill(
            IReadOnlyList<TaskItem> todayTasks,
            int overdueCount,
            bool isFocusLocked,
            int remainingSeconds,
            int activeFocusMinutes,
            string? boundTaskTitle,
            bool isPopoverOpen,
            OrchardPalette palette,
            Action onTogglePopover)
        {
            return new DynamicIslandPillControl(
                todayTasks,
                overdueCount,
                isFocusLocked,
                remainingSeconds,
                activeFocusMinutes,
                boundTaskTitle,
                isPopoverOpen,
                palette,
                onTogglePopover);
        }

        private sealed class DynamicIslandPillControl : Grid, IFocusTickUpdatable
        {
            private readonly bool _isFocusLocked;
            private readonly TextBlock _centerTb;
            private readonly TextBlock _metricTb;
            private readonly Border _glowLayer;
            private readonly GradientStop _stopMid;
            private readonly GradientStop _stopEdge;
            private readonly GradientStop _stopFade;

            public DynamicIslandPillControl(
                IReadOnlyList<TaskItem> todayTasks,
                int overdueCount,
                bool isFocusLocked,
                int remainingSeconds,
                int activeFocusMinutes,
                string? boundTaskTitle,
                bool isPopoverOpen,
                OrchardPalette palette,
                Action onTogglePopover)
            {
                _isFocusLocked = isFocusLocked;
                Height = 27;
                MinWidth = 148;
                MaxWidth = 178;
                Cursor = Cursors.Hand;
                Tag = "GQ_Interactive";

                int total = todayTasks.Count;
                int done = todayTasks.Count(t => t.Status == GuoQianDesk.Core.Models.TaskStatus.Done);
                bool allCleared = total > 0 && done == total;

                double ratio;
                if (isFocusLocked)
                {
                    double totalSecs = Math.Max(60.0, activeFocusMinutes * 60.0);
                    ratio = Math.Clamp((totalSecs - Math.Max(0, remainingSeconds)) / totalSecs, 0.06, 1.0);
                }
                else
                {
                    ratio = total > 0 ? Math.Clamp((double)done / total, 0.0, 1.0) : 0.0;
                }

                string centerLabel = isFocusLocked
                    ? (!string.IsNullOrWhiteSpace(boundTaskTitle) ? boundTaskTitle! : "专注中")
                    : (total == 0
                        ? (overdueCount > 0 ? $"逾期 {overdueCount}" : "今日空闲")
                        : (allCleared ? "全部完成" : $"今日 {done}/{total}"));

                string metricText = isFocusLocked
                    ? $"{Math.Max(0, remainingSeconds) / 60:D2}:{Math.Max(0, remainingSeconds) % 60:D2}"
                    : (total == 0 ? "专注" : $"{(int)Math.Round(ratio * 100.0)}%");

                Color accentInk = palette.IsDark ? palette.IslandGlowEnd : palette.IslandGlowStart;
                var pillShell = new Border
                {
                    CornerRadius = new CornerRadius(13.5),
                    Background = OrchardTheme.Brush(palette.IslandBg),
                    BorderBrush = (isPopoverOpen || isFocusLocked)
                        ? OrchardTheme.Brush(accentInk, palette.IsDark ? 0.62 : 0.48)
                        : OrchardTheme.Brush(palette.IslandRim),
                    BorderThickness = new Thickness(1),
                    ClipToBounds = true
                };
                pillShell.MouseEnter += (_, _) =>
                {
                    pillShell.BorderBrush = OrchardTheme.Brush(
                        isPopoverOpen || isFocusLocked ? accentInk : palette.LineStrong,
                        isPopoverOpen || isFocusLocked ? 0.80 : 1.0);
                };
                pillShell.MouseLeave += (_, _) =>
                {
                    pillShell.BorderBrush = (isPopoverOpen || isFocusLocked)
                        ? OrchardTheme.Brush(accentInk, palette.IsDark ? 0.62 : 0.48)
                        : OrchardTheme.Brush(palette.IslandRim);
                };

                var layers = new Grid();

                // 仅在专注计时或 100% 完成时铺极淡柔光（平时保持纯净无浑浊半截绿底斑）
                double clampedR = Math.Clamp(ratio, 0.04, 1.0);
                bool fullGlow = ratio >= 0.995;
                double baseAlpha = isFocusLocked ? (palette.IsDark ? 0.22 : 0.13) : (fullGlow ? (palette.IsDark ? 0.20 : 0.12) : 0.0);

                _stopMid = new GradientStop(
                    OrchardTheme.WithAlpha(palette.IslandGlowEnd, baseAlpha),
                    fullGlow ? 0.55 : Math.Max(0.01, clampedR * 0.80));
                _stopEdge = new GradientStop(
                    OrchardTheme.WithAlpha(palette.IslandGlowEnd, fullGlow ? baseAlpha : baseAlpha * 0.45),
                    fullGlow ? 0.98 : clampedR);
                _stopFade = new GradientStop(
                    OrchardTheme.WithAlpha(palette.IslandGlowEnd, fullGlow ? baseAlpha : 0.0),
                    fullGlow ? 1.0 : Math.Min(1.0, clampedR + 0.18));

                var glowStops = new GradientStopCollection
                {
                    new GradientStop(OrchardTheme.WithAlpha(palette.IslandGlowStart, baseAlpha), 0.0),
                    _stopMid,
                    _stopEdge,
                    _stopFade
                };
                _glowLayer = new Border
                {
                    CornerRadius = new CornerRadius(13.5),
                    Opacity = (isFocusLocked || fullGlow) ? 1.0 : 0.0,
                    Background = new LinearGradientBrush(glowStops, new Point(0, 0.5), new Point(1, 0.5))
                };
                layers.Children.Add(_glowLayer);

                var row = new Grid { Margin = new Thickness(8.5, 0, 9.5, 0) };
                row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                FrameworkElement leadBadge;
                if (allCleared && !isFocusLocked)
                {
                    leadBadge = new Border
                    {
                        Width = 14,
                        Height = 14,
                        CornerRadius = new CornerRadius(7),
                        Background = OrchardTheme.Brush(palette.StatusJade),
                        Margin = new Thickness(0, 0, 6, 0),
                        Child = OrchardTheme.CreateVectorIcon(VectorIconKind.Checkmark, 8.5, palette.OnStatusJade, 2.0)
                    };
                }
                else
                {
                    // 双轨微缩进度环（精密光学指示，彻底取代浑浊半截绿底块）
                    var ringGrid = new Grid
                    {
                        Width = 13,
                        Height = 13,
                        VerticalAlignment = VerticalAlignment.Center,
                        Margin = new Thickness(0, 0, 6, 0)
                    };
                    ringGrid.Children.Add(new Ellipse
                    {
                        Width = 13,
                        Height = 13,
                        Stroke = OrchardTheme.Brush(palette.IslandTrack),
                        StrokeThickness = 1.8
                    });
                    Color ringCol = (!isFocusLocked && overdueCount > 0 && total == 0)
                        ? palette.FruitFill(FruitKind.Lemon)
                        : accentInk;
                    double circ = Math.PI * 11.2 / 1.8;
                    double arcDash = Math.Max(0.18, circ * (isFocusLocked ? ratio : Math.Max(ratio, total == 0 && overdueCount > 0 ? 0.35 : 0.08)));
                    ringGrid.Children.Add(new Ellipse
                    {
                        Width = 13,
                        Height = 13,
                        Stroke = OrchardTheme.Brush(ringCol),
                        StrokeThickness = 1.8,
                        StrokeStartLineCap = PenLineCap.Round,
                        StrokeEndLineCap = PenLineCap.Round,
                        StrokeDashArray = new DoubleCollection { arcDash, circ + 4.0 },
                        RenderTransformOrigin = new Point(0.5, 0.5),
                        RenderTransform = new RotateTransform(-90)
                    });
                    leadBadge = ringGrid;
                }
                Grid.SetColumn(leadBadge, 0);
                row.Children.Add(leadBadge);

                _centerTb = new TextBlock
                {
                    Text = centerLabel,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 11,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(palette.IslandInk),
                    TextTrimming = TextTrimming.CharacterEllipsis,
                    VerticalAlignment = VerticalAlignment.Center,
                    MaxWidth = 102
                };
                Grid.SetColumn(_centerTb, 1);
                row.Children.Add(_centerTb);

                _metricTb = new TextBlock
                {
                    Text = metricText,
                    FontFamily = OrchardTheme.MonoFont,
                    FontSize = 10.5,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(
                        allCleared && !isFocusLocked
                            ? palette.StatusJade
                            : (isFocusLocked ? accentInk : palette.IslandMuted)),
                    VerticalAlignment = VerticalAlignment.Center,
                    Margin = new Thickness(6, 0, 0, 0)
                };
                Grid.SetColumn(_metricTb, 2);
                row.Children.Add(_metricTb);

                layers.Children.Add(row);
                pillShell.Child = layers;

                var btn = OrchardTheme.CreateBareButton(
                    pillShell,
                    "点击展开今日四段分类进度与番茄专注控制卡",
                    onClick: onTogglePopover);
                Children.Add(btn);
            }

            public void UpdateFocusTick(int remainingSeconds, int durationMinutes, string? boundTaskTitle)
            {
                if (!_isFocusLocked) return;
                double totalSecs = Math.Max(60.0, durationMinutes * 60.0);
                double ratio = Math.Clamp((totalSecs - Math.Max(0, remainingSeconds)) / totalSecs, 0.06, 1.0);
                _centerTb.Text = !string.IsNullOrWhiteSpace(boundTaskTitle) ? boundTaskTitle! : "专注中";
                _metricTb.Text = $"{Math.Max(0, remainingSeconds) / 60:D2}:{Math.Max(0, remainingSeconds) % 60:D2}";
                _glowLayer.Opacity = 1.0;
                double clampedR = Math.Clamp(ratio, 0.04, 0.98);
                _stopMid.Offset = Math.Max(0.01, clampedR * 0.82);
                _stopEdge.Offset = clampedR;
                _stopFade.Offset = Math.Min(1.0, clampedR + 0.18);
            }
        }

        public static FrameworkElement CreateDynamicIslandPopoverCard(
            IReadOnlyList<TaskItem> todayTasks,
            int overdueCount,
            bool isFocusLocked,
            int remainingSeconds,
            int focusDurationMinutes,
            int activeFocusMinutes,
            string? boundTaskTitle,
            int? boundTaskId,
            TimeZoneInfo timeZone,
            OrchardPalette palette,
            Action<FruitKind> onSelectCategory,
            Action<TaskItem?> onStartFocus,
            Action onStopFocus,
            Action<int> onChangeFocusMinutes,
            Action<TaskItem> onCompleteBoundTask,
            Action onShrinkToMiniPill,
            Action onOpenDailySummary,
            Action onClose)
        {
            return new DynamicIslandPopoverControl(
                todayTasks,
                overdueCount,
                isFocusLocked,
                remainingSeconds,
                focusDurationMinutes,
                activeFocusMinutes,
                boundTaskTitle,
                boundTaskId,
                timeZone,
                palette,
                onSelectCategory,
                onStartFocus,
                onStopFocus,
                onChangeFocusMinutes,
                onCompleteBoundTask,
                onShrinkToMiniPill,
                onOpenDailySummary,
                onClose);
        }

        private sealed class DynamicIslandPopoverControl : Border, IFocusTickUpdatable
        {
            private readonly bool _isFocusLocked;
            private readonly TextBlock? _clockTb;
            private readonly TextBlock? _minsLeftTb;
            private readonly TextBlock? _pctTb;
            private readonly ColumnDefinition? _focusFillCol;
            private readonly ColumnDefinition? _focusRestCol;

            public DynamicIslandPopoverControl(
                IReadOnlyList<TaskItem> todayTasks,
                int overdueCount,
                bool isFocusLocked,
                int remainingSeconds,
                int focusDurationMinutes,
                int activeFocusMinutes,
                string? boundTaskTitle,
                int? boundTaskId,
                TimeZoneInfo timeZone,
                OrchardPalette palette,
                Action<FruitKind> onSelectCategory,
                Action<TaskItem?> onStartFocus,
                Action onStopFocus,
                Action<int> onChangeFocusMinutes,
                Action<TaskItem> onCompleteBoundTask,
                Action onShrinkToMiniPill,
                Action onOpenDailySummary,
                Action onClose)
            {
                _isFocusLocked = isFocusLocked;
                Width = 324;
                HorizontalAlignment = HorizontalAlignment.Center;
                VerticalAlignment = VerticalAlignment.Top;
                CornerRadius = new CornerRadius(16);
                Background = OrchardTheme.Brush(palette.IslandCardBg);
                BorderBrush = OrchardTheme.Brush(palette.IslandRim);
                BorderThickness = new Thickness(1);
                Padding = new Thickness(12);
                Tag = "GQ_Interactive";
                Color accentInk = palette.IsDark ? palette.IslandGlowEnd : palette.IslandGlowStart;
                Effect = new DropShadowEffect
                {
                    Color = Colors.Black,
                    Opacity = palette.IsDark ? 0.50 : 0.16,
                    BlurRadius = 20,
                    ShadowDepth = 6
                };

                int total = todayTasks.Count;
                int done = todayTasks.Count(t => t.Status == GuoQianDesk.Core.Models.TaskStatus.Done);
                var nextPending = todayTasks.FirstOrDefault(t => t.Status == GuoQianDesk.Core.Models.TaskStatus.Pending);
                var activeBound = boundTaskId.HasValue
                    ? todayTasks.FirstOrDefault(t => t.RealTaskId == boundTaskId.Value && t.Status == GuoQianDesk.Core.Models.TaskStatus.Pending)
                    : null;

                var col = new StackPanel { Orientation = Orientation.Vertical };

                // 1. 顶部标题与小窗按钮
                var topRow = new Grid { Margin = new Thickness(0, 0, 0, 10) };
                topRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                topRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                topRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                topRow.Children.Add(new Ellipse
                {
                    Width = 7,
                    Height = 7,
                    Fill = OrchardTheme.Brush(isFocusLocked || (total > 0 && done == total) ? palette.StatusJade : palette.Brand),
                    VerticalAlignment = VerticalAlignment.Center,
                    Margin = new Thickness(0, 0, 6, 0)
                });

                var headTitle = new TextBlock
                {
                    Text = isFocusLocked ? "专注计时中" : (total > 0 && done == total ? "今日待办已全部完成" : "今日分类进度与专注"),
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 11.5,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(palette.IslandInk),
                    VerticalAlignment = VerticalAlignment.Center
                };
                Grid.SetColumn(headTitle, 1);
                topRow.Children.Add(headTitle);

                if (isFocusLocked)
                {
                    var miniChip = new Border
                    {
                        CornerRadius = new CornerRadius(10),
                        Background = OrchardTheme.Brush(palette.IslandTrack, 0.78),
                        Padding = new Thickness(7, 2.5, 7, 2.5),
                        Child = new TextBlock
                        {
                            Text = "小窗",
                            FontFamily = OrchardTheme.PrimaryFont,
                            FontSize = 9.5,
                            FontWeight = FontWeights.SemiBold,
                            Foreground = OrchardTheme.Brush(palette.IslandInk)
                        }
                    };
                    var miniBtn = OrchardTheme.CreateBareButton(miniChip, "缩小为桌面迷你灵动胶囊", onClick: () =>
                    {
                        onClose();
                        onShrinkToMiniPill();
                    });
                    Grid.SetColumn(miniBtn, 2);
                    topRow.Children.Add(miniBtn);
                }
                else
                {
                    var countTb = new TextBlock
                    {
                        Text = $"{done} / {total}",
                        FontFamily = OrchardTheme.MonoFont,
                        FontSize = 11,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = OrchardTheme.Brush(palette.IslandMuted),
                        VerticalAlignment = VerticalAlignment.Center
                    };
                    Grid.SetColumn(countTb, 2);
                    topRow.Children.Add(countTb);
                }
                col.Children.Add(topRow);

                // 2. 四段分类进度轨（项目 · 习惯 · 日常 · 逾期，各自采用四果本色）
                var segGrid = new UniformGrid { Columns = 4, Margin = new Thickness(0, 0, 0, 10) };
                foreach (var fk in FruitKindExtensions.All)
                {
                    var capturedFk = fk;
                    int segDone;
                    int segTotal;
                    double segRatio;
                    bool isWarn = false;

                    if (capturedFk == FruitKind.Lemon)
                    {
                        var lemons = todayTasks.Where(t => t.FruitKind == FruitKind.Lemon).ToList();
                        int pendingOv = Math.Max(overdueCount, lemons.Count(t => t.Status == GuoQianDesk.Core.Models.TaskStatus.Pending));
                        segDone = lemons.Count(t => t.Status == GuoQianDesk.Core.Models.TaskStatus.Done);
                        segTotal = pendingOv + segDone;
                        isWarn = pendingOv > 0;
                        segRatio = !isWarn ? 1.0 : Math.Max(0.22, segTotal > 0 ? (double)segDone / segTotal : 0.0);
                    }
                    else
                    {
                        var matching = todayTasks.Where(t => t.FruitKind == capturedFk).ToList();
                        segDone = matching.Count(t => t.Status == GuoQianDesk.Core.Models.TaskStatus.Done);
                        segTotal = matching.Count;
                        segRatio = segTotal > 0 ? (double)segDone / segTotal : 0.0;
                    }

                    Color segBarCol = capturedFk == FruitKind.Lemon
                        ? (isWarn ? palette.FruitFill(FruitKind.Lemon) : palette.StatusJade)
                        : palette.FruitFill(capturedFk);

                    var segStack = new StackPanel { Orientation = Orientation.Vertical, Margin = new Thickness(2, 0, 2, 0) };
                    var track = new Grid { Height = 3.5, Margin = new Thickness(0, 0, 0, 5) };
                    track.Children.Add(new Border
                    {
                        CornerRadius = new CornerRadius(1.75),
                        Background = OrchardTheme.Brush(palette.IslandTrack)
                    });
                    if (segRatio > 0.01)
                    {
                        var barSplit = new Grid();
                        barSplit.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(segRatio, GridUnitType.Star) });
                        barSplit.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(Math.Max(0.001, 1.0 - segRatio), GridUnitType.Star) });
                        var fillBar = new Border
                        {
                            CornerRadius = new CornerRadius(1.75),
                            Background = OrchardTheme.Brush(segBarCol)
                        };
                        Grid.SetColumn(fillBar, 0);
                        barSplit.Children.Add(fillBar);
                        track.Children.Add(barSplit);
                    }
                    segStack.Children.Add(track);

                    var metaRow = new Grid();
                    metaRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                    metaRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                    metaRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                    var em = FruitVectorRenderer.CreateFruitEmblem(capturedFk, 10, FruitVisualMode.Flat, palette, solo: true, tiny: true);
                    em.Margin = new Thickness(0, 0, 3, 0);
                    Grid.SetColumn(em, 0);
                    metaRow.Children.Add(em);

                    var roleTb = new TextBlock
                    {
                        Text = capturedFk.RoleTag(),
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 10,
                        FontWeight = FontWeights.Medium,
                        Foreground = OrchardTheme.Brush(palette.IslandMuted),
                        VerticalAlignment = VerticalAlignment.Center
                    };
                    Grid.SetColumn(roleTb, 1);
                    metaRow.Children.Add(roleTb);

                    string statusStr = capturedFk == FruitKind.Lemon
                        ? (isWarn ? overdueCount.ToString(CultureInfo.InvariantCulture) : "✓")
                        : (segTotal > 0 && segDone == segTotal ? "✓" : $"{segDone}/{segTotal}");
                    var statTb = new TextBlock
                    {
                        Text = statusStr,
                        FontFamily = OrchardTheme.MonoFont,
                        FontSize = 9,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = OrchardTheme.Brush(
                            statusStr == "✓" ? palette.StatusJade : (isWarn ? palette.FruitCat(FruitKind.Lemon) : palette.IslandMuted)),
                        VerticalAlignment = VerticalAlignment.Center
                    };
                    Grid.SetColumn(statTb, 2);
                    metaRow.Children.Add(statTb);

                    segStack.Children.Add(metaRow);
                    segGrid.Children.Add(OrchardTheme.CreateBareButton(
                        new Border { Padding = new Thickness(3, 2, 3, 2), Background = Brushes.Transparent, Child = segStack },
                        $"查看「{capturedFk.RoleTag()}」分类",
                        onClick: () =>
                        {
                            onClose();
                            onSelectCategory(capturedFk);
                        }));
                }
                col.Children.Add(segGrid);

                // 3. 中部微凹番茄状态槽
                var wellCol = new StackPanel { Orientation = Orientation.Vertical };
                if (isFocusLocked)
                {
                    double totalSecs = Math.Max(60.0, activeFocusMinutes * 60.0);
                    double elapsedRatio = Math.Clamp((totalSecs - Math.Max(0, remainingSeconds)) / totalSecs, 0.04, 1.0);

                    var r1 = new Grid { Margin = new Thickness(0, 0, 0, 6) };
                    r1.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                    r1.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                    r1.Children.Add(new TextBlock
                    {
                        Text = !string.IsNullOrWhiteSpace(boundTaskTitle) ? boundTaskTitle! : "专注计时",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 11,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = OrchardTheme.Brush(palette.IslandInk),
                        TextTrimming = TextTrimming.CharacterEllipsis
                    });

                    _clockTb = new TextBlock
                    {
                        Text = $"{Math.Max(0, remainingSeconds) / 60:D2}:{Math.Max(0, remainingSeconds) % 60:D2}",
                        FontFamily = OrchardTheme.MonoFont,
                        FontSize = 12,
                        FontWeight = FontWeights.Bold,
                        Foreground = OrchardTheme.Brush(accentInk),
                        Margin = new Thickness(6, 0, 0, 0)
                    };
                    Grid.SetColumn(_clockTb, 1);
                    r1.Children.Add(_clockTb);
                    wellCol.Children.Add(r1);

                    var progTrack = new Grid { Height = 3.5, Margin = new Thickness(0, 0, 0, 6) };
                    progTrack.Children.Add(new Border
                    {
                        CornerRadius = new CornerRadius(1.75),
                        Background = OrchardTheme.Brush(palette.IslandTrack)
                    });
                    var progSplit = new Grid();
                    _focusFillCol = new ColumnDefinition { Width = new GridLength(elapsedRatio, GridUnitType.Star) };
                    _focusRestCol = new ColumnDefinition { Width = new GridLength(Math.Max(0.001, 1.0 - elapsedRatio), GridUnitType.Star) };
                    progSplit.ColumnDefinitions.Add(_focusFillCol);
                    progSplit.ColumnDefinitions.Add(_focusRestCol);
                    var progBar = new Border
                    {
                        CornerRadius = new CornerRadius(1.5),
                        Background = new LinearGradientBrush(palette.IslandGlowStart, palette.IslandGlowEnd, new Point(0, 0.5), new Point(1, 0.5))
                    };
                    Grid.SetColumn(progBar, 0);
                    progSplit.Children.Add(progBar);
                    progTrack.Children.Add(progSplit);
                    wellCol.Children.Add(progTrack);

                    var r2 = new Grid();
                    r2.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                    r2.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                    int minsLeft = Math.Max(1, (Math.Max(0, remainingSeconds) + 59) / 60);
                    _minsLeftTb = new TextBlock
                    {
                        Text = $"剩余约 {minsLeft} 分钟",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 9.8,
                        Foreground = OrchardTheme.Brush(palette.IslandMuted)
                    };
                    r2.Children.Add(_minsLeftTb);

                    _pctTb = new TextBlock
                    {
                        Text = $"{(int)Math.Round(elapsedRatio * 100.0)}%",
                        FontFamily = OrchardTheme.MonoFont,
                        FontSize = 9.8,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = OrchardTheme.Brush(palette.IslandMuted)
                    };
                    Grid.SetColumn(_pctTb, 1);
                    r2.Children.Add(_pctTb);
                    wellCol.Children.Add(r2);
                }
                else
                {
                    var nextRow = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 0, 0, 7) };
                    nextRow.Children.Add(new TextBlock
                    {
                        Text = "›",
                        FontFamily = OrchardTheme.MonoFont,
                        FontSize = 11.5,
                        FontWeight = FontWeights.Bold,
                        Foreground = OrchardTheme.Brush(palette.Brand),
                        Margin = new Thickness(0, 0, 5, 0)
                    });
                    string nextSummary = nextPending != null
                        ? (TimeZoneHelper.Hm(nextPending.EffectiveIso, timeZone) is string hm ? $"{hm} {nextPending.Title}" : nextPending.Title)
                        : (total > 0 ? $"今日 {total} 项待办已全部清空" : "暂无今日待办，底部可一键添加");
                    nextRow.Children.Add(new TextBlock
                    {
                        Text = nextSummary,
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 10.5,
                        FontWeight = FontWeights.Medium,
                        Foreground = OrchardTheme.Brush(nextPending != null || total > 0 ? palette.IslandInk : palette.IslandMuted),
                        TextTrimming = TextTrimming.CharacterEllipsis,
                        MaxWidth = 268
                    });
                    wellCol.Children.Add(nextRow);

                    var durRow = new Grid();
                    durRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                    durRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                    durRow.Children.Add(new TextBlock
                    {
                        Text = "番茄时长",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 9.8,
                        Foreground = OrchardTheme.Brush(palette.IslandMuted),
                        VerticalAlignment = VerticalAlignment.Center
                    });

                    var chips = new StackPanel { Orientation = Orientation.Horizontal };
                    foreach (int mins in new[] { 15, 25, 45 })
                    {
                        int capturedM = mins;
                        bool active = focusDurationMinutes == capturedM;
                        var chip = new Border
                        {
                            CornerRadius = new CornerRadius(9),
                            Background = active ? OrchardTheme.Brush(palette.Brand) : OrchardTheme.Brush(palette.IslandTrack, 0.75),
                            Padding = new Thickness(7, 2.5, 7, 2.5),
                            Margin = new Thickness(4, 0, 0, 0),
                            Child = new TextBlock
                            {
                                Text = $"{capturedM}分",
                                FontFamily = OrchardTheme.MonoFont,
                                FontSize = 9.5,
                                FontWeight = active ? FontWeights.Bold : FontWeights.Medium,
                                Foreground = OrchardTheme.Brush(active ? palette.OnBrand : palette.IslandMuted)
                            }
                        };
                        chips.Children.Add(OrchardTheme.CreateBareButton(chip, $"设定番茄时长为 {capturedM} 分钟", onClick: () => onChangeFocusMinutes(capturedM)));
                    }
                    Grid.SetColumn(chips, 1);
                    durRow.Children.Add(chips);
                    wellCol.Children.Add(durRow);
                }

                col.Children.Add(new Border
                {
                    CornerRadius = new CornerRadius(10),
                    Background = OrchardTheme.Brush(palette.IslandWellBg),
                    BorderBrush = OrchardTheme.Brush(palette.IslandRim, 0.78),
                    BorderThickness = new Thickness(1),
                    Padding = new Thickness(10, 8.5, 10, 8.5),
                    Margin = new Thickness(0, 0, 0, 10),
                    Child = wellCol
                });

                // 4. 底部等宽双操作按钮
                var btnGrid = new Grid();
                btnGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                btnGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(8) });
                btnGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

                if (isFocusLocked)
                {
                    var leftBox = new Border
                    {
                        Height = 30,
                        CornerRadius = new CornerRadius(8),
                        Background = OrchardTheme.Brush(activeBound != null ? palette.StatusJade : palette.Brand),
                        Child = new TextBlock
                        {
                            Text = activeBound != null ? "✓ 完成任务" : "今日小结",
                            FontFamily = OrchardTheme.PrimaryFont,
                            FontSize = 11,
                            FontWeight = FontWeights.SemiBold,
                            Foreground = OrchardTheme.Brush(activeBound != null ? palette.OnStatusJade : palette.OnBrand),
                            HorizontalAlignment = HorizontalAlignment.Center,
                            VerticalAlignment = VerticalAlignment.Center
                        }
                    };
                    var leftBtn = OrchardTheme.CreateBareButton(leftBox, onClick: () =>
                    {
                        if (activeBound != null)
                        {
                            onCompleteBoundTask(activeBound);
                            onClose();
                        }
                        else
                        {
                            onClose();
                            onOpenDailySummary();
                        }
                    });
                    Grid.SetColumn(leftBtn, 0);
                    btnGrid.Children.Add(leftBtn);

                    var rightBox = new Border
                    {
                        Height = 30,
                        CornerRadius = new CornerRadius(8),
                        Background = OrchardTheme.Brush(palette.IslandWellBg),
                        BorderBrush = OrchardTheme.Brush(palette.IslandRim),
                        BorderThickness = new Thickness(1),
                        Child = new TextBlock
                        {
                            Text = "结束专注",
                            FontFamily = OrchardTheme.PrimaryFont,
                            FontSize = 11,
                            FontWeight = FontWeights.Medium,
                            Foreground = OrchardTheme.Brush(palette.IslandInk),
                            HorizontalAlignment = HorizontalAlignment.Center,
                            VerticalAlignment = VerticalAlignment.Center
                        }
                    };
                    var rightBtn = OrchardTheme.CreateBareButton(rightBox, onClick: () =>
                    {
                        onStopFocus();
                        onClose();
                    });
                    Grid.SetColumn(rightBtn, 2);
                    btnGrid.Children.Add(rightBtn);
                }
                else
                {
                    var leftBox = new Border
                    {
                        Height = 30,
                        CornerRadius = new CornerRadius(8),
                        Background = OrchardTheme.Brush(palette.Brand),
                        Child = new TextBlock
                        {
                            Text = $"开始 {focusDurationMinutes}分 专注",
                            FontFamily = OrchardTheme.PrimaryFont,
                            FontSize = 11,
                            FontWeight = FontWeights.SemiBold,
                            Foreground = OrchardTheme.Brush(palette.OnBrand),
                            HorizontalAlignment = HorizontalAlignment.Center,
                            VerticalAlignment = VerticalAlignment.Center
                        }
                    };
                    var leftBtn = OrchardTheme.CreateBareButton(leftBox, onClick: () => onStartFocus(nextPending));
                    Grid.SetColumn(leftBtn, 0);
                    btnGrid.Children.Add(leftBtn);

                    var rightBox = new Border
                    {
                        Height = 30,
                        CornerRadius = new CornerRadius(8),
                        Background = OrchardTheme.Brush(palette.IslandWellBg),
                        BorderBrush = OrchardTheme.Brush(palette.IslandRim),
                        BorderThickness = new Thickness(1),
                        Child = new TextBlock
                        {
                            Text = "今日小结",
                            FontFamily = OrchardTheme.PrimaryFont,
                            FontSize = 11,
                            FontWeight = FontWeights.Medium,
                            Foreground = OrchardTheme.Brush(palette.IslandInk),
                            HorizontalAlignment = HorizontalAlignment.Center,
                            VerticalAlignment = VerticalAlignment.Center
                        }
                    };
                    var rightBtn = OrchardTheme.CreateBareButton(rightBox, onClick: () =>
                    {
                        onClose();
                        onOpenDailySummary();
                    });
                    Grid.SetColumn(rightBtn, 2);
                    btnGrid.Children.Add(rightBtn);
                }

                col.Children.Add(btnGrid);
                Child = col;
            }

            public void UpdateFocusTick(int remainingSeconds, int durationMinutes, string? boundTaskTitle)
            {
                if (!_isFocusLocked) return;
                double totalSecs = Math.Max(60.0, durationMinutes * 60.0);
                double ratio = Math.Clamp((totalSecs - Math.Max(0, remainingSeconds)) / totalSecs, 0.04, 1.0);
                if (_clockTb != null)
                    _clockTb.Text = $"{Math.Max(0, remainingSeconds) / 60:D2}:{Math.Max(0, remainingSeconds) % 60:D2}";
                if (_minsLeftTb != null)
                    _minsLeftTb.Text = $"剩余约 {Math.Max(1, (Math.Max(0, remainingSeconds) + 59) / 60)} 分钟";
                if (_pctTb != null)
                    _pctTb.Text = $"{(int)Math.Round(ratio * 100.0)}%";
                if (_focusFillCol != null && _focusRestCol != null)
                {
                    _focusFillCol.Width = new GridLength(ratio, GridUnitType.Star);
                    _focusRestCol.Width = new GridLength(Math.Max(0.001, 1.0 - ratio), GridUnitType.Star);
                }
            }
        }

        // =====================================================================
        // 01. 「抹去」朱砂软胶橡皮擦掉屑擦除胶囊
        // =====================================================================
        public static FrameworkElement CreateEraserDeletePill(
            string label,
            string doneLabel,
            OrchardPalette palette,
            double height,
            Action onErased)
        {
            return new EraserPillControl(label, doneLabel, palette, height, onErased);
        }

        private sealed class EraserPillControl : Grid
        {
            private const double KnobWidth = 46.0;
            private readonly Border _track;
            private readonly Border _labelClipHost;
            private readonly TextBlock _promptLabel;
            private readonly TextBlock _doneText;
            private readonly Canvas _crumbCanvas;
            private readonly Border _knobHost;
            private readonly TranslateTransform _knobTranslate = new(0, 0);
            private readonly Action _onErased;

            private double _progress;
            private bool _committed;
            private bool _dragging;
            private Point _dragStart;
            private readonly Random _rng = new();

            public EraserPillControl(string label, string doneLabel, OrchardPalette palette, double height, Action onErased)
            {
                Height = height;
                _onErased = onErased;
                AutomationProperties.SetName(this, label);

                _track = new Border
                {
                    CornerRadius = new CornerRadius(height * 0.5),
                    Background = OrchardTheme.HexBrush(palette.IsDark ? "#1B1815" : "#EDE6D8"),
                    BorderBrush = OrchardTheme.Brush(palette.LineStrong, 0.82),
                    BorderThickness = new Thickness(1)
                };
                Children.Add(_track);

                _promptLabel = new TextBlock
                {
                    Text = label,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 11.5,
                    FontWeight = FontWeights.Medium,
                    Foreground = OrchardTheme.Brush(palette.InkSoft),
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center,
                    Margin = new Thickness(KnobWidth * 0.65, 0, 10, 0),
                    IsHitTestVisible = false
                };
                _labelClipHost = new Border
                {
                    Child = _promptLabel,
                    IsHitTestVisible = false
                };
                Children.Add(_labelClipHost);

                _doneText = new TextBlock
                {
                    Text = "✦ " + doneLabel,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 11.5,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(palette.Brand),
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center,
                    Visibility = Visibility.Collapsed,
                    IsHitTestVisible = false
                };
                Children.Add(_doneText);

                _crumbCanvas = new Canvas { IsHitTestVisible = false, ClipToBounds = true };
                Children.Add(_crumbCanvas);

                _knobHost = BuildEraserKnob(KnobWidth, Math.Max(18, height - 6));
                _knobHost.HorizontalAlignment = HorizontalAlignment.Left;
                _knobHost.VerticalAlignment = VerticalAlignment.Center;
                _knobHost.Margin = new Thickness(4, 0, 0, 0);
                _knobHost.RenderTransform = _knobTranslate;
                _knobHost.Cursor = Cursors.Hand;
                _knobHost.ToolTip = "向右拖动橡皮擦（或单击滑块一键擦过）";

                _knobHost.MouseLeftButtonDown += OnKnobMouseDown;
                _knobHost.MouseMove += OnKnobMouseMove;
                _knobHost.MouseLeftButtonUp += OnKnobMouseUp;
                Children.Add(_knobHost);
            }

            protected override Size ArrangeOverride(Size finalSize)
            {
                var arranged = base.ArrangeOverride(finalSize);
                UpdateVisualProgress(finalSize.Width, finalSize.Height);
                return arranged;
            }

            private void UpdateVisualProgress(double totalWidth, double totalHeight)
            {
                double w = Math.Max(120, totalWidth);
                double travel = Math.Max(1, w - KnobWidth - 8);
                double knobX = _progress * travel;
                _knobTranslate.X = knobX;

                double maskLeft = Math.Min(w, 4 + knobX + KnobWidth * 0.72);
                _labelClipHost.Clip = new RectangleGeometry(new Rect(maskLeft, 0, Math.Max(0, w - maskLeft), Math.Max(20, totalHeight)));
            }

            private void OnKnobMouseDown(object sender, MouseButtonEventArgs e)
            {
                if (_committed) return;
                _dragging = true;
                _dragStart = e.GetPosition(this);
                _knobHost.CaptureMouse();
                e.Handled = true;
            }

            private void OnKnobMouseMove(object sender, MouseEventArgs e)
            {
                if (!_dragging || _committed) return;
                double w = Math.Max(120, ActualWidth);
                double travel = Math.Max(1, w - KnobWidth - 8);
                double dx = e.GetPosition(this).X - _dragStart.X;
                double next = Math.Clamp(dx / travel, 0, 1);
                if (!OrchardTheme.ReduceMotion && next > _progress + 0.04)
                {
                    SpawnCrumbs(4 + next * travel + KnobWidth * 0.7, ActualHeight * 0.56);
                }
                _progress = next;
                UpdateVisualProgress(w, ActualHeight);
            }

            private async void OnKnobMouseUp(object sender, MouseButtonEventArgs e)
            {
                if (!_dragging) return;
                _dragging = false;
                _knobHost.ReleaseMouseCapture();
                e.Handled = true;

                double moved = Math.Abs(e.GetPosition(this).X - _dragStart.X);
                if (moved < 4.0)
                {
                    await AutoPlayEraseAsync();
                }
                else if (_progress >= 0.76)
                {
                    await CommitEraseAsync();
                }
                else
                {
                    _progress = 0;
                    UpdateVisualProgress(ActualWidth, ActualHeight);
                }
            }

            private void SpawnCrumbs(double x, double y)
            {
                if (_crumbCanvas.Children.Count > 18)
                    _crumbCanvas.Children.RemoveRange(0, 4);

                for (int i = 0; i < 2; i++)
                {
                    double sz = 2.6 + _rng.NextDouble() * 2.0;
                    var crumb = new Border
                    {
                        Width = sz,
                        Height = sz * 0.72,
                        CornerRadius = new CornerRadius(1.1),
                        Background = OrchardTheme.HexBrush(i % 2 == 0 ? "#E88B84" : "#C96A63", 0.88),
                        RenderTransform = new RotateTransform(_rng.Next(-40, 40))
                    };
                    Canvas.SetLeft(crumb, x + _rng.Next(-5, 5));
                    Canvas.SetTop(crumb, Math.Clamp(y + _rng.Next(-5, 6), 4, Math.Max(8, ActualHeight - 7)));
                    _crumbCanvas.Children.Add(crumb);
                }
            }

            private async Task AutoPlayEraseAsync()
            {
                if (_committed) return;
                if (!OrchardTheme.ReduceMotion)
                {
                    double travel = Math.Max(1, ActualWidth - KnobWidth - 8);
                    for (int s = 1; s <= 6; s++)
                    {
                        _progress = s / 6.0;
                        SpawnCrumbs(4 + _progress * travel + KnobWidth * 0.6, ActualHeight * 0.55);
                        UpdateVisualProgress(ActualWidth, ActualHeight);
                        await Task.Delay(28);
                    }
                }
                await CommitEraseAsync();
            }

            private async Task CommitEraseAsync()
            {
                if (_committed) return;
                _committed = true;
                _progress = 1.0;
                UpdateVisualProgress(ActualWidth, ActualHeight);
                _promptLabel.Visibility = Visibility.Collapsed;
                _knobHost.Visibility = Visibility.Collapsed;
                _doneText.Visibility = Visibility.Visible;

                await Task.Delay(OrchardTheme.ReduceMotion ? 90 : 240);
                _onErased();

                await Task.Delay(240);
                _crumbCanvas.Children.Clear();
                _doneText.Visibility = Visibility.Collapsed;
                _promptLabel.Visibility = Visibility.Visible;
                _knobHost.Visibility = Visibility.Visible;
                _progress = 0;
                _committed = false;
                UpdateVisualProgress(ActualWidth, ActualHeight);
            }

            private static Border BuildEraserKnob(double width, double height)
            {
                var root = new Grid { Width = width, Height = height };

                // 底层立体暗边
                root.Children.Add(new Border
                {
                    CornerRadius = new CornerRadius(6.5),
                    Background = OrchardTheme.HexBrush("#B95850"),
                    Margin = new Thickness(0, 1.8, 0, 0)
                });

                var twoTone = new Grid { Margin = new Thickness(0, 0, 0, 1.2) };
                twoTone.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(width * 0.34) });
                twoTone.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

                var paperSleeve = new Border
                {
                    CornerRadius = new CornerRadius(6.5, 0, 0, 6.5),
                    Background = OrchardTheme.HexBrush("#FAF4E8")
                };
                Grid.SetColumn(paperSleeve, 0);
                twoTone.Children.Add(paperSleeve);

                var pinkRubber = new Border
                {
                    CornerRadius = new CornerRadius(0, 6.5, 6.5, 0),
                    Background = new LinearGradientBrush(
                        OrchardTheme.Hex("#EE958D"),
                        OrchardTheme.Hex("#DC756D"),
                        new Point(0, 0),
                        new Point(0, 1)),
                    Child = new TextBlock
                    {
                        Text = "抹去",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 9.5,
                        FontWeight = FontWeights.Bold,
                        Foreground = OrchardTheme.HexBrush("#612520"),
                        HorizontalAlignment = HorizontalAlignment.Center,
                        VerticalAlignment = VerticalAlignment.Center
                    }
                };
                Grid.SetColumn(pinkRubber, 1);
                twoTone.Children.Add(pinkRubber);
                root.Children.Add(twoTone);

                root.Children.Add(new Border
                {
                    CornerRadius = new CornerRadius(6.5),
                    BorderBrush = OrchardTheme.Brush(Colors.White, 0.45),
                    BorderThickness = new Thickness(0.9),
                    Margin = new Thickness(0, 0, 0, 1.2)
                });

                return new Border
                {
                    Child = root,
                    Effect = new DropShadowEffect
                    {
                        Color = Colors.Black,
                        Opacity = 0.20,
                        BlurRadius = 4,
                        ShadowDepth = 1.5
                    }
                };
            }
        }

        // =====================================================================
        // 02. 「果币入槽」3D 鎏金铜钱滑入竖向窄槽胶囊
        // =====================================================================
        public static FrameworkElement CreateCoinSlotActionPill(
            string promptText,
            string doneText,
            OrchardPalette palette,
            bool isBusy,
            Func<Task<bool>> onTriggered)
        {
            return new CoinSlotPillControl(promptText, doneText, palette, isBusy, onTriggered);
        }

        private sealed class CoinSlotPillControl : Grid
        {
            private const double CoinSize = 28.0;
            private const double PillHeight = 38.0;
            private readonly Border _labelClipHost;
            private readonly TextBlock _promptLabel;
            private readonly TextBlock _doneLabel;
            private readonly Border _slotVisual;
            private readonly Border _jadeCheckSeal;
            private readonly FrameworkElement _coinKnob;
            private readonly TranslateTransform _coinTranslate = new(0, 0);
            private readonly ScaleTransform _coinPerspectiveScale = new(1.0, 1.0);
            private readonly Func<Task<bool>> _onTriggered;
            private readonly bool _isBusy;

            private double _progress;
            private bool _dragging;
            private bool _inserting;
            private Point _dragStart;

            public CoinSlotPillControl(
                string promptText,
                string doneText,
                OrchardPalette palette,
                bool isBusy,
                Func<Task<bool>> onTriggered)
            {
                Height = PillHeight;
                _isBusy = isBusy;
                _onTriggered = onTriggered;
                AutomationProperties.SetName(this, promptText);

                var trackBrush = new LinearGradientBrush(
                    OrchardTheme.Hex(palette.IsDark ? "#211B16" : "#312820"),
                    OrchardTheme.Hex(palette.IsDark ? "#171310" : "#231C16"),
                    new Point(0, 0),
                    new Point(0, 1));

                Children.Add(new Border
                {
                    CornerRadius = new CornerRadius(PillHeight * 0.5),
                    Background = trackBrush,
                    BorderBrush = OrchardTheme.HexBrush("#F6D57A", 0.34),
                    BorderThickness = new Thickness(1)
                });

                _promptLabel = new TextBlock
                {
                    Text = isBusy ? "正在同步入云匣…" : promptText,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 11.5,
                    FontWeight = FontWeights.Medium,
                    Foreground = OrchardTheme.HexBrush("#F5EFE4", 0.92),
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center,
                    Margin = new Thickness(CoinSize + 8, 0, 28, 0)
                };
                _labelClipHost = new Border { Child = _promptLabel, IsHitTestVisible = false };
                Children.Add(_labelClipHost);

                _doneLabel = new TextBlock
                {
                    Text = doneText,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 12,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.HexBrush("#F6D57A"),
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center,
                    Margin = new Thickness(0, 0, 18, 0),
                    Visibility = Visibility.Collapsed
                };
                Children.Add(_doneLabel);

                // 右侧黄铜竖向投币口 `|`
                _slotVisual = new Border
                {
                    Width = 5.5,
                    Height = 22,
                    CornerRadius = new CornerRadius(2.8),
                    Background = OrchardTheme.Brush(Colors.Black, 0.85),
                    BorderBrush = OrchardTheme.HexBrush("#F6D57A", 0.85),
                    BorderThickness = new Thickness(1),
                    HorizontalAlignment = HorizontalAlignment.Right,
                    VerticalAlignment = VerticalAlignment.Center,
                    Margin = new Thickness(0, 0, 16, 0)
                };
                Children.Add(_slotVisual);

                _jadeCheckSeal = new Border
                {
                    Width = 22,
                    Height = 22,
                    CornerRadius = new CornerRadius(11),
                    Background = OrchardTheme.HexBrush("#4B8F52"),
                    HorizontalAlignment = HorizontalAlignment.Right,
                    VerticalAlignment = VerticalAlignment.Center,
                    Margin = new Thickness(0, 0, 10, 0),
                    Visibility = Visibility.Collapsed,
                    Child = OrchardTheme.CreateVectorIcon(VectorIconKind.Checkmark, 12, OrchardTheme.Hex("#FBF8F1"), 2.0)
                };
                Children.Add(_jadeCheckSeal);

                var tg = new TransformGroup();
                tg.Children.Add(_coinPerspectiveScale);
                tg.Children.Add(_coinTranslate);

                _coinKnob = BuildEmbossedGoldCoin(CoinSize);
                _coinKnob.HorizontalAlignment = HorizontalAlignment.Left;
                _coinKnob.VerticalAlignment = VerticalAlignment.Center;
                _coinKnob.Margin = new Thickness(5, 0, 0, 0);
                _coinKnob.RenderTransformOrigin = new Point(0.5, 0.5);
                _coinKnob.RenderTransform = tg;
                _coinKnob.Cursor = Cursors.Hand;
                _coinKnob.ToolTip = "向右滑入投币口（或单击果币自动滑入）";

                _coinKnob.MouseLeftButtonDown += OnCoinDown;
                _coinKnob.MouseMove += OnCoinMove;
                _coinKnob.MouseLeftButtonUp += OnCoinUp;
                Children.Add(_coinKnob);
            }

            protected override Size ArrangeOverride(Size finalSize)
            {
                var arranged = base.ArrangeOverride(finalSize);
                UpdateCoinPosition(finalSize.Width, finalSize.Height);
                return arranged;
            }

            private void UpdateCoinPosition(double totalW, double totalH)
            {
                double w = Math.Max(160, totalW);
                double slotX = w - 20;
                double travel = Math.Max(1, slotX - CoinSize - 5);
                double coinX = _progress * travel;
                _coinTranslate.X = coinX;

                // 靠近窄槽时 3D 侧转入匣感（X 轴透视压缩）
                double turnRatio = Math.Clamp((_progress - 0.70) / 0.30, 0, 1);
                _coinPerspectiveScale.ScaleX = OrchardTheme.ReduceMotion ? 1.0 : Math.Max(0.18, 1.0 - turnRatio * 0.80);

                double clipStart = Math.Min(w, 5 + coinX + CoinSize * 0.55);
                _labelClipHost.Clip = new RectangleGeometry(new Rect(clipStart, 0, Math.Max(0, w - clipStart), Math.Max(24, totalH)));
            }

            private void OnCoinDown(object sender, MouseButtonEventArgs e)
            {
                if (_isBusy || _inserting) return;
                _dragging = true;
                _dragStart = e.GetPosition(this);
                _coinKnob.CaptureMouse();
                e.Handled = true;
            }

            private void OnCoinMove(object sender, MouseEventArgs e)
            {
                if (!_dragging || _isBusy || _inserting) return;
                double w = Math.Max(160, ActualWidth);
                double travel = Math.Max(1, w - 20 - CoinSize - 5);
                _progress = Math.Clamp((e.GetPosition(this).X - _dragStart.X) / travel, 0, 1);
                UpdateCoinPosition(w, ActualHeight);
            }

            private async void OnCoinUp(object sender, MouseButtonEventArgs e)
            {
                if (!_dragging) return;
                _dragging = false;
                _coinKnob.ReleaseMouseCapture();
                e.Handled = true;

                double moved = Math.Abs(e.GetPosition(this).X - _dragStart.X);
                if (moved < 4.0)
                {
                    if (!OrchardTheme.ReduceMotion)
                    {
                        for (int s = 1; s <= 5; s++)
                        {
                            _progress = s / 5.0;
                            UpdateCoinPosition(ActualWidth, ActualHeight);
                            await Task.Delay(26);
                        }
                    }
                    await InsertCoinAndExecuteAsync();
                }
                else if (_progress >= 0.78)
                {
                    await InsertCoinAndExecuteAsync();
                }
                else
                {
                    _progress = 0;
                    UpdateCoinPosition(ActualWidth, ActualHeight);
                }
            }

            private async Task InsertCoinAndExecuteAsync()
            {
                if (_inserting) return;
                _inserting = true;
                _progress = 1.0;
                UpdateCoinPosition(ActualWidth, ActualHeight);
                _coinKnob.Visibility = Visibility.Collapsed;
                _promptLabel.Text = "正在同步入云匣…";

                bool ok = await _onTriggered();
                if (ok)
                {
                    _promptLabel.Visibility = Visibility.Collapsed;
                    _slotVisual.Visibility = Visibility.Collapsed;
                    _doneLabel.Visibility = Visibility.Visible;
                    _jadeCheckSeal.Visibility = Visibility.Visible;
                    await Task.Delay(1600);
                }

                _doneLabel.Visibility = Visibility.Collapsed;
                _jadeCheckSeal.Visibility = Visibility.Collapsed;
                _slotVisual.Visibility = Visibility.Visible;
                _promptLabel.Visibility = Visibility.Visible;
                _coinKnob.Visibility = Visibility.Visible;
                _progress = 0;
                _inserting = false;
                UpdateCoinPosition(ActualWidth, ActualHeight);
            }

            private static FrameworkElement BuildEmbossedGoldCoin(double size)
            {
                var grid = new Grid { Width = size, Height = size };
                var goldGrad = new LinearGradientBrush
                {
                    StartPoint = new Point(0, 0),
                    EndPoint = new Point(1, 1),
                    GradientStops = new GradientStopCollection
                    {
                        new GradientStop(OrchardTheme.Hex("#FFE799"), 0.0),
                        new GradientStop(OrchardTheme.Hex("#E5AF39"), 0.55),
                        new GradientStop(OrchardTheme.Hex("#B57E18"), 1.0)
                    }
                };
                grid.Children.Add(new Ellipse
                {
                    Fill = goldGrad,
                    Stroke = OrchardTheme.HexBrush("#FFF7D6", 0.85),
                    StrokeThickness = 1.3
                });
                grid.Children.Add(new Ellipse
                {
                    Margin = new Thickness(3.2),
                    Stroke = OrchardTheme.HexBrush("#8E5E0B", 0.55),
                    StrokeThickness = 0.9
                });
                grid.Children.Add(new Border
                {
                    Width = size * 0.28,
                    Height = size * 0.28,
                    CornerRadius = new CornerRadius(1.8),
                    Background = OrchardTheme.HexBrush("#2A211A"),
                    BorderBrush = OrchardTheme.HexBrush("#FFE799", 0.85),
                    BorderThickness = new Thickness(0.9),
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center
                });
                return new Border
                {
                    Child = grid,
                    Effect = new DropShadowEffect
                    {
                        Color = Colors.Black,
                        Opacity = 0.35,
                        BlurRadius = 4,
                        ShadowDepth = 1.5
                    }
                };
            }
        }

        // =====================================================================
        // 03. 「封签」黄铜细齿拉链番茄专注舱（首帧 ArrangeOverride 确定性咬合排版）
        // =====================================================================
        public static FrameworkElement CreateZipperFocusCapsule(
            bool isLocked,
            int remainingSeconds,
            int durationMinutes,
            OrchardPalette palette,
            Action<bool> onToggleLock,
            Action? onOpenIncenseCurtain = null,
            Action? onShrinkToPill = null,
            Action? onCollapseIdleBar = null)
        {
            return new ZipperFocusControl(isLocked, remainingSeconds, durationMinutes, palette, onToggleLock, onOpenIncenseCurtain, onShrinkToPill, onCollapseIdleBar);
        }

        private sealed class ZipperFocusControl : Grid, IFocusTickUpdatable
        {
            private const double PullWidth = 28.0;
            private const double CapsuleHeight = 30.0;

            private readonly Border _closedLinenOverlay;
            private readonly Canvas _teethCanvas;
            private readonly Border _badgeClipHost;
            private readonly TextBlock _countdownTb;
            private readonly FrameworkElement _pullKnob;
            private readonly TranslateTransform _pullTranslate = new(0, 0);
            private readonly OrchardPalette _palette;
            private readonly Action<bool> _onToggleLock;
            private readonly bool _isLocked;

            private double _progress;
            private bool _dragging;
            private Point _dragStart;

            public ZipperFocusControl(
                bool isLocked,
                int remainingSeconds,
                int durationMinutes,
                OrchardPalette palette,
                Action<bool> onToggleLock,
                Action? onOpenIncenseCurtain = null,
                Action? onShrinkToPill = null,
                Action? onCollapseIdleBar = null)
            {
                Height = CapsuleHeight;
                _isLocked = isLocked;
                _progress = isLocked ? 1.0 : 0.0;
                _palette = palette;
                _onToggleLock = onToggleLock;

                string countdown = $"{remainingSeconds / 60:D2}:{remainingSeconds % 60:D2}";
                AutomationProperties.SetName(
                    this,
                    isLocked
                        ? $"番茄专注封签中，剩余 {countdown}，点击结束"
                        : $"拉上黄铜封签，开启 {durationMinutes} 分钟番茄专注");

                // 1. 底层温润竹麻内衬（克制大面积朱砂底，专注封签合拢后转为青茶亚麻）
                Children.Add(new Border
                {
                    CornerRadius = new CornerRadius(CapsuleHeight * 0.5),
                    Background = new LinearGradientBrush(
                        OrchardTheme.Hex(palette.IsDark ? "#2D2721" : "#EAE1D1"),
                        OrchardTheme.Hex(palette.IsDark ? "#221D19" : "#DCD0BC"),
                        new Point(0, 0),
                        new Point(0, 1)),
                    Child = new TextBlock
                    {
                        Text = $"拉上黄铜封签 · 开启 {durationMinutes}m 专注",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 10.5,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = OrchardTheme.Brush(palette.InkSoft),
                        HorizontalAlignment = HorizontalAlignment.Center,
                        VerticalAlignment = VerticalAlignment.Center,
                        Margin = new Thickness(26, 0, onCollapseIdleBar != null && !isLocked ? 24 : 10, 0)
                    }
                });

                // 2. 已合拢侧的橄榄青茶亚麻布面
                _closedLinenOverlay = new Border
                {
                    CornerRadius = new CornerRadius(CapsuleHeight * 0.5),
                    Background = new LinearGradientBrush(
                        OrchardTheme.Hex(palette.IsDark ? "#39482A" : "#586B3B"),
                        OrchardTheme.Hex(palette.IsDark ? "#2B371F" : "#47582E"),
                        new Point(0, 0),
                        new Point(0, 1)),
                    IsHitTestVisible = false
                };
                Children.Add(_closedLinenOverlay);

                // 3. 动态几何咬合黄铜链齿
                _teethCanvas = new Canvas { IsHitTestVisible = false, ClipToBounds = true };
                Children.Add(_teethCanvas);

                // 4. 已合拢织物面上的精致皮牌倒计时徽章 + 「守炉」焚香幕 / 「浮囊」迷你胶囊入口
                var centerBadgesHost = new StackPanel
                {
                    Orientation = Orientation.Horizontal,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center,
                    Margin = new Thickness(0, 0, 24, 0)
                };

                var badgeRow = new StackPanel
                {
                    Orientation = Orientation.Horizontal,
                    VerticalAlignment = VerticalAlignment.Center
                };
                badgeRow.Children.Add(new Ellipse
                {
                    Width = 6,
                    Height = 6,
                    Fill = OrchardTheme.HexBrush("#CFDC5A"),
                    VerticalAlignment = VerticalAlignment.Center,
                    Margin = new Thickness(0, 0, 5, 0)
                });
                _countdownTb = new TextBlock
                {
                    Text = $"专注 · {countdown}",
                    FontFamily = OrchardTheme.MonoFont,
                    FontSize = 10.5,
                    FontWeight = FontWeights.Bold,
                    Foreground = OrchardTheme.HexBrush("#F8F5EC"),
                    VerticalAlignment = VerticalAlignment.Center
                };
                badgeRow.Children.Add(_countdownTb);

                var leatherBadge = new Border
                {
                    CornerRadius = new CornerRadius(10),
                    Background = OrchardTheme.HexBrush(palette.IsDark ? "#28331D" : "#42522B"),
                    BorderBrush = OrchardTheme.HexBrush("#F3D999", 0.38),
                    BorderThickness = new Thickness(0.8),
                    Padding = new Thickness(8, 2.5, 8, 2.5),
                    VerticalAlignment = VerticalAlignment.Center,
                    Child = badgeRow
                };
                centerBadgesHost.Children.Add(leatherBadge);

                if (isLocked && onOpenIncenseCurtain != null)
                {
                    var incenseChip = new Border
                    {
                        CornerRadius = new CornerRadius(9),
                        Background = OrchardTheme.Brush(Colors.Black, 0.24),
                        BorderBrush = OrchardTheme.HexBrush("#F3D999", 0.45),
                        BorderThickness = new Thickness(0.8),
                        Padding = new Thickness(6.5, 2.2, 6.5, 2.2),
                        Margin = new Thickness(5, 0, 0, 0),
                        Child = new TextBlock
                        {
                            Text = "守炉",
                            FontFamily = OrchardTheme.PrimaryFont,
                            FontSize = 9.5,
                            FontWeight = FontWeights.Bold,
                            Foreground = OrchardTheme.HexBrush("#FFE7A3")
                        }
                    };
                    centerBadgesHost.Children.Add(OrchardTheme.CreateBareButton(
                        incenseChip,
                        "展开「宋式焚香」26节点可破风拨烟流体专注幕",
                        onClick: onOpenIncenseCurtain));
                }

                if (isLocked && onShrinkToPill != null)
                {
                    var pillChip = new Border
                    {
                        CornerRadius = new CornerRadius(9),
                        Background = OrchardTheme.Brush(Colors.Black, 0.20),
                        BorderBrush = OrchardTheme.Brush(Colors.White, 0.26),
                        BorderThickness = new Thickness(0.7),
                        Padding = new Thickness(6, 2.2, 6, 2.2),
                        Margin = new Thickness(4, 0, 0, 0),
                        Child = new TextBlock
                        {
                            Text = "浮囊",
                            FontFamily = OrchardTheme.PrimaryFont,
                            FontSize = 9.5,
                            FontWeight = FontWeights.Bold,
                            Foreground = OrchardTheme.HexBrush("#F8F5EC")
                        }
                    };
                    centerBadgesHost.Children.Add(OrchardTheme.CreateBareButton(
                        pillChip,
                        "收缩为 186×38 迷你燃香灵动浮囊",
                        onClick: onShrinkToPill));
                }

                _badgeClipHost = new Border { Child = centerBadgesHost, IsHitTestVisible = isLocked };
                Children.Add(_badgeClipHost);

                // 5. 外框边线
                Children.Add(new Border
                {
                    CornerRadius = new CornerRadius(CapsuleHeight * 0.5),
                    BorderBrush = OrchardTheme.Brush(palette.LineStrong, 0.65),
                    BorderThickness = new Thickness(1),
                    IsHitTestVisible = false
                });

                // 6. 拉丝黄铜竹节拉锁头
                _pullKnob = BuildBrassZipperPull(PullWidth, CapsuleHeight - 6);
                _pullKnob.HorizontalAlignment = HorizontalAlignment.Left;
                _pullKnob.VerticalAlignment = VerticalAlignment.Center;
                _pullKnob.Margin = new Thickness(5, 0, 0, 0);
                _pullKnob.RenderTransform = _pullTranslate;
                _pullKnob.Cursor = Cursors.Hand;
                _pullKnob.ToolTip = isLocked
                    ? "向左拉开封签（或单击结束专注）"
                    : "向右拉上封签（或单击开启专注计时）";

                _pullKnob.MouseLeftButtonDown += OnPullDown;
                _pullKnob.MouseMove += OnPullMove;
                _pullKnob.MouseLeftButtonUp += OnPullUp;
                Children.Add(_pullKnob);

                if (!isLocked && onCollapseIdleBar != null)
                {
                    var foldBtn = OrchardTheme.CreateBareButton(
                        new Border
                        {
                            Width = 19,
                            Height = 19,
                            CornerRadius = new CornerRadius(9.5),
                            Background = OrchardTheme.Brush(palette.Card, 0.78),
                            BorderBrush = OrchardTheme.Brush(palette.Line),
                            BorderThickness = new Thickness(0.8),
                            Child = OrchardTheme.CreateVectorIcon(VectorIconKind.CloseX, 8.2, palette.InkFaint, 1.8)
                        },
                        "收起专注拉链舱（可随时从下方工具栏「专注」重新唤出）",
                        onClick: onCollapseIdleBar);
                    foldBtn.HorizontalAlignment = HorizontalAlignment.Right;
                    foldBtn.VerticalAlignment = VerticalAlignment.Center;
                    foldBtn.Margin = new Thickness(0, 0, 6, 0);
                    Children.Add(foldBtn);
                }
            }

            public void UpdateFocusTick(int remainingSeconds, int durationMinutes, string? boundTaskTitle)
            {
                string countdown = $"{remainingSeconds / 60:D2}:{remainingSeconds % 60:D2}";
                _countdownTb.Text = $"专注 · {countdown}";
                AutomationProperties.SetName(
                    this,
                    _isLocked
                        ? $"番茄专注封签中，剩余 {countdown}，点击结束"
                        : $"拉上黄铜封签，开启 {durationMinutes} 分钟番茄专注");
            }

            protected override Size ArrangeOverride(Size finalSize)
            {
                var arranged = base.ArrangeOverride(finalSize);
                LayoutZipperGeometry(finalSize.Width, finalSize.Height);
                return arranged;
            }

            private void LayoutZipperGeometry(double width, double height)
            {
                double w = Math.Max(150, width);
                double h = Math.Max(24, height);
                double travel = Math.Max(1, w - PullWidth - 13);
                double zipperX = 5 + _progress * travel;
                _pullTranslate.X = _progress * travel;

                double closedWidth = _progress >= 0.98 ? w : Math.Clamp(zipperX + PullWidth * 0.5, 0, w);
                _closedLinenOverlay.Clip = new RectangleGeometry(new Rect(0, 0, closedWidth, h));

                double badgeMaskWidth = Math.Clamp(zipperX - 4, 0, w);
                _badgeClipHost.Clip = new RectangleGeometry(new Rect(0, 0, badgeMaskWidth, h));

                // 重绘咬合黄铜链齿
                _teethCanvas.Children.Clear();
                double midY = h * 0.5;
                double sliderCenter = zipperX + PullWidth * 0.45;
                var brassLight = OrchardTheme.HexBrush("#F3D999");
                var brassDeep = OrchardTheme.HexBrush("#B89047");

                double x = 12;
                int idx = 0;
                while (x < w - 12)
                {
                    double dist = x - sliderCenter;
                    if (dist > 0 && _progress >= 0.98)
                    {
                        x += 3.6;
                        idx++;
                        continue;
                    }
                    double spread = dist <= 0 ? 0 : Math.Min(1.0, dist / 26.0) * (h * 0.30);
                    bool isTop = (idx % 2) == 0;
                    double ty = isTop ? (midY - 2.1 - spread) : (midY + 0.3 + spread);

                    var tooth = new Border
                    {
                        Width = 2.6,
                        Height = 2.0,
                        CornerRadius = new CornerRadius(0.6),
                        Background = isTop ? brassLight : brassDeep
                    };
                    Canvas.SetLeft(tooth, x);
                    Canvas.SetTop(tooth, ty);
                    _teethCanvas.Children.Add(tooth);

                    x += 3.6;
                    idx++;
                }
            }

            private void OnPullDown(object sender, MouseButtonEventArgs e)
            {
                _dragging = true;
                _dragStart = e.GetPosition(this);
                _pullKnob.CaptureMouse();
                e.Handled = true;
            }

            private void OnPullMove(object sender, MouseEventArgs e)
            {
                if (!_dragging) return;
                double w = Math.Max(150, ActualWidth);
                double travel = Math.Max(1, w - PullWidth - 13);
                double baseX = _isLocked ? travel : 0;
                double dx = e.GetPosition(this).X - _dragStart.X;
                _progress = Math.Clamp((baseX + dx) / travel, 0, 1);
                LayoutZipperGeometry(w, ActualHeight);
            }

            private void OnPullUp(object sender, MouseButtonEventArgs e)
            {
                if (!_dragging) return;
                _dragging = false;
                _pullKnob.ReleaseMouseCapture();
                e.Handled = true;

                double moved = Math.Abs(e.GetPosition(this).X - _dragStart.X);
                bool nextLocked = moved < 4.0 ? !_isLocked : (_progress >= 0.55);
                _progress = nextLocked ? 1.0 : 0.0;
                LayoutZipperGeometry(ActualWidth, ActualHeight);
                if (nextLocked != _isLocked)
                    _onToggleLock(nextLocked);
            }

            private static FrameworkElement BuildBrassZipperPull(double width, double height)
            {
                var row = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };

                var bodyGrad = new LinearGradientBrush
                {
                    StartPoint = new Point(0, 0),
                    EndPoint = new Point(0, 1),
                    GradientStops = new GradientStopCollection
                    {
                        new GradientStop(OrchardTheme.Hex("#F8E5B4"), 0.0),
                        new GradientStop(OrchardTheme.Hex("#C79D52"), 0.55),
                        new GradientStop(OrchardTheme.Hex("#9B7432"), 1.0)
                    }
                };

                var body = new Border
                {
                    Width = width * 0.62,
                    Height = height,
                    CornerRadius = new CornerRadius(4.5),
                    Background = bodyGrad,
                    BorderBrush = OrchardTheme.Brush(Colors.White, 0.6),
                    BorderThickness = new Thickness(0.8),
                    Child = new Border
                    {
                        Width = 2.2,
                        Height = height * 0.48,
                        CornerRadius = new CornerRadius(1.1),
                        Background = OrchardTheme.HexBrush("#5E4319"),
                        HorizontalAlignment = HorizontalAlignment.Center,
                        VerticalAlignment = VerticalAlignment.Center
                    }
                };
                row.Children.Add(body);

                row.Children.Add(new Border
                {
                    Width = width * 0.34,
                    Height = height * 0.52,
                    CornerRadius = new CornerRadius(4),
                    BorderBrush = OrchardTheme.HexBrush("#DFBA70"),
                    BorderThickness = new Thickness(2),
                    VerticalAlignment = VerticalAlignment.Center,
                    Margin = new Thickness(1, 0, 0, 0)
                });

                return new Border
                {
                    Child = row,
                    Effect = new DropShadowEffect
                    {
                        Color = Colors.Black,
                        Opacity = 0.28,
                        BlurRadius = 3,
                        ShadowDepth = 1.2
                    }
                };
            }
        }

        // =====================================================================
        // 04. 半透明磨砂宣纸果袋「悬停扇形探卡」分类栏（与选中日任务严格同源计数）
        // =====================================================================
        public static FrameworkElement CreateFrostedBasketPocketBar(
            IReadOnlyDictionary<FruitKind, int> countsByFruit,
            int totalTaskCount,
            WorkspaceCoordinator.BasketFilter activeFilter,
            OrchardPalette palette,
            Func<FruitKind, List<TaskItem>> previewProvider,
            Action<WorkspaceCoordinator.BasketFilter> onSelectFilter,
            FrameworkElement? cardRootForCoord = null,
            Action<WorkspaceCoordinator.BasketFilter, double, double>? onSelectFilterWithOrigin = null,
            StickerDragSessionWpf? dragSession = null)
        {
            var barGrid = new Grid { Height = 28 };
            barGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            for (int i = 0; i < 4; i++)
                barGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

            static (double Nx, double Ny) ComputeElementNormCenter(FrameworkElement el, FrameworkElement? root, double fallbackX)
            {
                if (root != null && el.IsLoaded && root.ActualWidth > 20 && root.ActualHeight > 20)
                {
                    try
                    {
                        var pt = el.TranslatePoint(new Point(el.ActualWidth * 0.5, el.ActualHeight * 0.5), root);
                        return (
                            Math.Clamp(pt.X / root.ActualWidth, 0.06, 0.94),
                            Math.Clamp(pt.Y / root.ActualHeight, 0.08, 0.92));
                    }
                    catch { }
                }
                return (fallbackX, 0.48);
            }

            // Column 0: 「全部」总签卡
            bool allSelected = activeFilter.IsAll;
            var allRow = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                VerticalAlignment = VerticalAlignment.Center
            };
            allRow.Children.Add(new TextBlock
            {
                Text = "全部",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 11,
                FontWeight = allSelected ? FontWeights.SemiBold : FontWeights.Medium,
                Foreground = OrchardTheme.Brush(allSelected ? palette.OnBrand : palette.InkSoft),
                VerticalAlignment = VerticalAlignment.Center
            });
            if (totalTaskCount > 0)
            {
                allRow.Children.Add(new TextBlock
                {
                    Text = totalTaskCount.ToString(CultureInfo.InvariantCulture),
                    FontFamily = OrchardTheme.MonoFont,
                    FontSize = 10,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(allSelected ? palette.OnBrand : palette.InkSoft, 0.88),
                    Margin = new Thickness(3, 0, 0, 0),
                    VerticalAlignment = VerticalAlignment.Center
                });
            }

            var allCard = new Border
            {
                Height = 28,
                CornerRadius = new CornerRadius(OrchardRadius.S),
                Background = OrchardTheme.Brush(allSelected ? palette.Brand : palette.Card, allSelected ? 1.0 : 0.78),
                BorderBrush = OrchardTheme.Brush(allSelected ? palette.Brand : palette.Line),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(8, 0, 8, 0),
                Margin = new Thickness(0, 0, 4, 0),
                Child = allRow
            };
            var allBtn = OrchardTheme.CreateBareButton(
                allCard,
                $"全部果篮，待办 {totalTaskCount} 项",
                onClick: () =>
                {
                    var (nx, ny) = ComputeElementNormCenter(allCard, cardRootForCoord, 0.12);
                    if (onSelectFilterWithOrigin != null)
                        onSelectFilterWithOrigin(WorkspaceCoordinator.BasketFilter.All, nx, ny);
                    else
                        onSelectFilter(WorkspaceCoordinator.BasketFilter.All);
                });
            Grid.SetColumn(allBtn, 0);
            barGrid.Children.Add(allBtn);

            // Columns 1..4: 四果半透明磨砂果袋
            for (int idx = 0; idx < FruitKindExtensions.All.Length; idx++)
            {
                var fruit = FruitKindExtensions.All[idx];
                int capturedIdx = idx;
                int count = countsByFruit.TryGetValue(fruit, out int c) ? c : 0;
                bool isSelected = !activeFilter.IsAll && activeFilter.Fruit == fruit;
                var previews = previewProvider(fruit);

                var pocket = BuildSingleFrostedPocket(
                    fruit,
                    count,
                    isSelected,
                    palette,
                    previews,
                    isLastColumn: idx == 3,
                    dragSession: dragSession,
                    onClickWithElement: el =>
                    {
                        var nextFilter = isSelected
                            ? WorkspaceCoordinator.BasketFilter.All
                            : WorkspaceCoordinator.BasketFilter.FromFruit(fruit);
                        var (nx, ny) = ComputeElementNormCenter(el, cardRootForCoord, 0.28 + capturedIdx * 0.20);
                        if (onSelectFilterWithOrigin != null)
                            onSelectFilterWithOrigin(nextFilter, nx, ny);
                        else
                            onSelectFilter(nextFilter);
                    });

                Grid.SetColumn(pocket, idx + 1);
                barGrid.Children.Add(pocket);
            }

            return barGrid;
        }

        private static FrameworkElement BuildSingleFrostedPocket(
            FruitKind fruit,
            int count,
            bool isSelected,
            OrchardPalette palette,
            List<TaskItem> previewTasks,
            bool isLastColumn,
            StickerDragSessionWpf? dragSession,
            Action<FrameworkElement> onClickWithElement)
        {
            var pocketInner = new Grid();

            // 顶唇半透明高光线
            pocketInner.Children.Add(new Border
            {
                Height = 1.0,
                CornerRadius = new CornerRadius(0.5),
                Background = OrchardTheme.Brush(Colors.White, palette.IsDark ? 0.06 : 0.62),
                VerticalAlignment = VerticalAlignment.Top,
                Margin = new Thickness(6, 1.5, 6, 0),
                IsHitTestVisible = false
            });

            var contentRow = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center
            };

            // 严守 AGENTS.md：标签位的果子一律实色 Flat（哪怕计数是 0）
            contentRow.Children.Add(FruitVectorRenderer.CreateFruitEmblem(
                fruit, 14, FruitVisualMode.Flat, palette, solo: true));

            contentRow.Children.Add(new TextBlock
            {
                Text = fruit.Label(),
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 10.5,
                FontWeight = isSelected ? FontWeights.SemiBold : FontWeights.Medium,
                Foreground = OrchardTheme.Brush(isSelected ? palette.Ink : palette.InkSoft),
                Margin = new Thickness(3.5, 0, 0, 0),
                VerticalAlignment = VerticalAlignment.Center
            });

            if (count > 0)
            {
                Color countColor = fruit == FruitKind.Lemon
                    ? palette.FruitCat(FruitKind.Lemon)
                    : (isSelected ? palette.Ink : palette.InkFaint);
                contentRow.Children.Add(new TextBlock
                {
                    Text = count.ToString(CultureInfo.InvariantCulture),
                    FontFamily = OrchardTheme.MonoFont,
                    FontSize = 9.5,
                    FontWeight = FontWeights.Bold,
                    Foreground = OrchardTheme.Brush(countColor),
                    Margin = new Thickness(3, 0, 0, 0),
                    VerticalAlignment = VerticalAlignment.Center
                });
            }
            pocketInner.Children.Add(contentRow);

            var pocketBorder = new Border
            {
                Height = 28,
                CornerRadius = new CornerRadius(OrchardRadius.S),
                Background = isSelected
                    ? OrchardTheme.Brush(palette.FruitTone(fruit))
                    : OrchardTheme.Brush(palette.Card, 0.74),
                BorderBrush = OrchardTheme.Brush(isSelected ? palette.FruitCat(fruit) : palette.Line),
                BorderThickness = new Thickness(isSelected ? 1.25 : 1.0),
                Padding = new Thickness(4, 0, 4, 0),
                Margin = new Thickness(0, 0, isLastColumn ? 0 : 4, 0),
                Child = pocketInner
            };
            dragSession?.RegisterBasketPocket(fruit, pocketBorder, palette.FruitCat(fruit));

            Popup? fanPopup = null;
            if (previewTasks.Count > 0)
            {
                fanPopup = new Popup
                {
                    AllowsTransparency = true,
                    PlacementTarget = pocketBorder,
                    Placement = PlacementMode.Top,
                    HorizontalOffset = fruit == FruitKind.Lemon ? -28 : (fruit == FruitKind.Tanghulu ? 8 : 0),
                    VerticalOffset = -4,
                    IsHitTestVisible = false,
                    StaysOpen = true,
                    Child = BuildFanOutCardsVisual(fruit, previewTasks, palette)
                };
            }

            pocketBorder.MouseEnter += (_, _) =>
            {
                if (!isSelected)
                {
                    pocketBorder.Background = OrchardTheme.Brush(palette.Card, 0.95);
                    pocketBorder.BorderBrush = OrchardTheme.Brush(palette.LineStrong);
                }
                if (fanPopup != null) fanPopup.IsOpen = true;
            };

            pocketBorder.MouseLeave += (_, _) =>
            {
                if (!isSelected)
                {
                    pocketBorder.Background = OrchardTheme.Brush(palette.Card, 0.74);
                    pocketBorder.BorderBrush = OrchardTheme.Brush(palette.Line);
                }
                if (fanPopup != null) fanPopup.IsOpen = false;
            };
            pocketBorder.Unloaded += (_, _) =>
            {
                if (fanPopup != null) fanPopup.IsOpen = false;
            };

            return OrchardTheme.CreateBareButton(
                pocketBorder,
                $"{fruit.Label()}果篮，待办 {count} 项",
                onClick: () =>
                {
                    if (fanPopup != null) fanPopup.IsOpen = false;
                    onClickWithElement(pocketBorder);
                });
        }

        private static FrameworkElement BuildFanOutCardsVisual(
            FruitKind fruit,
            List<TaskItem> tasks,
            OrchardPalette palette)
        {
            double[] angles = fruit == FruitKind.Lemon ? new[] { -10.0, -3.5, 3.0 } : new[] { -7.5, 0.0, 7.5 };
            double[] dxArr = fruit == FruitKind.Lemon ? new[] { -12.0, -4.0, 3.0 } : new[] { -9.0, 0.0, 9.0 };

            var arena = new Grid { Width = 148, Height = 62, IsHitTestVisible = false };
            var shown = tasks.Take(3).ToList();
            for (int idx = shown.Count - 1; idx >= 0; idx--)
            {
                var item = shown[idx];
                var row = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
                row.Children.Add(new Ellipse
                {
                    Width = 4.5,
                    Height = 4.5,
                    Fill = OrchardTheme.Brush(palette.FruitFill(fruit)),
                    VerticalAlignment = VerticalAlignment.Center,
                    Margin = new Thickness(0, 0, 4, 0)
                });
                row.Children.Add(new TextBlock
                {
                    Text = item.Title,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 9.5,
                    FontWeight = FontWeights.Medium,
                    Foreground = OrchardTheme.Brush(palette.Ink),
                    TextTrimming = TextTrimming.CharacterEllipsis,
                    MaxWidth = 92
                });

                var tg = new TransformGroup();
                tg.Children.Add(new RotateTransform(angles[Math.Min(2, idx)]));
                tg.Children.Add(new TranslateTransform(dxArr[Math.Min(2, idx)], -idx * 5.5));

                var cardFill = new LinearGradientBrush
                {
                    StartPoint = new Point(0, 0),
                    EndPoint = new Point(1, 1),
                    GradientStops = new GradientStopCollection
                    {
                        new GradientStop(OrchardTheme.WithAlpha(palette.CardRaised, 0.98), 0.0),
                        new GradientStop(OrchardTheme.Hex(palette.IsDark ? "#3A3226" : "#FFF8E3", 0.98), 0.50),
                        new GradientStop(OrchardTheme.WithAlpha(palette.CardRaised, 0.98), 1.0)
                    }
                };

                var miniCard = new Border
                {
                    Width = 116,
                    CornerRadius = new CornerRadius(6),
                    Background = cardFill,
                    BorderBrush = OrchardTheme.Brush(palette.FruitCat(fruit), 0.48),
                    BorderThickness = new Thickness(0.9),
                    Padding = new Thickness(7, 4, 7, 4),
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Bottom,
                    Margin = new Thickness(0, 0, 0, 6),
                    RenderTransformOrigin = new Point(0.5, 1.0),
                    RenderTransform = tg,
                    Effect = new DropShadowEffect
                    {
                        Color = Colors.Black,
                        Opacity = palette.IsDark ? 0.42 : 0.16,
                        BlurRadius = 6,
                        ShadowDepth = 2
                    },
                    Child = row
                };
                arena.Children.Add(miniCard);
            }
            return arena;
        }

        // =====================================================================
        // 05. 昼 · 宣纸 / 夜 · 炉火 / 窗 · 琉璃「元素辉光主题胶囊」
        // =====================================================================
        public static FrameworkElement CreateElementalThemeSwitcher(
            WorkspaceCoordinator.ThemeStyle current,
            OrchardPalette palette,
            Action<WorkspaceCoordinator.ThemeStyle> onSelect,
            Action<WorkspaceCoordinator.ThemeStyle, double>? onSelectWithOrigin = null)
        {
            var row = new WrapPanel { Orientation = Orientation.Horizontal };
            WorkspaceCoordinator.ThemeStyle[] styles =
            {
                WorkspaceCoordinator.ThemeStyle.SolarPaper,
                WorkspaceCoordinator.ThemeStyle.MorningGlass,
                WorkspaceCoordinator.ThemeStyle.BambooGrove,
                WorkspaceCoordinator.ThemeStyle.FestiveGilded,
                WorkspaceCoordinator.ThemeStyle.EmberNight,
                WorkspaceCoordinator.ThemeStyle.IndigoStarlight
            };

            for (int sIdx = 0; sIdx < styles.Length; sIdx++)
            {
                var captured = styles[sIdx];
                double approxOriginX = 0.18 + sIdx * 0.22;
                bool active = current == captured;

                var tp = OrchardPalette.Resolve(captured);
                Color bgCol = !active ? palette.TrayBg : tp.Bg;
                Color iconCol = !active ? palette.InkFaint : tp.Brand;
                Color textCol = !active ? palette.InkSoft : tp.Ink;
                Color borderCol = !active ? palette.Line : tp.Brand;

                VectorIconKind iconKind = captured switch
                {
                    WorkspaceCoordinator.ThemeStyle.SolarPaper => VectorIconKind.SunDay,
                    WorkspaceCoordinator.ThemeStyle.EmberNight => VectorIconKind.MoonStars,
                    _ => VectorIconKind.SparkleGlass
                };

                var pillGrid = new Grid();

                var labelStack = new StackPanel
                {
                    Orientation = Orientation.Horizontal,
                    VerticalAlignment = VerticalAlignment.Center,
                    Margin = new Thickness(8, 0, 8, 0)
                };
                labelStack.Children.Add(OrchardTheme.CreateVectorIcon(iconKind, 11, iconCol));
                labelStack.Children.Add(new TextBlock
                {
                    Text = captured.ThemeTitle(),
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10.5,
                    FontWeight = active ? FontWeights.SemiBold : FontWeights.Medium,
                    Foreground = OrchardTheme.Brush(textCol),
                    Margin = new Thickness(4, 0, 0, 0),
                    VerticalAlignment = VerticalAlignment.Center
                });
                pillGrid.Children.Add(labelStack);

                var pillBorder = new Border
                {
                    Height = 25,
                    CornerRadius = new CornerRadius(12.5),
                    Background = OrchardTheme.Brush(bgCol),
                    BorderBrush = OrchardTheme.Brush(borderCol),
                    BorderThickness = new Thickness(1),
                    Margin = new Thickness(0, 0, 6, 0),
                    Child = pillGrid
                };

                var btn = OrchardMotionHelpers.AttachMagneticPull(
                    OrchardTheme.CreateBareButton(
                        pillBorder,
                        $"主题：{captured.ThemeTitle()}",
                        onClick: () =>
                        {
                            if (onSelectWithOrigin != null)
                                onSelectWithOrigin(captured, approxOriginX);
                            else
                                onSelect(captured);
                        }),
                    0.18, 2.2);
                row.Children.Add(btn);
            }

            return row;
        }

        // =====================================================================
        // 06. 手撕微卷台历日牌 + 二十四节气篆印
        // =====================================================================
        public static FrameworkElement CreateTearOffDayBadge(
            string dayYmd,
            bool isToday,
            SolarAlmanac.AlmanacSnapshot? almanac,
            OrchardPalette palette,
            Action onTapToday,
            int unlockedSealCount = 0,
            Action? onTapSolarTerm = null,
            bool showPhenology = true)
        {
            int dayNum = 17;
            int monthIdx = 12;
            if (TimeZoneHelper.ParseYmd(dayYmd) is var (_, m, d))
            {
                monthIdx = m;
                dayNum = d;
            }
            string[] cnMonths = { "一月", "二月", "三月", "四月", "五月", "六月", "七月", "八月", "九月", "十月", "十一月", "十二月" };
            string[] cnWeeks = { "周日", "周一", "周二", "周三", "周四", "周五", "周六" };
            int dow = TimeZoneHelper.Weekday0Sun(dayYmd);
            string monthWeekText = $"{cnMonths[Math.Clamp(monthIdx - 1, 0, 11)]}·{cnWeeks[Math.Clamp(dow, 0, 6)]}";

            var rootRow = new Grid
            {
                VerticalAlignment = VerticalAlignment.Center
            };
            rootRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            rootRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

            // 左侧 38x34 双孔手撕台历牌
            var calPageStack = new StackPanel { Orientation = Orientation.Vertical };

            var topBarGrid = new Grid { Width = 38, Height = 9 };
            topBarGrid.Children.Add(new Border
            {
                CornerRadius = new CornerRadius(6.5, 6.5, 0, 0),
                Background = OrchardTheme.Brush(isToday ? palette.Brand : palette.LineStrong)
            });
            var holesRow = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center
            };
            holesRow.Children.Add(new Ellipse { Width = 3, Height = 3, Fill = OrchardTheme.Brush(palette.Bg), Margin = new Thickness(0, 0, 6.5, 0) });
            holesRow.Children.Add(new Ellipse { Width = 3, Height = 3, Fill = OrchardTheme.Brush(palette.Bg), Margin = new Thickness(6.5, 0, 0, 0) });
            topBarGrid.Children.Add(holesRow);
            calPageStack.Children.Add(topBarGrid);

            calPageStack.Children.Add(new Border
            {
                Width = 38,
                Height = 25,
                CornerRadius = new CornerRadius(0, 0, 6.5, 6.5),
                Background = OrchardTheme.Brush(palette.CardRaised),
                Child = new TextBlock
                {
                    Text = dayNum.ToString(CultureInfo.InvariantCulture),
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 17.5,
                    FontWeight = FontWeights.Bold,
                    Foreground = OrchardTheme.Brush(palette.Ink),
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center
                }
            });

            var calCard = new Border
            {
                Width = 38,
                Height = 34,
                CornerRadius = new CornerRadius(7),
                BorderBrush = OrchardTheme.Brush(isToday ? palette.Brand : palette.LineStrong, isToday ? 0.65 : 1.0),
                BorderThickness = new Thickness(1),
                Child = calPageStack,
                Effect = new DropShadowEffect
                {
                    Color = Colors.Black,
                    Opacity = palette.IsDark ? 0.30 : 0.08,
                    BlurRadius = 4,
                    ShadowDepth = 1.5
                }
            };

            var calBtn = OrchardTheme.CreateBareButton(
                calCard,
                isToday ? "今日台历签" : "点击撕回今天",
                $"{monthWeekText} {dayNum} 日",
                onTapToday);
            Grid.SetColumn(calBtn, 0);
            rootRow.Children.Add(calBtn);

            // 右侧月份星期 + 节气七十二候篆印
            var infoCol = new StackPanel
            {
                Orientation = Orientation.Vertical,
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(6.5, 0, 3, 0)
            };

            var topLine = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            topLine.Children.Add(new TextBlock
            {
                Text = monthWeekText,
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 11.5,
                FontWeight = FontWeights.SemiBold,
                Foreground = OrchardTheme.Brush(palette.Ink),
                VerticalAlignment = VerticalAlignment.Center
            });

            if (!isToday)
            {
                var backPill = new Border
                {
                    CornerRadius = new CornerRadius(7),
                    Background = OrchardTheme.Brush(palette.BrandSoft),
                    Padding = new Thickness(5, 1, 5, 1),
                    Margin = new Thickness(4, 0, 0, 0),
                    Child = new TextBlock
                    {
                        Text = "回今天",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 9.5,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = OrchardTheme.Brush(palette.Brand)
                    }
                };
                topLine.Children.Add(OrchardTheme.CreateBareButton(backPill, "回到今天", onClick: onTapToday));
            }
            infoCol.Children.Add(topLine);

            if (almanac != null)
            {
                var almRow = new Grid
                {
                    Margin = new Thickness(0, 2, 0, 0)
                };
                almRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                almRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

                string sealLabel = unlockedSealCount > 0
                    ? $"{almanac.CurrentTerm}·{almanac.PentadOrder} 印{unlockedSealCount}"
                    : $"{almanac.CurrentTerm}·{almanac.PentadOrder}";

                Color sealFg = almanac.IsExactTermDay ? palette.OnBrand : palette.Brand;
                var sealInner = new StackPanel
                {
                    Orientation = Orientation.Horizontal,
                    VerticalAlignment = VerticalAlignment.Center
                };
                sealInner.Children.Add(new TextBlock
                {
                    Text = sealLabel,
                    FontFamily = OrchardTheme.SerifFont,
                    FontSize = 9.4,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(sealFg),
                    VerticalAlignment = VerticalAlignment.Center
                });
                if (onTapSolarTerm != null)
                {
                    var chev = OrchardTheme.CreateVectorIcon(VectorIconKind.ChevronRight, 7.5, sealFg, 2.0);
                    chev.Margin = new Thickness(2.5, 0, 0, 0);
                    sealInner.Children.Add(chev);
                }

                var sealChip = new Border
                {
                    CornerRadius = new CornerRadius(4),
                    Background = OrchardTheme.Brush(almanac.IsExactTermDay ? palette.Brand : palette.BrandSoft),
                    BorderBrush = OrchardTheme.Brush(palette.Brand, 0.36),
                    BorderThickness = new Thickness(0.85),
                    Padding = new Thickness(4.5, 1.2, 4.2, 1.2),
                    Child = sealInner
                };

                FrameworkElement sealHost;
                if (onTapSolarTerm != null)
                {
                    sealChip.MouseEnter += (_, _) =>
                    {
                        sealChip.BorderBrush = OrchardTheme.Brush(palette.Brand, 0.85);
                    };
                    sealChip.MouseLeave += (_, _) =>
                    {
                        sealChip.BorderBrush = OrchardTheme.Brush(palette.Brand, 0.36);
                    };
                    var termBtn = OrchardTheme.CreateBareButton(
                        sealChip,
                        $"掀开「四时印谱 · 二十四节气藏印匣」（已解锁 {unlockedSealCount}/24 枚）",
                        onClick: onTapSolarTerm);
                    Grid.SetColumn(termBtn, 0);
                    almRow.Children.Add(termBtn);
                    sealHost = termBtn;
                }
                else
                {
                    Grid.SetColumn(sealChip, 0);
                    almRow.Children.Add(sealChip);
                    sealHost = sealChip;
                }

                if (showPhenology && !string.IsNullOrWhiteSpace(almanac.Phenology))
                {
                    var phenoTb = new TextBlock
                    {
                        Text = almanac.Phenology,
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 10,
                        FontWeight = FontWeights.Medium,
                        Foreground = OrchardTheme.Brush(palette.InkFaint),
                        Margin = new Thickness(5, 0, 0, 0),
                        VerticalAlignment = VerticalAlignment.Center,
                        TextTrimming = TextTrimming.None
                    };
                    Grid.SetColumn(phenoTb, 1);
                    almRow.Children.Add(phenoTb);

                    // 像素级防残字：当右侧工具栏挤占导致物候区不足以完整容纳三字物候（< 44px）时整体优雅隐去，绝不留下 "荔." / ".." 残斑
                    almRow.SizeChanged += (_, _) =>
                    {
                        double remaining = almRow.ActualWidth - sealHost.ActualWidth;
                        phenoTb.Visibility = remaining >= 44.0 ? Visibility.Visible : Visibility.Collapsed;
                    };
                }
                infoCol.Children.Add(almRow);
            }

            Grid.SetColumn(infoCol, 1);
            rootRow.Children.Add(infoCol);
            return rootRow;
        }

        // =====================================================================
        // 07. 机械棘轮调时旋钮（支持鼠标拖拽与滚轮步进调节）
        // =====================================================================
        public static FrameworkElement CreateHapticTimeDial(
            int minutesValue,
            OrchardPalette palette,
            Action<int> onChangeMinutes,
            int minVal = 5,
            int maxVal = 90,
            int step = 5)
        {
            var row = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                VerticalAlignment = VerticalAlignment.Center,
                ToolTip = "拖动旋钮或滚动鼠标滚轮调节专注分钟数"
            };

            var dialCanvas = new Canvas
            {
                Width = 30,
                Height = 30,
                Cursor = Cursors.SizeNS,
                Background = Brushes.Transparent
            };

            var bgCircle = new Ellipse
            {
                Width = 30,
                Height = 30,
                Fill = new LinearGradientBrush(
                    OrchardTheme.Hex(palette.IsDark ? "#353029" : "#FAF6EE"),
                    OrchardTheme.Hex(palette.IsDark ? "#1E1A16" : "#E5DDD0"),
                    new Point(0, 0),
                    new Point(1, 1)),
                Stroke = OrchardTheme.Brush(palette.LineStrong),
                StrokeThickness = 1
            };
            dialCanvas.Children.Add(bgCircle);

            double cx = 15, cy = 15, outerR = 12.5, innerR = 10.0;
            var tickBrush = OrchardTheme.Brush(palette.InkFaint, 0.55);
            for (int i = 0; i <= 12; i++)
            {
                double rad = (-135.0 + i * 22.5) * Math.PI / 180.0;
                double cos = Math.Cos(rad);
                double sin = Math.Sin(rad);
                dialCanvas.Children.Add(new Line
                {
                    X1 = cx + cos * innerR,
                    Y1 = cy + sin * innerR,
                    X2 = cx + cos * outerR,
                    Y2 = cy + sin * outerR,
                    Stroke = tickBrush,
                    StrokeThickness = 1
                });
            }

            var pointerRotate = new RotateTransform(ComputeAngle(minutesValue, minVal, maxVal), 15, 15);
            var pointer = new Border
            {
                Width = 2.4,
                Height = 7.2,
                CornerRadius = new CornerRadius(1.2),
                Background = OrchardTheme.Brush(palette.Brand)
            };
            Canvas.SetLeft(pointer, 15 - 1.2);
            Canvas.SetTop(pointer, 4.0);
            var pointerHost = new Canvas
            {
                Width = 30,
                Height = 30,
                RenderTransform = pointerRotate
            };
            pointerHost.Children.Add(pointer);
            dialCanvas.Children.Add(pointerHost);

            var label = new TextBlock
            {
                Text = $"{minutesValue}m",
                FontFamily = OrchardTheme.MonoFont,
                FontSize = 11.5,
                FontWeight = FontWeights.Bold,
                Foreground = OrchardTheme.Brush(palette.Ink),
                Width = 34,
                Margin = new Thickness(8, 0, 0, 0),
                VerticalAlignment = VerticalAlignment.Center
            };

            int curMinutes = minutesValue;
            bool dragging = false;
            Point dragStart = default;
            int startVal = minutesValue;

            void ApplyMinutes(int raw)
            {
                int snapped = Math.Clamp((raw / step) * step, minVal, maxVal);
                if (snapped == curMinutes) return;
                curMinutes = snapped;
                pointerRotate.Angle = ComputeAngle(curMinutes, minVal, maxVal);
                label.Text = $"{curMinutes}m";
                onChangeMinutes(curMinutes);
            }

            dialCanvas.MouseLeftButtonDown += (_, e) =>
            {
                dragging = true;
                dragStart = e.GetPosition(dialCanvas);
                startVal = curMinutes;
                dialCanvas.CaptureMouse();
                e.Handled = true;
            };
            dialCanvas.MouseMove += (_, e) =>
            {
                if (!dragging) return;
                var pos = e.GetPosition(dialCanvas);
                int deltaSteps = (int)((-(pos.Y - dragStart.Y) + (pos.X - dragStart.X)) / 10.0);
                ApplyMinutes(startVal + deltaSteps * step);
            };
            dialCanvas.MouseLeftButtonUp += (_, e) =>
            {
                if (!dragging) return;
                dragging = false;
                dialCanvas.ReleaseMouseCapture();
                e.Handled = true;
            };
            dialCanvas.MouseWheel += (_, e) =>
            {
                ApplyMinutes(curMinutes + (e.Delta > 0 ? step : -step));
                e.Handled = true;
            };

            row.Children.Add(dialCanvas);
            row.Children.Add(label);
            return row;
        }

        private static double ComputeAngle(int val, int minVal, int maxVal)
        {
            double span = Math.Max(1, maxVal - minVal);
            double norm = Math.Clamp((val - minVal) / span, 0, 1);
            return -135.0 + norm * 270.0;
        }
    }
}
