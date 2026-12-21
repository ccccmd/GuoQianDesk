using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Effects;
using System.Windows.Shapes;
using System.Windows.Threading;
using GuoQianDesk.Core.Models;

namespace GuoQianDesk.Windows.Views
{
    public enum FruitVisualMode
    {
        Line, // 未做：淡果色填充 + 文字安全果色描边（绝不用纯无色空心圈）
        Flat  // 已完成或标签/筛选展示位：饱和实色 + 糖衣高光/缝线/割纹/果叶（哪怕计数为 0）
    }

    /// <summary>
    /// 「四果铺」纯几何矢量渲染器（1:1 复刻 `Fruit.tsx` 与 macOS `FruitEmblemCanvas.swift` / `ProgressSkewerView.swift`）。
    /// 全站零水果 Emoji，严格执行 `AGENTS.md` 四果画法、墨印方章与四槽立体竹签规范。
    /// </summary>
    public static class FruitVectorRenderer
    {
        public static FrameworkElement CreateFruitEmblem(
            FruitKind kind,
            double size,
            FruitVisualMode mode,
            OrchardPalette palette,
            bool solo = false,
            bool tiny = false)
        {
            bool useSoloBerry = kind == FruitKind.Tanghulu && (tiny || solo || size <= 34.0);

            Color ff = palette.FruitFill(kind);
            Color ffd = palette.FruitDeep(kind);
            Color fc = palette.FruitCat(kind);

            Brush fillBrush = mode == FruitVisualMode.Flat
                ? OrchardTheme.Brush(ff)
                : OrchardTheme.Brush(ff, palette.IsDark ? 0.44 : 0.34);

            Color strokeColor = mode == FruitVisualMode.Flat
                ? ((tiny && palette.IsDark) ? ffd : palette.FruitLine)
                : fc;
            Brush strokeBrush = OrchardTheme.Brush(strokeColor);

            double mainStrokeWidth = tiny
                ? (mode == FruitVisualMode.Flat ? 2.5 : 2.3)
                : (mode == FruitVisualMode.Line ? (palette.IsDark ? 2.25 : 2.0) : 1.65);

            var canvas = new Canvas
            {
                Width = 48,
                Height = 48,
                ClipToBounds = false,
                IsHitTestVisible = false
            };

            switch (kind)
            {
                case FruitKind.Tanghulu:
                    if (useSoloBerry)
                        DrawTinyBerry(canvas, mode, tiny, palette, fillBrush, strokeBrush, mainStrokeWidth, ffd);
                    else
                        DrawTripleTanghulu(canvas, mode, palette, fillBrush, strokeBrush, mainStrokeWidth, ffd);
                    break;
                case FruitKind.Tennis:
                    DrawTennis(canvas, mode, tiny, palette, fillBrush, strokeBrush, mainStrokeWidth, fc);
                    break;
                case FruitKind.Bread:
                    DrawBread(canvas, mode, tiny, palette, fillBrush, strokeBrush, mainStrokeWidth, ffd, fc);
                    break;
                case FruitKind.Lemon:
                    DrawLemon(canvas, mode, tiny, palette, fillBrush, strokeBrush, mainStrokeWidth, ffd, fc);
                    break;
            }

            return new Viewbox
            {
                Width = size,
                Height = size,
                Stretch = Stretch.Uniform,
                Child = canvas,
                IsHitTestVisible = false
            };
        }

        private static void DrawTinyBerry(
            Canvas canvas,
            FruitVisualMode mode,
            bool tiny,
            OrchardPalette palette,
            Brush fill,
            Brush stroke,
            double strokeWidth,
            Color detail)
        {
            var stick = new Line
            {
                X1 = 24,
                Y1 = 2,
                X2 = 24,
                Y2 = 13,
                Stroke = mode == FruitVisualMode.Line ? stroke : OrchardTheme.Brush(palette.StickCore),
                StrokeThickness = 2.7,
                StrokeStartLineCap = PenLineCap.Round,
                StrokeEndLineCap = PenLineCap.Round
            };
            canvas.Children.Add(stick);

            var berry = new Ellipse
            {
                Width = 40,
                Height = 40,
                Fill = fill,
                Stroke = stroke,
                StrokeThickness = strokeWidth
            };
            Canvas.SetLeft(berry, 4);
            Canvas.SetTop(berry, 7);
            canvas.Children.Add(berry);

            if (mode == FruitVisualMode.Flat && !tiny)
            {
                var gloss = new Path
                {
                    Data = Geometry.Parse("M 9.93,23.49 A 14.5,14.5 0 0 1 18.10,13.75"),
                    Stroke = OrchardTheme.Brush(palette.FruitGloss, 0.88),
                    StrokeThickness = 2.1,
                    StrokeStartLineCap = PenLineCap.Round,
                    StrokeEndLineCap = PenLineCap.Round
                };
                canvas.Children.Add(gloss);

                AddDot(canvas, 17.7, 35.3, 2.6, OrchardTheme.Brush(detail, 0.55));
                AddDot(canvas, 26.6, 37.8, 2.0, OrchardTheme.Brush(detail, 0.55));
            }
        }

        private static void DrawTripleTanghulu(
            Canvas canvas,
            FruitVisualMode mode,
            OrchardPalette palette,
            Brush fill,
            Brush stroke,
            double strokeWidth,
            Color detail)
        {
            canvas.Children.Add(new Line
            {
                X1 = 24,
                Y1 = 2.5,
                X2 = 24,
                Y2 = 46,
                Stroke = OrchardTheme.Brush(palette.StickCore),
                StrokeThickness = 2.6,
                StrokeStartLineCap = PenLineCap.Round,
                StrokeEndLineCap = PenLineCap.Round
            });

            (double cy, double r)[] berries = { (11.6, 8.4), (24.0, 8.1), (36.2, 7.8) };
            foreach (var (cy, r) in berries)
            {
                var orb = new Ellipse
                {
                    Width = r * 2,
                    Height = r * 2,
                    Fill = fill,
                    Stroke = stroke,
                    StrokeThickness = strokeWidth
                };
                Canvas.SetLeft(orb, 24 - r);
                Canvas.SetTop(orb, cy - r);
                canvas.Children.Add(orb);

                if (mode == FruitVisualMode.Flat)
                {
                    double gr = r * 0.68;
                    double sx = 24 - gr * 0.96;
                    double sy = cy - gr * 0.25;
                    double ex = 24 - gr * 0.31;
                    double ey = cy - gr * 0.95;
                    canvas.Children.Add(new Path
                    {
                        Data = Geometry.Parse(string.Format(
                            CultureInfo.InvariantCulture,
                            "M {0:F2},{1:F2} A {2:F2},{2:F2} 0 0 1 {3:F2},{4:F2}",
                            sx, sy, gr, ex, ey)),
                        Stroke = OrchardTheme.Brush(palette.FruitGloss, 0.85),
                        StrokeThickness = 1.7,
                        StrokeStartLineCap = PenLineCap.Round,
                        StrokeEndLineCap = PenLineCap.Round
                    });
                    AddDot(canvas, 24 + r * 0.25, cy + r * 0.2, 1.7, OrchardTheme.Brush(detail, 0.5));
                }
            }
        }

        private static void DrawTennis(
            Canvas canvas,
            FruitVisualMode mode,
            bool tiny,
            OrchardPalette palette,
            Brush fill,
            Brush stroke,
            double strokeWidth,
            Color cat)
        {
            var ball = new Ellipse
            {
                Width = 40,
                Height = 40,
                Fill = fill,
                Stroke = stroke,
                StrokeThickness = strokeWidth
            };
            Canvas.SetLeft(ball, 4);
            Canvas.SetTop(ball, 4);
            canvas.Children.Add(ball);

            Brush seamBrush = mode == FruitVisualMode.Flat
                ? OrchardTheme.Brush(palette.FruitSeam)
                : OrchardTheme.Brush(cat, 0.75);
            double seamW = tiny ? 2.0 : 2.5;

            canvas.Children.Add(new Path
            {
                Data = Geometry.Parse("M 7.4,12 C 19.4,19.2 19.4,28.8 7.4,36"),
                Stroke = seamBrush,
                StrokeThickness = seamW,
                StrokeStartLineCap = PenLineCap.Round,
                StrokeEndLineCap = PenLineCap.Round
            });
            canvas.Children.Add(new Path
            {
                Data = Geometry.Parse("M 40.6,12 C 28.6,19.2 28.6,28.8 40.6,36"),
                Stroke = seamBrush,
                StrokeThickness = seamW,
                StrokeStartLineCap = PenLineCap.Round,
                StrokeEndLineCap = PenLineCap.Round
            });

            if (mode == FruitVisualMode.Flat && !tiny)
            {
                var gloss = new Ellipse
                {
                    Width = 12.4,
                    Height = 7.0,
                    Fill = OrchardTheme.Brush(palette.FruitGloss, 0.28),
                    RenderTransformOrigin = new Point(0.5, 0.5),
                    RenderTransform = new RotateTransform(-34)
                };
                Canvas.SetLeft(gloss, 16.6 - 6.2);
                Canvas.SetTop(gloss, 15.0 - 3.5);
                canvas.Children.Add(gloss);
            }
        }

        private static void DrawBread(
            Canvas canvas,
            FruitVisualMode mode,
            bool tiny,
            OrchardPalette palette,
            Brush fill,
            Brush stroke,
            double strokeWidth,
            Color detail,
            Color cat)
        {
            var sub = new Canvas { Width = 48, Height = 48 };
            var tg = new TransformGroup();
            tg.Children.Add(new ScaleTransform(1.15, 1.15));
            tg.Children.Add(new TranslateTransform(-3.6, -3.6));
            sub.RenderTransform = tg;

            sub.Children.Add(new Path
            {
                Data = Geometry.Parse("M 6.5,33.4 C 6.5,19.6 15.0,11.4 24.0,11.4 C 33.0,11.4 41.5,19.6 41.5,33.4 Q 41.5,37.0 37.4,37.0 L 10.6,37.0 Q 6.5,37.0 6.5,33.4 Z"),
                Fill = fill,
                Stroke = stroke,
                StrokeThickness = strokeWidth / 1.15,
                StrokeLineJoin = PenLineJoin.Round
            });

            Color crustBase = mode == FruitVisualMode.Flat ? palette.FruitCrust : OrchardTheme.WithAlpha(cat, 0.85);
            sub.Children.Add(new Path
            {
                Data = Geometry.Parse("M 13.6,25.4 C 17.4,18.8 23.6,15.6 29.6,16.2"),
                Stroke = OrchardTheme.Brush(crustBase),
                StrokeThickness = tiny ? 2.1 : 2.7,
                StrokeStartLineCap = PenLineCap.Round,
                StrokeEndLineCap = PenLineCap.Round
            });

            if (!tiny)
            {
                sub.Children.Add(new Path
                {
                    Data = Geometry.Parse("M 20.6,31.0 C 24.2,26.8 29.4,24.8 34.4,25.8"),
                    Stroke = OrchardTheme.Brush(crustBase, 0.82),
                    StrokeThickness = 2.1,
                    StrokeStartLineCap = PenLineCap.Round,
                    StrokeEndLineCap = PenLineCap.Round
                });
            }

            if (mode == FruitVisualMode.Flat && !tiny)
            {
                sub.Children.Add(new Line
                {
                    X1 = 10,
                    Y1 = 35.5,
                    X2 = 38,
                    Y2 = 35.5,
                    Stroke = OrchardTheme.Brush(detail, 0.45),
                    StrokeThickness = 1.2,
                    StrokeStartLineCap = PenLineCap.Round,
                    StrokeEndLineCap = PenLineCap.Round
                });
            }

            canvas.Children.Add(sub);
        }

        private static void DrawLemon(
            Canvas canvas,
            FruitVisualMode mode,
            bool tiny,
            OrchardPalette palette,
            Brush fill,
            Brush stroke,
            double strokeWidth,
            Color detail,
            Color cat)
        {
            var sub = new Canvas
            {
                Width = 48,
                Height = 48,
                RenderTransform = new RotateTransform(-28, 24, 24)
            };

            sub.Children.Add(new Path
            {
                Data = Geometry.Parse(
                    "M 5.4,25.0 Q 5.4,22.9 8.0,22.7 C 9.6,17.1 16.2,12.9 24.0,12.9 " +
                    "C 31.8,12.9 38.4,17.1 40.0,22.7 Q 42.6,22.9 42.6,25.0 Q 42.6,27.1 40.0,27.3 " +
                    "C 38.4,32.9 31.8,37.1 24.0,37.1 C 16.2,37.1 9.6,32.9 8.0,27.3 Q 5.4,27.1 5.4,25.0 Z"),
                Fill = fill,
                Stroke = stroke,
                StrokeThickness = strokeWidth,
                StrokeLineJoin = PenLineJoin.Round
            });

            if (!tiny)
            {
                sub.Children.Add(new Path
                {
                    Data = Geometry.Parse("M 41.2,23.2 Q 44.8,17.6 49.4,18.6 Q 47.6,24.2 41.8,24.4 Z"),
                    Fill = OrchardTheme.Brush(palette.FruitLeaf, mode == FruitVisualMode.Flat ? 1.0 : 0.45),
                    Stroke = mode == FruitVisualMode.Flat ? stroke : OrchardTheme.Brush(cat),
                    StrokeThickness = 1.3,
                    StrokeLineJoin = PenLineJoin.Round
                });
            }

            if (mode == FruitVisualMode.Flat && !tiny)
            {
                sub.Children.Add(new Path
                {
                    Data = Geometry.Parse("M 12.6,20.4 C 15.2,16.4 19.6,14.6 23.4,14.6"),
                    Stroke = OrchardTheme.Brush(palette.FruitGloss, 0.85),
                    StrokeThickness = 1.9,
                    StrokeStartLineCap = PenLineCap.Round,
                    StrokeEndLineCap = PenLineCap.Round
                });

                (double px, double py)[] pores =
                {
                    (17.0, 21.6), (22.2, 19.6), (28.2, 20.6), (33.0, 23.2),
                    (14.6, 26.4), (20.4, 29.6), (27.2, 31.0), (32.2, 28.4)
                };
                var poreBrush = OrchardTheme.Brush(detail, 0.5);
                foreach (var (px, py) in pores)
                    AddDot(sub, px - 0.85, py - 0.85, 1.7, poreBrush);
            }

            canvas.Children.Add(sub);
        }

        private static void AddDot(Canvas canvas, double left, double top, double diameter, Brush fill)
        {
            var d = new Ellipse { Width = diameter, Height = diameter, Fill = fill };
            Canvas.SetLeft(d, left);
            Canvas.SetTop(d, top);
            canvas.Children.Add(d);
        }

        /// <summary>
        /// 无果清单（收集箱 / 自建清单）勾选钮：未做完画带清单色的素圈，做完盖微倾墨印方章（严禁画朱砂红圆盘以免误读成山楂）。
        /// </summary>
        public static FrameworkElement CreatePlainRingOrStamp(
            double size,
            bool isDone,
            string? customColorHex,
            OrchardPalette palette,
            bool isSquare = false)
        {
            var host = new Grid { Width = size, Height = size, IsHitTestVisible = false };

            if (isDone)
            {
                double boxSize = size * 0.86;
                var seal = new Border
                {
                    Width = boxSize,
                    Height = boxSize,
                    CornerRadius = new CornerRadius(size * 0.22),
                    Background = OrchardTheme.Brush(palette.Ink, palette.IsDark ? 0.88 : 0.90),
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center,
                    RenderTransformOrigin = new Point(0.5, 0.5),
                    RenderTransform = new RotateTransform(-3.5),
                    Child = OrchardTheme.CreateVectorIcon(VectorIconKind.Checkmark, boxSize * 0.72, palette.Card, Math.Max(1.8, size * 0.11))
                };
                host.Children.Add(seal);
                return host;
            }

            Color accent = !string.IsNullOrWhiteSpace(customColorHex)
                ? OrchardTheme.Hex(customColorHex)
                : palette.InkSoft;

            if (isSquare)
            {
                host.Children.Add(new Border
                {
                    Width = size * 0.84,
                    Height = size * 0.84,
                    CornerRadius = new CornerRadius(size * 0.22),
                    Background = OrchardTheme.Brush(accent, 0.18),
                    BorderBrush = OrchardTheme.Brush(accent),
                    BorderThickness = new Thickness(1.65),
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center
                });
            }
            else
            {
                host.Children.Add(new Ellipse
                {
                    Width = size * 0.86,
                    Height = size * 0.86,
                    Fill = OrchardTheme.Brush(accent, 0.18),
                    Stroke = OrchardTheme.Brush(accent),
                    StrokeThickness = 1.65,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center
                });
            }
            return host;
        }

        /// <summary>
        /// 日历微缩果子点（严守 AGENTS.md：做完的果子点满不透明度；无果清单未做为空心方块、做完填清单色而非黑块）。
        /// </summary>
        public static FrameworkElement CreateCalendarFruitDot(
            ListKind listKind,
            string colorHex,
            bool isDone,
            double size,
            OrchardPalette palette)
        {
            if (listKind.ToFruit() is FruitKind fk)
            {
                return CreateFruitEmblem(
                    fk,
                    size,
                    isDone ? FruitVisualMode.Flat : FruitVisualMode.Line,
                    palette,
                    solo: true,
                    tiny: true);
            }

            Color listCol = !string.IsNullOrWhiteSpace(colorHex) ? OrchardTheme.Hex(colorHex) : palette.InkSoft;
            double box = Math.Max(6.5, size * 0.82);
            return new Border
            {
                Width = box,
                Height = box,
                CornerRadius = new CornerRadius(Math.Max(1.6, box * 0.24)),
                Background = isDone ? OrchardTheme.Brush(listCol) : OrchardTheme.Brush(listCol, 0.18),
                BorderBrush = OrchardTheme.Brush(listCol),
                BorderThickness = new Thickness(isDone ? 0 : 1.25),
                VerticalAlignment = VerticalAlignment.Center,
                IsHitTestVisible = false
            };
        }

        /// <summary>
        /// 今日页头立体竹签进度串（前段四种果子优先 + 纤细竹签牌分隔 + 签尾固定四槽竹节 + 签尖前 +N + 里程表计数）。
        /// </summary>
        public static FrameworkElement CreateProgressSkewer(
            IReadOnlyList<TaskItem> tasks,
            ISet<string> arrivingKeys,
            OrchardPalette palette,
            int maxVisible,
            double orbSize,
            Action<TaskItem>? onSelectTask,
            Action? onTapSummaryCounter = null,
            FrameworkElement? cardRootForCoord = null,
            Action<double, double>? onReportNextTailSlotNorm = null,
            Action<FruitKind>? onOpenFruitAtelier = null)
        {
            const int tailSlotCount = 4;

            var pending = tasks.Where(t => t.Status == TaskStatus.Pending).ToList();
            var seen = new HashSet<string>();
            var leads = new List<TaskItem>();
            var rest = new List<TaskItem>();
            foreach (var item in pending)
            {
                string key = item.FruitKind?.ToWireValue() ?? "plain";
                if (seen.Add(key))
                    leads.Add(item);
                else
                    rest.Add(item);
            }
            leads.Sort((a, b) => (a.FruitKind?.SortRank() ?? 99).CompareTo(b.FruitKind?.SortRank() ?? 99));
            var pendingAll = leads.Concat(rest).ToList();

            var doneAll = tasks
                .Where(t => t.Status == TaskStatus.Done)
                .OrderBy(t => t.CompletedAt ?? "", StringComparer.Ordinal)
                .ToList();

            int settledDoneCount = doneAll.Count(t => !arrivingKeys.Contains($"t-{t.RealTaskId}"));
            bool windowed = tasks.Count > maxVisible;
            int pendingCap = Math.Max(1, maxVisible - tailSlotCount);
            var pendingShown = windowed ? pendingAll.Take(pendingCap).ToList() : pendingAll;
            int hiddenPendingCount = Math.Max(0, pendingAll.Count - pendingShown.Count);
            var doneShown = doneAll.Count > tailSlotCount
                ? doneAll.Skip(doneAll.Count - tailSlotCount).ToList()
                : doneAll;

            var rootGrid = new Grid
            {
                MinHeight = orbSize + 4,
                VerticalAlignment = VerticalAlignment.Center
            };
            rootGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            rootGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            rootGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            // Column 0: 三层受光竹签杆 + 果子串
            var skewerArena = new Grid { VerticalAlignment = VerticalAlignment.Center };

            var bambooStickGrid = new Grid
            {
                VerticalAlignment = VerticalAlignment.Center,
                IsHitTestVisible = false,
                Margin = new Thickness(2, 0, 2, 0)
            };
            bambooStickGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            bambooStickGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var shaft = new Border
            {
                Height = 3.5,
                CornerRadius = new CornerRadius(1.75, 0, 0, 1.75),
                Background = OrchardTheme.Brush(palette.StickCore),
                VerticalAlignment = VerticalAlignment.Center,
                Child = new Border
                {
                    Height = 1.15,
                    CornerRadius = new CornerRadius(0.6),
                    Background = OrchardTheme.Brush(palette.StickLight),
                    VerticalAlignment = VerticalAlignment.Top,
                    Margin = new Thickness(1, 0.2, 0, 0)
                }
            };
            Grid.SetColumn(shaft, 0);
            bambooStickGrid.Children.Add(shaft);

            var tip = new Polygon
            {
                Points = new PointCollection { new Point(0, 0), new Point(8.5, 1.85), new Point(0, 3.7) },
                Fill = OrchardTheme.Brush(palette.StickDeep),
                VerticalAlignment = VerticalAlignment.Center
            };
            Grid.SetColumn(tip, 1);
            bambooStickGrid.Children.Add(tip);
            skewerArena.Children.Add(bambooStickGrid);

            if (tasks.Count == 0)
            {
                var emptyPill = new Border
                {
                    CornerRadius = new CornerRadius(11),
                    Background = OrchardTheme.Brush(palette.Card, 0.88),
                    BorderBrush = OrchardTheme.Brush(palette.Line),
                    BorderThickness = new Thickness(1),
                    Padding = new Thickness(10, 2.5, 10, 2.5),
                    Margin = new Thickness(8, 0, 12, 0),
                    HorizontalAlignment = HorizontalAlignment.Left,
                    VerticalAlignment = VerticalAlignment.Center,
                    Child = new TextBlock
                    {
                        Text = "今日竹签尚空 · 在下方记第一颗果子",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 11,
                        FontWeight = FontWeights.Medium,
                        Foreground = OrchardTheme.Brush(palette.InkFaint)
                    }
                };
                skewerArena.Children.Add(emptyPill);
            }
            else
            {
                var orbsRow = new StackPanel
                {
                    Orientation = Orientation.Horizontal,
                    VerticalAlignment = VerticalAlignment.Center,
                    Margin = new Thickness(6, 0, 12, 0)
                };

                foreach (var item in pendingShown)
                {
                    var captured = item;
                    var orbVisual = CreateSkewerOrbVisual(captured, isDone: false, orbSize, palette);
                    string pTip = captured.FruitKind is FruitKind pFk
                        ? $"待办：{captured.Title}（左键定位 · 右键进入「{pFk.Label()}」微工坊）"
                        : $"待办：{captured.Title}（点击定位）";
                    var btn = OrchardTheme.CreateBareButton(
                        orbVisual,
                        pTip,
                        onClick: () => onSelectTask?.Invoke(captured));
                    AttachSkewerOrbContextMenu(btn, captured, onSelectTask, onOpenFruitAtelier);
                    btn.Margin = new Thickness(0, 0, 3, 0);
                    orbsRow.Children.Add(btn);
                }

                if (hiddenPendingCount > 0)
                {
                    orbsRow.Children.Add(new Border
                    {
                        CornerRadius = new CornerRadius(8),
                        Background = OrchardTheme.Brush(palette.Card),
                        BorderBrush = OrchardTheme.Brush(palette.LineStrong),
                        BorderThickness = new Thickness(1),
                        Padding = new Thickness(5, 1, 5, 1),
                        Margin = new Thickness(1, 0, 4, 0),
                        VerticalAlignment = VerticalAlignment.Center,
                        Child = new TextBlock
                        {
                            Text = $"+{hiddenPendingCount}",
                            FontFamily = OrchardTheme.MonoFont,
                            FontSize = 10,
                            FontWeight = FontWeights.SemiBold,
                            Foreground = OrchardTheme.Brush(palette.InkSoft)
                        }
                    });
                }
                else if (pendingShown.Count > 0)
                {
                    // 严守 AGENTS.md：无折叠项时仅画纤细竖向竹签牌，绝不画白色圆胶囊以免误读为素圈任务
                    orbsRow.Children.Add(new Border
                    {
                        Width = 2.4,
                        Height = 12,
                        CornerRadius = new CornerRadius(1.2),
                        Background = OrchardTheme.Brush(palette.StickDeep),
                        VerticalAlignment = VerticalAlignment.Center,
                        Margin = new Thickness(2, 0, 5, 0)
                    });
                }

                int targetEmptySlot = Math.Min(doneShown.Count, Math.Max(0, tailSlotCount - 1));
                FrameworkElement? targetSlotElement = null;

                for (int slot = 0; slot < tailSlotCount; slot++)
                {
                    if (slot < doneShown.Count)
                    {
                        var doneTask = doneShown[slot];
                        bool arriving = arrivingKeys.Contains($"t-{doneTask.RealTaskId}");
                        var orbVisual = CreateSkewerOrbVisual(doneTask, isDone: !arriving, orbSize, palette);
                        string dTip = doneTask.FruitKind is FruitKind dFk
                            ? $"已完成：{doneTask.Title}（左键定位 · 右键进入「{dFk.Label()}」微工坊）"
                            : $"已完成：{doneTask.Title}（点击定位）";
                        var btn = OrchardTheme.CreateBareButton(
                            orbVisual,
                            dTip,
                            onClick: () => onSelectTask?.Invoke(doneTask));
                        AttachSkewerOrbContextMenu(btn, doneTask, onSelectTask, onOpenFruitAtelier);
                        btn.Margin = new Thickness(0, 0, 3, 0);
                        if (slot == targetEmptySlot || arriving)
                            targetSlotElement = btn;
                        orbsRow.Children.Add(btn);
                    }
                    else
                    {
                        // 未点亮槽位画成竹签上的立体竹节（绝不画空心圆）
                        var nodeEl = CreateBambooNodeTick(orbSize, palette);
                        if (slot == targetEmptySlot && targetSlotElement == null)
                            targetSlotElement = nodeEl;
                        orbsRow.Children.Add(nodeEl);
                    }
                }

                if (cardRootForCoord != null && onReportNextTailSlotNorm != null && targetSlotElement != null)
                {
                    void ReportTailCoord()
                    {
                        if (!targetSlotElement.IsLoaded || !cardRootForCoord.IsLoaded ||
                            cardRootForCoord.ActualWidth <= 20 || cardRootForCoord.ActualHeight <= 20)
                            return;
                        try
                        {
                            var pt = targetSlotElement.TranslatePoint(
                                new Point(targetSlotElement.ActualWidth * 0.5, targetSlotElement.ActualHeight * 0.5),
                                cardRootForCoord);
                            double nx = Math.Clamp(pt.X / cardRootForCoord.ActualWidth, 0.08, 0.92);
                            double ny = Math.Clamp(pt.Y / cardRootForCoord.ActualHeight, 0.04, 0.35);
                            onReportNextTailSlotNorm(nx, ny);
                        }
                        catch { }
                    }
                    rootGrid.Loaded += (_, _) => ReportTailCoord();
                    rootGrid.SizeChanged += (_, _) => ReportTailCoord();
                }

                skewerArena.Children.Add(orbsRow);
            }

            Grid.SetColumn(skewerArena, 0);
            rootGrid.Children.Add(skewerArena);

            // Column 1: 超过 4 颗时的 +N 溢出标
            if (settledDoneCount > tailSlotCount)
            {
                var overflowText = new TextBlock
                {
                    Text = $"+{settledDoneCount - tailSlotCount}",
                    FontFamily = OrchardTheme.MonoFont,
                    FontSize = 10,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(palette.Brand),
                    VerticalAlignment = VerticalAlignment.Center,
                    Margin = new Thickness(4, 0, 2, 0)
                };
                Grid.SetColumn(overflowText, 1);
                rootGrid.Children.Add(overflowText);
            }

            // Column 2: 里程表分数计数 `settledDone / total`（支持点击一键生成 2x 宣纸日课海报）
            var counterRow = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                VerticalAlignment = VerticalAlignment.Center
            };
            AutomationProperties.SetName(counterRow, $"今日进度：已完成 {settledDoneCount} 项，共 {tasks.Count} 项");
            if (onTapSummaryCounter != null)
            {
                var posterIc = OrchardTheme.CreateVectorIcon(VectorIconKind.PosterCard, 9.2, palette.InkFaint, 1.5);
                posterIc.Margin = new Thickness(0, 0, 3.2, 0);
                counterRow.Children.Add(posterIc);
            }
            counterRow.Children.Add(new TextBlock
            {
                Text = settledDoneCount.ToString(CultureInfo.InvariantCulture),
                FontFamily = OrchardTheme.MonoFont,
                FontSize = 12.5,
                FontWeight = FontWeights.Bold,
                Foreground = OrchardTheme.Brush(settledDoneCount > 0 ? palette.Brand : palette.InkSoft),
                VerticalAlignment = VerticalAlignment.Center
            });
            counterRow.Children.Add(new TextBlock
            {
                Text = "/",
                FontFamily = OrchardTheme.MonoFont,
                FontSize = 11,
                Foreground = OrchardTheme.Brush(palette.InkFaint),
                Margin = new Thickness(1.5, 0, 1.5, 0),
                VerticalAlignment = VerticalAlignment.Center
            });
            counterRow.Children.Add(new TextBlock
            {
                Text = tasks.Count.ToString(CultureInfo.InvariantCulture),
                FontFamily = OrchardTheme.MonoFont,
                FontSize = 11.5,
                FontWeight = FontWeights.Medium,
                Foreground = OrchardTheme.Brush(palette.InkFaint),
                VerticalAlignment = VerticalAlignment.Center
            });

            if (onTapSummaryCounter != null)
            {
                var pill = new Border
                {
                    CornerRadius = new CornerRadius(10),
                    Background = OrchardTheme.Brush(palette.Card, 0.84),
                    BorderBrush = OrchardTheme.Brush(palette.Line),
                    BorderThickness = new Thickness(0.95),
                    Padding = new Thickness(6, 1.8, 6, 1.8),
                    Margin = new Thickness(6, 0, 0, 0),
                    Child = counterRow
                };
                pill.MouseEnter += (_, _) =>
                {
                    pill.BorderBrush = OrchardTheme.Brush(palette.Brand, 0.60);
                    pill.Background = OrchardTheme.Brush(palette.CardRaised, 0.96);
                };
                pill.MouseLeave += (_, _) =>
                {
                    pill.BorderBrush = OrchardTheme.Brush(palette.Line);
                    pill.Background = OrchardTheme.Brush(palette.Card, 0.84);
                };
                var counterBtn = OrchardTheme.CreateBareButton(pill, "点击生成「今日宣纸日课 2x 海报」", onClick: onTapSummaryCounter);
                Grid.SetColumn(counterBtn, 2);
                rootGrid.Children.Add(counterBtn);
            }
            else
            {
                counterRow.Margin = new Thickness(6, 0, 0, 0);
                Grid.SetColumn(counterRow, 2);
                rootGrid.Children.Add(counterRow);
            }

            return rootGrid;
        }

        private static void AttachSkewerOrbContextMenu(
            FrameworkElement target,
            TaskItem task,
            Action<TaskItem>? onSelectTask,
            Action<FruitKind>? onOpenFruitAtelier)
        {
            if (onOpenFruitAtelier == null || task.FruitKind is not FruitKind orbFruit)
                return;

            var ctx = new ContextMenu();
            var locateItem = new MenuItem { Header = $"定位「{task.Title}」" };
            locateItem.Click += (_, _) => onSelectTask?.Invoke(task);
            ctx.Items.Add(locateItem);

            var atelierItem = new MenuItem { Header = $"展卷进入「{orbFruit.Label()}」专属微工坊" };
            atelierItem.Click += (_, _) => onOpenFruitAtelier(orbFruit);
            ctx.Items.Add(atelierItem);

            target.ContextMenu = ctx;
        }

        private static FrameworkElement CreateSkewerOrbVisual(TaskItem task, bool isDone, double orbSize, OrchardPalette palette)
        {
            if (task.FruitKind is FruitKind fk)
            {
                return CreateFruitEmblem(
                    fk,
                    orbSize,
                    isDone ? FruitVisualMode.Flat : FruitVisualMode.Line,
                    palette,
                    solo: true);
            }
            return CreatePlainRingOrStamp(orbSize * 0.88, isDone, task.List?.Color, palette);
        }

        private static FrameworkElement CreateBambooNodeTick(double height, OrchardPalette palette)
        {
            var box = new Grid
            {
                Width = 10,
                Height = height,
                Margin = new Thickness(0, 0, 2, 0),
                IsHitTestVisible = false
            };
            box.Children.Add(new Border
            {
                Width = 3.6,
                Height = 9.5,
                CornerRadius = new CornerRadius(1.8),
                Background = OrchardTheme.Brush(palette.StickDeep),
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center
            });
            box.Children.Add(new Border
            {
                Width = 1.4,
                Height = 7.5,
                CornerRadius = new CornerRadius(0.7),
                Background = OrchardTheme.Brush(palette.StickLight),
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(-1.2, 0, 0, 0)
            });
            return box;
        }

        /// <summary>
        /// 子任务迷你竹签串进度（严守 AGENTS.md：竹签只穿果子那一段，分数接在签尖后面，绝不套面板色/粉色胶囊外框）。
        /// </summary>
        public static FrameworkElement CreateMiniSubtaskSkewerBadge(
            int done,
            int total,
            FruitKind fruit,
            OrchardPalette palette)
        {
            int count = Math.Clamp(total, 1, 5);
            var row = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(2, 0, 2, 0)
            };

            var berriesGrid = new Grid { VerticalAlignment = VerticalAlignment.Center };
            berriesGrid.Children.Add(new Border
            {
                Width = count * 9.5 + 4,
                Height = 1.8,
                CornerRadius = new CornerRadius(0.9),
                Background = OrchardTheme.Brush(palette.StickCore),
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center
            });

            var dotsStack = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center
            };
            for (int i = 0; i < count; i++)
            {
                bool lit = i < done;
                dotsStack.Children.Add(new Ellipse
                {
                    Width = 7.5,
                    Height = 7.5,
                    Fill = OrchardTheme.Brush(lit ? palette.FruitFill(fruit) : palette.FruitTone(fruit)),
                    Stroke = OrchardTheme.Brush(
                        lit ? (palette.IsDark ? palette.FruitDeep(fruit) : palette.FruitLine) : palette.FruitCat(fruit)),
                    StrokeThickness = 1.2,
                    Margin = new Thickness(1, 0, 1, 0)
                });
            }
            berriesGrid.Children.Add(dotsStack);
            row.Children.Add(berriesGrid);

            row.Children.Add(new TextBlock
            {
                Text = $"{done}/{total}",
                FontFamily = OrchardTheme.MonoFont,
                FontSize = 10,
                FontWeight = FontWeights.Medium,
                Foreground = OrchardTheme.Brush(palette.InkSoft),
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(3.5, 0, 0, 0)
            });

            return row;
        }

        public static FrameworkElement CreateBreadToastRackBadge(int streak, OrchardPalette palette)
        {
            int shown = Math.Clamp(streak, 1, 7);
            bool baked = streak >= 7;
            var row = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                VerticalAlignment = VerticalAlignment.Center,
                ToolTip = $"连续完成 {streak} 天"
            };
            for (int i = 0; i < shown; i++)
            {
                var slice = new Border
                {
                    Width = 5.5,
                    Height = 8.5,
                    CornerRadius = new CornerRadius(2),
                    Background = OrchardTheme.Brush(palette.FruitFill(FruitKind.Bread)),
                    BorderBrush = OrchardTheme.Brush(palette.FruitDeep(FruitKind.Bread)),
                    BorderThickness = new Thickness(0.8),
                    Margin = new Thickness(0.75, 0, 0.75, 0),
                    RenderTransformOrigin = new Point(0.5, 1.0),
                    RenderTransform = baked ? new RotateTransform((i - 3) * 2.4) : Transform.Identity
                };
                row.Children.Add(slice);
            }
            if (streak > 7)
            {
                row.Children.Add(new TextBlock
                {
                    Text = $"+{streak - 7}",
                    FontFamily = OrchardTheme.MonoFont,
                    FontSize = 9.5,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(palette.FruitCat(FruitKind.Bread)),
                    Margin = new Thickness(2, 0, 0, 0),
                    VerticalAlignment = VerticalAlignment.Center
                });
            }
            return row;
        }

        public static FrameworkElement CreateTennisRallyBadge(int streak, OrchardPalette palette)
        {
            var row = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                VerticalAlignment = VerticalAlignment.Center
            };

            var ballBox = new Grid { VerticalAlignment = VerticalAlignment.Center };
            if (streak >= 10)
            {
                ballBox.Children.Add(new Ellipse
                {
                    Width = 9,
                    Height = 9,
                    Fill = OrchardTheme.Brush(palette.FruitFill(FruitKind.Tennis), 0.28),
                    Margin = new Thickness(-4, 0, 4, 0)
                });
            }
            ballBox.Children.Add(CreateFruitEmblem(FruitKind.Tennis, 11, FruitVisualMode.Flat, palette, tiny: true));
            row.Children.Add(ballBox);

            row.Children.Add(new TextBlock
            {
                Text = $"×{streak}",
                FontFamily = OrchardTheme.MonoFont,
                FontSize = 10,
                FontWeight = FontWeights.SemiBold,
                Foreground = OrchardTheme.Brush(palette.FruitCat(FruitKind.Tennis)),
                Margin = new Thickness(3, 0, 0, 0),
                VerticalAlignment = VerticalAlignment.Center
            });

            return new Border
            {
                CornerRadius = new CornerRadius(8),
                Background = OrchardTheme.Brush(palette.FruitTone(FruitKind.Tennis), 0.72),
                Padding = new Thickness(5, 1, 5, 1),
                VerticalAlignment = VerticalAlignment.Center,
                ToolTip = $"连续完成 {streak} 次",
                Child = row
            };
        }

        /// <summary>
        /// 今日待办全部完成时落下的朱砂方篆印「今日收签」。
        /// </summary>
        public static FrameworkElement CreateTodayClearedSeal(OrchardPalette palette)
        {
            var col = new StackPanel
            {
                Orientation = Orientation.Vertical,
                HorizontalAlignment = HorizontalAlignment.Center
            };
            col.Children.Add(new TextBlock
            {
                Text = "今日",
                FontFamily = OrchardTheme.SerifFont,
                FontSize = 13.5,
                FontWeight = FontWeights.Bold,
                Foreground = OrchardTheme.Brush(palette.Brand),
                HorizontalAlignment = HorizontalAlignment.Center
            });
            col.Children.Add(new TextBlock
            {
                Text = "收签",
                FontFamily = OrchardTheme.SerifFont,
                FontSize = 13.5,
                FontWeight = FontWeights.Bold,
                Foreground = OrchardTheme.Brush(palette.Brand),
                HorizontalAlignment = HorizontalAlignment.Center,
                Margin = new Thickness(0, 1, 0, 0)
            });

            var innerFrame = new Border
            {
                CornerRadius = new CornerRadius(5),
                BorderBrush = OrchardTheme.Brush(palette.Brand),
                BorderThickness = new Thickness(2.2),
                Padding = new Thickness(9, 6, 9, 6),
                Child = col
            };

            return new Border
            {
                CornerRadius = new CornerRadius(7),
                Background = OrchardTheme.Brush(palette.Card, 0.96),
                BorderBrush = OrchardTheme.Brush(palette.Brand, 0.45),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(1.5),
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center,
                IsHitTestVisible = false,
                RenderTransformOrigin = new Point(0.5, 0.5),
                RenderTransform = new RotateTransform(-6),
                Effect = new DropShadowEffect
                {
                    Color = palette.Brand,
                    Opacity = 0.28,
                    BlurRadius = 12,
                    ShadowDepth = 3
                },
                Child = innerFrame
            };
        }

        // =====================================================================
        // v2.1.0 柠檬递进酸度三点标、子任务满串「收」印与毛笔飞白+四果粒子爆发画布
        // =====================================================================

        public static FrameworkElement CreateLemonAcidityDots(int overdueDays, OrchardPalette palette)
        {
            int level = overdueDays >= 14 ? 3 : (overdueDays >= 7 ? 2 : (overdueDays >= 3 ? 1 : 0));
            var row = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                VerticalAlignment = VerticalAlignment.Center,
                Visibility = level > 0 ? Visibility.Visible : Visibility.Collapsed,
                ToolTip = $"积压酸度 {level} 级（逾期 {overdueDays} 天）"
            };
            for (int i = 0; i < level; i++)
            {
                row.Children.Add(new Ellipse
                {
                    Width = 4.8,
                    Height = 4.8,
                    Fill = OrchardTheme.Brush(palette.FruitFill(FruitKind.Lemon)),
                    Stroke = OrchardTheme.Brush(palette.FruitCat(FruitKind.Lemon)),
                    StrokeThickness = 0.7,
                    Margin = new Thickness(1, 0, 1, 0)
                });
            }
            return row;
        }

        public static FrameworkElement CreateSubtaskClearedSeal(OrchardPalette palette)
        {
            return new Border
            {
                Width = 14,
                Height = 14,
                CornerRadius = new CornerRadius(3),
                Background = OrchardTheme.Brush(palette.Brand),
                HorizontalAlignment = HorizontalAlignment.Left,
                VerticalAlignment = VerticalAlignment.Bottom,
                Margin = new Thickness(12, 0, 0, 0),
                RenderTransformOrigin = new Point(0.5, 0.5),
                RenderTransform = new RotateTransform(-8),
                IsHitTestVisible = false,
                Child = new TextBlock
                {
                    Text = "收",
                    FontFamily = OrchardTheme.SerifFont,
                    FontSize = 8.5,
                    FontWeight = FontWeights.Bold,
                    Foreground = OrchardTheme.Brush(palette.OnBrand),
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center
                }
            };
        }

        public static FrameworkElement CreateCalligraphicAndFruitBurstOverlay(
            FruitKind? fruit,
            bool isOverdueLemon,
            OrchardPalette palette)
        {
            return new CalligraphicFruitBurstElement(fruit, isOverdueLemon, palette);
        }

        private sealed class CalligraphicFruitBurstElement : FrameworkElement
        {
            private readonly FruitKind? _fruit;
            private readonly OrchardPalette _palette;
            private readonly DateTimeOffset _startedAt;
            private readonly System.Windows.Threading.DispatcherTimer _timer;

            public CalligraphicFruitBurstElement(FruitKind? fruit, bool isOverdueLemon, OrchardPalette palette)
            {
                _fruit = isOverdueLemon ? FruitKind.Lemon : fruit;
                _palette = palette;
                _startedAt = DateTimeOffset.UtcNow;
                IsHitTestVisible = false;
                ClipToBounds = true;

                _timer = new System.Windows.Threading.DispatcherTimer(System.Windows.Threading.DispatcherPriority.Render)
                {
                    Interval = TimeSpan.FromMilliseconds(16)
                };
                _timer.Tick += (_, _) =>
                {
                    if ((DateTimeOffset.UtcNow - _startedAt).TotalSeconds > 0.62)
                        _timer.Stop();
                    InvalidateVisual();
                };
                _timer.Start();
                Unloaded += (_, _) => _timer.Stop();
            }

            protected override void OnRender(DrawingContext dc)
            {
                double w = ActualWidth;
                double h = ActualHeight;
                if (w <= 20 || h <= 10) return;

                double elapsed = (DateTimeOffset.UtcNow - _startedAt).TotalSeconds;
                if (elapsed < 0 || elapsed > 0.62) return;

                // 1. 第一拍：毛笔飞白浓墨疾扫划过标题
                double sweep = Math.Clamp(elapsed / 0.16, 0.0, 1.0);
                double slashFade = elapsed > 0.30 ? Math.Max(0.0, 1.0 - (elapsed - 0.30) / 0.22) : 1.0;
                double sx0 = 36.0;
                double sx1 = sx0 + Math.Max(14.0, (w - 86.0) * sweep);
                double midY = h * 0.50;

                var brushPen = new Pen(OrchardTheme.Brush(_palette.Ink, 0.86 * slashFade), 2.3)
                {
                    StartLineCap = PenLineCap.Round,
                    EndLineCap = PenLineCap.Round
                };
                dc.DrawLine(brushPen, new Point(sx0, midY + 0.5), new Point(sx1, midY - 0.8));
                dc.DrawEllipse(OrchardTheme.Brush(_palette.Ink, 0.88 * slashFade), null, new Point(sx0 + 1, midY), 2.1, 1.7);

                if (sweep > 0.45)
                {
                    for (int b = 0; b < 3; b++)
                    {
                        double off = (b - 1) * 1.4;
                        var bristlePen = new Pen(OrchardTheme.Brush(_palette.Ink, (0.52 - b * 0.12) * slashFade), 0.75);
                        dc.DrawLine(bristlePen, new Point(Math.Max(sx0, sx1 - 20), midY + off * 0.5), new Point(sx1 + (3 - b) * 2.2, midY - 0.8 + off));
                    }
                }

                // 2. 第二拍：四果专属物理粒子爆发
                double t = Math.Clamp(elapsed / 0.58, 0.0, 1.0);
                switch (_fruit)
                {
                    case FruitKind.Tanghulu:
                        double cFade = 1.0 - Math.Pow(t, 1.5);
                        for (int i = 0; i < 8; i++)
                        {
                            double ang = -1.25 + i * 0.36;
                            double spd = 34.0 + (i % 3) * 16.0;
                            double cx = 19.0 + Math.Cos(ang) * spd * t;
                            double cy = h * 0.5 + Math.Sin(ang) * spd * t + 46.0 * t * t;
                            double r = ((i % 2 == 0) ? 3.6 : 2.6) * (1.0 - t * 0.35);
                            Brush fill = (i % 2 == 0)
                                ? OrchardTheme.Brush(_palette.FruitFill(FruitKind.Tanghulu), 0.84 * cFade)
                                : OrchardTheme.HexBrush("#FFF8EE", 0.92 * cFade);
                            dc.DrawEllipse(fill, new Pen(OrchardTheme.Brush(_palette.FruitCat(FruitKind.Tanghulu), 0.55 * cFade), 0.6), new Point(cx, cy), r, r * 1.3);
                        }
                        break;

                    case FruitKind.Tennis:
                        double tFade = 1.0 - Math.Max(0.0, (t - 0.68) / 0.32);

                        Point BallAt(double u)
                        {
                            double cl = Math.Clamp(u, 0, 1);
                            double spanX = Math.Min(56.0, Math.Max(36.0, w * 0.22));
                            double bx = 19.0 + spanX * cl;
                            double floor = h - 6.0;
                            double by = cl < 0.66
                                ? floor - Math.Sin((cl / 0.66) * Math.PI) * (h * 0.64)
                                : floor - Math.Sin(((cl - 0.66) / 0.34) * Math.PI) * (h * 0.26);
                            return new Point(bx, by);
                        }

                        for (int tr = 4; tr >= 1; tr--)
                        {
                            double lag = t - tr * 0.032;
                            if (lag <= 0) continue;
                            double r = 4.5 - tr * 0.7;
                            dc.DrawEllipse(OrchardTheme.Brush(_palette.FruitFill(FruitKind.Tennis), (0.45 - tr * 0.09) * tFade), null, BallAt(lag), r, r);
                        }
                        dc.DrawEllipse(OrchardTheme.Brush(_palette.FruitFill(FruitKind.Tennis), tFade),
                            new Pen(OrchardTheme.Brush(_palette.FruitCat(FruitKind.Tennis), tFade), 1.0), BallAt(t), 4.7, 4.7);
                        break;

                    case FruitKind.Bread:
                        double gAlpha = Math.Sin(t * Math.PI) * 0.42;
                        dc.DrawRoundedRectangle(null, new Pen(OrchardTheme.HexBrush("#E5A54B", gAlpha), 1.8), new Rect(1, 1, Math.Max(2, w - 2), Math.Max(2, h - 2)), 7, 7);
                        double sFade = 1.0 - Math.Pow(t, 1.4);
                        var steamPen = new Pen(OrchardTheme.HexBrush("#E3A857", 0.62 * sFade), 1.8) { StartLineCap = PenLineCap.Round, EndLineCap = PenLineCap.Round };
                        for (int s = 0; s < 2; s++)
                        {
                            double bx = 22.0 + s * 14.0;
                            double by = h * 0.55 - t * 20.0;
                            dc.DrawLine(steamPen, new Point(bx - 2, by + 6), new Point(bx + 2, by - 8));
                        }
                        break;

                    case FruitKind.Lemon:
                        double floorY = h - 2.5;
                        for (int i = 0; i < 5; i++)
                        {
                            double vx = (i - 2) * 13.0 + (i % 2 == 0 ? 3.0 : -2.5);
                            double impT = 0.52 + (i % 2) * 0.08;
                            if (t <= impT)
                            {
                                double u = t / impT;
                                double px = 19.0 + vx * u;
                                double py = h * 0.5 + (floorY - h * 0.5) * u * u;
                                dc.DrawEllipse(OrchardTheme.Brush(_palette.FruitFill(FruitKind.Lemon), 0.92), null, new Point(px, py), 2.3, 3.2);
                            }
                            else
                            {
                                double bt = Math.Clamp((t - impT) / (1.0 - impT), 0, 1);
                                double hitX = 19.0 + vx;
                                foreach (double dir in new[] { -1.0, 1.0 })
                                {
                                    dc.DrawEllipse(OrchardTheme.Brush(_palette.FruitFill(FruitKind.Lemon), 0.86 * (1.0 - bt)),
                                        null,
                                        new Point(hitX + dir * 9.0 * bt, floorY - Math.Sin(bt * Math.PI) * 6.0),
                                        1.7, 1.7);
                                }
                            }
                        }
                        break;

                    default:
                        double iFade = 1.0 - t;
                        var shockPen = new Pen(OrchardTheme.Brush(_palette.Ink, 0.55 * iFade), 1.3) { StartLineCap = PenLineCap.Round, EndLineCap = PenLineCap.Round };
                        for (int k = 0; k < 4; k++)
                        {
                            double ang = Math.PI * 0.25 + k * (Math.PI * 0.5);
                            dc.DrawLine(shockPen,
                                new Point(19 + Math.Cos(ang) * (8 + t * 8), h * 0.5 + Math.Sin(ang) * (8 + t * 8)),
                                new Point(19 + Math.Cos(ang) * (12 + t * 14), h * 0.5 + Math.Sin(ang) * (12 + t * 14)));
                        }
                        break;
                }
            }
        }

        /// <summary>
        /// 第 2 拍真实空间抛物线飞果入签层（从被点勾选钮真实坐标飞向顶部竹签下一个待点亮空竹节槽位）。
        /// </summary>
        public static FrameworkElement CreateFlyingFruitOverlay(
            GuoQianDesk.Core.Store.WorkspaceCoordinator.FlyingFruitEvent flight,
            OrchardPalette palette,
            Action<string>? onLanded = null)
        {
            return new FlyingFruitArcControl(flight, palette, onLanded);
        }

        private sealed class FlyingFruitArcControl : Canvas
        {
            private readonly GuoQianDesk.Core.Store.WorkspaceCoordinator.FlyingFruitEvent _flight;
            private readonly FrameworkElement _orb;
            private readonly ScaleTransform _orbScale = new(0.88, 0.88);
            private readonly System.Windows.Threading.DispatcherTimer _timer;
            private readonly Action<string>? _onLanded;
            private readonly DateTimeOffset _startedAt;
            private bool _landed;

            public FlyingFruitArcControl(
                GuoQianDesk.Core.Store.WorkspaceCoordinator.FlyingFruitEvent flight,
                OrchardPalette palette,
                Action<string>? onLanded)
            {
                _flight = flight;
                _onLanded = onLanded;
                _startedAt = DateTimeOffset.UtcNow;
                IsHitTestVisible = false;
                ClipToBounds = false;

                _orb = flight.Fruit is FruitKind fk
                    ? CreateFruitEmblem(fk, 21, FruitVisualMode.Flat, palette, solo: true)
                    : CreatePlainRingOrStamp(19.5, true, flight.ColorHex, palette);
                _orb.RenderTransformOrigin = new Point(0.5, 0.5);
                _orb.RenderTransform = _orbScale;
                _orb.Opacity = 0.0;
                Children.Add(_orb);

                _timer = new System.Windows.Threading.DispatcherTimer(System.Windows.Threading.DispatcherPriority.Render)
                {
                    Interval = TimeSpan.FromMilliseconds(16)
                };
                _timer.Tick += (_, _) => StepArc();
                Loaded += (_, _) =>
                {
                    StepArc();
                    _timer.Start();
                };
                Unloaded += (_, _) => _timer.Stop();
            }

            private void StepArc()
            {
                if (_landed) return;
                if (OrchardTheme.ReduceMotion)
                {
                    CompleteLanding();
                    return;
                }

                double w = Math.Max(200, ActualWidth);
                double h = Math.Max(200, ActualHeight);
                double elapsed = (DateTimeOffset.UtcNow - _startedAt).TotalSeconds;
                const double duration = 0.32;
                if (elapsed >= duration)
                {
                    CompleteLanding();
                    return;
                }

                double rawT = Math.Clamp(elapsed / duration, 0.0, 1.0);
                double p = 1.0 - Math.Pow(1.0 - rawT, 2.2);

                double sx = w * Math.Clamp(_flight.StartNormX, 0.05, 0.95);
                double sy = h * Math.Clamp(_flight.StartNormY, 0.08, 0.95);
                double ex = w * Math.Clamp(_flight.EndNormX, 0.08, 0.92);
                double ey = h * Math.Clamp(_flight.EndNormY, 0.04, 0.36);
                double cx = (sx + ex) * 0.5 + 14.0;
                double cy = Math.Max(8.0, Math.Min(sy, ey) - 36.0);

                double u = 1.0 - p;
                double x = u * u * sx + 2 * u * p * cx + p * p * ex;
                double y = u * u * sy + 2 * u * p * cy + p * p * ey;

                double scale = 0.88 + Math.Sin(p * Math.PI) * 0.24;
                _orbScale.ScaleX = scale;
                _orbScale.ScaleY = scale;
                _orb.Opacity = p > 0.88 ? Math.Max(0.0, (1.0 - p) / 0.12) : 1.0;

                SetLeft(_orb, x - 10.5);
                SetTop(_orb, y - 10.5);
            }

            private void CompleteLanding()
            {
                if (_landed) return;
                _landed = true;
                _timer.Stop();
                _orb.Opacity = 0.0;
                _onLanded?.Invoke(_flight.TaskKey);
            }
        }
    }
}
