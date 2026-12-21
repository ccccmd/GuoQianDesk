using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Effects;
using System.Windows.Shapes;
using GuoQianDesk.Core.Models;
using GuoQianDesk.Core.Store;
using GuoQianDesk.Core.Time;
using TaskStatus = GuoQianDesk.Core.Models.TaskStatus;

namespace GuoQianDesk.Windows.Views
{
    /// <summary>
    /// `GuoQianDesk v2.3.0`「四果百戏 · 专属微工坊」Windows WPF 四大差异化舞台与延续链/收签仪式组件总成
    /// （与 macOS `FourFruitAteliersView.swift` &amp; `FruitSignatureEffects.swift` 1:1 视觉与交互同构，零 Emoji 纯矢量）。
    /// </summary>
    public static class FourFruitAteliersBuilder
    {
        public static string AtelierBadgeTitle(FruitKind fruit) => fruit switch
        {
            FruitKind.Tanghulu => "串签坊",
            FruitKind.Tennis => "对打场",
            FruitKind.Bread => "烘焙坊",
            _ => "破冰台"
        };

        private static string AtelierHeaderTitle(FruitKind fruit) => fruit switch
        {
            FruitKind.Tanghulu => "糖葫芦 · 串签坊",
            FruitKind.Tennis => "网球 · 对打球场",
            FruitKind.Bread => "面包 · 三炉烘焙坊",
            _ => "柠檬 · 鲜榨破冰台"
        };

        private static string AtelierMotto(FruitKind fruit) => fruit switch
        {
            FruitKind.Tanghulu => "竹签穿果 · 步步成串 · 满签收印",
            FruitKind.Tennis => "隔网挥拍 · 十四日落点 · 循环不息",
            FruitKind.Bread => "朝昼夕三炉 · 单击出炉 · 七片成条",
            _ => "切一刀五分钟破冰 · 榨酸回甘"
        };

        // =====================================================================
        // 0. 通用卡片微结构：延续链 `◎●○ pos/total` 徽标、左缘竖竹签脊线、球场极淡中网与拔签收印仪式
        // =====================================================================

        public static FrameworkElement CreateVerticalBambooSpine(OrchardPalette palette)
        {
            var host = new Grid
            {
                Width = 5,
                HorizontalAlignment = HorizontalAlignment.Left,
                IsHitTestVisible = false,
                Margin = new Thickness(1.5, 4, 0, 4)
            };
            host.Children.Add(new Border
            {
                Width = 2.2,
                CornerRadius = new CornerRadius(1.1),
                Background = OrchardTheme.Brush(palette.StickCore),
                HorizontalAlignment = HorizontalAlignment.Left,
                Child = new Border
                {
                    Width = 0.75,
                    Background = OrchardTheme.Brush(palette.StickLight),
                    HorizontalAlignment = HorizontalAlignment.Left
                }
            });
            return host;
        }

        public static FrameworkElement CreateTennisCourtNetBackdrop(OrchardPalette palette)
        {
            var grid = new Grid { IsHitTestVisible = false, ClipToBounds = true };
            Color lc = palette.FruitCat(FruitKind.Tennis);
            double alpha = palette.IsDark ? 0.08 : 0.055;

            grid.Children.Add(new Line
            {
                X1 = 0,
                Y1 = 0,
                X2 = 0,
                Y2 = 1,
                Stretch = Stretch.Fill,
                Width = 1,
                Stroke = OrchardTheme.Brush(lc, alpha),
                StrokeThickness = 1.0,
                StrokeDashArray = new DoubleCollection { 2.5, 2.5 },
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Stretch,
                Margin = new Thickness(16, 3, 0, 3)
            });

            grid.Children.Add(new Border
            {
                Height = 0.8,
                Background = OrchardTheme.Brush(lc, alpha * 0.75),
                VerticalAlignment = VerticalAlignment.Bottom,
                Margin = new Thickness(32, 0, 12, 3.5)
            });
            return grid;
        }

        public static FrameworkElement CreateChainSkewerBadge(
            ChainInfo chain,
            TaskItem currentTask,
            FruitKind fruit,
            OrchardPalette palette,
            Func<List<TaskItem>>? chainMembersProvider = null,
            Action<TaskItem>? onSelectMember = null,
            Action<string>? onAppendToTail = null,
            Action? onUnlink = null)
        {
            int count = Math.Clamp(chain.Total, 2, 5);
            int activeIdx = Math.Clamp(chain.Pos - 1, 0, count - 1);

            var row = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };

            var berriesArena = new Grid { VerticalAlignment = VerticalAlignment.Center };
            berriesArena.Children.Add(new Border
            {
                Width = count * 10.5 + 4,
                Height = 1.8,
                CornerRadius = new CornerRadius(0.9),
                Background = OrchardTheme.Brush(palette.StickCore),
                VerticalAlignment = VerticalAlignment.Center
            });

            var dotsRow = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center
            };
            for (int idx = 0; idx < count; idx++)
            {
                // 严守 AGENTS.md：走到第几颗就亮几颗，当前这一颗加朱砂圈
                bool reached = idx <= activeIdx;
                bool isCurrent = idx == activeIdx;

                var cell = new Grid { Width = 10.6, Height = 10.6, Margin = new Thickness(1, 0, 1, 0) };
                if (isCurrent)
                {
                    cell.Children.Add(new Ellipse
                    {
                        Width = 10.4,
                        Height = 10.4,
                        Stroke = OrchardTheme.Brush(palette.Brand),
                        StrokeThickness = 1.15
                    });
                }
                cell.Children.Add(new Ellipse
                {
                    Width = 7.2,
                    Height = 7.2,
                    Fill = OrchardTheme.Brush(reached ? palette.FruitFill(fruit) : palette.FruitTone(fruit)),
                    Stroke = OrchardTheme.Brush(
                        reached
                            ? (palette.IsDark ? palette.FruitDeep(fruit) : palette.FruitLine)
                            : palette.FruitCat(fruit)),
                    StrokeThickness = 1.1,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center
                });
                dotsRow.Children.Add(cell);
            }
            berriesArena.Children.Add(dotsRow);
            row.Children.Add(berriesArena);

            row.Children.Add(new TextBlock
            {
                Text = $"{chain.Pos}/{chain.Total}",
                FontFamily = OrchardTheme.MonoFont,
                FontSize = 9.8,
                FontWeight = FontWeights.SemiBold,
                Foreground = OrchardTheme.Brush(palette.InkSoft),
                Margin = new Thickness(3.5, 0, 0, 0),
                VerticalAlignment = VerticalAlignment.Center
            });

            Popup? chainPopup = null;
            Button? badgeBtn = null;
            badgeBtn = OrchardTheme.CreateBareButton(
                row,
                $"任务延续链第 {chain.Pos}/{chain.Total} 环（点击查看整串或接到链尾）",
                onClick: () =>
                {
                    if (chainPopup != null && chainPopup.IsOpen)
                    {
                        chainPopup.IsOpen = false;
                        return;
                    }
                    var members = chainMembersProvider?.Invoke() ?? new List<TaskItem> { currentTask };
                    chainPopup = BuildChainPopoverPopup(
                        badgeBtn!,
                        currentTask,
                        members,
                        palette,
                        onSelectMember,
                        onAppendToTail,
                        onUnlink);
                    chainPopup.IsOpen = true;
                });
            badgeBtn.Unloaded += (_, _) =>
            {
                if (chainPopup != null) chainPopup.IsOpen = false;
            };
            return badgeBtn;
        }

        private static Popup BuildChainPopoverPopup(
            FrameworkElement target,
            TaskItem currentTask,
            List<TaskItem> members,
            OrchardPalette palette,
            Action<TaskItem>? onSelectMember,
            Action<string>? onAppendToTail,
            Action? onUnlink)
        {
            Popup? popupRef = null;
            var tailTask = members.Count > 0 ? members[^1] : currentTask;
            bool isAtTail = tailTask.RealTaskId == currentTask.RealTaskId;

            var col = new StackPanel { Orientation = Orientation.Vertical };

            var headGrid = new Grid { Margin = new Thickness(0, 0, 0, 7) };
            headGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            headGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            headGrid.Children.Add(new TextBlock
            {
                Text = $"延续链整串 · {members.Count} 环",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 11.2,
                FontWeight = FontWeights.Bold,
                Foreground = OrchardTheme.Brush(palette.Ink)
            });

            if (onUnlink != null)
            {
                var unlinkBtn = OrchardTheme.CreateBareButton(
                    new TextBlock
                    {
                        Text = "断开此环",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 9.8,
                        Foreground = OrchardTheme.Brush(palette.InkFaint)
                    },
                    "将当前任务从延续链中断开",
                    onClick: () =>
                    {
                        if (popupRef != null) popupRef.IsOpen = false;
                        onUnlink();
                    });
                Grid.SetColumn(unlinkBtn, 1);
                headGrid.Children.Add(unlinkBtn);
            }
            col.Children.Add(headGrid);

            var spineArena = new Grid();
            spineArena.Children.Add(new Border
            {
                Width = 2.2,
                CornerRadius = new CornerRadius(1.1),
                Background = OrchardTheme.Brush(palette.StickCore),
                HorizontalAlignment = HorizontalAlignment.Left,
                Margin = new Thickness(8.5, 5, 0, 5)
            });

            var memberStack = new StackPanel { Orientation = Orientation.Vertical };
            for (int i = 0; i < members.Count; i++)
            {
                var member = members[i];
                bool isCur = member.RealTaskId == currentTask.RealTaskId;
                bool mDone = member.Status == TaskStatus.Done;

                var mRow = new Grid { Margin = new Thickness(0, 2, 0, 2) };
                mRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                mRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                mRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                mRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                var iconWrap = new Grid { Width = 19, Height = 19, Margin = new Thickness(0, 0, 6, 0) };
                if (isCur)
                {
                    iconWrap.Children.Add(new Ellipse
                    {
                        Width = 19,
                        Height = 19,
                        Stroke = OrchardTheme.Brush(palette.Brand),
                        StrokeThickness = 1.25
                    });
                }
                FrameworkElement icon = member.FruitKind is FruitKind mfk
                    ? FruitVectorRenderer.CreateFruitEmblem(mfk, 14.5, mDone ? FruitVisualMode.Flat : FruitVisualMode.Line, palette, solo: true, tiny: true)
                    : FruitVectorRenderer.CreatePlainRingOrStamp(13.5, mDone, member.List?.Color, palette);
                iconWrap.Children.Add(icon);
                Grid.SetColumn(iconWrap, 0);
                mRow.Children.Add(iconWrap);

                var idxTb = new TextBlock
                {
                    Text = $"{i + 1}.",
                    FontFamily = OrchardTheme.MonoFont,
                    FontSize = 9.8,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(isCur ? palette.Brand : palette.InkFaint),
                    VerticalAlignment = VerticalAlignment.Center,
                    Margin = new Thickness(0, 0, 4, 0)
                };
                Grid.SetColumn(idxTb, 1);
                mRow.Children.Add(idxTb);

                var mTitle = new TextBlock
                {
                    Text = member.Title,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 11.2,
                    FontWeight = isCur ? FontWeights.SemiBold : FontWeights.Normal,
                    Foreground = OrchardTheme.Brush(mDone ? palette.InkFaint : palette.Ink),
                    TextTrimming = TextTrimming.CharacterEllipsis,
                    VerticalAlignment = VerticalAlignment.Center
                };
                if (mDone) mTitle.TextDecorations = TextDecorations.Strikethrough;
                Grid.SetColumn(mTitle, 2);
                mRow.Children.Add(mTitle);

                if (isCur)
                {
                    var curTag = new Border
                    {
                        CornerRadius = new CornerRadius(7),
                        Background = OrchardTheme.Brush(palette.BrandSoft),
                        Padding = new Thickness(4.5, 1, 4.5, 1),
                        Margin = new Thickness(4, 0, 0, 0),
                        Child = new TextBlock
                        {
                            Text = "当前",
                            FontFamily = OrchardTheme.PrimaryFont,
                            FontSize = 8.8,
                            FontWeight = FontWeights.Bold,
                            Foreground = OrchardTheme.Brush(palette.Brand)
                        }
                    };
                    Grid.SetColumn(curTag, 3);
                    mRow.Children.Add(curTag);
                }

                memberStack.Children.Add(OrchardTheme.CreateBareButton(
                    mRow,
                    $"定位至「{member.Title}」",
                    onClick: () =>
                    {
                        if (popupRef != null) popupRef.IsOpen = false;
                        onSelectMember?.Invoke(member);
                    }));
            }
            spineArena.Children.Add(memberStack);
            col.Children.Add(spineArena);

            if (onAppendToTail != null)
            {
                col.Children.Add(new Border
                {
                    Height = 1,
                    Background = OrchardTheme.Brush(palette.Line),
                    Margin = new Thickness(0, 7, 0, 7)
                });

                var inputGrid = new Grid();
                inputGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                inputGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                var tb = new TextBox
                {
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10.5,
                    Foreground = OrchardTheme.Brush(palette.Ink),
                    CaretBrush = OrchardTheme.Brush(palette.Brand),
                    Background = OrchardTheme.Brush(palette.CardRaised),
                    BorderBrush = OrchardTheme.Brush(palette.LineStrong),
                    BorderThickness = new Thickness(1),
                    Padding = new Thickness(5, 3, 5, 3)
                };
                Grid.SetColumn(tb, 0);
                inputGrid.Children.Add(tb);

                void SubmitAppend()
                {
                    string clean = tb.Text.Trim();
                    if (string.IsNullOrEmpty(clean)) return;
                    tb.Text = "";
                    if (popupRef != null) popupRef.IsOpen = false;
                    onAppendToTail(clean);
                }

                tb.PreviewKeyDown += (_, e) =>
                {
                    if (e.Key == Key.Enter && e.ImeProcessedKey == Key.None)
                    {
                        e.Handled = true;
                        SubmitAppend();
                    }
                };

                var appendPill = new Border
                {
                    CornerRadius = new CornerRadius(5),
                    Background = OrchardTheme.Brush(palette.Brand),
                    Padding = new Thickness(7, 3.5, 7, 3.5),
                    Margin = new Thickness(5, 0, 0, 0),
                    Child = new TextBlock
                    {
                        Text = isAtTail ? "添加后续" : "接到链尾",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 9.8,
                        FontWeight = FontWeights.Bold,
                        Foreground = OrchardTheme.Brush(palette.OnBrand)
                    }
                };
                var appendBtn = OrchardTheme.CreateBareButton(
                    appendPill,
                    $"新任务永远接在链尾「{tailTask.Title}」后面",
                    onClick: SubmitAppend);
                Grid.SetColumn(appendBtn, 1);
                inputGrid.Children.Add(appendBtn);
                col.Children.Add(inputGrid);
            }

            var popCard = new Border
            {
                Width = 256,
                CornerRadius = new CornerRadius(OrchardRadius.M),
                Background = OrchardTheme.Brush(palette.CardRaised, 0.98),
                BorderBrush = OrchardTheme.Brush(palette.LineStrong),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(10),
                Margin = new Thickness(6),
                Effect = new DropShadowEffect
                {
                    Color = Colors.Black,
                    Opacity = palette.IsDark ? 0.45 : 0.18,
                    BlurRadius = 10,
                    ShadowDepth = 3
                },
                Child = col
            };

            popupRef = new Popup
            {
                AllowsTransparency = true,
                PlacementTarget = target,
                Placement = PlacementMode.Bottom,
                StaysOpen = false,
                Child = popCard
            };
            return popupRef;
        }

        public static FrameworkElement CreateTanghuluSealCeremonyOverlay(
            string projectTitle,
            OrchardPalette palette,
            Action onDismiss)
        {
            var backdrop = new Grid
            {
                Background = OrchardTheme.Brush(Colors.Black, palette.IsDark ? 0.34 : 0.14),
                Cursor = Cursors.Hand
            };
            backdrop.MouseLeftButtonUp += (_, _) => onDismiss();

            var visualArena = new Grid { Height = 78, Margin = new Thickness(0, 0, 0, 6) };
            var skewerHost = new Grid { HorizontalAlignment = HorizontalAlignment.Center };
            skewerHost.Children.Add(new Border
            {
                Width = 3.2,
                Height = 72,
                CornerRadius = new CornerRadius(1.6),
                Background = OrchardTheme.Brush(palette.StickCore),
                HorizontalAlignment = HorizontalAlignment.Center
            });
            var berriesCol = new StackPanel
            {
                Orientation = Orientation.Vertical,
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center
            };
            for (int i = 0; i < 3; i++)
            {
                var b = FruitVectorRenderer.CreateFruitEmblem(FruitKind.Tanghulu, 19, FruitVisualMode.Flat, palette, solo: true);
                b.Margin = new Thickness(0, 1.5, 0, 1.5);
                berriesCol.Children.Add(b);
            }
            skewerHost.Children.Add(berriesCol);
            visualArena.Children.Add(skewerHost);

            var sealBox = new Border
            {
                Width = 34,
                Height = 34,
                CornerRadius = new CornerRadius(5),
                Background = OrchardTheme.Brush(palette.Card, 0.97),
                BorderBrush = OrchardTheme.Brush(palette.Brand),
                BorderThickness = new Thickness(2.0),
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(46, 20, 0, 0),
                RenderTransformOrigin = new Point(0.5, 0.5),
                RenderTransform = new RotateTransform(-8),
                Child = new TextBlock
                {
                    Text = "收",
                    FontFamily = OrchardTheme.SerifFont,
                    FontSize = 16,
                    FontWeight = FontWeights.Bold,
                    Foreground = OrchardTheme.Brush(palette.Brand),
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center
                }
            };
            visualArena.Children.Add(sealBox);

            var col = new StackPanel { Orientation = Orientation.Vertical };
            col.Children.Add(visualArena);
            col.Children.Add(new TextBlock
            {
                Text = "拔签收印 · 挂入陈列架",
                FontFamily = OrchardTheme.SerifFont,
                FontSize = 11.5,
                FontWeight = FontWeights.Bold,
                Foreground = OrchardTheme.Brush(palette.Brand),
                HorizontalAlignment = HorizontalAlignment.Center,
                Margin = new Thickness(0, 0, 0, 4)
            });
            col.Children.Add(new TextBlock
            {
                Text = $"「{projectTitle}」",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 11,
                FontWeight = FontWeights.Medium,
                Foreground = OrchardTheme.Brush(palette.Ink),
                HorizontalAlignment = HorizontalAlignment.Center,
                TextTrimming = TextTrimming.CharacterEllipsis
            });

            var centerCard = new Border
            {
                Width = 228,
                CornerRadius = new CornerRadius(OrchardRadius.M),
                Background = OrchardTheme.Brush(palette.CardRaised, 0.98),
                BorderBrush = OrchardTheme.Brush(palette.Brand, 0.55),
                BorderThickness = new Thickness(1.2),
                Padding = new Thickness(16, 14, 16, 14),
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center,
                Effect = new DropShadowEffect
                {
                    Color = Colors.Black,
                    Opacity = palette.IsDark ? 0.45 : 0.20,
                    BlurRadius = 14,
                    ShadowDepth = 5
                },
                Child = col
            };
            backdrop.Children.Add(centerCard);
            return backdrop;
        }

        // =====================================================================
        // 1. 四座「果袋专属微工坊」总舞台入口
        // =====================================================================

        public static FrameworkElement CreateFourFruitAtelierView(
            FruitKind fruit,
            WorkspaceCoordinator store,
            OrchardPalette palette,
            Action<TaskItem> onSelectTask,
            Action<TaskItem>? onOpenEditor = null)
        {
            var outer = new Grid();
            outer.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            outer.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });

            // 工坊题铭横匾（标签位果子一律实色 Flat）
            var plaqueRow = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            var emblem = FruitVectorRenderer.CreateFruitEmblem(fruit, 15, FruitVisualMode.Flat, palette, solo: true);
            emblem.Margin = new Thickness(0, 0, 6, 0);
            plaqueRow.Children.Add(emblem);
            plaqueRow.Children.Add(new TextBlock
            {
                Text = AtelierHeaderTitle(fruit),
                FontFamily = OrchardTheme.SerifFont,
                FontSize = 11.5,
                FontWeight = FontWeights.Bold,
                Foreground = OrchardTheme.Brush(palette.Ink),
                VerticalAlignment = VerticalAlignment.Center
            });
            plaqueRow.Children.Add(new TextBlock
            {
                Text = $" · {AtelierMotto(fruit)}",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 10,
                FontWeight = FontWeights.Medium,
                Foreground = OrchardTheme.Brush(palette.InkSoft),
                VerticalAlignment = VerticalAlignment.Center,
                TextTrimming = TextTrimming.CharacterEllipsis
            });

            var plaqueCard = new Border
            {
                CornerRadius = new CornerRadius(OrchardRadius.S),
                Background = OrchardTheme.Brush(palette.FruitTone(fruit), palette.IsDark ? 0.42 : 0.62),
                BorderBrush = OrchardTheme.Brush(palette.FruitCat(fruit), 0.32),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(9, 5, 9, 5),
                Margin = new Thickness(0, 0, 0, 6),
                Child = plaqueRow
            };
            Grid.SetRow(plaqueCard, 0);
            outer.Children.Add(plaqueCard);

            FrameworkElement bodyContent = fruit switch
            {
                FruitKind.Tanghulu => BuildTanghuluSkewerAtelier(store, palette, onSelectTask, onOpenEditor),
                FruitKind.Tennis => BuildTennisRallyCourtAtelier(store, palette, onSelectTask, onOpenEditor),
                FruitKind.Bread => BuildBreadBakeryTrayAtelier(store, palette, onSelectTask, onOpenEditor),
                _ => BuildLemonPressIcebreakerAtelier(store, palette, onSelectTask, onOpenEditor)
            };
            bodyContent.Margin = new Thickness(0, 0, 5, 0);

            var sv = new ScrollViewer
            {
                VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
                HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled,
                Content = bodyContent
            };
            OrchardTheme.ApplySleekScrollViewerStyle(sv, palette);
            Grid.SetRow(sv, 1);
            outer.Children.Add(sv);
            return outer;
        }

        // =====================================================================
        // 1A. 糖葫芦 · 串签坊（短横杆收签陈列架 + 延续链组 + 子果真串 + 拔签盖「收」印）
        // =====================================================================

        private static Button CreateAtelierEditableTitleButton(
            TextBlock titleTb,
            TaskItem item,
            Action<TaskItem>? onOpenEditor,
            Action<TaskItem> onSelectTask)
        {
            var btn = OrchardTheme.CreateBareButton(
                titleTb,
                "点击原位编辑果签（右键可在日签列表中定位）",
                onClick: () =>
                {
                    if (item.IsSyntheticCompletionRow) return;
                    (onOpenEditor ?? onSelectTask)(item);
                });
            var ctx = new ContextMenu();
            if (!item.IsSyntheticCompletionRow && onOpenEditor != null)
            {
                var editMi = new MenuItem { Header = "编辑果签…" };
                editMi.Click += (_, _) => onOpenEditor(item);
                ctx.Items.Add(editMi);
            }
            var locateMi = new MenuItem { Header = "在日签列表中定位" };
            locateMi.Click += (_, _) => onSelectTask(item);
            ctx.Items.Add(locateMi);
            btn.ContextMenu = ctx;
            return btn;
        }

        private static FrameworkElement BuildTanghuluSkewerAtelier(
            WorkspaceCoordinator store,
            OrchardPalette palette,
            Action<TaskItem> onSelectTask,
            Action<TaskItem>? onOpenEditor)
        {
            var col = new StackPanel { Orientation = Orientation.Vertical };

            // 1. 收签陈列架（每格自带一段竹横杆、首尾相连，只有一根签时是一根短横杆挂一根签）
            col.Children.Add(BuildTrophySkewerRack(store.SealedSkewers, palette));

            // 2. 延续链长串组
            foreach (var group in store.TanghuluChainGroups)
            {
                col.Children.Add(BuildChainSkewerGroupCard(group, store, palette, onSelectTask, onOpenEditor));
            }

            // 3. 项目子果真串卡
            if (store.TanghuluChainGroups.Count == 0 && store.TanghuluProjectTasks.Count == 0)
            {
                col.Children.Add(BuildEmptyAtelierCard(
                    FruitKind.Tanghulu,
                    "串签坊尚无待办项目 · 在下方速记或把大任务拖入〔糖葫芦〕果袋成串",
                    palette));
            }
            else
            {
                foreach (var project in store.TanghuluProjectTasks)
                {
                    store.SubtasksByParent.TryGetValue(project.Id, out var subs);
                    col.Children.Add(BuildTrueSkewerProjectCard(
                        project,
                        subs ?? (IReadOnlyList<TaskItem>)Array.Empty<TaskItem>(),
                        store.PendingSealPromptTaskId == project.RealTaskId,
                        store,
                        palette,
                        onSelectTask,
                        onOpenEditor));
                }
            }

            return col;
        }

        private static FrameworkElement BuildTrophySkewerRack(
            IReadOnlyList<SealedSkewerRecord> all,
            OrchardPalette palette)
        {
            var rackHost = new Border
            {
                CornerRadius = new CornerRadius(OrchardRadius.M),
                Background = OrchardTheme.Brush(palette.Card, 0.82),
                BorderBrush = OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(10, 8, 10, 8),
                Margin = new Thickness(0, 0, 0, 7)
            };

            bool expanded = false;
            void RebuildRack()
            {
                const int perRow = 4;
                var col = new StackPanel { Orientation = Orientation.Vertical };

                var head = new Grid { Margin = new Thickness(0, 0, 0, 6) };
                head.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                head.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                var titleRow = new StackPanel { Orientation = Orientation.Horizontal };
                titleRow.Children.Add(new TextBlock
                {
                    Text = "收签陈列架",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10.5,
                    FontWeight = FontWeights.Bold,
                    Foreground = OrchardTheme.Brush(palette.InkSoft)
                });
                titleRow.Children.Add(new TextBlock
                {
                    Text = $" · 已收 {all.Count} 签",
                    FontFamily = OrchardTheme.MonoFont,
                    FontSize = 10,
                    Foreground = OrchardTheme.Brush(palette.InkFaint)
                });
                head.Children.Add(titleRow);

                if (all.Count > perRow)
                {
                    var expBtn = OrchardTheme.CreateBareButton(
                        new TextBlock
                        {
                            Text = expanded ? "收起" : $"展开全部 {all.Count} 件",
                            FontFamily = OrchardTheme.PrimaryFont,
                            FontSize = 9.8,
                            FontWeight = FontWeights.SemiBold,
                            Foreground = OrchardTheme.Brush(palette.Brand)
                        },
                        onClick: () =>
                        {
                            expanded = !expanded;
                            RebuildRack();
                        });
                    Grid.SetColumn(expBtn, 1);
                    head.Children.Add(expBtn);
                }
                col.Children.Add(head);

                if (all.Count == 0)
                {
                    var emptyRow = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
                    var miniRail = new StackPanel { Orientation = Orientation.Vertical, Width = 68, Margin = new Thickness(0, 0, 8, 0) };
                    miniRail.Children.Add(new Border
                    {
                        Height = 3,
                        CornerRadius = new CornerRadius(1.5),
                        Background = OrchardTheme.Brush(palette.StickCore)
                    });
                    miniRail.Children.Add(new Rectangle
                    {
                        Width = 3,
                        Height = 32,
                        Stroke = OrchardTheme.Brush(palette.LineStrong),
                        StrokeThickness = 1,
                        StrokeDashArray = new DoubleCollection { 2, 2 },
                        HorizontalAlignment = HorizontalAlignment.Center,
                        Margin = new Thickness(0, 2, 0, 0)
                    });
                    emptyRow.Children.Add(miniRail);
                    emptyRow.Children.Add(new TextBlock
                    {
                        Text = "将项目拆出子果并全部点亮，盖下『收』印即挂上此架",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 10,
                        Foreground = OrchardTheme.Brush(palette.InkFaint),
                        VerticalAlignment = VerticalAlignment.Center,
                        TextWrapping = TextWrapping.Wrap,
                        MaxWidth = 260
                    });
                    col.Children.Add(emptyRow);
                }
                else
                {
                    var shown = expanded ? all.ToList() : all.Take(perRow).ToList();
                    for (int offset = 0; offset < shown.Count; offset += perRow)
                    {
                        var rowItems = shown.Skip(offset).Take(perRow).ToList();
                        var rowStack = new StackPanel
                        {
                            Orientation = Orientation.Horizontal,
                            Margin = new Thickness(0, offset == 0 ? 0 : 6, 0, 0)
                        };
                        for (int c = 0; c < rowItems.Count; c++)
                        {
                            rowStack.Children.Add(BuildHangingTrophySkewerCell(
                                rowItems[c],
                                rowItems.Count,
                                isFirstInRow: c == 0,
                                isLastInRow: c == rowItems.Count - 1,
                                palette));
                        }
                        col.Children.Add(rowStack);
                    }
                }

                rackHost.Child = col;
            }

            RebuildRack();
            return rackHost;
        }

        private static FrameworkElement BuildHangingTrophySkewerCell(
            SealedSkewerRecord rec,
            int rowCount,
            bool isFirstInRow,
            bool isLastInRow,
            OrchardPalette palette)
        {
            int shownBerries = Math.Clamp(rec.BerryCount, 1, 4);
            string shortMd = rec.SealedYmd.Length >= 10 ? rec.SealedYmd.Substring(5) : rec.SealedYmd;
            bool isWideRow = rowCount <= 2;
            double cellW = rowCount == 1 ? 196.0 : (rowCount == 2 ? 156.0 : 86.0);

            var col = new StackPanel { Orientation = Orientation.Vertical, Width = cellW };

            // 每格自带一段竹横杆，首尾相连
            var railGrid = new Grid { Height = 5 };
            railGrid.Children.Add(new Border
            {
                Height = 3.0,
                CornerRadius = new CornerRadius(
                    isFirstInRow ? 1.5 : 0,
                    isLastInRow ? 1.5 : 0,
                    isLastInRow ? 1.5 : 0,
                    isFirstInRow ? 1.5 : 0),
                Background = OrchardTheme.Brush(palette.StickCore),
                Margin = new Thickness(isFirstInRow ? 4 : 0, 0, isLastInRow ? 4 : 0, 0),
                VerticalAlignment = VerticalAlignment.Center
            });
            railGrid.Children.Add(new Border
            {
                Width = 5,
                Height = 5,
                CornerRadius = new CornerRadius(1.2),
                Background = OrchardTheme.Brush(palette.Brand),
                HorizontalAlignment = HorizontalAlignment.Center
            });
            col.Children.Add(railGrid);

            var rot = new RotateTransform(0);
            var hangingGrid = new Grid
            {
                Height = 42,
                HorizontalAlignment = HorizontalAlignment.Center,
                RenderTransformOrigin = new Point(0.5, 0.0),
                RenderTransform = rot,
                Margin = new Thickness(0, 2, 0, 3)
            };
            hangingGrid.Children.Add(new Border
            {
                Width = 2.0,
                CornerRadius = new CornerRadius(1.0),
                Background = OrchardTheme.Brush(palette.StickCore),
                HorizontalAlignment = HorizontalAlignment.Center
            });
            var berriesCol = new StackPanel
            {
                Orientation = Orientation.Vertical,
                VerticalAlignment = VerticalAlignment.Center,
                HorizontalAlignment = HorizontalAlignment.Center
            };
            for (int b = 0; b < shownBerries; b++)
            {
                berriesCol.Children.Add(new Ellipse
                {
                    Width = 8.2,
                    Height = 8.2,
                    Fill = OrchardTheme.Brush(palette.FruitFill(FruitKind.Tanghulu)),
                    Stroke = OrchardTheme.Brush(palette.IsDark ? palette.FruitDeep(FruitKind.Tanghulu) : palette.FruitLine),
                    StrokeThickness = 0.9,
                    Margin = new Thickness(0, 0.8, 0, 0.8)
                });
            }
            hangingGrid.Children.Add(berriesCol);
            col.Children.Add(hangingGrid);

            if (isWideRow)
            {
                // 严守 AGENTS.md：陈列架仅 1–2 根签时放宽横杆并将「名称 · 日期」排在同一行
                var lineRow = new StackPanel
                {
                    Orientation = Orientation.Horizontal,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    Margin = new Thickness(4, 0, 4, 0)
                };
                lineRow.Children.Add(new TextBlock
                {
                    Text = rec.Title,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 9.8,
                    FontWeight = FontWeights.Medium,
                    Foreground = OrchardTheme.Brush(palette.Ink),
                    TextTrimming = TextTrimming.CharacterEllipsis,
                    MaxWidth = cellW - 44
                });
                lineRow.Children.Add(new TextBlock
                {
                    Text = $" · {shortMd}",
                    FontFamily = OrchardTheme.MonoFont,
                    FontSize = 8.8,
                    Foreground = OrchardTheme.Brush(palette.InkFaint),
                    VerticalAlignment = VerticalAlignment.Center
                });
                col.Children.Add(lineRow);
            }
            else
            {
                col.Children.Add(new TextBlock
                {
                    Text = rec.Title,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 9.5,
                    FontWeight = FontWeights.Medium,
                    Foreground = OrchardTheme.Brush(palette.Ink),
                    TextAlignment = TextAlignment.Center,
                    TextTrimming = TextTrimming.CharacterEllipsis,
                    Margin = new Thickness(3, 0, 3, 1)
                });
                col.Children.Add(new TextBlock
                {
                    Text = $"{shortMd} · {rec.BerryCount}颗",
                    FontFamily = OrchardTheme.MonoFont,
                    FontSize = 8.8,
                    Foreground = OrchardTheme.Brush(palette.InkFaint),
                    TextAlignment = TextAlignment.Center
                });
            }

            col.ToolTip = $"{rec.Title}（{rec.SealedYmd} 收签，共 {rec.BerryCount} 颗）";
            col.MouseEnter += (_, _) => { if (!OrchardTheme.ReduceMotion) rot.Angle = -4.5; };
            col.MouseLeave += (_, _) => { rot.Angle = 0; };
            return col;
        }

        private static FrameworkElement BuildChainSkewerGroupCard(
            List<TaskItem> members,
            WorkspaceCoordinator store,
            OrchardPalette palette,
            Action<TaskItem> onSelectTask,
            Action<TaskItem>? onOpenEditor)
        {
            int doneCount = members.Count(m => m.Status == TaskStatus.Done);
            var col = new StackPanel { Orientation = Orientation.Vertical };

            var headRow = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 0, 0, 5) };
            headRow.Children.Add(new TextBlock
            {
                Text = "延续链长串",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 10.2,
                FontWeight = FontWeights.Bold,
                Foreground = OrchardTheme.Brush(palette.FruitCat(FruitKind.Tanghulu))
            });
            headRow.Children.Add(new TextBlock
            {
                Text = $" · 亮了 {doneCount} / {members.Count} 环",
                FontFamily = OrchardTheme.MonoFont,
                FontSize = 9.8,
                Foreground = OrchardTheme.Brush(palette.InkFaint)
            });
            col.Children.Add(headRow);

            var spineArena = new Grid();
            spineArena.Children.Add(new Border
            {
                Width = 2.4,
                CornerRadius = new CornerRadius(1.2),
                Background = OrchardTheme.Brush(palette.StickCore),
                HorizontalAlignment = HorizontalAlignment.Left,
                Margin = new Thickness(9.0, 5, 0, 5)
            });

            var rowsCol = new StackPanel { Orientation = Orientation.Vertical };
            for (int i = 0; i < members.Count; i++)
            {
                var item = members[i];
                bool isDone = item.Status == TaskStatus.Done;

                var itemRow = new Grid { Margin = new Thickness(0, 2.5, 0, 2.5) };
                itemRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                itemRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

                var checkBtn = OrchardTheme.CreateBareButton(
                    FruitVectorRenderer.CreateFruitEmblem(
                        item.FruitKind ?? FruitKind.Tanghulu,
                        19,
                        isDone ? FruitVisualMode.Flat : FruitVisualMode.Line,
                        palette,
                        solo: true),
                    isDone ? "撤回完成" : "完成此环",
                    onClick: () => store.ToggleComplete(item));
                checkBtn.Margin = new Thickness(0, 0, 7, 0);
                Grid.SetColumn(checkBtn, 0);
                itemRow.Children.Add(checkBtn);

                var titleTb = new TextBlock
                {
                    Text = $"{i + 1}. {item.Title}",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 11.6,
                    FontWeight = isDone ? FontWeights.Normal : FontWeights.Medium,
                    Foreground = OrchardTheme.Brush(isDone ? palette.InkFaint : palette.Ink),
                    TextTrimming = TextTrimming.CharacterEllipsis,
                    VerticalAlignment = VerticalAlignment.Center
                };
                if (isDone) titleTb.TextDecorations = TextDecorations.Strikethrough;
                var jumpBtn = CreateAtelierEditableTitleButton(titleTb, item, onOpenEditor, onSelectTask);
                jumpBtn.HorizontalAlignment = HorizontalAlignment.Left;
                Grid.SetColumn(jumpBtn, 1);
                itemRow.Children.Add(jumpBtn);
                rowsCol.Children.Add(itemRow);
            }
            spineArena.Children.Add(rowsCol);
            col.Children.Add(spineArena);

            if (members.Count > 0)
            {
                var tailTask = members[^1];
                col.Children.Add(BuildInlineInputBar(
                    $"接到链尾「{tailTask.Title}」之后，回车续串…",
                    palette.FruitCat(FruitKind.Tanghulu),
                    palette,
                    $"GQ_ChainTail:{tailTask.Id}",
                    txt => store.AppendContinuationTask(tailTask, txt)));
            }

            return new Border
            {
                CornerRadius = new CornerRadius(OrchardRadius.M),
                Background = OrchardTheme.Brush(palette.Card, 0.86),
                BorderBrush = OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(10, 8, 10, 8),
                Margin = new Thickness(0, 0, 0, 7),
                Child = col
            };
        }

        private static FrameworkElement BuildTrueSkewerProjectCard(
            TaskItem project,
            IReadOnlyList<TaskItem> subtasks,
            bool isPendingSeal,
            WorkspaceCoordinator store,
            OrchardPalette palette,
            Action<TaskItem> onSelectTask,
            Action<TaskItem>? onOpenEditor)
        {
            bool isDone = project.Status == TaskStatus.Done;
            bool allSubsCleared = subtasks.Count > 0 && subtasks.All(s => s.Status == TaskStatus.Done);
            bool readyToSeal = !isDone && (isPendingSeal || allSubsCleared);

            var col = new StackPanel { Orientation = Orientation.Vertical };
            var chainInputPanel = new Grid { Visibility = Visibility.Collapsed, Margin = new Thickness(0, 5, 0, 0) };

            var topRow = new Grid { Margin = new Thickness(0, 0, 0, 5) };
            topRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            topRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            topRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var checkBtn = OrchardTheme.CreateBareButton(
                FruitVectorRenderer.CreateFruitEmblem(
                    FruitKind.Tanghulu, 21, isDone ? FruitVisualMode.Flat : FruitVisualMode.Line, palette, solo: true),
                onClick: () => store.ToggleComplete(project));
            checkBtn.Margin = new Thickness(0, 0, 8, 0);
            Grid.SetColumn(checkBtn, 0);
            topRow.Children.Add(checkBtn);

            var titleStack = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            var titleTb = new TextBlock
            {
                Text = project.Title,
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 12.2,
                FontWeight = isDone ? FontWeights.Normal : FontWeights.SemiBold,
                Foreground = OrchardTheme.Brush(isDone ? palette.InkFaint : palette.Ink),
                TextTrimming = TextTrimming.CharacterEllipsis,
                MaxWidth = readyToSeal ? 176 : 200
            };
            if (isDone) titleTb.TextDecorations = TextDecorations.Strikethrough;
            titleStack.Children.Add(CreateAtelierEditableTitleButton(titleTb, project, onOpenEditor, onSelectTask));

            if (subtasks.Count > 0)
            {
                var mini = FruitVectorRenderer.CreateMiniSubtaskSkewerBadge(
                    subtasks.Count(s => s.Status == TaskStatus.Done),
                    subtasks.Count,
                    FruitKind.Tanghulu,
                    palette);
                mini.Margin = new Thickness(5, 0, 0, 0);
                titleStack.Children.Add(mini);
            }
            Grid.SetColumn(titleStack, 1);
            topRow.Children.Add(titleStack);

            if (readyToSeal)
            {
                var sealPill = new Border
                {
                    CornerRadius = new CornerRadius(10),
                    Background = OrchardTheme.Brush(palette.Brand),
                    Padding = new Thickness(8, 3, 8, 3),
                    Child = new TextBlock
                    {
                        Text = "拔签盖「收」印",
                        FontFamily = OrchardTheme.SerifFont,
                        FontSize = 10,
                        FontWeight = FontWeights.Bold,
                        Foreground = OrchardTheme.Brush(palette.OnBrand)
                    }
                };
                var sealBtn = OrchardTheme.CreateBareButton(
                    sealPill,
                    "子果已满 · 拔签盖下『收』印并挂入顶部陈列架",
                    onClick: () => store.SealTanghuluProject(project));
                Grid.SetColumn(sealBtn, 2);
                topRow.Children.Add(sealBtn);
            }
            else if (!isDone)
            {
                var chainPill = new Border
                {
                    CornerRadius = new CornerRadius(9),
                    Background = OrchardTheme.Brush(palette.TrayBg),
                    Padding = new Thickness(6.5, 2, 6.5, 2),
                    Child = new TextBlock
                    {
                        Text = "接后续链",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 9.5,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = OrchardTheme.Brush(palette.InkSoft)
                    }
                };
                var chainBtn = OrchardTheme.CreateBareButton(
                    chainPill,
                    "为此项目串接下一环延续任务",
                    onClick: () =>
                    {
                        chainInputPanel.Visibility = chainInputPanel.Visibility == Visibility.Visible
                            ? Visibility.Collapsed
                            : Visibility.Visible;
                    });
                Grid.SetColumn(chainBtn, 2);
                topRow.Children.Add(chainBtn);
            }
            col.Children.Add(topRow);

            // 默认展开的竖竹签子果串
            var spineArena = new Grid();
            spineArena.Children.Add(new Border
            {
                Width = 2.2,
                CornerRadius = new CornerRadius(1.1),
                Background = OrchardTheme.Brush(palette.StickCore),
                HorizontalAlignment = HorizontalAlignment.Left,
                Margin = new Thickness(18, 3, 0, 3)
            });

            var subsCol = new StackPanel { Orientation = Orientation.Vertical };
            for (int idx = 0; idx < subtasks.Count; idx++)
            {
                int capturedIdx = idx;
                var sub = subtasks[idx];
                bool subDone = sub.Status == TaskStatus.Done;

                var sRow = new Grid { Margin = new Thickness(11.5, 2, 0, 2) };
                sRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                sRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                sRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                var subBtn = OrchardTheme.CreateBareButton(
                    FruitVectorRenderer.CreateFruitEmblem(
                        FruitKind.Tanghulu, 15, subDone ? FruitVisualMode.Flat : FruitVisualMode.Line, palette, solo: true, tiny: true),
                    onClick: () => store.ToggleComplete(sub));
                subBtn.Margin = new Thickness(0, 0, 7, 0);
                Grid.SetColumn(subBtn, 0);
                sRow.Children.Add(subBtn);

                var subTb = new TextBlock
                {
                    Text = sub.Title,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 11.2,
                    Foreground = OrchardTheme.Brush(subDone ? palette.InkFaint : palette.InkSoft),
                    TextTrimming = TextTrimming.CharacterEllipsis,
                    VerticalAlignment = VerticalAlignment.Center
                };
                if (subDone) subTb.TextDecorations = TextDecorations.Strikethrough;
                Grid.SetColumn(subTb, 1);
                sRow.Children.Add(subTb);

                if (subtasks.Count >= 2 && !isDone)
                {
                    var ordRow = new StackPanel { Orientation = Orientation.Horizontal };
                    ordRow.Children.Add(BuildMiniOrderArrow("↑", capturedIdx > 0, palette, () =>
                    {
                        var ids = subtasks.Select(x => x.Id).ToList();
                        (ids[capturedIdx], ids[capturedIdx - 1]) = (ids[capturedIdx - 1], ids[capturedIdx]);
                        store.ReorderSubtasks(project.RealTaskId, ids);
                    }));
                    ordRow.Children.Add(BuildMiniOrderArrow("↓", capturedIdx + 1 < subtasks.Count, palette, () =>
                    {
                        var ids = subtasks.Select(x => x.Id).ToList();
                        (ids[capturedIdx], ids[capturedIdx + 1]) = (ids[capturedIdx + 1], ids[capturedIdx]);
                        store.ReorderSubtasks(project.RealTaskId, ids);
                    }));
                    Grid.SetColumn(ordRow, 2);
                    sRow.Children.Add(ordRow);
                }
                subsCol.Children.Add(sRow);
            }

            if (!isDone)
            {
                var addBar = BuildInlineInputBar(
                    "从签尖串入一颗山楂子果，回车添加…",
                    palette.FruitCat(FruitKind.Tanghulu),
                    palette,
                    $"GQ_AtelierSub:{project.Id}",
                    berryTitle =>
                    {
                        store.CreateTask(new TaskDraft
                        {
                            Title = berryTitle,
                            ListId = project.ListId,
                            ParentId = project.RealTaskId
                        });
                        store.ExpandedSubtaskParentIds.Add(project.RealTaskId);
                        store.ReloadAllFromActiveRepo();
                    });
                addBar.Margin = new Thickness(11.5, 3, 0, 0);
                subsCol.Children.Add(addBar);
            }

            spineArena.Children.Add(subsCol);
            col.Children.Add(spineArena);

            if (!isDone)
            {
                chainInputPanel.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                chainInputPanel.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                var cHost = new Grid();
                var cHint = new TextBlock
                {
                    Text = "下一环延续任务标题…",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10.2,
                    Foreground = OrchardTheme.Brush(palette.InkFaint),
                    IsHitTestVisible = false,
                    VerticalAlignment = VerticalAlignment.Center,
                    Margin = new Thickness(6, 0, 4, 0)
                };
                var cBox = new TextBox
                {
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10.5,
                    Foreground = OrchardTheme.Brush(palette.Ink),
                    CaretBrush = OrchardTheme.Brush(palette.Brand),
                    Background = OrchardTheme.Brush(palette.CardRaised),
                    BorderBrush = OrchardTheme.Brush(palette.Line),
                    BorderThickness = new Thickness(1),
                    Padding = new Thickness(5, 3, 5, 3)
                };
                cBox.TextChanged += (_, _) =>
                {
                    cHint.Visibility = string.IsNullOrEmpty(cBox.Text) ? Visibility.Visible : Visibility.Collapsed;
                };
                void SubmitContinuation()
                {
                    string clean = cBox.Text.Trim();
                    if (string.IsNullOrEmpty(clean)) return;
                    cBox.Text = "";
                    chainInputPanel.Visibility = Visibility.Collapsed;
                    store.AppendContinuationTask(project, clean);
                }
                cBox.PreviewKeyDown += (_, e) =>
                {
                    if (e.Key == Key.Enter && e.ImeProcessedKey == Key.None)
                    {
                        e.Handled = true;
                        SubmitContinuation();
                    }
                };
                cHost.Children.Add(cBox);
                cHost.Children.Add(cHint);
                Grid.SetColumn(cHost, 0);
                chainInputPanel.Children.Add(cHost);

                var genPill = new Border
                {
                    CornerRadius = new CornerRadius(5),
                    Background = OrchardTheme.Brush(palette.Brand),
                    Padding = new Thickness(7.5, 3.5, 7.5, 3.5),
                    Margin = new Thickness(5, 0, 0, 0),
                    Child = new TextBlock
                    {
                        Text = "生成延续链",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 9.6,
                        FontWeight = FontWeights.Bold,
                        Foreground = OrchardTheme.Brush(palette.OnBrand)
                    }
                };
                var genBtn = OrchardTheme.CreateBareButton(genPill, "接在链尾生成延续链", onClick: SubmitContinuation);
                Grid.SetColumn(genBtn, 1);
                chainInputPanel.Children.Add(genBtn);
                col.Children.Add(chainInputPanel);
            }

            return new Border
            {
                CornerRadius = new CornerRadius(OrchardRadius.M),
                Background = OrchardTheme.Brush(palette.Card, isDone ? 0.52 : 0.88),
                BorderBrush = OrchardTheme.Brush(readyToSeal ? palette.Brand : palette.Line, readyToSeal ? 0.65 : 1.0),
                BorderThickness = new Thickness(readyToSeal ? 1.25 : 1.0),
                Padding = new Thickness(10, 8, 10, 8),
                Margin = new Thickness(0, 0, 0, 7),
                Child = col
            };
        }

        public static FrameworkElement BuildMiniOrderArrow(
            string symbol,
            bool enabled,
            OrchardPalette palette,
            Action onClick)
        {
            var tb = new TextBlock
            {
                Text = symbol,
                FontFamily = OrchardTheme.MonoFont,
                FontSize = 9.5,
                FontWeight = FontWeights.Bold,
                Foreground = OrchardTheme.Brush(enabled ? palette.InkFaint : palette.Line),
                Margin = new Thickness(3, 0, 1, 0)
            };
            var btn = OrchardTheme.CreateBareButton(tb, enabled ? "调整子果顺序" : null, onClick: () =>
            {
                if (enabled) onClick();
            });
            btn.IsEnabled = enabled;
            return btn;
        }

        private static FrameworkElement BuildInlineInputBar(
            string placeholder,
            Color accent,
            OrchardPalette palette,
            string focusTag,
            Action<string> onSubmit)
        {
            var grid = new Grid { Margin = new Thickness(0, 4, 0, 0) };
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

            var plus = OrchardTheme.CreateVectorIcon(VectorIconKind.PlusCircle, 10.5, accent);
            plus.Margin = new Thickness(0, 0, 5, 0);
            plus.VerticalAlignment = VerticalAlignment.Center;
            Grid.SetColumn(plus, 0);
            grid.Children.Add(plus);

            var host = new Grid();
            var hint = new TextBlock
            {
                Text = placeholder,
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 10.8,
                Foreground = OrchardTheme.Brush(palette.InkFaint),
                IsHitTestVisible = false,
                VerticalAlignment = VerticalAlignment.Center
            };
            host.Children.Add(hint);

            var box = new TextBox
            {
                Tag = focusTag,
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 10.8,
                Foreground = OrchardTheme.Brush(palette.Ink),
                CaretBrush = OrchardTheme.Brush(palette.Brand),
                Background = Brushes.Transparent,
                BorderThickness = new Thickness(0)
            };
            box.TextChanged += (_, _) =>
            {
                hint.Visibility = string.IsNullOrEmpty(box.Text) ? Visibility.Visible : Visibility.Collapsed;
            };
            box.PreviewKeyDown += (_, e) =>
            {
                if (e.Key == Key.Enter && e.ImeProcessedKey == Key.None)
                {
                    e.Handled = true;
                    string t = box.Text.Trim();
                    if (!string.IsNullOrEmpty(t))
                    {
                        box.Text = "";
                        onSubmit(t);
                    }
                }
            };
            host.Children.Add(box);
            Grid.SetColumn(host, 1);
            grid.Children.Add(host);
            return grid;
        }

        // =====================================================================
        // 1B. 网球 · 对打球场（单行句读记分牌 + 待定拍一键发球舱 + 近 14 日回球落点轨迹带）
        // =====================================================================

        private static FrameworkElement BuildTennisRallyCourtAtelier(
            WorkspaceCoordinator store,
            OrchardPalette palette,
            Action<TaskItem> onSelectTask,
            Action<TaskItem>? onOpenEditor)
        {
            var col = new StackPanel { Orientation = Orientation.Vertical };

            // 1. 单行句读球场记分牌（严守 AGENTS.md：单行指标带，不切后台四方格）
            var scoreBg = new Grid();
            scoreBg.Children.Add(CreateTennisCourtNetBackdrop(palette));
            var scoreRow = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                Margin = new Thickness(10, 7, 10, 7)
            };
            scoreRow.Children.Add(new TextBlock
            {
                Text = $"今日待接 {store.TennisTodayPendingCount} 球",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 10.8,
                FontWeight = FontWeights.Bold,
                Foreground = OrchardTheme.Brush(
                    store.TennisTodayPendingCount > 0 ? palette.FruitCat(FruitKind.Tennis) : palette.InkSoft)
            });
            scoreRow.Children.Add(new TextBlock
            {
                Text = $" · 已回 {store.TennisTodayReturnedCount} 球 · 最高连打 {store.TennisBestRally} 回合",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 10.8,
                FontWeight = FontWeights.SemiBold,
                Foreground = OrchardTheme.Brush(palette.Ink)
            });
            scoreBg.Children.Add(scoreRow);

            col.Children.Add(new Border
            {
                CornerRadius = new CornerRadius(OrchardRadius.S),
                Background = OrchardTheme.Brush(palette.Card, 0.84),
                BorderBrush = OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(1),
                Margin = new Thickness(0, 0, 0, 7),
                Child = scoreBg
            });

            // 2. 待定拍一键发球舱
            if (store.UnruledTennisTasks.Count > 0)
            {
                var serveCol = new StackPanel { Orientation = Orientation.Vertical };
                serveCol.Children.Add(new TextBlock
                {
                    Text = "发球定拍舱 · 选择节奏即刻开球",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10.2,
                    FontWeight = FontWeights.Bold,
                    Foreground = OrchardTheme.Brush(palette.FruitCat(FruitKind.Tennis)),
                    Margin = new Thickness(0, 0, 0, 6)
                });

                foreach (var unruled in store.UnruledTennisTasks)
                {
                    var captured = unruled;
                    bool isPendingFocus = store.PendingServeRuleTaskId == captured.RealTaskId;
                    var itemCol = new StackPanel { Orientation = Orientation.Vertical };
                    itemCol.Children.Add(new TextBlock
                    {
                        Text = captured.Title,
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 11.6,
                        FontWeight = FontWeights.Medium,
                        Foreground = OrchardTheme.Brush(palette.Ink),
                        TextTrimming = TextTrimming.CharacterEllipsis,
                        Margin = new Thickness(0, 0, 0, 5)
                    });

                    var presetsRow = new StackPanel { Orientation = Orientation.Horizontal };
                    foreach (var preset in TennisServePresetExtensions.All)
                    {
                        var capturedPreset = preset;
                        var pill = new Border
                        {
                            CornerRadius = new CornerRadius(9),
                            Background = OrchardTheme.Brush(palette.FruitTone(FruitKind.Tennis)),
                            BorderBrush = OrchardTheme.Brush(palette.FruitCat(FruitKind.Tennis), 0.45),
                            BorderThickness = new Thickness(0.9),
                            Padding = new Thickness(8, 3, 8, 3),
                            Margin = new Thickness(0, 0, 5, 0),
                            Child = new TextBlock
                            {
                                Text = capturedPreset.Label(),
                                FontFamily = OrchardTheme.PrimaryFont,
                                FontSize = 9.8,
                                FontWeight = FontWeights.SemiBold,
                                Foreground = OrchardTheme.Brush(palette.FruitCat(FruitKind.Tennis))
                            }
                        };
                        presetsRow.Children.Add(OrchardTheme.CreateBareButton(
                            pill,
                            $"设为「{capturedPreset.Label()}」循环发球",
                            onClick: () => store.ApplyTennisServePreset(captured, capturedPreset)));
                    }
                    itemCol.Children.Add(presetsRow);

                    serveCol.Children.Add(new Border
                    {
                        CornerRadius = new CornerRadius(OrchardRadius.S),
                        Background = OrchardTheme.Brush(palette.Card, 0.92),
                        BorderBrush = OrchardTheme.Brush(isPendingFocus ? palette.FruitCat(FruitKind.Tennis) : palette.Line),
                        BorderThickness = new Thickness(isPendingFocus ? 1.3 : 1.0),
                        Padding = new Thickness(8),
                        Margin = new Thickness(0, 0, 0, 5),
                        Child = itemCol
                    });
                }

                col.Children.Add(new Border
                {
                    CornerRadius = new CornerRadius(OrchardRadius.M),
                    Background = OrchardTheme.Brush(palette.FruitTone(FruitKind.Tennis), palette.IsDark ? 0.22 : 0.36),
                    BorderBrush = OrchardTheme.Brush(palette.FruitCat(FruitKind.Tennis), 0.32),
                    BorderThickness = new Thickness(1),
                    Padding = new Thickness(9, 8, 9, 4),
                    Margin = new Thickness(0, 0, 0, 7),
                    Child = serveCol
                });
            }

            // 3. 近 14 日回球落点轨迹带卡
            if (store.TennisCourtSnapshots.Count == 0 && store.UnruledTennisTasks.Count == 0)
            {
                col.Children.Add(BuildEmptyAtelierCard(
                    FruitKind.Tennis,
                    "球场尚无对打回合 · 输入『每天晨跑』或将任务拖入〔网球〕果袋定拍发球",
                    palette));
            }
            else
            {
                foreach (var snap in store.TennisCourtSnapshots)
                {
                    col.Children.Add(BuildVolleyTrajectoryCard(snap, store, palette, onSelectTask, onOpenEditor));
                }
            }

            return col;
        }

        private static FrameworkElement BuildVolleyTrajectoryCard(
            TennisCourtItemSnapshot snap,
            WorkspaceCoordinator store,
            OrchardPalette palette,
            Action<TaskItem> onSelectTask,
            Action<TaskItem>? onOpenEditor)
        {
            var task = snap.Task;
            bool canHitToday = !snap.IsReturnedToday && task.Status == TaskStatus.Pending && !task.VirtualOccurrence;

            var bgHost = new Grid();
            bgHost.Children.Add(CreateTennisCourtNetBackdrop(palette));

            var col = new StackPanel { Orientation = Orientation.Vertical, Margin = new Thickness(10, 8, 10, 8) };

            var headGrid = new Grid { Margin = new Thickness(0, 0, 0, 7) };
            headGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            headGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            headGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var ballIcon = FruitVectorRenderer.CreateFruitEmblem(
                FruitKind.Tennis,
                18,
                snap.IsReturnedToday ? FruitVisualMode.Flat : FruitVisualMode.Line,
                palette,
                solo: true);
            ballIcon.Margin = new Thickness(0, 0, 6, 0);
            Grid.SetColumn(ballIcon, 0);
            headGrid.Children.Add(ballIcon);

            var titleWrap = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            titleWrap.Children.Add(CreateAtelierEditableTitleButton(
                new TextBlock
                {
                    Text = task.Title,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 12,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(palette.Ink),
                    TextTrimming = TextTrimming.CharacterEllipsis,
                    MaxWidth = 190
                },
                task,
                onOpenEditor,
                onSelectTask));

            if (task.Recur != null)
            {
                titleWrap.Children.Add(new Border
                {
                    CornerRadius = new CornerRadius(7),
                    Background = OrchardTheme.Brush(palette.FruitTone(FruitKind.Tennis)),
                    Padding = new Thickness(5.5, 1, 5.5, 1),
                    Margin = new Thickness(6, 0, 0, 0),
                    Child = new TextBlock
                    {
                        Text = task.Recur.SummaryLabel,
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 9.2,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = OrchardTheme.Brush(palette.FruitCat(FruitKind.Tennis))
                    }
                });
            }
            Grid.SetColumn(titleWrap, 1);
            headGrid.Children.Add(titleWrap);

            if (snap.CurrentRally > 0)
            {
                var rallyBadge = FruitVectorRenderer.CreateTennisRallyBadge(snap.CurrentRally, palette);
                Grid.SetColumn(rallyBadge, 2);
                headGrid.Children.Add(rallyBadge);
            }
            col.Children.Add(headGrid);

            // 近 14 日球场落点轨迹带
            var courtStripCol = new StackPanel { Orientation = Orientation.Vertical };
            var stripArena = new Grid { Height = 20 };
            stripArena.Children.Add(new Border
            {
                Height = 1,
                Background = OrchardTheme.Brush(palette.Line, 0.7),
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(6, 0, 6, 0)
            });
            stripArena.Children.Add(new Line
            {
                X1 = 0,
                Y1 = 2,
                X2 = 0,
                Y2 = 18,
                Stroke = OrchardTheme.Brush(palette.FruitCat(FruitKind.Tennis), 0.35),
                StrokeThickness = 1,
                StrokeDashArray = new DoubleCollection { 2, 2 },
                HorizontalAlignment = HorizontalAlignment.Center
            });

            var cellsGrid = new UniformGrid { Rows = 1, Columns = Math.Max(1, snap.Cells14Days.Count) };
            for (int i = 0; i < snap.Cells14Days.Count; i++)
            {
                var st = snap.Cells14Days[i];
                string ymd = i < snap.DayYmds14.Count ? snap.DayYmds14[i] : "";
                var cellHost = new Grid
                {
                    Background = Brushes.Transparent,
                    ToolTip = $"{ymd} · {VolleyStateLabel(st)}"
                };

                switch (st)
                {
                    case VolleyCellState.Returned:
                        cellHost.Children.Add(FruitVectorRenderer.CreateFruitEmblem(
                            FruitKind.Tennis, 11.5, FruitVisualMode.Flat, palette, solo: true, tiny: true));
                        break;
                    case VolleyCellState.PendingToday:
                        cellHost.Children.Add(new Ellipse
                        {
                            Width = 15.5,
                            Height = 15.5,
                            Stroke = OrchardTheme.Brush(palette.FruitCat(FruitKind.Tennis), 0.45),
                            StrokeThickness = 1,
                            HorizontalAlignment = HorizontalAlignment.Center,
                            VerticalAlignment = VerticalAlignment.Center
                        });
                        cellHost.Children.Add(FruitVectorRenderer.CreateFruitEmblem(
                            FruitKind.Tennis, 12, FruitVisualMode.Line, palette, solo: true, tiny: true));
                        break;
                    case VolleyCellState.Missed:
                        cellHost.Children.Add(new Ellipse
                        {
                            Width = 8,
                            Height = 8,
                            Stroke = OrchardTheme.Brush(palette.InkFaint, 0.55),
                            StrokeThickness = 1,
                            StrokeDashArray = new DoubleCollection { 1.8, 1.8 },
                            HorizontalAlignment = HorizontalAlignment.Center,
                            VerticalAlignment = VerticalAlignment.Center
                        });
                        break;
                    default:
                        cellHost.Children.Add(new Ellipse
                        {
                            Width = 3.4,
                            Height = 3.4,
                            Fill = OrchardTheme.Brush(palette.LineStrong, 0.55),
                            HorizontalAlignment = HorizontalAlignment.Center,
                            VerticalAlignment = VerticalAlignment.Center
                        });
                        break;
                }
                cellsGrid.Children.Add(cellHost);
            }
            stripArena.Children.Add(cellsGrid);
            courtStripCol.Children.Add(stripArena);

            var axisLegend = new Grid { Margin = new Thickness(2, 2, 2, 0) };
            axisLegend.Children.Add(new TextBlock
            {
                Text = "14 日前",
                FontFamily = OrchardTheme.MonoFont,
                FontSize = 8.8,
                Foreground = OrchardTheme.Brush(palette.InkFaint),
                HorizontalAlignment = HorizontalAlignment.Left
            });
            axisLegend.Children.Add(new TextBlock
            {
                Text = "球网",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 8.8,
                Foreground = OrchardTheme.Brush(palette.InkFaint),
                HorizontalAlignment = HorizontalAlignment.Center
            });
            axisLegend.Children.Add(new TextBlock
            {
                Text = "今日",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 8.8,
                FontWeight = FontWeights.SemiBold,
                Foreground = OrchardTheme.Brush(palette.FruitCat(FruitKind.Tennis)),
                HorizontalAlignment = HorizontalAlignment.Right
            });
            courtStripCol.Children.Add(axisLegend);

            col.Children.Add(new Border
            {
                CornerRadius = new CornerRadius(6),
                Background = OrchardTheme.Brush(palette.TrayBg, 0.65),
                Padding = new Thickness(6, 5, 6, 4),
                Margin = new Thickness(0, 0, 0, 7),
                Child = courtStripCol
            });

            var footGrid = new Grid();
            footGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            footGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            footGrid.Children.Add(new TextBlock
            {
                Text = snap.NextServeLabel,
                FontFamily = OrchardTheme.MonoFont,
                FontSize = 10,
                FontWeight = FontWeights.Medium,
                Foreground = OrchardTheme.Brush(palette.InkSoft),
                VerticalAlignment = VerticalAlignment.Center
            });

            if (snap.IsReturnedToday)
            {
                var donePill = new Border
                {
                    CornerRadius = new CornerRadius(10),
                    Background = OrchardTheme.Brush(palette.FruitTone(FruitKind.Tennis)),
                    Padding = new Thickness(8, 3, 8, 3),
                    Child = new TextBlock
                    {
                        Text = "今日已回球 ✓",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 10,
                        FontWeight = FontWeights.Bold,
                        Foreground = OrchardTheme.Brush(palette.FruitCat(FruitKind.Tennis))
                    }
                };
                Grid.SetColumn(donePill, 1);
                footGrid.Children.Add(donePill);
            }
            else if (canHitToday)
            {
                var hitPill = new Border
                {
                    CornerRadius = new CornerRadius(10),
                    Background = OrchardTheme.Brush(palette.FruitFill(FruitKind.Tennis)),
                    BorderBrush = OrchardTheme.Brush(palette.FruitCat(FruitKind.Tennis)),
                    BorderThickness = new Thickness(0.9),
                    Padding = new Thickness(10, 3.5, 10, 3.5),
                    Child = new TextBlock
                    {
                        Text = "挥拍回球",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 10.2,
                        FontWeight = FontWeights.Bold,
                        Foreground = palette.IsDark ? OrchardTheme.HexBrush("#161B08") : OrchardTheme.Brush(palette.Ink)
                    }
                };
                var hitBtn = OrchardTheme.CreateBareButton(hitPill, "立即挥拍打卡并推进至下一回合", onClick: () => store.ToggleComplete(task));
                Grid.SetColumn(hitBtn, 1);
                footGrid.Children.Add(hitBtn);
            }
            col.Children.Add(footGrid);

            bgHost.Children.Add(col);
            return new Border
            {
                CornerRadius = new CornerRadius(OrchardRadius.M),
                Background = OrchardTheme.Brush(palette.Card, 0.88),
                BorderBrush = OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(1),
                Margin = new Thickness(0, 0, 0, 7),
                Child = bgHost
            };
        }

        private static string VolleyStateLabel(VolleyCellState s) => s switch
        {
            VolleyCellState.Returned => "已挥拍回球",
            VolleyCellState.PendingToday => "今日待接发球",
            VolleyCellState.Missed => "漏接",
            _ => "休息日"
        };

        // =====================================================================
        // 1C. 面包 · 三炉烘焙坊（7 片金黄出炉炉头 + 口粮配方 + 早/午/晚双列口粮方砖）
        // =====================================================================

        private static FrameworkElement BuildBreadBakeryTrayAtelier(
            WorkspaceCoordinator store,
            OrchardPalette palette,
            Action<TaskItem> onSelectTask,
            Action<TaskItem>? onOpenEditor)
        {
            var snap = store.BreadBakerySnapshot;
            bool allEmpty = snap.MorningTasks.Count == 0 && snap.NoonTasks.Count == 0 && snap.EveningTasks.Count == 0;

            var col = new StackPanel { Orientation = Orientation.Vertical };

            // 1. 七片金黄出炉炉头 + 口粮配方折叠抽屉
            var ovenHeadHost = new Border
            {
                CornerRadius = new CornerRadius(OrchardRadius.M),
                Background = OrchardTheme.Brush(palette.Card, 0.88),
                BorderBrush = OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(9, 8, 9, 8),
                Margin = new Thickness(0, 0, 0, 7)
            };

            bool recipeDrawerOpen = allEmpty;
            void RebuildOvenHeader()
            {
                var hCol = new StackPanel { Orientation = Orientation.Vertical };
                var topGrid = new Grid();
                topGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                topGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                topGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                var loafGraphic = BuildSevenSliceLoafGraphic(snap.SliceLitCount, snap.SliceLitCount >= 7, palette);
                loafGraphic.Margin = new Thickness(0, 0, 8, 0);
                Grid.SetColumn(loafGraphic, 0);
                topGrid.Children.Add(loafGraphic);

                var infoCol = new StackPanel { Orientation = Orientation.Vertical, VerticalAlignment = VerticalAlignment.Center };
                infoCol.Children.Add(new TextBlock
                {
                    Text = snap.SliceLitCount >= 7 ? "整条金黄出炉 · 麦香满炉" : $"七片成条炉 · 已烤亮 {snap.SliceLitCount} / 7 片",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 11,
                    FontWeight = FontWeights.Bold,
                    Foreground = OrchardTheme.Brush(palette.Ink)
                });
                infoCol.Children.Add(new TextBlock
                {
                    Text = $"最高连烤 {snap.MaxDailyStreak} 天 · 累计出炉 {snap.TotalBakedLoaves} 整条",
                    FontFamily = OrchardTheme.MonoFont,
                    FontSize = 9.6,
                    Foreground = OrchardTheme.Brush(palette.InkSoft)
                });
                Grid.SetColumn(infoCol, 1);
                topGrid.Children.Add(infoCol);

                var recipePill = new Border
                {
                    CornerRadius = new CornerRadius(10),
                    Background = OrchardTheme.Brush(palette.FruitTone(FruitKind.Bread)),
                    BorderBrush = OrchardTheme.Brush(palette.FruitCat(FruitKind.Bread), 0.45),
                    BorderThickness = new Thickness(0.9),
                    Padding = new Thickness(7.5, 3, 7.5, 3),
                    VerticalAlignment = VerticalAlignment.Center,
                    Child = new TextBlock
                    {
                        Text = recipeDrawerOpen ? "收起配方" : "+ 口粮配方",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 9.6,
                        FontWeight = FontWeights.Bold,
                        Foreground = OrchardTheme.Brush(palette.FruitCat(FruitKind.Bread))
                    }
                };
                var recipeBtn = OrchardTheme.CreateBareButton(recipePill, "一键铺入早/午/晚日常口粮配方", onClick: () =>
                {
                    recipeDrawerOpen = !recipeDrawerOpen;
                    RebuildOvenHeader();
                });
                Grid.SetColumn(recipeBtn, 2);
                topGrid.Children.Add(recipeBtn);
                hCol.Children.Add(topGrid);

                if (recipeDrawerOpen)
                {
                    var presetsGrid = new UniformGrid { Rows = 1, Columns = 3, Margin = new Thickness(0, 7, 0, 0) };
                    for (int pIdx = 0; pIdx < BreadStaplePresetExtensions.All.Length; pIdx++)
                    {
                        var preset = BreadStaplePresetExtensions.All[pIdx];
                        var pCol = new StackPanel { Orientation = Orientation.Vertical };
                        pCol.Children.Add(new TextBlock
                        {
                            Text = $"+ {preset.Title()}",
                            FontFamily = OrchardTheme.PrimaryFont,
                            FontSize = 9.4,
                            FontWeight = FontWeights.SemiBold,
                            Foreground = OrchardTheme.Brush(palette.Ink),
                            TextTrimming = TextTrimming.CharacterEllipsis
                        });
                        pCol.Children.Add(new TextBlock
                        {
                            Text = preset.BatchLabel(),
                            FontFamily = OrchardTheme.MonoFont,
                            FontSize = 8.5,
                            Foreground = OrchardTheme.Brush(palette.FruitCat(FruitKind.Bread))
                        });

                        var pCard = new Border
                        {
                            CornerRadius = new CornerRadius(6),
                            Background = OrchardTheme.Brush(palette.TrayBg, 0.9),
                            BorderBrush = OrchardTheme.Brush(palette.Line),
                            BorderThickness = new Thickness(0.8),
                            Padding = new Thickness(6, 4, 6, 4),
                            Margin = new Thickness(pIdx == 0 ? 0 : 2.5, 0, pIdx == 2 ? 0 : 2.5, 0),
                            Child = pCol
                        };
                        presetsGrid.Children.Add(OrchardTheme.CreateBareButton(
                            pCard,
                            $"一键添入每日循环口粮「{preset.Title()}」",
                            onClick: () => store.SeedBreadStaplePreset(preset)));
                    }
                    hCol.Children.Add(presetsGrid);
                }

                ovenHeadHost.Child = hCol;
            }
            RebuildOvenHeader();
            col.Children.Add(ovenHeadHost);

            // 2. 早炉 · 午炉 · 晚炉双列口粮方砖
            if (allEmpty)
            {
                col.Children.Add(BuildEmptyAtelierCard(
                    FruitKind.Bread,
                    "今日烘焙托盘尚空 · 点击上方三款『口粮配方』一键铺盘，或拖任务入〔面包〕果袋",
                    palette));
            }
            else
            {
                foreach (var batch in BreadOvenBatchExtensions.All)
                {
                    var items = batch switch
                    {
                        BreadOvenBatch.MorningOven => snap.MorningTasks,
                        BreadOvenBatch.NoonOven => snap.NoonTasks,
                        _ => snap.EveningTasks
                    };
                    if (items.Count == 0) continue;

                    var trayCol = new StackPanel { Orientation = Orientation.Vertical };
                    var trayHead = new Grid { Margin = new Thickness(0, 0, 0, 6) };
                    trayHead.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                    trayHead.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                    var leftTitle = new StackPanel { Orientation = Orientation.Horizontal };
                    leftTitle.Children.Add(new TextBlock
                    {
                        Text = batch.Title(),
                        FontFamily = OrchardTheme.SerifFont,
                        FontSize = 10.8,
                        FontWeight = FontWeights.Bold,
                        Foreground = OrchardTheme.Brush(palette.FruitCat(FruitKind.Bread))
                    });
                    leftTitle.Children.Add(new TextBlock
                    {
                        Text = $"  {batch.Subtitle()}",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 9.5,
                        Foreground = OrchardTheme.Brush(palette.InkFaint),
                        VerticalAlignment = VerticalAlignment.Center
                    });
                    trayHead.Children.Add(leftTitle);

                    int bakedCount = items.Count(t => t.Status == TaskStatus.Done);
                    var countTb = new TextBlock
                    {
                        Text = $"出炉 {bakedCount}/{items.Count}",
                        FontFamily = OrchardTheme.MonoFont,
                        FontSize = 9.5,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = OrchardTheme.Brush(palette.InkSoft)
                    };
                    Grid.SetColumn(countTb, 1);
                    trayHead.Children.Add(countTb);
                    trayCol.Children.Add(trayHead);

                    var tilesGrid = new UniformGrid { Columns = 2 };
                    for (int tIdx = 0; tIdx < items.Count; tIdx++)
                    {
                        var tile = BuildWarmBreadBakeTile(items[tIdx], tIdx % 2 == 0, store, palette, onSelectTask, onOpenEditor);
                        tilesGrid.Children.Add(tile);
                    }
                    trayCol.Children.Add(tilesGrid);

                    col.Children.Add(new Border
                    {
                        CornerRadius = new CornerRadius(OrchardRadius.M),
                        Background = OrchardTheme.Brush(palette.Card, 0.76),
                        BorderBrush = OrchardTheme.Brush(palette.Line),
                        BorderThickness = new Thickness(1),
                        Padding = new Thickness(9, 8, 9, 5),
                        Margin = new Thickness(0, 0, 0, 7),
                        Child = trayCol
                    });
                }
            }

            return col;
        }

        private static FrameworkElement BuildSevenSliceLoafGraphic(int litSlices, bool isFullLoaf, OrchardPalette palette)
        {
            var row = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            for (int i = 0; i < 7; i++)
            {
                bool isLit = i < litSlices;
                var slice = new Border
                {
                    Width = 8.5,
                    Height = 17,
                    CornerRadius = new CornerRadius(3, 3, 2, 2),
                    Background = OrchardTheme.Brush(isLit ? palette.FruitFill(FruitKind.Bread) : palette.FruitTone(FruitKind.Bread)),
                    BorderBrush = OrchardTheme.Brush(isLit ? palette.FruitDeep(FruitKind.Bread) : palette.FruitCat(FruitKind.Bread), isLit ? 1.0 : 0.45),
                    BorderThickness = new Thickness(1),
                    Margin = new Thickness(1.2, 0, 1.2, 0),
                    RenderTransformOrigin = new Point(0.5, 1.0),
                    RenderTransform = isFullLoaf ? new RotateTransform((i - 3) * 2.5) : null
                };
                row.Children.Add(slice);
            }
            return row;
        }

        private static FrameworkElement BuildWarmBreadBakeTile(
            TaskItem task,
            bool isLeftCol,
            WorkspaceCoordinator store,
            OrchardPalette palette,
            Action<TaskItem> onSelectTask,
            Action<TaskItem>? onOpenEditor)
        {
            bool isBaked = task.Status == TaskStatus.Done;
            bool isFutureBlocked = task.VirtualOccurrence;
            string clockLabel = "日常口粮";
            if (!string.IsNullOrEmpty(task.EffectiveIso) &&
                TimeZoneHelper.ParseIso(task.EffectiveIso, store.ActiveTimeZone) is DateTimeOffset dt)
            {
                var wp = TimeZoneHelper.GetWallParts(dt, store.ActiveTimeZone);
                if (!(wp.Hour == 0 && wp.Minute == 0))
                    clockLabel = $"{wp.Hour:D2}:{wp.Minute:D2}";
            }

            var layers = new Grid();
            var col = new StackPanel { Orientation = Orientation.Vertical, Margin = new Thickness(8.5, 7.5, 8.5, 7.5) };

            var headGrid = new Grid { Margin = new Thickness(0, 0, 0, 5) };
            headGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            headGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

            var breadEmblem = FruitVectorRenderer.CreateFruitEmblem(
                FruitKind.Bread,
                18,
                isBaked ? FruitVisualMode.Flat : FruitVisualMode.Line,
                palette,
                solo: true);
            breadEmblem.Opacity = isFutureBlocked ? 0.48 : 1.0;
            headGrid.Children.Add(breadEmblem);

            var tagTb = new TextBlock
            {
                Text = isBaked ? "已出炉 ✓" : clockLabel,
                FontFamily = OrchardTheme.MonoFont,
                FontSize = 9.2,
                FontWeight = FontWeights.Bold,
                Foreground = OrchardTheme.Brush(isBaked ? palette.FruitCat(FruitKind.Bread) : palette.InkFaint),
                HorizontalAlignment = HorizontalAlignment.Right,
                VerticalAlignment = VerticalAlignment.Center
            };
            Grid.SetColumn(tagTb, 1);
            headGrid.Children.Add(tagTb);
            col.Children.Add(headGrid);

            var titleTb = new TextBlock
            {
                Text = task.Title,
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 11.4,
                FontWeight = isBaked ? FontWeights.Medium : FontWeights.SemiBold,
                Foreground = OrchardTheme.Brush(isBaked ? palette.InkSoft : palette.Ink),
                TextWrapping = TextWrapping.Wrap,
                MaxHeight = 32,
                TextTrimming = TextTrimming.CharacterEllipsis,
                Margin = new Thickness(0, 0, 0, 4)
            };
            if (isBaked) titleTb.TextDecorations = TextDecorations.Strikethrough;
            col.Children.Add(titleTb);

            col.Children.Add(new TextBlock
            {
                Text = isFutureBlocked
                    ? "未来排期 · 到日可烤"
                    : ((task.Streak ?? 0) > 0
                        ? $"连烤 {task.Streak} 天"
                        : (isBaked ? "金黄酥皮回温" : "点按烤熟出炉")),
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 9.0,
                FontWeight = (!isFutureBlocked && (task.Streak ?? 0) > 0) ? FontWeights.SemiBold : FontWeights.Medium,
                Foreground = OrchardTheme.Brush((!isFutureBlocked && (task.Streak ?? 0) > 0) ? palette.FruitCat(FruitKind.Bread) : palette.InkFaint)
            });

            layers.Children.Add(col);

            var tileBorder = new Border
            {
                MinHeight = 68,
                CornerRadius = new CornerRadius(OrchardRadius.S),
                Background = isBaked
                    ? OrchardTheme.Brush(palette.FruitTone(FruitKind.Bread), palette.IsDark ? 0.52 : 0.85)
                    : OrchardTheme.Brush(palette.Card, 0.88),
                BorderBrush = OrchardTheme.Brush(
                    isBaked ? palette.FruitCat(FruitKind.Bread) : palette.Line,
                    isBaked ? 0.65 : 1.0),
                BorderThickness = new Thickness(isBaked ? 1.15 : 1.0),
                Margin = new Thickness(isLeftCol ? 0 : 3.5, 0, isLeftCol ? 3.5 : 0, 6),
                Child = layers
            };

            var ctx = new ContextMenu();
            if (!isFutureBlocked)
            {
                var bakeMi = new MenuItem { Header = isBaked ? "撤回此次出炉" : "烤熟出炉" };
                bakeMi.Click += (_, _) => store.ToggleComplete(task);
                ctx.Items.Add(bakeMi);
            }
            if (!task.IsSyntheticCompletionRow && onOpenEditor != null)
            {
                var editMi = new MenuItem { Header = "编辑果签…" };
                editMi.Click += (_, _) => onOpenEditor(task);
                ctx.Items.Add(editMi);
            }
            var locateMi = new MenuItem { Header = "在日签列表中定位" };
            locateMi.Click += (_, _) => onSelectTask(task);
            ctx.Items.Add(locateMi);
            ctx.Items.Add(new Separator());
            var delMi = new MenuItem { Header = "抹去此项口粮" };
            delMi.Click += (_, _) => store.DeleteTaskWithEraser(task);
            ctx.Items.Add(delMi);
            tileBorder.ContextMenu = ctx;

            var tileBtn = OrchardTheme.CreateBareButton(
                tileBorder,
                isFutureBlocked ? "未来循环实例不可提前勾选" : (isBaked ? "点击撤回出炉" : "单击即刻烤熟出炉"),
                onClick: async () =>
                {
                    if (isFutureBlocked) return;
                    if (!isBaked && !OrchardTheme.ReduceMotion)
                    {
                        layers.Children.Add(FruitVectorRenderer.CreateCalligraphicAndFruitBurstOverlay(
                            FruitKind.Bread,
                            false,
                            palette));
                        await System.Threading.Tasks.Task.Delay(95);
                    }
                    store.ToggleComplete(task);
                });
            tileBtn.IsEnabled = !isFutureBlocked;
            return tileBtn;
        }

        // =====================================================================
        // 1D. 柠檬 · 鲜榨破冰台（全局酸度计 + 「切一刀 · 5m 破冰」+ 榨汁回甘）
        // =====================================================================

        private static FrameworkElement BuildLemonPressIcebreakerAtelier(
            WorkspaceCoordinator store,
            OrchardPalette palette,
            Action<TaskItem> onSelectTask,
            Action<TaskItem>? onOpenEditor)
        {
            var snap = store.LemonAciditySnapshot;
            double meterRatio = Math.Clamp(snap.TotalAcidDegrees / 24.0, 0.0, 1.0);
            var col = new StackPanel { Orientation = Orientation.Vertical };

            // 1. 全局积酸度数计
            var meterCol = new StackPanel { Orientation = Orientation.Vertical };
            var headGrid = new Grid { Margin = new Thickness(0, 0, 0, 6) };
            headGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            headGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            headGrid.Children.Add(new TextBlock
            {
                Text = $"全局酸度计 · {snap.LevelLabel}",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 11,
                FontWeight = FontWeights.Bold,
                Foreground = OrchardTheme.Brush(snap.TotalAcidDegrees > 0 ? palette.FruitCat(FruitKind.Lemon) : palette.Ink),
                VerticalAlignment = VerticalAlignment.Center
            });

            if (store.OverdueTriageQueue.Count > 0)
            {
                var deckPill = new Border
                {
                    CornerRadius = new CornerRadius(10),
                    Background = OrchardTheme.Brush(palette.FruitTone(FruitKind.Lemon)),
                    BorderBrush = OrchardTheme.Brush(palette.FruitCat(FruitKind.Lemon), 0.5),
                    BorderThickness = new Thickness(0.9),
                    Padding = new Thickness(8, 2.5, 8, 2.5),
                    Child = new TextBlock
                    {
                        Text = "3D 甩卡清酸",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 9.6,
                        FontWeight = FontWeights.Bold,
                        Foreground = OrchardTheme.Brush(palette.FruitCat(FruitKind.Lemon))
                    }
                };
                var deckBtn = OrchardTheme.CreateBareButton(deckPill, "打开 3D 扑克叠卡清酸台", onClick: () => store.SetOverdueTriageOpen(true));
                Grid.SetColumn(deckBtn, 1);
                headGrid.Children.Add(deckBtn);
            }
            meterCol.Children.Add(headGrid);

            var barGrid = new Grid { Height = 7, Margin = new Thickness(0, 0, 0, 6) };
            barGrid.ColumnDefinitions.Add(new ColumnDefinition
            {
                Width = snap.TotalAcidDegrees == 0
                    ? new GridLength(0)
                    : new GridLength(Math.Max(0.06, meterRatio), GridUnitType.Star)
            });
            barGrid.ColumnDefinitions.Add(new ColumnDefinition
            {
                Width = new GridLength(Math.Max(0.001, 1.0 - (snap.TotalAcidDegrees == 0 ? 0 : Math.Max(0.06, meterRatio))), GridUnitType.Star)
            });

            var trackBg = new Border
            {
                CornerRadius = new CornerRadius(3.5),
                Background = OrchardTheme.Brush(palette.TrayBg),
                BorderBrush = OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(0.8)
            };
            Grid.SetColumnSpan(trackBg, 2);
            barGrid.Children.Add(trackBg);

            if (snap.TotalAcidDegrees > 0)
            {
                var fillBar = new Border
                {
                    CornerRadius = new CornerRadius(3.5),
                    Background = OrchardTheme.Brush(palette.FruitFill(FruitKind.Lemon))
                };
                Grid.SetColumn(fillBar, 0);
                barGrid.Children.Add(fillBar);
            }
            meterCol.Children.Add(barGrid);

            meterCol.Children.Add(new TextBlock
            {
                Text = snap.SourTaskCount == 0
                    ? "今日诸签皆鲜，无积压陈酸 · 保持从容节奏"
                    : $"共 {snap.SourTaskCount} 颗待榨柠檬 · 先切一刀做 5 分钟即可打破拖延阻力",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 9.8,
                Foreground = OrchardTheme.Brush(palette.InkSoft)
            });

            col.Children.Add(new Border
            {
                CornerRadius = new CornerRadius(OrchardRadius.M),
                Background = OrchardTheme.Brush(palette.Card, 0.88),
                BorderBrush = OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(9, 8, 9, 8),
                Margin = new Thickness(0, 0, 0, 7),
                Child = meterCol
            });

            // 2. 鲜榨破冰卡队列
            if (snap.SortedSourTasks.Count == 0)
            {
                col.Children.Add(BuildEmptyAtelierCard(
                    FruitKind.Lemon,
                    "0° 清甜回甘 · 当前没有任何逾期积压待办",
                    palette));
            }
            else
            {
                foreach (var sourTask in snap.SortedSourTasks)
                {
                    store.SubtasksByParent.TryGetValue(sourTask.Id, out var subs);
                    col.Children.Add(BuildLemonIcebreakerCard(
                        sourTask,
                        subs ?? (IReadOnlyList<TaskItem>)Array.Empty<TaskItem>(),
                        store,
                        palette,
                        onSelectTask,
                        onOpenEditor));
                }
            }

            return col;
        }

        private static FrameworkElement BuildLemonIcebreakerCard(
            TaskItem task,
            IReadOnlyList<TaskItem> subtasks,
            WorkspaceCoordinator store,
            OrchardPalette palette,
            Action<TaskItem> onSelectTask,
            Action<TaskItem>? onOpenEditor)
        {
            int overdueDays = 0;
            if (TimeZoneHelper.Ymd(task.EffectiveIso, store.ActiveTimeZone) is string effYmd)
                overdueDays = Math.Max(0, TimeZoneHelper.DiffDays(effYmd, store.TodayYmd));
            int acidDeg = overdueDays > 0 ? Math.Min(14, overdueDays) : 1;
            bool hasPendingSlice = subtasks.Any(s => s.Status == TaskStatus.Pending);

            var bgLayers = new Grid();
            bgLayers.Children.Add(new Border
            {
                CornerRadius = new CornerRadius(OrchardRadius.M),
                Background = new LinearGradientBrush(
                    OrchardTheme.WithAlpha(palette.FruitFill(FruitKind.Lemon), Math.Min(0.24, Math.Max(1, overdueDays) * 0.04)),
                    Colors.Transparent,
                    new Point(0, 0.5),
                    new Point(0.55, 0.5)),
                IsHitTestVisible = false
            });

            var col = new StackPanel { Orientation = Orientation.Vertical, Margin = new Thickness(10, 8.5, 10, 8.5) };

            var headGrid = new Grid { Margin = new Thickness(0, 0, 0, 6) };
            headGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            headGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            headGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var lemIcon = FruitVectorRenderer.CreateFruitEmblem(FruitKind.Lemon, 20, FruitVisualMode.Line, palette, solo: true);
            lemIcon.Margin = new Thickness(0, 0, 7, 0);
            Grid.SetColumn(lemIcon, 0);
            headGrid.Children.Add(lemIcon);

            var titleTb = new TextBlock
            {
                Text = task.Title,
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 12,
                FontWeight = FontWeights.SemiBold,
                Foreground = OrchardTheme.Brush(palette.Ink),
                TextTrimming = TextTrimming.CharacterEllipsis,
                VerticalAlignment = VerticalAlignment.Center
            };
            var titleBtn = CreateAtelierEditableTitleButton(titleTb, task, onOpenEditor, onSelectTask);
            titleBtn.HorizontalAlignment = HorizontalAlignment.Left;
            Grid.SetColumn(titleBtn, 1);
            headGrid.Children.Add(titleBtn);

            var acidTag = new Border
            {
                CornerRadius = new CornerRadius(8),
                Background = OrchardTheme.Brush(palette.FruitTone(FruitKind.Lemon)),
                Padding = new Thickness(6, 1.5, 6, 1.5),
                Margin = new Thickness(6, 0, 0, 0),
                Child = new TextBlock
                {
                    Text = overdueDays > 0 ? $"酸 {overdueDays} 天 · {acidDeg}°" : "待破冰 · 1°",
                    FontFamily = OrchardTheme.MonoFont,
                    FontSize = 9.6,
                    FontWeight = FontWeights.Bold,
                    Foreground = OrchardTheme.Brush(palette.FruitCat(FruitKind.Lemon))
                }
            };
            Grid.SetColumn(acidTag, 2);
            headGrid.Children.Add(acidTag);
            col.Children.Add(headGrid);

            if (subtasks.Count > 0)
            {
                var slicesStack = new StackPanel { Orientation = Orientation.Vertical };
                foreach (var sub in subtasks)
                {
                    var capturedSub = sub;
                    bool subDone = capturedSub.Status == TaskStatus.Done;
                    var sRow = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 2, 0, 2) };
                    var sBtn = OrchardTheme.CreateBareButton(
                        FruitVectorRenderer.CreateFruitEmblem(
                            FruitKind.Lemon, 14, subDone ? FruitVisualMode.Flat : FruitVisualMode.Line, palette, solo: true, tiny: true),
                        onClick: () => store.ToggleComplete(capturedSub));
                    sBtn.Margin = new Thickness(0, 0, 6, 0);
                    sRow.Children.Add(sBtn);

                    var sTb = new TextBlock
                    {
                        Text = capturedSub.Title,
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 11,
                        FontWeight = FontWeights.Medium,
                        Foreground = OrchardTheme.Brush(subDone ? palette.InkFaint : palette.InkSoft),
                        TextTrimming = TextTrimming.CharacterEllipsis,
                        MaxWidth = 290
                    };
                    if (subDone) sTb.TextDecorations = TextDecorations.Strikethrough;
                    sRow.Children.Add(sTb);
                    slicesStack.Children.Add(sRow);
                }
                col.Children.Add(new Border
                {
                    CornerRadius = new CornerRadius(6),
                    Background = OrchardTheme.Brush(palette.TrayBg, 0.6),
                    Padding = new Thickness(8, 4, 8, 4),
                    Margin = new Thickness(0, 0, 0, 7),
                    Child = slicesStack
                });
            }

            var actionsGrid = new Grid();
            actionsGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            actionsGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            actionsGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            actionsGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var slicePill = new Border
            {
                CornerRadius = new CornerRadius(10),
                Background = OrchardTheme.Brush(palette.FruitFill(FruitKind.Lemon)),
                BorderBrush = OrchardTheme.Brush(palette.FruitCat(FruitKind.Lemon)),
                BorderThickness = new Thickness(0.9),
                Padding = new Thickness(8.5, 3.5, 8.5, 3.5),
                Margin = new Thickness(0, 0, 6, 0),
                Child = new TextBlock
                {
                    Text = hasPendingSlice ? "开启 5m 破冰微专注" : "切一刀 · 5m 破冰",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10,
                    FontWeight = FontWeights.Bold,
                    Foreground = palette.IsDark ? OrchardTheme.HexBrush("#1E1604") : OrchardTheme.Brush(palette.Ink)
                }
            };
            var sliceBtn = OrchardTheme.CreateBareButton(
                slicePill,
                hasPendingSlice ? "开启 5 分钟破冰番茄专注" : "自动拆出一条 5 分钟即可做完的零压力首步",
                onClick: () => store.SliceLemonIcebreaker(task, startFiveMinFocus: hasPendingSlice));
            Grid.SetColumn(sliceBtn, 0);
            actionsGrid.Children.Add(sliceBtn);

            var squeezePill = new Border
            {
                CornerRadius = new CornerRadius(10),
                Background = OrchardTheme.Brush(palette.FruitTone(FruitKind.Lemon)),
                Padding = new Thickness(8, 3.5, 8, 3.5),
                Child = new TextBlock
                {
                    Text = "当场榨汁划毕",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(palette.FruitCat(FruitKind.Lemon))
                }
            };
            var squeezeBtn = OrchardTheme.CreateBareButton(squeezePill, "直接完成并降低全局酸度", onClick: () => store.ToggleComplete(task));
            Grid.SetColumn(squeezeBtn, 1);
            actionsGrid.Children.Add(squeezeBtn);

            var deferBtn = OrchardTheme.CreateBareButton(
                new TextBlock
                {
                    Text = "改期明日",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10,
                    FontWeight = FontWeights.Medium,
                    Foreground = OrchardTheme.Brush(palette.InkSoft),
                    VerticalAlignment = VerticalAlignment.Center
                },
                "顺延至明天",
                onClick: () => store.RescheduleTask(task, 1));
            Grid.SetColumn(deferBtn, 3);
            actionsGrid.Children.Add(deferBtn);

            col.Children.Add(actionsGrid);
            bgLayers.Children.Add(col);

            return new Border
            {
                CornerRadius = new CornerRadius(OrchardRadius.M),
                Background = OrchardTheme.Brush(palette.Card, 0.88),
                BorderBrush = OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(1),
                Margin = new Thickness(0, 0, 0, 7),
                Child = bgLayers
            };
        }

        private static FrameworkElement BuildEmptyAtelierCard(FruitKind fruit, string hint, OrchardPalette palette)
        {
            var col = new StackPanel
            {
                Orientation = Orientation.Vertical,
                HorizontalAlignment = HorizontalAlignment.Center
            };
            var em = FruitVectorRenderer.CreateFruitEmblem(fruit, 22, FruitVisualMode.Flat, palette, solo: true);
            em.Margin = new Thickness(0, 0, 0, 5);
            col.Children.Add(em);
            col.Children.Add(new TextBlock
            {
                Text = hint,
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 10.5,
                FontWeight = FontWeights.Medium,
                Foreground = OrchardTheme.Brush(palette.InkFaint),
                TextAlignment = TextAlignment.Center,
                TextWrapping = TextWrapping.Wrap,
                MaxWidth = 310
            });

            return new Border
            {
                CornerRadius = new CornerRadius(OrchardRadius.M),
                Background = OrchardTheme.Brush(palette.Card, 0.55),
                BorderBrush = OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(14, 16, 14, 16),
                Margin = new Thickness(0, 0, 0, 7),
                Child = col
            };
        }
    }
}
