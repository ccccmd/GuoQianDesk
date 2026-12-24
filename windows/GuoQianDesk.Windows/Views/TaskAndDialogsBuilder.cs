using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Shapes;
using System.Windows.Threading;
using GuoQianDesk.Core.Models;
using GuoQianDesk.Core.Store;
using GuoQianDesk.Core.Sync;
using GuoQianDesk.Core.Time;
using GuoQianDesk.Windows.Interop;
using IoPath = System.IO.Path;
using TaskStatus = GuoQianDesk.Core.Models.TaskStatus;
using WinForms = System.Windows.Forms;

namespace GuoQianDesk.Windows.Views
{
    /// <summary>
    /// 四果任务行、竖竹签子任务串、二次确认任务编辑弹窗、全局一句话速记浮窗以及单机/联机双模存储设置舱。
    /// </summary>
    public static class TaskAndDialogsBuilder
    {
        // =====================================================================
        // 1. 四果任务行 + 竖竹签子任务串 + 右键菜单
        // =====================================================================
        public static FrameworkElement CreateTaskRow(
            TaskItem task,
            IReadOnlyList<TaskItem> subtasks,
            bool isSubtasksExpanded,
            bool isHighlighted,
            string todayYmd,
            TimeZoneInfo timeZone,
            IReadOnlyList<TaskList> lists,
            OrchardPalette palette,
            Action<TaskItem, double, double> onToggleComplete,
            Action onToggleExpandSubtasks,
            Action<string> onAddSubtask,
            Action<int> onReschedule,
            Action<int?> onMoveList,
            Action onOpenEditor,
            Action onFocusTask,
            Action onEraseDelete,
            bool isSubtasksRecentlyCleared = false,
            StickerDragSessionWpf? dragSession = null,
            FrameworkElement? dragCardRoot = null,
            Action? onPinAsCountdown = null,
            bool isPendingSealPrompt = false,
            bool isPendingServeSetup = false,
            Func<List<TaskItem>>? chainMembersProvider = null,
            Action<TaskItem>? onSelectChainMember = null,
            Action<string>? onAppendChainContinuation = null,
            Action? onUnlinkChain = null,
            Action<List<int>>? onReorderSubtasks = null,
            Action? onSealProject = null,
            Action<TennisServePreset>? onApplyServePreset = null,
            Action<bool>? onSliceLemonIcebreaker = null)
        {
            bool isDone = task.Status == TaskStatus.Done;
            bool isSyntheticLog = task.IsSyntheticCompletionRow;

            (string Text, int OverdueDays)? dueInfo = task.Status == TaskStatus.Pending
                ? TimeZoneHelper.DueBadgeText(task.EffectiveIso, todayYmd, timeZone)
                : null;
            int overdueDays = dueInfo?.OverdueDays ?? 0;
            bool allSubtasksCleared = (subtasks.Count > 0 && subtasks.All(s => s.Status == TaskStatus.Done)) ||
                                      (task.Subtasks.Total > 0 && task.Subtasks.Done == task.Subtasks.Total);
            bool readyToSealTanghulu = !isDone &&
                                       !isSyntheticLog &&
                                       task.FruitKind == FruitKind.Tanghulu &&
                                       (isPendingSealPrompt || allSubtasksCleared) &&
                                       onSealProject != null;

            var bgLayers = new Grid();
            bool completeLocked = false;

            var outerCol = new StackPanel { Orientation = Orientation.Vertical };

            var mainRow = new Grid { Margin = new Thickness(6, 7, 6, 7) };
            mainRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            mainRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            mainRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            // 1. 左侧单果即勾选框（严守 AGENTS.md：四果用 18px 线稿未做 / 实色已完成，收集箱与自建清单用带色环 / -3.5° 墨印，绝不出现圆圈+小果双重圆）
            FruitKind? rowFruit = (!isDone && overdueDays > 0 && task.FruitKind == null)
                ? FruitKind.Lemon
                : task.FruitKind;

            FrameworkElement BuildCheckVisual(bool doneState) => rowFruit is FruitKind rfk
                ? FruitVectorRenderer.CreateFruitEmblem(
                    rfk,
                    18.0,
                    doneState ? FruitVisualMode.Flat : FruitVisualMode.Line,
                    palette,
                    solo: true)
                : FruitVectorRenderer.CreatePlainRingOrStamp(
                    16.5,
                    doneState,
                    task.List?.Color,
                    palette);

            var checkHost = new Grid { Width = 19, Height = 19 };
            checkHost.Opacity = task.VirtualOccurrence ? 0.42 : 1.0;
            checkHost.Children.Add(BuildCheckVisual(isDone));

            static (double Nx, double Ny) ComputeCheckboxNormOrigin(FrameworkElement sourceEl, FrameworkElement? root)
            {
                if (root != null && sourceEl.IsLoaded && root.ActualWidth > 20 && root.ActualHeight > 20)
                {
                    try
                    {
                        var pt = sourceEl.TranslatePoint(new Point(sourceEl.ActualWidth * 0.5, sourceEl.ActualHeight * 0.5), root);
                        return (
                            Math.Clamp(pt.X / root.ActualWidth, 0.05, 0.95),
                            Math.Clamp(pt.Y / root.ActualHeight, 0.08, 0.95));
                    }
                    catch { }
                }
                return (0.10, 0.64);
            }

            TextBlock? titleTbRef = null;
            Button? checkBtnRef = null;
            var checkBtn = OrchardTheme.CreateBareButton(
                checkHost,
                task.VirtualOccurrence
                    ? "未到日期的循环任务不可提前完成"
                    : (isDone ? "点击取消完成" : "点击标记完成"),
                onClick: async () =>
                {
                    if (task.VirtualOccurrence || completeLocked) return;
                    completeLocked = true;
                    var (nx, ny) = checkBtnRef != null ? ComputeCheckboxNormOrigin(checkBtnRef, dragCardRoot) : (0.10, 0.64);

                    if (!isDone && !OrchardTheme.ReduceMotion)
                    {
                        checkHost.Children.Clear();
                        var litEmblem = BuildCheckVisual(true);
                        var st = new ScaleTransform(0.68, 0.68);
                        litEmblem.RenderTransformOrigin = new Point(0.5, 0.5);
                        litEmblem.RenderTransform = st;
                        checkHost.Children.Add(litEmblem);
                        var bounce = new System.Windows.Media.Animation.DoubleAnimation(0.68, 1.0, TimeSpan.FromMilliseconds(155))
                        {
                            EasingFunction = new System.Windows.Media.Animation.BackEase { Amplitude = 0.28, EasingMode = System.Windows.Media.Animation.EasingMode.EaseOut }
                        };
                        st.BeginAnimation(ScaleTransform.ScaleXProperty, bounce);
                        st.BeginAnimation(ScaleTransform.ScaleYProperty, bounce);
                        if (titleTbRef != null)
                        {
                            titleTbRef.TextDecorations = TextDecorations.Strikethrough;
                            titleTbRef.Foreground = OrchardTheme.Brush(palette.InkFaint);
                        }
                        await Task.Delay(160);
                    }
                    onToggleComplete(task, nx, ny);
                });
            checkBtnRef = checkBtn;
            checkBtn.IsEnabled = !task.VirtualOccurrence;
            checkBtn.VerticalAlignment = VerticalAlignment.Center;
            checkBtn.Margin = new Thickness(0, 0, 8, 0);
            Grid.SetColumn(checkBtn, 0);
            mainRow.Children.Add(checkBtn);

            // 2. 标题 + 紧跟标题末尾的竹签子任务进度与顺序链徽标（直接将 TextBlock 作为 InlineTrailingPanel 首元素，确保有限宽度下省略号生效！）
            var centerCol = new StackPanel
            {
                Tag = isSyntheticLog ? null : "GQ_Interactive",
                Orientation = Orientation.Vertical,
                VerticalAlignment = VerticalAlignment.Center,
                Background = Brushes.Transparent,
                Cursor = isSyntheticLog ? Cursors.Arrow : Cursors.Hand
            };

            var titleWrap = new InlineTrailingPanel();

            var titleTb = new TextBlock
            {
                Text = task.Title,
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 12.5,
                FontWeight = isDone ? FontWeights.Normal : FontWeights.Medium,
                Foreground = OrchardTheme.Brush(isDone ? palette.InkFaint : palette.Ink),
                TextTrimming = TextTrimming.CharacterEllipsis,
                VerticalAlignment = VerticalAlignment.Center
            };
            if (isDone)
                titleTb.TextDecorations = TextDecorations.Strikethrough;
            titleTbRef = titleTb;
            titleWrap.Children.Add(titleTb);

            var inlineBadges = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            if (task.Subtasks.Total > 0 && !isSyntheticLog)
            {
                var miniSkewer = FruitVectorRenderer.CreateMiniSubtaskSkewerBadge(
                    task.Subtasks.Done,
                    task.Subtasks.Total,
                    task.FruitKind ?? FruitKind.Tanghulu,
                    palette);
                var subToggleBtn = OrchardTheme.CreateBareButton(
                    miniSkewer,
                    "展开 / 收起子任务串",
                    onClick: onToggleExpandSubtasks);
                subToggleBtn.Margin = new Thickness(5, 0, 0, 0);
                inlineBadges.Children.Add(subToggleBtn);
            }

            if (task.Chain != null && !isSyntheticLog)
            {
                var chainBadge = FourFruitAteliersBuilder.CreateChainSkewerBadge(
                    task.Chain,
                    task,
                    task.FruitKind ?? FruitKind.Tanghulu,
                    palette,
                    chainMembersProvider,
                    onSelectChainMember,
                    onAppendChainContinuation,
                    onUnlinkChain);
                chainBadge.Margin = new Thickness(5, 0, 0, 0);
                inlineBadges.Children.Add(chainBadge);
            }

            if (task.Streak is int streak && streak >= 2)
            {
                inlineBadges.Children.Add(new Border
                {
                    CornerRadius = new CornerRadius(8),
                    Background = OrchardTheme.Brush(palette.TrayBg),
                    Padding = new Thickness(4.5, 1, 4.5, 1),
                    Margin = new Thickness(5, 0, 0, 0),
                    Child = new TextBlock
                    {
                        Text = $"{streak}天",
                        FontFamily = OrchardTheme.MonoFont,
                        FontSize = 9,
                        FontWeight = FontWeights.Medium,
                        Foreground = OrchardTheme.Brush(palette.InkFaint)
                    }
                });
            }
            titleWrap.Children.Add(inlineBadges);
            centerCol.Children.Add(titleWrap);

            if (task.Tags.Count > 0 || task.Recur != null || isSyntheticLog)
            {
                var subRow = new StackPanel
                {
                    Orientation = Orientation.Horizontal,
                    Margin = new Thickness(0, 1.5, 0, 0)
                };
                if (isSyntheticLog)
                {
                    subRow.Children.Add(new TextBlock
                    {
                        Text = "今日已打卡",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 9.5,
                        FontWeight = FontWeights.Medium,
                        Foreground = OrchardTheme.Brush(palette.InkFaint),
                        Margin = new Thickness(0, 0, 5, 0)
                    });
                }
                else if (task.Recur != null)
                {
                    subRow.Children.Add(new TextBlock
                    {
                        Text = task.Recur.SummaryLabel,
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 9.5,
                        FontWeight = FontWeights.Medium,
                        Foreground = OrchardTheme.Brush(palette.FruitCat(FruitKind.Tennis)),
                        Margin = new Thickness(0, 0, 5, 0)
                    });
                }
                foreach (var tag in task.Tags.Take(2))
                {
                    subRow.Children.Add(new TextBlock
                    {
                        Text = $"#{tag.Name}",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 9.5,
                        FontWeight = FontWeights.Medium,
                        Foreground = OrchardTheme.Brush(palette.InkFaint),
                        Margin = new Thickness(0, 0, 4, 0)
                    });
                }
                centerCol.Children.Add(subRow);
            }

            if (!isDone && !isSyntheticLog && task.FruitKind == FruitKind.Tennis && task.Recur == null && onApplyServePreset != null)
            {
                var serveRow = new StackPanel
                {
                    Orientation = Orientation.Horizontal,
                    Margin = new Thickness(0, 3, 0, 0)
                };
                serveRow.Children.Add(new TextBlock
                {
                    Text = isPendingServeSetup ? "设置周期：" : "重复：",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 9.2,
                    FontWeight = isPendingServeSetup ? FontWeights.Bold : FontWeights.Medium,
                    Foreground = OrchardTheme.Brush(isPendingServeSetup ? palette.FruitCat(FruitKind.Tennis) : palette.InkFaint),
                    VerticalAlignment = VerticalAlignment.Center,
                    Margin = new Thickness(0, 0, 3, 0)
                });
                foreach (var preset in TennisServePresetExtensions.All)
                {
                    var capturedPreset = preset;
                    var spPill = new Border
                    {
                        CornerRadius = new CornerRadius(7),
                        Background = OrchardTheme.Brush(palette.FruitTone(FruitKind.Tennis)),
                        BorderBrush = OrchardTheme.Brush(palette.FruitCat(FruitKind.Tennis), isPendingServeSetup ? 0.65 : 0.35),
                        BorderThickness = new Thickness(0.8),
                        Padding = new Thickness(5.5, 1, 5.5, 1),
                        Margin = new Thickness(0, 0, 3.5, 0),
                        Child = new TextBlock
                        {
                            Text = capturedPreset.Label(),
                            FontFamily = OrchardTheme.PrimaryFont,
                            FontSize = 8.8,
                            FontWeight = FontWeights.SemiBold,
                            Foreground = OrchardTheme.Brush(palette.FruitCat(FruitKind.Tennis))
                        }
                    };
                    serveRow.Children.Add(OrchardTheme.CreateBareButton(
                        spPill,
                        $"设为「{capturedPreset.Label()}」重复习惯",
                        onClick: () => onApplyServePreset(capturedPreset)));
                }
                centerCol.Children.Add(serveRow);
            }

            bool rowDragMoved = false;
            centerCol.MouseLeftButtonUp += (_, e) =>
            {
                if (!rowDragMoved && !isSyntheticLog && e.OriginalSource is not Button)
                {
                    onOpenEditor();
                }
            };
            Grid.SetColumn(centerCol, 1);
            mainRow.Children.Add(centerCol);

            // 3. 行尾：优先级朱印 + 逾期柠檬标常驻（悬停绝不隐藏时间/优先级元信息！仅在左侧优雅补出紧凑子任务/编辑轻钮）
            var rightHost = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(6, 0, 0, 0)
            };

            var hoverTools = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                VerticalAlignment = VerticalAlignment.Center,
                Visibility = Visibility.Collapsed,
                Margin = new Thickness(0, 0, 4, 0)
            };
            if (!isSyntheticLog)
            {
                var focusToolBtn = CreateRowQuickToolButton(
                    VectorIconKind.PlayFilled,
                    "以此任务开始番茄专注",
                    palette,
                    onFocusTask);
                hoverTools.Children.Add(focusToolBtn);

                if (task.Subtasks.Total == 0)
                {
                    var subBtn = CreateRowQuickToolButton(
                        VectorIconKind.SubtaskIndent,
                        "添加子任务",
                        palette,
                        onToggleExpandSubtasks);
                    subBtn.Margin = new Thickness(3, 0, 0, 0);
                    hoverTools.Children.Add(subBtn);
                }
                var editToolBtn = CreateRowQuickToolButton(
                    VectorIconKind.Ellipsis,
                    "编辑任务详情与更多操作",
                    palette,
                    onOpenEditor);
                editToolBtn.Margin = new Thickness(3, 0, 0, 0);
                hoverTools.Children.Add(editToolBtn);
            }
            rightHost.Children.Add(hoverTools);

            if (readyToSealTanghulu)
            {
                var sealPill = new Border
                {
                    CornerRadius = new CornerRadius(8),
                    Background = OrchardTheme.Brush(palette.StatusJade),
                    Padding = new Thickness(6, 2, 6, 2),
                    Margin = new Thickness(0, 0, 4, 0),
                    Child = new TextBlock
                    {
                        Text = "归档",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 9.2,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = OrchardTheme.Brush(Colors.White)
                    }
                };
                rightHost.Children.Add(OrchardTheme.CreateBareButton(
                    sealPill,
                    "子任务已全部完成 · 点击完成并归档",
                    onClick: onSealProject));
            }
            else if (!isDone && !isSyntheticLog && !task.ParentId.HasValue &&
                     (overdueDays >= 2 || task.FruitKind == FruitKind.Lemon) &&
                     task.Subtasks.Total == 0 && onSliceLemonIcebreaker != null)
            {
                var slicePill = new Border
                {
                    CornerRadius = new CornerRadius(8),
                    Background = OrchardTheme.Brush(palette.FruitTone(FruitKind.Lemon)),
                    Padding = new Thickness(5.5, 1.5, 5.5, 1.5),
                    Margin = new Thickness(0, 0, 4, 0),
                    Child = new TextBlock
                    {
                        Text = "5分钟起步",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 8.8,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = OrchardTheme.Brush(palette.FruitCat(FruitKind.Lemon))
                    }
                };
                rightHost.Children.Add(OrchardTheme.CreateBareButton(
                    slicePill,
                    "自动拆出一条 5 分钟即可做完的第一步",
                    onClick: () => onSliceLemonIcebreaker(false)));
            }

            var statusGroup = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            if (task.Priority >= 2 && !isDone)
            {
                statusGroup.Children.Add(new Border
                {
                    CornerRadius = new CornerRadius(4),
                    Background = OrchardTheme.Brush(palette.SealVermilion, 0.12),
                    Padding = new Thickness(4.5, 1, 4.5, 1),
                    Margin = new Thickness(0, 0, 4, 0),
                    Child = new TextBlock
                    {
                        Text = "紧急",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 9.2,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = OrchardTheme.Brush(palette.SealVermilion)
                    }
                });
            }
            else if (task.Priority == 1 && !isDone)
            {
                statusGroup.Children.Add(new TextBlock
                {
                    Text = "重要",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 9.2,
                    FontWeight = FontWeights.Medium,
                    Foreground = OrchardTheme.Brush(palette.PriorityImportant),
                    Margin = new Thickness(0, 0, 4, 0),
                    VerticalAlignment = VerticalAlignment.Center
                });
            }

            if (dueInfo is var (dueText, ovDays))
            {
                statusGroup.Children.Add(new TextBlock
                {
                    Text = ovDays >= 7 ? $"逾期 {ovDays}天" : dueText,
                    FontFamily = OrchardTheme.MonoFont,
                    FontSize = 10.2,
                    FontWeight = ovDays > 0 ? FontWeights.SemiBold : FontWeights.Normal,
                    Foreground = OrchardTheme.Brush(ovDays > 0 ? palette.FruitCat(FruitKind.Lemon) : palette.InkFaint),
                    VerticalAlignment = VerticalAlignment.Center
                });
            }
            rightHost.Children.Add(statusGroup);

            Grid.SetColumn(rightHost, 2);
            mainRow.Children.Add(rightHost);
            outerCol.Children.Add(mainRow);

            // 4. 竖竹签子任务串展开区
            if (isSubtasksExpanded && !isSyntheticLog)
            {
                var subArena = new StackPanel
                {
                    Orientation = Orientation.Vertical,
                    Margin = new Thickness(0, 0, 8, 6)
                };

                // 竖竹签脊线贯穿子任务果标（严守 AGENTS.md）
                var spineGrid = new Grid();
                spineGrid.Children.Add(new Border
                {
                    Width = 2.0,
                    CornerRadius = new CornerRadius(1.0),
                    Background = OrchardTheme.Brush(palette.StickCore),
                    HorizontalAlignment = HorizontalAlignment.Left,
                    Margin = new Thickness(18, 3, 0, 3)
                });

                var subListStack = new StackPanel { Orientation = Orientation.Vertical };
                for (int sIdx = 0; sIdx < subtasks.Count; sIdx++)
                {
                    int capturedIdx = sIdx;
                    var capturedSub = subtasks[sIdx];
                    bool subDone = capturedSub.Status == TaskStatus.Done;
                    var subRow = new Grid
                    {
                        Margin = new Thickness(11.5, 2, 0, 2)
                    };
                    subRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                    subRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                    subRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                    FruitKind? subFruit = capturedSub.FruitKind ?? task.FruitKind;
                    FrameworkElement subIcon = subFruit.HasValue
                        ? FruitVectorRenderer.CreateFruitEmblem(
                            subFruit.Value, 15, subDone ? FruitVisualMode.Flat : FruitVisualMode.Line, palette, solo: true, tiny: true)
                        : FruitVectorRenderer.CreatePlainRingOrStamp(
                            14, subDone, capturedSub.List?.Color ?? task.List?.Color, palette);

                    Button? subBtnRef = null;
                    var subCheckBtn = OrchardTheme.CreateBareButton(
                        subIcon,
                        subDone ? "撤回子任务完成" : "完成子任务",
                        onClick: () =>
                        {
                            var (snx, sny) = subBtnRef != null ? ComputeCheckboxNormOrigin(subBtnRef, dragCardRoot) : (0.12, 0.66);
                            onToggleComplete(capturedSub, snx, sny);
                        });
                    subBtnRef = subCheckBtn;
                    subCheckBtn.Margin = new Thickness(0, 0, 7, 0);
                    Grid.SetColumn(subCheckBtn, 0);
                    subRow.Children.Add(subCheckBtn);

                    var subTb = new TextBlock
                    {
                        Text = capturedSub.Title,
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 11.5,
                        Foreground = OrchardTheme.Brush(subDone ? palette.InkFaint : palette.InkSoft),
                        VerticalAlignment = VerticalAlignment.Center,
                        TextTrimming = TextTrimming.CharacterEllipsis
                    };
                    if (subDone)
                        subTb.TextDecorations = TextDecorations.Strikethrough;
                    Grid.SetColumn(subTb, 1);
                    subRow.Children.Add(subTb);

                    if (subtasks.Count >= 2 && !isDone && onReorderSubtasks != null)
                    {
                        var ordRow = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
                        ordRow.Children.Add(FourFruitAteliersBuilder.BuildMiniOrderArrow("↑", capturedIdx > 0, palette, () =>
                        {
                            var ids = subtasks.Select(x => x.Id).ToList();
                            (ids[capturedIdx], ids[capturedIdx - 1]) = (ids[capturedIdx - 1], ids[capturedIdx]);
                            onReorderSubtasks(ids);
                        }));
                        ordRow.Children.Add(FourFruitAteliersBuilder.BuildMiniOrderArrow("↓", capturedIdx + 1 < subtasks.Count, palette, () =>
                        {
                            var ids = subtasks.Select(x => x.Id).ToList();
                            (ids[capturedIdx], ids[capturedIdx + 1]) = (ids[capturedIdx + 1], ids[capturedIdx]);
                            onReorderSubtasks(ids);
                        }));
                        Grid.SetColumn(ordRow, 2);
                        subRow.Children.Add(ordRow);
                    }

                    subListStack.Children.Add(subRow);
                }
                spineGrid.Children.Add(subListStack);
                bool allSubsDone = subtasks.Count > 0 && subtasks.All(s => s.Status == TaskStatus.Done);
                if (allSubsDone || isSubtasksRecentlyCleared)
                {
                    spineGrid.Children.Add(FruitVectorRenderer.CreateSubtaskClearedSeal(palette));
                }
                subArena.Children.Add(spineGrid);

                // 添加子任务输入框
                var addSubGrid = new Grid { Margin = new Thickness(12, 4, 4, 0) };
                addSubGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                addSubGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

                Color plusCol = task.FruitKind is FruitKind pfk ? palette.FruitCat(pfk) : palette.Brand;
                var plusIcon = OrchardTheme.CreateVectorIcon(VectorIconKind.PlusCircle, 11, plusCol);
                plusIcon.Margin = new Thickness(0, 0, 5, 0);
                plusIcon.VerticalAlignment = VerticalAlignment.Center;
                Grid.SetColumn(plusIcon, 0);
                addSubGrid.Children.Add(plusIcon);

                var subInputHost = new Grid();
                var subHint = new TextBlock
                {
                    Text = "串入一颗子任务，回车添加…",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 11,
                    Foreground = OrchardTheme.Brush(palette.InkFaint),
                    IsHitTestVisible = false,
                    VerticalAlignment = VerticalAlignment.Center
                };
                subInputHost.Children.Add(subHint);

                var subBox = new TextBox
                {
                    Tag = $"GQ_SubtaskInput:{task.Id}",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 11,
                    Foreground = OrchardTheme.Brush(palette.Ink),
                    CaretBrush = OrchardTheme.Brush(palette.Brand),
                    Background = Brushes.Transparent,
                    BorderThickness = new Thickness(0)
                };
                subBox.TextChanged += (_, _) =>
                {
                    subHint.Visibility = string.IsNullOrEmpty(subBox.Text) ? Visibility.Visible : Visibility.Collapsed;
                };
                subBox.PreviewKeyDown += (_, e) =>
                {
                    if (e.Key == Key.Enter && e.ImeProcessedKey == Key.None)
                    {
                        e.Handled = true;
                        string t = subBox.Text.Trim();
                        if (!string.IsNullOrEmpty(t))
                        {
                            subBox.Text = "";
                            onAddSubtask(t);
                        }
                    }
                };
                subInputHost.Children.Add(subBox);
                Grid.SetColumn(subInputHost, 1);
                addSubGrid.Children.Add(subInputHost);
                subArena.Children.Add(addSubGrid);

                outerCol.Children.Add(subArena);
            }

            // 扁平底部分割细线 + 悬停柔和底色（消除卡片套卡片）
            outerCol.Children.Add(new Border
            {
                Height = 1,
                Background = OrchardTheme.Brush(palette.Line, 0.75),
                Margin = new Thickness(30, 0, 0, 0)
            });

            var cardFillBorder = new Border
            {
                CornerRadius = new CornerRadius(7),
                Background = isHighlighted
                    ? OrchardTheme.Brush(palette.BrandSoft)
                    : Brushes.Transparent
            };
            bgLayers.Children.Add(cardFillBorder);
            bgLayers.Children.Add(outerCol);

            var rowCard = new Border
            {
                Tag = "GQ_InteractiveRow",
                CornerRadius = new CornerRadius(7),
                BorderBrush = Brushes.Transparent,
                BorderThickness = new Thickness(0),
                Margin = new Thickness(0),
                Child = bgLayers
            };

            // 整行 >= 5px 位移直接起拖钟摆排期（严守 AGENTS.md：已完成任务与循环任务不可拖）
            if (!isDone && !isSyntheticLog && task.Recur == null && !task.VirtualOccurrence &&
                dragSession != null && dragCardRoot != null)
            {
                Point? rowPressPt = null;
                rowCard.PreviewMouseLeftButtonDown += (_, e) =>
                {
                    if (e.ClickCount > 1) return;
                    if (IsInsideNestedButtonOrInput(e.OriginalSource as DependencyObject, rowCard)) return;
                    rowPressPt = e.GetPosition(dragCardRoot);
                    rowDragMoved = false;
                };
                rowCard.PreviewMouseMove += (_, e) =>
                {
                    if (!rowPressPt.HasValue || e.LeftButton != MouseButtonState.Pressed) return;
                    Point cur = e.GetPosition(dragCardRoot);
                    if (!rowDragMoved)
                    {
                        if ((cur - rowPressPt.Value).Length < 5.0) return;
                        rowDragMoved = true;
                        rowCard.CaptureMouse();
                        dragSession.BeginDrag(task, dragCardRoot, cur, palette);
                    }
                    else
                    {
                        e.Handled = true;
                        dragSession.UpdateDrag(dragCardRoot, cur, palette);
                    }
                };
                rowCard.PreviewMouseLeftButtonUp += (_, e) =>
                {
                    if (!rowPressPt.HasValue) return;
                    rowPressPt = null;
                    if (rowDragMoved)
                    {
                        e.Handled = true;
                        if (rowCard.IsMouseCaptured)
                            rowCard.ReleaseMouseCapture();
                        dragSession.EndDrag(
                            (dragCardRoot.Tag as WorkspaceCoordinator)!,
                            dragCardRoot,
                            e.GetPosition(dragCardRoot));
                        rowCard.Dispatcher.BeginInvoke(new Action(() => rowDragMoved = false), DispatcherPriority.Input);
                    }
                };
            }

            rowCard.MouseEnter += (_, _) =>
            {
                if (!isHighlighted)
                {
                    cardFillBorder.Background = OrchardTheme.Brush(palette.TrayBg);
                }
                if (!isDone && !isSyntheticLog)
                {
                    hoverTools.Visibility = Visibility.Visible;
                }
            };
            rowCard.MouseLeave += (_, _) =>
            {
                if (!isHighlighted)
                {
                    cardFillBorder.Background = Brushes.Transparent;
                }
                hoverTools.Visibility = Visibility.Collapsed;
            };

            // 右键快捷菜单
            var ctxMenu = new ContextMenu();
            if (isSyntheticLog)
            {
                var undoItem = new MenuItem { Header = "撤回此次完成打卡" };
                undoItem.Click += (_, _) => onToggleComplete(task, 0.12, 0.64);
                ctxMenu.Items.Add(undoItem);
            }
            else
            {
                if (task.Recur == null && !task.VirtualOccurrence)
                {
                    var toToday = new MenuItem { Header = "改期至今天" };
                    toToday.Click += (_, _) => onReschedule(0);
                    ctxMenu.Items.Add(toToday);

                    var toTmr = new MenuItem { Header = "顺延至明天" };
                    toTmr.Click += (_, _) => onReschedule(1);
                    ctxMenu.Items.Add(toTmr);

                    var toNextWk = new MenuItem { Header = "顺延至 7 天后" };
                    toNextWk.Click += (_, _) => onReschedule(7);
                    ctxMenu.Items.Add(toNextWk);

                    ctxMenu.Items.Add(new Separator());
                }

                var moveSubMenu = new MenuItem { Header = "移入清单" };
                foreach (var lst in lists)
                {
                    var capturedList = lst;
                    var li = new MenuItem { Header = capturedList.ShortName };
                    li.Click += (_, _) => onMoveList(capturedList.Id);
                    moveSubMenu.Items.Add(li);
                }
                var toInbox = new MenuItem { Header = "移回收集箱" };
                toInbox.Click += (_, _) => onMoveList(null);
                moveSubMenu.Items.Add(toInbox);
                ctxMenu.Items.Add(moveSubMenu);

                var expSub = new MenuItem { Header = isSubtasksExpanded ? "收起子任务" : "展开子任务" };
                expSub.Click += (_, _) => onToggleExpandSubtasks();
                ctxMenu.Items.Add(expSub);

                var focusItem = new MenuItem { Header = "开始专注计时" };
                focusItem.Click += (_, _) => onFocusTask();
                ctxMenu.Items.Add(focusItem);

                if (onPinAsCountdown != null)
                {
                    var pinCd = new MenuItem { Header = "设为倒数日" };
                    pinCd.Click += (_, _) => onPinAsCountdown();
                    ctxMenu.Items.Add(pinCd);
                }

                if (readyToSealTanghulu && onSealProject != null)
                {
                    var sealMi = new MenuItem { Header = "完成并归档项目" };
                    sealMi.Click += (_, _) => onSealProject();
                    ctxMenu.Items.Add(sealMi);
                }

                if (!isDone && !task.ParentId.HasValue && onSliceLemonIcebreaker != null)
                {
                    var sliceMi = new MenuItem { Header = "拆出 5 分钟第一步" };
                    sliceMi.Click += (_, _) => onSliceLemonIcebreaker(false);
                    ctxMenu.Items.Add(sliceMi);
                }

                var editItem = new MenuItem { Header = "编辑任务详情…" };
                editItem.Click += (_, _) => onOpenEditor();
                ctxMenu.Items.Add(editItem);

                ctxMenu.Items.Add(new Separator());

                var delItem = new MenuItem { Header = "删除任务（可撤销）" };
                delItem.Click += (_, _) => onEraseDelete();
                ctxMenu.Items.Add(delItem);
            }
            rowCard.ContextMenu = ctxMenu;

            return rowCard;
        }

        private static bool IsInsideNestedButtonOrInput(DependencyObject? src, DependencyObject stopAt)
        {
            var cur = src;
            while (cur != null && !ReferenceEquals(cur, stopAt))
            {
                if (cur is ButtonBase or TextBoxBase or PasswordBox or ScrollBar or Thumb)
                    return true;
                cur = OrchardTheme.GetSafeParent(cur);
            }
            return false;
        }

        private static FrameworkElement CreateRowQuickToolButton(
            VectorIconKind icon,
            string tooltip,
            OrchardPalette palette,
            Action onClick)
        {
            var box = new Border
            {
                Width = 19,
                Height = 19,
                CornerRadius = new CornerRadius(5),
                Background = OrchardTheme.Brush(palette.TrayBg),
                Child = OrchardTheme.CreateVectorIcon(icon, 10, palette.InkSoft)
            };
            return OrchardTheme.CreateBareButton(box, tooltip, onClick: onClick);
        }

        /// <summary>
        /// 让子任务迷你签与连击徽标紧贴标题末尾排列（严守 AGENTS.md），同时在超长标题时自动为标题留出省略空间。
        /// </summary>
        private sealed class InlineTrailingPanel : Panel
        {
            protected override Size MeasureOverride(Size availableSize)
            {
                if (InternalChildren.Count == 0) return default;
                if (InternalChildren.Count == 1)
                {
                    InternalChildren[0].Measure(availableSize);
                    return InternalChildren[0].DesiredSize;
                }

                var lead = InternalChildren[0];
                var trail = InternalChildren[1];
                trail.Measure(new Size(double.PositiveInfinity, availableSize.Height));
                double remW = double.IsInfinity(availableSize.Width)
                    ? double.PositiveInfinity
                    : Math.Max(36, availableSize.Width - trail.DesiredSize.Width);
                lead.Measure(new Size(remW, availableSize.Height));

                double totalW = lead.DesiredSize.Width + trail.DesiredSize.Width;
                if (!double.IsInfinity(availableSize.Width))
                    totalW = Math.Min(availableSize.Width, totalW);
                return new Size(totalW, Math.Max(lead.DesiredSize.Height, trail.DesiredSize.Height));
            }

            protected override Size ArrangeOverride(Size finalSize)
            {
                if (InternalChildren.Count == 0) return finalSize;
                if (InternalChildren.Count == 1)
                {
                    InternalChildren[0].Arrange(new Rect(0, 0, finalSize.Width, finalSize.Height));
                    return finalSize;
                }

                var lead = InternalChildren[0];
                var trail = InternalChildren[1];
                double trailW = Math.Min(finalSize.Width, trail.DesiredSize.Width);
                double leadW = Math.Min(lead.DesiredSize.Width, Math.Max(0, finalSize.Width - trailW));

                double leadY = Math.Max(0, (finalSize.Height - lead.DesiredSize.Height) * 0.5);
                double trailY = Math.Max(0, (finalSize.Height - trail.DesiredSize.Height) * 0.5);

                lead.Arrange(new Rect(0, leadY, leadW, lead.DesiredSize.Height));
                trail.Arrange(new Rect(leadW, trailY, trailW, trail.DesiredSize.Height));
                return finalSize;
            }
        }

        /// <summary>
        /// 已无损收纳折叠提示条（方便用户随时展开查看或恢复常显）。
        /// </summary>
        public static FrameworkElement CreateFoldedCompletedSummaryBar(
            int foldedCount,
            bool isShowingFolded,
            OrchardPalette palette,
            Action onToggleShow,
            Action onRestoreAll)
        {
            var row = new Grid();
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var labelTb = new TextBlock
            {
                Text = $"{(isShowingFolded ? "▾" : "▸")} 已完成 {foldedCount} 项",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 10.2,
                FontWeight = FontWeights.SemiBold,
                Foreground = OrchardTheme.Brush(palette.InkSoft),
                VerticalAlignment = VerticalAlignment.Center
            };
            Grid.SetColumn(labelTb, 0);
            row.Children.Add(labelTb);

            var hintTb = new TextBlock
            {
                Text = isShowingFolded ? "收起" : "展开",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 9.6,
                FontWeight = FontWeights.SemiBold,
                Foreground = OrchardTheme.Brush(palette.InkFaint),
                VerticalAlignment = VerticalAlignment.Center
            };
            Grid.SetColumn(hintTb, 1);
            row.Children.Add(hintTb);

            var bar = new Border
            {
                CornerRadius = new CornerRadius(6),
                Background = Brushes.Transparent,
                Padding = new Thickness(6, 5, 6, 5),
                Margin = new Thickness(0, 4, 0, 1),
                Child = row
            };
            bar.MouseEnter += (_, _) => bar.Background = OrchardTheme.Brush(palette.WellBg);
            bar.MouseLeave += (_, _) => bar.Background = Brushes.Transparent;
            return OrchardTheme.CreateBareButton(bar, isShowingFolded ? "收起已完成事项" : "展开查看已完成事项", onClick: onToggleShow);
        }
    }

    // =========================================================================
    // 2. 内联任务编辑弹窗（完整实现 AGENTS.md 未保存改动二次确认、防按键连发、全清单选择与 saveThen 改期）
    // =========================================================================
    public sealed class TaskEditWindow : Window
    {
        private readonly TaskItem _task;
        private readonly IReadOnlyList<TaskList> _lists;
        private readonly OrchardPalette _palette;
        private readonly WorkspaceCoordinator.ThemeStyle _themeStyle;
        private readonly Action<string, string, int> _onSave;
        private readonly Action<int> _onReschedule;
        private readonly Action<int?> _onMoveList;
        private readonly Action _onErase;
        private readonly Func<string, string, Task<List<DecomposeStepItem>>>? _onAiDecompose;
        private readonly Action<List<DecomposeStepItem>>? _onCommitDecomposedSteps;
        private readonly Action<string, string, int?>? _onPinAsCountdown;
        private readonly IReadOnlyList<TaskItem>? _chainMembers;
        private readonly Action<string>? _onAppendChainContinuation;
        private readonly Action? _onUnlinkChain;
        private readonly Action<TennisServePreset>? _onApplyServePreset;
        private readonly DispatcherTimer _discardResetTimer;

        private string _titleValue;
        private string _notesValue;
        private int _priorityValue;
        private int? _selectedListId;
        private bool _confirmDiscard;
        private List<DecomposeStepItem> _decomposedSteps = new();
        private bool _isDecomposing;
        private string _continuationDraft = "";

        public TaskEditWindow(
            Window owner,
            TaskItem task,
            IReadOnlyList<TaskList> lists,
            OrchardPalette palette,
            WorkspaceCoordinator.ThemeStyle themeStyle,
            Action<string, string, int> onSave,
            Action<int> onReschedule,
            Action<int?> onMoveList,
            Action onErase,
            Func<string, string, Task<List<DecomposeStepItem>>>? onAiDecompose = null,
            Action<List<DecomposeStepItem>>? onCommitDecomposedSteps = null,
            Action<string, string, int?>? onPinAsCountdown = null,
            IReadOnlyList<TaskItem>? chainMembers = null,
            Action<string>? onAppendChainContinuation = null,
            Action? onUnlinkChain = null,
            Action<TennisServePreset>? onApplyServePreset = null)
        {
            Owner = owner;
            _task = task;
            _lists = lists;
            _palette = palette;
            _themeStyle = themeStyle;
            _onSave = onSave;
            _onReschedule = onReschedule;
            _onMoveList = onMoveList;
            _onErase = onErase;
            _onAiDecompose = onAiDecompose;
            _onCommitDecomposedSteps = onCommitDecomposedSteps;
            _onPinAsCountdown = onPinAsCountdown;
            _chainMembers = chainMembers;
            _onAppendChainContinuation = onAppendChainContinuation;
            _onUnlinkChain = onUnlinkChain;
            _onApplyServePreset = onApplyServePreset;

            _titleValue = task.Title;
            _notesValue = task.Notes;
            _priorityValue = task.Priority;
            _selectedListId = task.ListId;

            _discardResetTimer = new DispatcherTimer { Interval = TimeSpan.FromSeconds(3) };
            _discardResetTimer.Tick += (_, _) =>
            {
                _discardResetTimer.Stop();
                if (_confirmDiscard)
                {
                    _confirmDiscard = false;
                    RebuildUi();
                }
            };
            Closed += (_, _) => _discardResetTimer.Stop();

            Title = "编辑任务";
            Width = 316;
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
                if (e.IsRepeat)
                {
                    e.Handled = true;
                    return;
                }
                if (e.Key == Key.Escape)
                {
                    e.Handled = true;
                    RequestSafeClose();
                }
            };

            RebuildUi();
        }

        private bool IsDirty =>
            _titleValue != _task.Title ||
            _notesValue != _task.Notes ||
            _priorityValue != _task.Priority ||
            _selectedListId != _task.ListId;

        private void RequestSafeClose()
        {
            if (IsDirty && !_confirmDiscard)
            {
                _confirmDiscard = true;
                _discardResetTimer.Stop();
                _discardResetTimer.Start();
                RebuildUi();
                return;
            }
            _discardResetTimer.Stop();
            _confirmDiscard = false;
            Close();
        }

        private bool SaveIfDirty()
        {
            string clean = _titleValue.Trim();
            if (string.IsNullOrEmpty(clean)) return false;
            if (!IsDirty) return true;

            if (_selectedListId != _task.ListId)
            {
                _onMoveList(_selectedListId);
            }
            if (clean != _task.Title || _notesValue != _task.Notes || _priorityValue != _task.Priority)
            {
                _onSave(clean, _notesValue, _priorityValue);
            }
            return true;
        }

        private void RebuildUi()
        {
            var col = new StackPanel { Orientation = Orientation.Vertical, Margin = new Thickness(12) };

            // 顶栏：编辑果签（可拖拽）+ 二次确认关闭钮
            var topGrid = new Grid { Margin = new Thickness(0, 0, 0, 8), Background = Brushes.Transparent };
            topGrid.MouseLeftButtonDown += (_, e) =>
            {
                if (e.ButtonState == MouseButtonState.Pressed &&
                    !OrchardTheme.IsInteractiveElement(e.OriginalSource as DependencyObject))
                {
                    try { DragMove(); } catch { }
                }
            };
            topGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            topGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var headTb = new TextBlock
            {
                Text = "编辑任务",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 12.5,
                FontWeight = FontWeights.Bold,
                Foreground = OrchardTheme.Brush(_palette.Ink),
                VerticalAlignment = VerticalAlignment.Center
            };
            Grid.SetColumn(headTb, 0);
            topGrid.Children.Add(headTb);

            var closeVisual = _confirmDiscard
                ? (UIElement)new Border
                {
                    CornerRadius = new CornerRadius(5),
                    Background = OrchardTheme.Brush(_palette.Brand),
                    Padding = new Thickness(7, 2.5, 7, 2.5),
                    Child = new TextBlock
                    {
                        Text = "放弃修改",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 10,
                        FontWeight = FontWeights.Bold,
                        Foreground = OrchardTheme.Brush(_palette.OnBrand)
                    }
                }
                : new Border
                {
                    Width = 22,
                    Height = 22,
                    CornerRadius = new CornerRadius(6),
                    Background = OrchardTheme.Brush(_palette.TrayBg),
                    Child = OrchardTheme.CreateVectorIcon(VectorIconKind.CloseX, 10, _palette.InkFaint, 1.8)
                };

            var closeBtn = OrchardTheme.CreateBareButton(closeVisual, "关闭编辑器（Esc）", onClick: RequestSafeClose);
            Grid.SetColumn(closeBtn, 1);
            topGrid.Children.Add(closeBtn);
            col.Children.Add(topGrid);

            // 标题框（圆角容器零直角穿刺）
            var (titleHost, titleBox) = OrchardTheme.CreateRoundedTextBoxHost(_titleValue, _palette, "任务标题");
            titleBox.FontSize = 12;
            titleBox.FontWeight = FontWeights.SemiBold;
            titleBox.TextChanged += (_, _) =>
            {
                _titleValue = titleBox.Text;
                if (_confirmDiscard) _confirmDiscard = false;
            };
            titleHost.Margin = new Thickness(0, 0, 0, 6);
            col.Children.Add(titleHost);

            // 备注框（圆角容器零直角穿刺）
            var (notesHost, notesBox) = OrchardTheme.CreateRoundedTextBoxHost(_notesValue, _palette, "备注（可选）", multiline: true, fixedHeight: 54);
            notesBox.FontSize = 11;
            notesBox.Foreground = OrchardTheme.Brush(_palette.InkSoft);
            notesBox.TextChanged += (_, _) =>
            {
                _notesValue = notesBox.Text;
                if (_confirmDiscard) _confirmDiscard = false;
            };
            notesHost.BorderBrush = OrchardTheme.Brush(_palette.Line);
            notesHost.Margin = new Thickness(0, 0, 0, 8);
            col.Children.Add(notesHost);

            // 清单选择（收集箱 + 四果实色 Flat + 全体自建清单）
            var listScroller = new ScrollViewer
            {
                HorizontalScrollBarVisibility = ScrollBarVisibility.Auto,
                VerticalScrollBarVisibility = ScrollBarVisibility.Disabled,
                Margin = new Thickness(0, 0, 0, 8)
            };
            var listRow = new StackPanel { Orientation = Orientation.Horizontal };

            // 收集箱芯片
            bool inboxSelected = !_selectedListId.HasValue;
            var inboxChipContent = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            inboxChipContent.Children.Add(FruitVectorRenderer.CreatePlainRingOrStamp(12, false, null, _palette, isSquare: true));
            inboxChipContent.Children.Add(new TextBlock
            {
                Text = "收集箱",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 10,
                FontWeight = FontWeights.Medium,
                Foreground = OrchardTheme.Brush(_palette.Ink),
                Margin = new Thickness(3.5, 0, 0, 0)
            });
            var inboxBorder = new Border
            {
                CornerRadius = new CornerRadius(5),
                Background = OrchardTheme.Brush(inboxSelected ? _palette.CardRaised : _palette.TrayBg),
                BorderBrush = OrchardTheme.Brush(inboxSelected ? _palette.Ink : _palette.Line),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(6, 3, 6, 3),
                Margin = new Thickness(0, 0, 4, 0),
                Child = inboxChipContent
            };
            listRow.Children.Add(OrchardTheme.CreateBareButton(inboxBorder, "移回收集箱", onClick: () =>
            {
                _selectedListId = null;
                _confirmDiscard = false;
                RebuildUi();
            }));

            foreach (var lst in _lists)
            {
                var capturedList = lst;
                bool active = _selectedListId == capturedList.Id;
                var chipStack = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
                if (capturedList.Kind.ToFruit() is FruitKind fk)
                {
                    chipStack.Children.Add(FruitVectorRenderer.CreateFruitEmblem(fk, 12, FruitVisualMode.Flat, _palette, solo: true, tiny: true));
                }
                else
                {
                    chipStack.Children.Add(FruitVectorRenderer.CreatePlainRingOrStamp(12, false, capturedList.Color, _palette, isSquare: true));
                }
                chipStack.Children.Add(new TextBlock
                {
                    Text = capturedList.ShortName,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10,
                    FontWeight = FontWeights.Medium,
                    Foreground = OrchardTheme.Brush(_palette.Ink),
                    Margin = new Thickness(3.5, 0, 0, 0)
                });

                Brush chipBg = !active
                    ? OrchardTheme.Brush(_palette.TrayBg)
                    : (capturedList.Kind.ToFruit() is FruitKind fk2
                        ? OrchardTheme.Brush(_palette.FruitTone(fk2))
                        : OrchardTheme.HexBrush(capturedList.Color, 0.20));

                Brush chipBorder = !active
                    ? OrchardTheme.Brush(_palette.Line)
                    : (capturedList.Kind.ToFruit() is FruitKind fk3
                        ? OrchardTheme.Brush(_palette.FruitCat(fk3))
                        : OrchardTheme.HexBrush(capturedList.Color));

                var lstBorder = new Border
                {
                    CornerRadius = new CornerRadius(5),
                    Background = chipBg,
                    BorderBrush = chipBorder,
                    BorderThickness = new Thickness(1),
                    Padding = new Thickness(6, 3, 6, 3),
                    Margin = new Thickness(0, 0, 4, 0),
                    Child = chipStack
                };
                listRow.Children.Add(OrchardTheme.CreateBareButton(lstBorder, capturedList.Name, onClick: () =>
                {
                    _selectedListId = capturedList.Id;
                    _confirmDiscard = false;
                    RebuildUi();
                }));
            }
            listScroller.Content = listRow;
            col.Children.Add(listScroller);

            // 优先级（平常墨色细线，要紧/急朱砂）+ 今天/明天快捷改期（saveThen 自动先保存）
            var prioGrid = new Grid { Margin = new Thickness(0, 0, 0, 8) };
            prioGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            prioGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var prioLeft = new StackPanel { Orientation = Orientation.Horizontal };
            string[] pLabels = { "普通", "重要", "紧急" };
            for (int p = 0; p < 3; p++)
            {
                int capturedP = p;
                bool pActive = _priorityValue == capturedP;
                var pBorder = new Border
                {
                    CornerRadius = new CornerRadius(5),
                    Background = pActive
                        ? OrchardTheme.Brush(capturedP == 0 ? _palette.CardRaised : _palette.BrandSoft)
                        : OrchardTheme.Brush(_palette.TrayBg),
                    BorderBrush = pActive
                        ? OrchardTheme.Brush(capturedP == 0 ? _palette.Ink : _palette.Brand)
                        : OrchardTheme.Brush(_palette.Line),
                    BorderThickness = new Thickness(1),
                    Padding = new Thickness(7, 2.5, 7, 2.5),
                    Margin = new Thickness(0, 0, 4, 0),
                    Child = new TextBlock
                    {
                        Text = pLabels[capturedP],
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 10,
                        FontWeight = pActive ? FontWeights.SemiBold : FontWeights.Normal,
                        Foreground = OrchardTheme.Brush(
                            pActive ? (capturedP == 0 ? _palette.Ink : _palette.Brand) : _palette.InkSoft)
                    }
                };
                prioLeft.Children.Add(OrchardTheme.CreateBareButton(pBorder, pLabels[capturedP], onClick: () =>
                {
                    _priorityValue = capturedP;
                    _confirmDiscard = false;
                    RebuildUi();
                }));
            }
            Grid.SetColumn(prioLeft, 0);
            prioGrid.Children.Add(prioLeft);

            if (_task.Recur == null && !_task.VirtualOccurrence)
            {
                var dateRight = new StackPanel { Orientation = Orientation.Horizontal };
                dateRight.Children.Add(CreateSmallOutlineAction("今天", _palette, () =>
                {
                    if (!SaveIfDirty()) return;
                    _onReschedule(0);
                    Close();
                }));
                var tmrBtn = CreateSmallOutlineAction("明天", _palette, () =>
                {
                    if (!SaveIfDirty()) return;
                    _onReschedule(1);
                    Close();
                });
                tmrBtn.Margin = new Thickness(4, 0, 0, 0);
                dateRight.Children.Add(tmrBtn);
                Grid.SetColumn(dateRight, 1);
                prioGrid.Children.Add(dateRight);
            }
            col.Children.Add(prioGrid);

            // 灵犀拆解步骤 & 设为吉日倒数签快捷行
            if (_onAiDecompose != null || _onPinAsCountdown != null)
            {
                var smartTools = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 0, 0, 7) };
                if (_onAiDecompose != null && !_task.ParentId.HasValue)
                {
                    var decPill = new Border
                    {
                        CornerRadius = new CornerRadius(5),
                        Background = OrchardTheme.Brush(_palette.BrandSoft),
                        BorderBrush = OrchardTheme.Brush(_palette.Brand, 0.40),
                        BorderThickness = new Thickness(1),
                        Padding = new Thickness(7, 3, 7, 3),
                        Margin = new Thickness(0, 0, 5, 0),
                        Child = new TextBlock
                        {
                            Text = _isDecomposing ? "正在拆分…" : "✦ AI 拆分子任务",
                            FontFamily = OrchardTheme.PrimaryFont,
                            FontSize = 9.5,
                            FontWeight = FontWeights.Bold,
                            Foreground = OrchardTheme.Brush(_palette.Brand)
                        }
                    };
                    smartTools.Children.Add(OrchardTheme.CreateBareButton(decPill, "自动将此任务拆解为 3~6 个可执行子步骤", onClick: async () =>
                    {
                        if (_isDecomposing || string.IsNullOrWhiteSpace(_titleValue)) return;
                        _isDecomposing = true;
                        RebuildUi();
                        _decomposedSteps = await _onAiDecompose(_titleValue.Trim(), _notesValue);
                        _isDecomposing = false;
                        RebuildUi();
                    }));
                }

                if (_onPinAsCountdown != null)
                {
                    smartTools.Children.Add(CreateSmallOutlineAction("设为倒数日", _palette, () =>
                    {
                        if (!SaveIfDirty()) return;
                        _onPinAsCountdown(_titleValue.Trim(), _notesValue, _selectedListId);
                        Close();
                    }));
                }
                col.Children.Add(smartTools);
            }

            if (_decomposedSteps.Count > 0 && _onCommitDecomposedSteps != null)
            {
                var stepsCol = new StackPanel { Orientation = Orientation.Vertical };
                foreach (var step in _decomposedSteps)
                {
                    var captured = step;
                    var sRow = new Grid { Margin = new Thickness(0, 2, 0, 2) };
                    sRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                    sRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

                    var cb = OrchardTheme.CreateBareButton(
                        SmartFolioModulesBuilder.BuildVermilionOutlineCheckbox(captured.Selected, _palette),
                        onClick: () =>
                        {
                            captured.Selected = !captured.Selected;
                            RebuildUi();
                        });
                    cb.Margin = new Thickness(0, 0, 6, 0);
                    Grid.SetColumn(cb, 0);
                    sRow.Children.Add(cb);

                    var stTb = new TextBlock
                    {
                        Text = captured.DurationMin.HasValue ? $"{captured.Title}（{captured.DurationMin.Value}m）" : captured.Title,
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 10,
                        Foreground = OrchardTheme.Brush(captured.Selected ? _palette.Ink : _palette.InkFaint),
                        TextTrimming = TextTrimming.CharacterEllipsis
                    };
                    Grid.SetColumn(stTb, 1);
                    sRow.Children.Add(stTb);
                    stepsCol.Children.Add(sRow);
                }

                int selSteps = _decomposedSteps.Count(s => s.Selected);
                var commitStepsBtn = OrchardTheme.CreateBareButton(
                    new Border
                    {
                        CornerRadius = new CornerRadius(5),
                        Background = OrchardTheme.Brush(selSteps > 0 ? _palette.Brand : _palette.InkFaint),
                        Padding = new Thickness(8, 3, 8, 3),
                        Margin = new Thickness(0, 5, 0, 0),
                        HorizontalAlignment = HorizontalAlignment.Right,
                        Child = new TextBlock
                        {
                            Text = $"添加子任务（{selSteps}）",
                            FontFamily = OrchardTheme.PrimaryFont,
                            FontSize = 9.5,
                            FontWeight = FontWeights.Bold,
                            Foreground = OrchardTheme.Brush(_palette.OnBrand)
                        }
                    },
                    onClick: () =>
                    {
                        if (selSteps <= 0) return;
                        if (!SaveIfDirty()) return;
                        _onCommitDecomposedSteps(_decomposedSteps);
                        Close();
                    });
                stepsCol.Children.Add(commitStepsBtn);

                col.Children.Add(new Border
                {
                    CornerRadius = new CornerRadius(6),
                    Background = OrchardTheme.Brush(_palette.Card),
                    BorderBrush = OrchardTheme.Brush(_palette.Line),
                    BorderThickness = new Thickness(1),
                    Padding = new Thickness(7, 5, 7, 5),
                    Margin = new Thickness(0, 0, 0, 8),
                    Child = stepsCol
                });
            }

            // 单条软胶橡皮擦抹去滑轨（之前插入网球发球定拍与延续链管理区）
            bool isTennisSelected = _lists.FirstOrDefault(l => l.Id == _selectedListId)?.Kind == ListKind.Tennis ||
                                    (!_selectedListId.HasValue && _task.FruitKind == FruitKind.Tennis);
            if (_onApplyServePreset != null && _task.Recur == null && !_task.VirtualOccurrence && isTennisSelected)
            {
                var serveBar = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 0, 0, 8) };
                serveBar.Children.Add(new TextBlock
                {
                    Text = "重复周期：",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 9.8,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(_palette.FruitCat(FruitKind.Tennis)),
                    VerticalAlignment = VerticalAlignment.Center,
                    Margin = new Thickness(0, 0, 4, 0)
                });
                foreach (var preset in TennisServePresetExtensions.All)
                {
                    var capturedPreset = preset;
                    var spBox = new Border
                    {
                        CornerRadius = new CornerRadius(5),
                        Background = OrchardTheme.Brush(_palette.FruitTone(FruitKind.Tennis)),
                        BorderBrush = OrchardTheme.Brush(_palette.FruitCat(FruitKind.Tennis), 0.45),
                        BorderThickness = new Thickness(1),
                        Padding = new Thickness(6, 2.5, 6, 2.5),
                        Margin = new Thickness(0, 0, 4, 0),
                        Child = new TextBlock
                        {
                            Text = capturedPreset.Label(),
                            FontFamily = OrchardTheme.PrimaryFont,
                            FontSize = 9.2,
                            FontWeight = FontWeights.SemiBold,
                            Foreground = OrchardTheme.Brush(_palette.FruitCat(FruitKind.Tennis))
                        }
                    };
                    serveBar.Children.Add(OrchardTheme.CreateBareButton(
                        spBox,
                        $"自动保存并设定「{capturedPreset.Label()}」循环发球",
                        onClick: () =>
                        {
                            if (!SaveIfDirty()) return;
                            _onApplyServePreset(capturedPreset);
                            Close();
                        }));
                }
                col.Children.Add(serveBar);
            }

            if (_onAppendChainContinuation != null && !_task.ParentId.HasValue && !_task.VirtualOccurrence)
            {
                var members = (_chainMembers != null && _chainMembers.Count > 0)
                    ? _chainMembers
                    : new List<TaskItem> { _task };
                var tailTask = members[^1];
                bool isAtTail = tailTask.RealTaskId == _task.RealTaskId;
                string appendLabel = isAtTail ? "添加下一步" : "加到最后一步";
                string appendTooltip = isAtTail
                    ? $"自动保存当前修改并添加在「{_task.Title}」后面"
                    : $"自动保存当前修改并添加在最后一步「{tailTask.Title}」后面";

                var chainBoxCol = new StackPanel { Orientation = Orientation.Vertical };
                var chainHead = new Grid { Margin = new Thickness(0, 0, 0, 4) };
                chainHead.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                chainHead.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                string chainTitleText = _task.Chain != null
                    ? $"顺序任务 · 第 {_task.Chain.Pos}/{_task.Chain.Total} 步"
                    : "顺序任务 · 按步骤依次推进";
                chainHead.Children.Add(new TextBlock
                {
                    Text = chainTitleText,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 9.8,
                    FontWeight = FontWeights.Bold,
                    Foreground = OrchardTheme.Brush(_palette.FruitCat(FruitKind.Tanghulu))
                });

                if (_task.Chain != null && _onUnlinkChain != null)
                {
                    var unlinkBtn = OrchardTheme.CreateBareButton(
                        new TextBlock
                        {
                            Text = "取消关联",
                            FontFamily = OrchardTheme.PrimaryFont,
                            FontSize = 9.4,
                            Foreground = OrchardTheme.Brush(_palette.InkFaint)
                        },
                        "自动保存并将此任务从延续链中断开",
                        onClick: () =>
                        {
                            if (!SaveIfDirty()) return;
                            _onUnlinkChain();
                            Close();
                        });
                    Grid.SetColumn(unlinkBtn, 1);
                    chainHead.Children.Add(unlinkBtn);
                }
                chainBoxCol.Children.Add(chainHead);

                var chainInputGrid = new Grid();
                chainInputGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                chainInputGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                var cHost = new Grid();
                var cHint = new TextBlock
                {
                    Text = isAtTail ? "输入下一步任务…" : $"添加在「{tailTask.Title}」之后…",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10,
                    Foreground = OrchardTheme.Brush(_palette.InkFaint),
                    IsHitTestVisible = false,
                    VerticalAlignment = VerticalAlignment.Center,
                    Margin = new Thickness(6, 0, 4, 0),
                    Visibility = string.IsNullOrEmpty(_continuationDraft) ? Visibility.Visible : Visibility.Collapsed
                };
                var cBox = new TextBox
                {
                    Text = _continuationDraft,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10.2,
                    Foreground = OrchardTheme.Brush(_palette.Ink),
                    CaretBrush = OrchardTheme.Brush(_palette.Brand),
                    Background = OrchardTheme.Brush(_palette.CardRaised),
                    BorderBrush = OrchardTheme.Brush(_palette.Line),
                    BorderThickness = new Thickness(1),
                    Padding = new Thickness(5, 3, 5, 3)
                };
                cBox.TextChanged += (_, _) =>
                {
                    _continuationDraft = cBox.Text;
                    cHint.Visibility = string.IsNullOrEmpty(cBox.Text) ? Visibility.Visible : Visibility.Collapsed;
                };
                void CommitChainAppend()
                {
                    string nextT = _continuationDraft.Trim();
                    if (string.IsNullOrEmpty(nextT)) return;
                    if (!SaveIfDirty()) return;
                    _onAppendChainContinuation(nextT);
                    Close();
                }
                cBox.PreviewKeyDown += (_, e) =>
                {
                    if (e.Key == Key.Enter && e.ImeProcessedKey == Key.None)
                    {
                        e.Handled = true;
                        CommitChainAppend();
                    }
                };
                cHost.Children.Add(cBox);
                cHost.Children.Add(cHint);
                Grid.SetColumn(cHost, 0);
                chainInputGrid.Children.Add(cHost);

                var appendBtn = CreateSmallOutlineAction(appendLabel, _palette, CommitChainAppend);
                appendBtn.ToolTip = appendTooltip;
                appendBtn.Margin = new Thickness(5, 0, 0, 0);
                Grid.SetColumn(appendBtn, 1);
                chainInputGrid.Children.Add(appendBtn);
                chainBoxCol.Children.Add(chainInputGrid);

                col.Children.Add(new Border
                {
                    CornerRadius = new CornerRadius(6),
                    Background = OrchardTheme.Brush(_palette.Card, 0.78),
                    BorderBrush = OrchardTheme.Brush(_palette.Line),
                    BorderThickness = new Thickness(1),
                    Padding = new Thickness(7, 5, 7, 5),
                    Margin = new Thickness(0, 0, 0, 8),
                    Child = chainBoxCol
                });
            }

            var eraser = TactileControlsBuilder.CreateEraserDeletePill(
                "滑动橡皮擦 · 抹去此条果签",
                "已抹去",
                _palette,
                28,
                () =>
                {
                    _onErase();
                    Close();
                });
            eraser.Margin = new Thickness(0, 0, 0, 9);
            col.Children.Add(eraser);

            // 底部取消 / 保存按钮
            var footerRow = new StackPanel
            {
                Orientation = Orientation.Horizontal,
                HorizontalAlignment = HorizontalAlignment.Right
            };
            if (_confirmDiscard)
            {
                var discardCard = new Border
                {
                    CornerRadius = new CornerRadius(5),
                    Background = OrchardTheme.Brush(_palette.SealVermilion),
                    Padding = new Thickness(9, 4, 9, 4),
                    Child = new TextBlock
                    {
                        Text = "确认放弃",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 10.5,
                        FontWeight = FontWeights.Bold,
                        Foreground = OrchardTheme.Brush(_palette.OnSeal)
                    }
                };
                footerRow.Children.Add(OrchardTheme.CreateBareButton(discardCard, "放弃未保存修改", onClick: RequestSafeClose));
            }
            else
            {
                footerRow.Children.Add(CreateSmallOutlineAction("取消", _palette, RequestSafeClose));
            }

            var saveCard = new Border
            {
                CornerRadius = new CornerRadius(5),
                Background = OrchardTheme.Brush(_palette.Brand),
                Padding = new Thickness(12, 4, 12, 4),
                Margin = new Thickness(6, 0, 0, 0),
                Child = new TextBlock
                {
                    Text = "保存",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10.5,
                    FontWeight = FontWeights.Bold,
                    Foreground = OrchardTheme.Brush(_palette.OnBrand)
                }
            };
            footerRow.Children.Add(OrchardTheme.CreateBareButton(saveCard, "保存修改", onClick: () =>
            {
                if (SaveIfDirty())
                {
                    Close();
                }
            }));
            col.Children.Add(footerRow);

            var card = OrchardTheme.CreateXuanGlassCard(
                _palette,
                _themeStyle,
                0.96,
                OrchardRadius.M,
                col,
                trackHoverRim: false,
                includeDropShadow: true);
            card.Margin = new Thickness(12);
            Content = card;
        }

        private static FrameworkElement CreateSmallOutlineAction(string text, OrchardPalette palette, Action onClick)
        {
            var box = new Border
            {
                CornerRadius = new CornerRadius(5),
                Background = OrchardTheme.Brush(palette.CardRaised, 0.8),
                BorderBrush = OrchardTheme.Brush(palette.LineStrong),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(7, 3, 7, 3),
                Child = new TextBlock
                {
                    Text = text,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10,
                    FontWeight = FontWeights.Medium,
                    Foreground = OrchardTheme.Brush(palette.InkSoft)
                }
            };
            return OrchardTheme.CreateBareButton(box, text, onClick: onClick);
        }
    }

    // =========================================================================
    // 3. Ctrl+Alt+K 屏幕中央 Spotlight 一句话速记浮窗
    // =========================================================================
    public sealed class SpotlightQuickCaptureWindow : Window
    {
        private bool _isClosing;

        public SpotlightQuickCaptureWindow(
            WorkspaceCoordinator store,
            Rect monitorWorkArea,
            Action? onOpenSealCabinet = null,
            Action? onOpenDayPoster = null,
            Action<TaskItem>? onSelectTask = null,
            Action<string>? onOpenAiComposer = null,
            Action? onOpenCountdowns = null,
            Action? onOpenDailyPlan = null,
            Action? onOpenEveningReview = null,
            Action? onEnsureExpandedStage = null,
            Action? onToggleDesktopVisibility = null)
        {
            var palette = OrchardPalette.Resolve(store.CurrentTheme);

            Title = "搜索与快速添加";
            Width = 468;
            SizeToContent = SizeToContent.Height;
            WindowStyle = WindowStyle.None;
            AllowsTransparency = true;
            Background = Brushes.Transparent;
            ResizeMode = ResizeMode.NoResize;
            ShowInTaskbar = false;
            Topmost = true;
            WindowStartupLocation = WindowStartupLocation.Manual;

            Left = monitorWorkArea.Left + (monitorWorkArea.Width - Width) * 0.5;
            Top = monitorWorkArea.Top + monitorWorkArea.Height * 0.22;

            SourceInitialized += (_, _) =>
            {
                var hwnd = new WindowInteropHelper(this).Handle;
                TrayAndWin32Controller.HideFromAltTab(hwnd);
            };
            OrchardTheme.AttachSubWindowWorkAreaClamp(this, null);

            void SafeClose()
            {
                if (_isClosing) return;
                _isClosing = true;
                try { Close(); } catch { }
            }

            Deactivated += (_, _) =>
            {
                if (!_isClosing && IsVisible) SafeClose();
            };

            var paletteCtrl = VisualSpectaclesBuilder.CreateCommandPaletteControl(
                store,
                palette,
                onOpenSealCabinet: () => { SafeClose(); onOpenSealCabinet?.Invoke(); },
                onOpenDayPoster: () => { SafeClose(); onOpenDayPoster?.Invoke(); },
                onSelectTask: tapped =>
                {
                    SafeClose();
                    if (onSelectTask != null)
                        onSelectTask(tapped);
                    else if (TimeZoneHelper.Ymd(tapped.EffectiveIso, store.ActiveTimeZone) is string ymd)
                        store.SelectDay(ymd);
                },
                onClose: SafeClose,
                onOpenAiComposer: () => { SafeClose(); onOpenAiComposer?.Invoke(""); },
                onOpenCountdowns: () => { SafeClose(); onOpenCountdowns?.Invoke(); },
                onOpenDailyPlan: () => { SafeClose(); onOpenDailyPlan?.Invoke(); },
                onOpenEveningReview: () => { SafeClose(); onOpenEveningReview?.Invoke(); },
                onEnsureExpandedStage: onEnsureExpandedStage,
                onToggleDesktopVisibility: onToggleDesktopVisibility);
            paletteCtrl.Margin = new Thickness(16);
            Content = paletteCtrl;
        }
    }

    // =========================================================================
    // 4. 单机本地自定义路径 ↔ 联机自托管同步 & 3D 鎏金果币合并上云设置舱
    // =========================================================================
    public sealed class StorageSettingsWindow : Window
    {
        private readonly WorkspaceCoordinator _store;

        private string _serverUrlInput;
        private bool _allowPrivateHttp;
        private string _usernameInput = "";
        private string _passwordInput = "";
        private bool _isRegisterTab;

        private string? _probeText;
        private string? _authStatusMessage;
        private string? _backupStatusMessage;
        private bool _backupIsError;
        private bool _isAuthenticating;
        private string? _mergeReportMessage;
        private string? _versionCheckMessage;
        private string? _latestReleaseUrl;

        // v2.2.0 灵犀 AI 直连与外部日历 ICS 订阅设置项状态
        private bool _aiEnabled;
        private AiProviderPreset _aiPreset;
        private AiProtocolKind _aiProtocol;
        private string _aiBaseUrl = "";
        private string _aiModel = "";
        private string _aiApiKeyInput = "";
        private string? _aiStatusMessage;
        private bool _isTestingAi;

        private string _icsUrlInput = "";
        private string _icsNameInput = "";
        private string? _icsStatusMessage;
        private bool _isFetchingIcs;
        private ScrollViewer? _activeScroller;

        public StorageSettingsWindow(Window owner, WorkspaceCoordinator store)
        {
            Owner = owner;
            _store = store;
            _serverUrlInput = store.AuthSession?.Origin ?? "http://127.0.0.1:8787";
            _allowPrivateHttp = store.AuthSession?.AllowPrivateHttp ?? true;

            _aiEnabled = store.AiConfig.Enabled;
            _aiPreset = store.AiConfig.Preset;
            _aiProtocol = store.AiConfig.ProtocolKind;
            _aiBaseUrl = store.AiConfig.BaseUrl;
            _aiModel = store.AiConfig.Model;
            _aiApiKeyInput = store.LoadSavedAiApiKey();

            Title = "果签桌面端 · 存储与外观设置";
            Width = 396;
            Height = 568;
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
                if (e.Key == Key.Escape)
                {
                    e.Handled = true;
                    Close();
                }
            };

            RebuildUi();
        }

        private void RebuildUi()
        {
            double savedScroll = _activeScroller?.VerticalOffset ?? 0.0;
            var palette = OrchardPalette.Resolve(_store.CurrentTheme);
            var rootGrid = new Grid { Margin = new Thickness(14) };
            rootGrid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            rootGrid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });

            // 顶部标题栏（可拖动窗口）
            var headerGrid = new Grid { Margin = new Thickness(0, 0, 0, 10), Background = Brushes.Transparent };
            headerGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            headerGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            headerGrid.MouseLeftButtonDown += (_, e) =>
            {
                if (e.ButtonState == MouseButtonState.Pressed) DragMove();
            };

            var titleRow = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            titleRow.Children.Add(FruitVectorRenderer.CreateFruitEmblem(FruitKind.Tanghulu, 20, FruitVisualMode.Flat, palette, solo: true));
            titleRow.Children.Add(new TextBlock
            {
                Text = "果签桌面端 · 存储与外观设置",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 13.5,
                FontWeight = FontWeights.Bold,
                Foreground = OrchardTheme.Brush(palette.Ink),
                Margin = new Thickness(6, 0, 0, 0),
                VerticalAlignment = VerticalAlignment.Center
            });
            Grid.SetColumn(titleRow, 0);
            headerGrid.Children.Add(titleRow);

            var closeBox = new Border
            {
                Width = 24,
                Height = 24,
                CornerRadius = new CornerRadius(12),
                Background = OrchardTheme.Brush(palette.TrayBg),
                Child = OrchardTheme.CreateVectorIcon(VectorIconKind.CloseX, 10, palette.InkFaint, 1.8)
            };
            var closeBtn = OrchardTheme.CreateBareButton(closeBox, "关闭设置（Esc）", onClick: Close);
            Grid.SetColumn(closeBtn, 1);
            headerGrid.Children.Add(closeBtn);

            Grid.SetRow(headerGrid, 0);
            rootGrid.Children.Add(headerGrid);

            // 滚动内容区
            var scroller = new ScrollViewer
            {
                VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
                HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled
            };
            _activeScroller = scroller;
            if (savedScroll > 0.5)
            {
                scroller.Loaded += (_, _) => scroller.ScrollToVerticalOffset(savedScroll);
            }
            var bodyCol = new StackPanel { Orientation = Orientation.Vertical, Margin = new Thickness(0, 0, 4, 0) };

            if (!string.IsNullOrEmpty(_store.SyncErrorBanner))
            {
                bodyCol.Children.Add(new Border
                {
                    CornerRadius = new CornerRadius(OrchardRadius.S),
                    Background = OrchardTheme.Brush(palette.FruitTone(FruitKind.Lemon)),
                    BorderBrush = OrchardTheme.Brush(palette.FruitCat(FruitKind.Lemon), 0.55),
                    BorderThickness = new Thickness(1),
                    Padding = new Thickness(8, 6, 8, 6),
                    Margin = new Thickness(0, 0, 0, 10),
                    Child = new TextBlock
                    {
                        Text = "⚠ " + _store.SyncErrorBanner,
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 10.5,
                        FontWeight = FontWeights.Medium,
                        Foreground = OrchardTheme.Brush(palette.Ink),
                        TextWrapping = TextWrapping.Wrap
                    }
                });
            }

            // Section 1: 宣纸琉璃氛围与专注棘轮
            var sec1 = new StackPanel { Orientation = Orientation.Vertical };
            sec1.Children.Add(TactileControlsBuilder.CreateElementalThemeSwitcher(
                _store.CurrentTheme,
                palette,
                nextTheme =>
                {
                    _store.SetTheme(nextTheme);
                    RebuildUi();
                },
                onSelectWithOrigin: (nextTheme, ox) =>
                {
                    _store.SwitchThemeWithCurtain(nextTheme, ox, 0.16);
                    RebuildUi();
                }));

            // 界面光影与微动效切换
            var intensityRow = new Grid { Margin = new Thickness(0, 8, 0, 0) };
            intensityRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            intensityRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            intensityRow.Children.Add(new TextBlock
            {
                Text = "界面光影与微动效",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 11,
                FontWeight = FontWeights.Medium,
                Foreground = OrchardTheme.Brush(palette.InkSoft),
                VerticalAlignment = VerticalAlignment.Center
            });
            var intPills = new StackPanel { Orientation = Orientation.Horizontal };
            intPills.Children.Add(BuildMiniActionPill(
                "丰富光影",
                palette,
                _store.VisualIntensity == WorkspaceCoordinator.AmbientVisualIntensity.Full,
                () => { _store.SetVisualIntensity(WorkspaceCoordinator.AmbientVisualIntensity.Full); RebuildUi(); }));
            var subtleBtn = BuildMiniActionPill(
                "纯净省电",
                palette,
                _store.VisualIntensity == WorkspaceCoordinator.AmbientVisualIntensity.Subtle,
                () => { _store.SetVisualIntensity(WorkspaceCoordinator.AmbientVisualIntensity.Subtle); RebuildUi(); });
            subtleBtn.Margin = new Thickness(5, 0, 0, 0);
            intPills.Children.Add(subtleBtn);
            Grid.SetColumn(intPills, 1);
            intensityRow.Children.Add(intPills);
            sec1.Children.Add(intensityRow);

            var opacityGrid = new Grid { Margin = new Thickness(0, 9, 0, 8) };
            opacityGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            opacityGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            opacityGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var opLabel = new TextBlock
            {
                Text = "窗口不透明度",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 11,
                FontWeight = FontWeights.Medium,
                Foreground = OrchardTheme.Brush(palette.InkSoft),
                VerticalAlignment = VerticalAlignment.Center
            };
            Grid.SetColumn(opLabel, 0);
            opacityGrid.Children.Add(opLabel);

            var opValueTb = new TextBlock
            {
                Text = $"{(int)Math.Round(Math.Clamp(_store.PaperOpacity, 0.72, 0.98) * 100)}%",
                FontFamily = OrchardTheme.MonoFont,
                FontSize = 10.5,
                FontWeight = FontWeights.Bold,
                Foreground = OrchardTheme.Brush(palette.Ink),
                Width = 42,
                TextAlignment = TextAlignment.Right,
                VerticalAlignment = VerticalAlignment.Center
            };
            Grid.SetColumn(opValueTb, 2);
            opacityGrid.Children.Add(opValueTb);

            var slider = new Slider
            {
                Minimum = 0.72,
                Maximum = 0.98,
                Value = Math.Clamp(_store.PaperOpacity, 0.72, 0.98),
                Margin = new Thickness(10, 0, 8, 0),
                VerticalAlignment = VerticalAlignment.Center
            };
            slider.ValueChanged += (_, e) =>
            {
                _store.SetPaperOpacity(e.NewValue);
                opValueTb.Text = $"{(int)Math.Round(Math.Clamp(_store.PaperOpacity, 0.72, 0.98) * 100)}%";
            };
            Grid.SetColumn(slider, 1);
            opacityGrid.Children.Add(slider);
            sec1.Children.Add(opacityGrid);

            var dialRow = new Grid();
            dialRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            dialRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            var dialText = new TextBlock
            {
                Text = "默认专注时长",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 11,
                FontWeight = FontWeights.Medium,
                Foreground = OrchardTheme.Brush(palette.InkSoft),
                VerticalAlignment = VerticalAlignment.Center
            };
            Grid.SetColumn(dialText, 0);
            dialRow.Children.Add(dialText);

            var durControls = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
            foreach (int presetM in new[] { 15, 25, 45 })
            {
                int capM = presetM;
                var pBtn = BuildMiniActionPill($"{capM}分", palette, _store.FocusDurationMinutes == capM, () =>
                {
                    _store.SetFocusDurationMinutes(capM);
                    RebuildUi();
                });
                pBtn.Margin = new Thickness(0, 0, 4, 0);
                durControls.Children.Add(pBtn);
            }
            durControls.Children.Add(BuildMiniActionPill("−", palette, false, () =>
            {
                _store.SetFocusDurationMinutes(Math.Max(5, _store.FocusDurationMinutes - 5));
                RebuildUi();
            }));
            durControls.Children.Add(new TextBlock
            {
                Text = $"{_store.FocusDurationMinutes}分钟",
                FontFamily = OrchardTheme.MonoFont,
                FontSize = 10,
                FontWeight = FontWeights.Bold,
                Foreground = OrchardTheme.Brush(palette.Ink),
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(6, 0, 6, 0)
            });
            durControls.Children.Add(BuildMiniActionPill("+", palette, false, () =>
            {
                _store.SetFocusDurationMinutes(Math.Min(90, _store.FocusDurationMinutes + 5));
                RebuildUi();
            }));
            Grid.SetColumn(durControls, 1);
            dialRow.Children.Add(durControls);
            sec1.Children.Add(dialRow);

            bodyCol.Children.Add(WrapSectionBox("外观主题与窗口质感", sec1, palette));

            // Section 2: 数据存储模式双轨切换
            var sec2 = new StackPanel { Orientation = Orientation.Vertical };
            var modeSwitchGrid = new Grid { Margin = new Thickness(0, 0, 0, 8) };
            modeSwitchGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            modeSwitchGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });

            var standaloneCard = BuildStorageModeCard(
                _store.StorageMode == StorageMode.Standalone,
                "单机本地存储",
                "零网络依赖 · 可选网盘目录",
                palette,
                () =>
                {
                    _store.SwitchStorageMode(StorageMode.Standalone);
                    RebuildUi();
                });
            standaloneCard.Margin = new Thickness(0, 0, 3, 0);
            Grid.SetColumn(standaloneCard, 0);
            modeSwitchGrid.Children.Add(standaloneCard);

            var onlineCard = BuildStorageModeCard(
                _store.StorageMode == StorageMode.Online,
                "联机网络同步",
                "连接果签服务 · 离线自动重放",
                palette,
                () =>
                {
                    if (_store.AuthSession != null)
                    {
                        _store.SwitchStorageMode(StorageMode.Online);
                        RebuildUi();
                    }
                    else
                    {
                        _authStatusMessage = "请先在下方填写果签服务地址并登录账号";
                        RebuildUi();
                    }
                });
            onlineCard.Margin = new Thickness(3, 0, 0, 0);
            Grid.SetColumn(onlineCard, 1);
            modeSwitchGrid.Children.Add(onlineCard);
            sec2.Children.Add(modeSwitchGrid);

            // A. 单机本地配置盒
            var localBoxCol = new StackPanel { Orientation = Orientation.Vertical };
            var localHead = new Grid();
            localHead.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            localHead.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            localHead.Children.Add(new TextBlock
            {
                Text = "单机库位置",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 10.5,
                FontWeight = FontWeights.SemiBold,
                Foreground = OrchardTheme.Brush(palette.InkSoft)
            });
            var changeDirBtn = OrchardTheme.CreateBareButton(
                new TextBlock
                {
                    Text = "更改目录 (OneDrive/iCloud/坚果云)…",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10.5,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(palette.Brand)
                },
                onClick: PickCustomStandaloneDirectory);
            Grid.SetColumn(changeDirBtn, 1);
            localHead.Children.Add(changeDirBtn);
            localBoxCol.Children.Add(localHead);

            localBoxCol.Children.Add(new TextBlock
            {
                Text = _store.StandaloneDbPath,
                FontFamily = OrchardTheme.MonoFont,
                FontSize = 9.5,
                Foreground = OrchardTheme.Brush(palette.InkFaint),
                TextWrapping = TextWrapping.Wrap,
                Margin = new Thickness(0, 4, 0, 6)
            });

            var backupBtns = new StackPanel { Orientation = Orientation.Horizontal };
            backupBtns.Children.Add(BuildMiniActionPill("导出 JSON 备份…", palette, isPrimary: false, ExportBackupJson));
            var impBtn = BuildMiniActionPill("导入 JSON 备份…", palette, isPrimary: false, ImportBackupJson);
            impBtn.Margin = new Thickness(8, 0, 0, 0);
            backupBtns.Children.Add(impBtn);
            localBoxCol.Children.Add(backupBtns);

            if (!string.IsNullOrEmpty(_backupStatusMessage))
            {
                localBoxCol.Children.Add(new TextBlock
                {
                    Text = _backupStatusMessage,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10,
                    FontWeight = FontWeights.Medium,
                    Foreground = OrchardTheme.Brush(_backupIsError ? palette.Brand : palette.FruitCat(FruitKind.Tennis)),
                    TextWrapping = TextWrapping.Wrap,
                    Margin = new Thickness(0, 5, 0, 0)
                });
            }

            sec2.Children.Add(new Border
            {
                CornerRadius = new CornerRadius(OrchardRadius.S),
                Background = OrchardTheme.Brush(palette.TrayBg),
                Padding = new Thickness(8),
                Margin = new Thickness(0, 0, 0, 8),
                Child = localBoxCol
            });

            // B. 联机登录 / 已连接工作区 / 永久错误恢复 / 3D 果币合并滑轨
            if (_store.AuthSession is AuthSession session)
            {
                var onlineConnected = new StackPanel { Orientation = Orientation.Vertical };
                var accHead = new Grid();
                accHead.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                accHead.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                accHead.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                accHead.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                var dot = new Ellipse
                {
                    Width = 7,
                    Height = 7,
                    Fill = _store.FailedOutboxCount > 0
                        ? OrchardTheme.Brush(palette.FruitFill(FruitKind.Lemon))
                        : OrchardTheme.HexBrush("#36B37E"),
                    VerticalAlignment = VerticalAlignment.Center,
                    Margin = new Thickness(0, 0, 5, 0)
                };
                Grid.SetColumn(dot, 0);
                accHead.Children.Add(dot);

                var accTb = new TextBlock
                {
                    Text = $"{session.User.Username} @ {session.Origin}",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 11,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(palette.Ink),
                    TextTrimming = TextTrimming.CharacterEllipsis,
                    VerticalAlignment = VerticalAlignment.Center
                };
                Grid.SetColumn(accTb, 1);
                accHead.Children.Add(accTb);

                var syncBtn = BuildMiniActionPill("立即同步", palette, isPrimary: false, async () =>
                {
                    await _store.TriggerSyncNowAsync();
                    RebuildUi();
                });
                syncBtn.Margin = new Thickness(6, 0, 6, 0);
                Grid.SetColumn(syncBtn, 2);
                accHead.Children.Add(syncBtn);

                var logoutBtn = OrchardTheme.CreateBareButton(
                    new TextBlock
                    {
                        Text = "退出",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 10.5,
                        FontWeight = FontWeights.Medium,
                        Foreground = OrchardTheme.Brush(palette.Brand),
                        VerticalAlignment = VerticalAlignment.Center
                    },
                    onClick: () =>
                    {
                        _store.LogoutOnlineAccount();
                        RebuildUi();
                    });
                Grid.SetColumn(logoutBtn, 3);
                accHead.Children.Add(logoutBtn);
                onlineConnected.Children.Add(accHead);

                onlineConnected.Children.Add(new TextBlock
                {
                    Text = $"{_store.LastSyncText} · 时区 {session.User.Timezone ?? "Asia/Shanghai"}",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10,
                    Foreground = OrchardTheme.Brush(palette.InkFaint),
                    Margin = new Thickness(0, 4, 0, 7)
                });

                if (_store.FailedOutboxCount > 0)
                {
                    var recoverCol = new StackPanel { Orientation = Orientation.Vertical };
                    recoverCol.Children.Add(new TextBlock
                    {
                        Text = $"有 {_store.FailedOutboxCount} 项离线变更被服务端拒绝：{_store.FailedOutboxFirstError ?? "关联实体已失效"}",
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 10,
                        FontWeight = FontWeights.SemiBold,
                        Foreground = OrchardTheme.Brush(palette.Brand),
                        TextWrapping = TextWrapping.Wrap,
                        Margin = new Thickness(0, 0, 0, 6)
                    });

                    var recBtns = new StackPanel { Orientation = Orientation.Horizontal };
                    recBtns.Children.Add(BuildMiniActionPill("改存至收集箱重试", palette, isPrimary: true, async () =>
                    {
                        await _store.RetryFailedOutboxInInboxAsync();
                        RebuildUi();
                    }));
                    var discardBtn = BuildMiniActionPill("放弃失败项", palette, isPrimary: false, () =>
                    {
                        _store.DiscardFailedOutbox();
                        RebuildUi();
                    });
                    discardBtn.Margin = new Thickness(8, 0, 0, 0);
                    recBtns.Children.Add(discardBtn);
                    recoverCol.Children.Add(recBtns);

                    onlineConnected.Children.Add(new Border
                    {
                        CornerRadius = new CornerRadius(OrchardRadius.S),
                        Background = OrchardTheme.Brush(palette.BrandSoft),
                        Padding = new Thickness(8),
                        Margin = new Thickness(0, 0, 0, 8),
                        Child = recoverCol
                    });
                }

                // 合并本机单机数据到云端（现代干净卡片 + 防连点保护）
                var mergeRow = new Grid();
                mergeRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                mergeRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                var mergeInfo = new StackPanel { Orientation = Orientation.Vertical, VerticalAlignment = VerticalAlignment.Center };
                mergeInfo.Children.Add(new TextBlock
                {
                    Text = "将本机单机数据合并到云端",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10.5,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(palette.Ink)
                });
                mergeInfo.Children.Add(new TextBlock
                {
                    Text = "保留云端记录，仅上传本机尚未同步的任务与清单",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 9.2,
                    Foreground = OrchardTheme.Brush(palette.InkFaint)
                });
                mergeRow.Children.Add(mergeInfo);

                var mergeBtn = BuildMiniActionPill("合并到云端", palette, isPrimary: false, async () =>
                {
                    if (_store.IsSyncing) return;
                    try
                    {
                        var report = await _store.MergeLocalDataToCloudAsync();
                        _mergeReportMessage = report.FailedCount > 0
                            ? $"合并完成：上传 {report.PushedTasks} 项、新建 {report.CreatedLists} 清单，{report.FailedCount} 项未通过（{report.FirstError ?? ""}）"
                            : $"✓ 合并完成：上传 {report.PushedTasks} 项任务、新建 {report.CreatedLists} 个清单（跳过已存在 {report.SkippedAlreadyMerged} 项）";
                    }
                    catch (Exception ex)
                    {
                        _mergeReportMessage = $"合并失败：{ex.Message}";
                    }
                    RebuildUi();
                });
                Grid.SetColumn(mergeBtn, 1);
                mergeRow.Children.Add(mergeBtn);

                onlineConnected.Children.Add(new Border
                {
                    CornerRadius = new CornerRadius(OrchardRadius.S),
                    Background = OrchardTheme.Brush(palette.WellBg),
                    BorderBrush = OrchardTheme.Brush(palette.Line),
                    BorderThickness = new Thickness(0.9),
                    Padding = new Thickness(8, 6, 8, 6),
                    Child = mergeRow
                });

                if (!string.IsNullOrEmpty(_mergeReportMessage))
                {
                    onlineConnected.Children.Add(new TextBlock
                    {
                        Text = _mergeReportMessage,
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 10,
                        FontWeight = FontWeights.Medium,
                        Foreground = OrchardTheme.Brush(palette.InkSoft),
                        TextWrapping = TextWrapping.Wrap,
                        Margin = new Thickness(0, 5, 0, 0)
                    });
                }

                sec2.Children.Add(onlineConnected);
            }
            else
            {
                var loginCol = new StackPanel { Orientation = Orientation.Vertical };
                var loginHead = new Grid { Margin = new Thickness(0, 0, 0, 6) };
                loginHead.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                loginHead.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                loginHead.Children.Add(new TextBlock
                {
                    Text = "添加网络存储位置（同项目果签服务端）",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 11,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(palette.Ink),
                    VerticalAlignment = VerticalAlignment.Center
                });

                var tabRow = new StackPanel { Orientation = Orientation.Horizontal };
                tabRow.Children.Add(BuildMiniActionPill("登录", palette, !_isRegisterTab, () =>
                {
                    _isRegisterTab = false;
                    RebuildUi();
                }));
                var regTab = BuildMiniActionPill("注册", palette, _isRegisterTab, () =>
                {
                    _isRegisterTab = true;
                    RebuildUi();
                });
                regTab.Margin = new Thickness(4, 0, 0, 0);
                tabRow.Children.Add(regTab);
                Grid.SetColumn(tabRow, 1);
                loginHead.Children.Add(tabRow);
                loginCol.Children.Add(loginHead);

                var urlGrid = new Grid { Margin = new Thickness(0, 0, 0, 5) };
                urlGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                urlGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                var (urlHost, urlBox) = OrchardTheme.CreateRoundedTextBoxHost(_serverUrlInput, palette, "https://todo.example.com 或 http://100.64.x.x:8787", cornerRadius: 5.5);
                urlBox.TextChanged += (_, _) => _serverUrlInput = urlBox.Text;
                Grid.SetColumn(urlHost, 0);
                urlGrid.Children.Add(urlHost);

                var probeBtn = BuildMiniActionPill("测试连接", palette, isPrimary: false, ProbeServerHealthAsync);
                probeBtn.Margin = new Thickness(6, 0, 0, 0);
                Grid.SetColumn(probeBtn, 1);
                urlGrid.Children.Add(probeBtn);
                loginCol.Children.Add(urlGrid);

                var lanCheck = new CheckBox
                {
                    Content = "允许局域网或内网连接（HTTP）",
                    IsChecked = _allowPrivateHttp,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10.5,
                    Foreground = OrchardTheme.Brush(palette.InkSoft),
                    Margin = new Thickness(0, 0, 0, 6)
                };
                lanCheck.Checked += (_, _) => _allowPrivateHttp = true;
                lanCheck.Unchecked += (_, _) => _allowPrivateHttp = false;
                loginCol.Children.Add(lanCheck);

                if (!string.IsNullOrEmpty(_probeText))
                {
                    loginCol.Children.Add(new TextBlock
                    {
                        Text = _probeText,
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 10,
                        FontWeight = FontWeights.Medium,
                        Foreground = OrchardTheme.Brush(palette.FruitCat(FruitKind.Tennis)),
                        TextWrapping = TextWrapping.Wrap,
                        Margin = new Thickness(0, 0, 0, 6)
                    });
                }

                var credGrid = new Grid();
                credGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                credGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                credGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                var (userHost, userBox) = OrchardTheme.CreateRoundedTextBoxHost(_usernameInput, palette, "用户名", cornerRadius: 5.5);
                userBox.TextChanged += (_, _) => _usernameInput = userBox.Text;
                userHost.Margin = new Thickness(0, 0, 5, 0);
                Grid.SetColumn(userHost, 0);
                credGrid.Children.Add(userHost);

                var passHost = new Grid();
                var passHint = new TextBlock
                {
                    Text = _isRegisterTab ? "密码（≥8位）" : "密码",
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10.5,
                    Foreground = OrchardTheme.Brush(palette.InkFaint),
                    Margin = new Thickness(1, 0, 0, 0),
                    VerticalAlignment = VerticalAlignment.Center,
                    IsHitTestVisible = false,
                    Visibility = string.IsNullOrEmpty(_passwordInput) ? Visibility.Visible : Visibility.Collapsed
                };
                var passBox = new PasswordBox
                {
                    Password = _passwordInput,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 11,
                    Foreground = OrchardTheme.Brush(palette.Ink),
                    Background = Brushes.Transparent,
                    BorderThickness = new Thickness(0),
                    Padding = new Thickness(0)
                };
                passBox.PasswordChanged += (_, _) =>
                {
                    _passwordInput = passBox.Password;
                    passHint.Visibility = string.IsNullOrEmpty(_passwordInput) ? Visibility.Visible : Visibility.Collapsed;
                };
                passHost.Children.Add(passBox);
                passHost.Children.Add(passHint);
                var passBorder = new Border
                {
                    CornerRadius = new CornerRadius(5.5),
                    Background = OrchardTheme.Brush(palette.CardRaised),
                    BorderBrush = OrchardTheme.Brush(palette.LineStrong),
                    BorderThickness = new Thickness(1),
                    Padding = new Thickness(6, 4, 6, 4),
                    Margin = new Thickness(0, 0, 6, 0),
                    Child = passHost
                };
                passBox.GotFocus += (_, _) => passBorder.BorderBrush = OrchardTheme.Brush(palette.Brand, 0.72);
                passBox.LostFocus += (_, _) => passBorder.BorderBrush = OrchardTheme.Brush(palette.LineStrong);
                Grid.SetColumn(passBorder, 1);
                credGrid.Children.Add(passBorder);

                var connBtn = BuildMiniActionPill(
                    _isAuthenticating ? "连接中…" : (_isRegisterTab ? "注册并连接" : "登录并同步"),
                    palette,
                    isPrimary: true,
                    PerformOnlineConnectAsync);
                Grid.SetColumn(connBtn, 2);
                credGrid.Children.Add(connBtn);
                loginCol.Children.Add(credGrid);

                if (!string.IsNullOrEmpty(_authStatusMessage))
                {
                    loginCol.Children.Add(new TextBlock
                    {
                        Text = _authStatusMessage,
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 10,
                        FontWeight = FontWeights.Medium,
                        Foreground = OrchardTheme.Brush(palette.Brand),
                        TextWrapping = TextWrapping.Wrap,
                        Margin = new Thickness(0, 5, 0, 0)
                    });
                }

                sec2.Children.Add(loginCol);
            }

            bodyCol.Children.Add(WrapSectionBox("数据存储模式（随时自由切换）", sec2, palette));

            // Section 2b: 灵犀 AI 引擎（单机 DPAPI 加密直连 / 联机自动复用果签云端）
            var secAi = new StackPanel { Orientation = Orientation.Vertical };
            var aiEnableCheck = new CheckBox
            {
                Content = "启用单机自配大模型网关（联机已配 AI 时优先走云端，离线自动降级本地分词）",
                IsChecked = _aiEnabled,
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 10,
                FontWeight = FontWeights.SemiBold,
                Foreground = OrchardTheme.Brush(palette.Ink),
                Margin = new Thickness(0, 0, 0, 6)
            };
            aiEnableCheck.Checked += (_, _) => _aiEnabled = true;
            aiEnableCheck.Unchecked += (_, _) => _aiEnabled = false;
            secAi.Children.Add(aiEnableCheck);

            var presetWrap = new WrapPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 0, 0, 6) };
            foreach (var p in AiProviderPresetExtensions.All)
            {
                var capturedP = p;
                var pBtn = BuildMiniActionPill(capturedP.Label(), palette, _aiPreset == capturedP, () =>
                {
                    _aiPreset = capturedP;
                    if (capturedP != AiProviderPreset.Custom)
                    {
                        _aiProtocol = capturedP.DefaultProtocol();
                        _aiBaseUrl = capturedP.DefaultBaseUrl();
                        _aiModel = capturedP.DefaultModel();
                    }
                    _aiEnabled = true;
                    RebuildUi();
                });
                pBtn.Margin = new Thickness(0, 0, 4, 4);
                presetWrap.Children.Add(pBtn);
            }
            secAi.Children.Add(presetWrap);

            var (aiUrlHost, aiUrlBox) = OrchardTheme.CreateRoundedTextBoxHost(_aiBaseUrl, palette, "接口地址（如 https://api.deepseek.com/v1）", cornerRadius: 5.5);
            aiUrlBox.TextChanged += (_, _) => _aiBaseUrl = aiUrlBox.Text;
            aiUrlHost.Margin = new Thickness(0, 0, 0, 5);
            secAi.Children.Add(aiUrlHost);

            var aiRow2 = new Grid { Margin = new Thickness(0, 0, 0, 6) };
            aiRow2.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            aiRow2.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1.2, GridUnitType.Star) });

            var (aiModelHost, aiModelBox) = OrchardTheme.CreateRoundedTextBoxHost(_aiModel, palette, "模型名称（如 deepseek-chat）", cornerRadius: 5.5);
            aiModelBox.TextChanged += (_, _) => _aiModel = aiModelBox.Text;
            aiModelHost.Margin = new Thickness(0, 0, 5, 0);
            Grid.SetColumn(aiModelHost, 0);
            aiRow2.Children.Add(aiModelHost);

            var aiKeyHost = new Grid();
            var aiKeyHint = new TextBlock
            {
                Text = _aiPreset == AiProviderPreset.LocalOllama ? "本地 Ollama 可留空" : "API 密钥（DPAPI 本地加密保存）",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 9.5,
                Foreground = OrchardTheme.Brush(palette.InkFaint),
                Margin = new Thickness(1, 0, 0, 0),
                VerticalAlignment = VerticalAlignment.Center,
                IsHitTestVisible = false,
                Visibility = string.IsNullOrEmpty(_aiApiKeyInput) ? Visibility.Visible : Visibility.Collapsed
            };
            var aiKeyBox = new PasswordBox
            {
                Password = _aiApiKeyInput,
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 11,
                Foreground = OrchardTheme.Brush(palette.Ink),
                Background = Brushes.Transparent,
                BorderThickness = new Thickness(0),
                Padding = new Thickness(0)
            };
            aiKeyBox.PasswordChanged += (_, _) =>
            {
                _aiApiKeyInput = aiKeyBox.Password;
                aiKeyHint.Visibility = string.IsNullOrEmpty(_aiApiKeyInput) ? Visibility.Visible : Visibility.Collapsed;
            };
            aiKeyHost.Children.Add(aiKeyBox);
            aiKeyHost.Children.Add(aiKeyHint);
            var aiKeyBorder = new Border
            {
                CornerRadius = new CornerRadius(5.5),
                Background = OrchardTheme.Brush(palette.CardRaised),
                BorderBrush = OrchardTheme.Brush(palette.LineStrong),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(6, 4, 6, 4),
                Child = aiKeyHost
            };
            aiKeyBox.GotFocus += (_, _) => aiKeyBorder.BorderBrush = OrchardTheme.Brush(palette.Brand, 0.72);
            aiKeyBox.LostFocus += (_, _) => aiKeyBorder.BorderBrush = OrchardTheme.Brush(palette.LineStrong);
            Grid.SetColumn(aiKeyBorder, 1);
            aiRow2.Children.Add(aiKeyBorder);
            secAi.Children.Add(aiRow2);

            var aiBtnRow = new StackPanel { Orientation = Orientation.Horizontal };
            aiBtnRow.Children.Add(BuildMiniActionPill("保存 AI 配置", palette, isPrimary: true, SaveAiSettings));
            var testAiBtn = BuildMiniActionPill(_isTestingAi ? "连通测试中…" : "测试连通", palette, isPrimary: false, TestAiConnectionAsync);
            testAiBtn.Margin = new Thickness(6, 0, 0, 0);
            aiBtnRow.Children.Add(testAiBtn);
            secAi.Children.Add(aiBtnRow);

            if (!string.IsNullOrEmpty(_aiStatusMessage))
            {
                secAi.Children.Add(new TextBlock
                {
                    Text = _aiStatusMessage,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10,
                    Foreground = OrchardTheme.Brush(palette.Brand),
                    TextWrapping = TextWrapping.Wrap,
                    Margin = new Thickness(0, 5, 0, 0)
                });
            }
            bodyCol.Children.Add(WrapSectionBox("AI 智能助手（DeepSeek / 千问 / OpenAI / Ollama）", secAi, palette));

            // Section 2c: 外部日历 ICS 订阅与本地导入（飞书 / Outlook / iCloud / 课表）
            var secIcs = new StackPanel { Orientation = Orientation.Vertical };
            var icsGrid = new Grid { Margin = new Thickness(0, 0, 0, 5) };
            icsGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1.6, GridUnitType.Star) });
            icsGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(0.9, GridUnitType.Star) });

            var (icsUrlHost, icsUrlBox) = OrchardTheme.CreateRoundedTextBoxHost(_icsUrlInput, palette, "粘贴 https:// 或 webcal:// 日历订阅地址", cornerRadius: 5.5);
            icsUrlBox.TextChanged += (_, _) => _icsUrlInput = icsUrlBox.Text;
            icsUrlHost.Margin = new Thickness(0, 0, 5, 0);
            Grid.SetColumn(icsUrlHost, 0);
            icsGrid.Children.Add(icsUrlHost);

            var (icsNameHost, icsNameBox) = OrchardTheme.CreateRoundedTextBoxHost(_icsNameInput, palette, "日历名（如：飞书会议 / 课表）", cornerRadius: 5.5);
            icsNameBox.TextChanged += (_, _) => _icsNameInput = icsNameBox.Text;
            Grid.SetColumn(icsNameHost, 1);
            icsGrid.Children.Add(icsNameHost);
            secIcs.Children.Add(icsGrid);

            var icsBtns = new StackPanel { Orientation = Orientation.Horizontal };
            icsBtns.Children.Add(BuildMiniActionPill(_isFetchingIcs ? "拉取中…" : "订阅并拉取", palette, isPrimary: true, AddIcsSubscriptionAsync));
            var impIcsBtn = BuildMiniActionPill("导入本地 .ics…", palette, isPrimary: false, ImportLocalIcsFile);
            impIcsBtn.Margin = new Thickness(6, 0, 6, 0);
            icsBtns.Children.Add(impIcsBtn);
            if (_store.CalendarSubscriptions.Count > 0)
            {
                icsBtns.Children.Add(BuildMiniActionPill("刷新全部", palette, isPrimary: false, RefreshAllIcsAsync));
            }
            secIcs.Children.Add(icsBtns);

            if (!string.IsNullOrEmpty(_icsStatusMessage))
            {
                secIcs.Children.Add(new TextBlock
                {
                    Text = _icsStatusMessage,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10,
                    Foreground = OrchardTheme.Brush(palette.InkSoft),
                    TextWrapping = TextWrapping.Wrap,
                    Margin = new Thickness(0, 5, 0, 0)
                });
            }

            if (_store.CalendarSubscriptions.Count > 0)
            {
                var subList = new StackPanel { Orientation = Orientation.Vertical, Margin = new Thickness(0, 6, 0, 0) };
                foreach (var sub in _store.CalendarSubscriptions)
                {
                    var capturedSub = sub;
                    var sr = new Grid { Margin = new Thickness(0, 2, 0, 2) };
                    sr.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                    sr.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                    sr.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

                    sr.Children.Add(new Ellipse
                    {
                        Width = 7,
                        Height = 7,
                        Fill = OrchardTheme.HexBrush(capturedSub.Color),
                        VerticalAlignment = VerticalAlignment.Center,
                        Margin = new Thickness(0, 0, 6, 0)
                    });

                    string statusInfo = !string.IsNullOrEmpty(capturedSub.LastError)
                        ? $"{capturedSub.Name} · {capturedSub.LastError}"
                        : $"{capturedSub.Name} · 已缓存";
                    var stTb = new TextBlock
                    {
                        Text = statusInfo,
                        FontFamily = OrchardTheme.PrimaryFont,
                        FontSize = 10,
                        Foreground = OrchardTheme.Brush(!string.IsNullOrEmpty(capturedSub.LastError) ? palette.Brand : palette.Ink),
                        TextTrimming = TextTrimming.CharacterEllipsis
                    };
                    Grid.SetColumn(stTb, 1);
                    sr.Children.Add(stTb);

                    var rmBtn = OrchardTheme.CreateBareButton(
                        OrchardTheme.CreateVectorIcon(VectorIconKind.CloseX, 9, palette.InkFaint, 1.8),
                        "移除此日历订阅",
                        onClick: () =>
                        {
                            _store.RemoveCalendarSubscription(capturedSub.Id);
                            RebuildUi();
                        });
                    Grid.SetColumn(rmBtn, 2);
                    sr.Children.Add(rmBtn);
                    subList.Children.Add(sr);
                }
                secIcs.Children.Add(subList);
            }
            bodyCol.Children.Add(WrapSectionBox("外部日历 ICS 同屏订阅（飞书 / Outlook / iCloud / 课表）", secIcs, palette));

            // Section 3: 桌面驻留与多版本维护
            var sec3 = new StackPanel { Orientation = Orientation.Vertical };
            var pinRow = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 0, 0, 7) };
            pinRow.Children.Add(new TextBlock
            {
                Text = "窗口层级：",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 11,
                Foreground = OrchardTheme.Brush(palette.InkSoft),
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(0, 0, 4, 0)
            });

            (WorkspaceCoordinator.WindowPinMode Mode, string Label)[] pinModes =
            {
                (WorkspaceCoordinator.WindowPinMode.DesktopWallpaper, "钉在桌面"),
                (WorkspaceCoordinator.WindowPinMode.FloatingTop, "悬浮置顶"),
                (WorkspaceCoordinator.WindowPinMode.TrayOnly, "仅托盘")
            };
            foreach (var (pm, label) in pinModes)
            {
                var capturedPm = pm;
                bool active = _store.PinMode == capturedPm;
                var pill = BuildMiniActionPill(label, palette, active, () =>
                {
                    _store.SetPinMode(capturedPm);
                    RebuildUi();
                });
                pill.Margin = new Thickness(0, 0, 5, 0);
                pinRow.Children.Add(pill);
            }
            sec3.Children.Add(pinRow);

            var hkCheck = new CheckBox
            {
                Content = "启用全局快捷键（Ctrl+Alt+G 显隐贴纸 · Ctrl+Alt+K 屏幕速记）",
                IsChecked = _store.GlobalHotkeysEnabled,
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 10.5,
                FontWeight = FontWeights.Medium,
                Foreground = OrchardTheme.Brush(palette.InkSoft),
                Margin = new Thickness(0, 0, 0, 5)
            };
            hkCheck.Checked += (_, _) => _store.SetGlobalHotkeysEnabled(true);
            hkCheck.Unchecked += (_, _) => _store.SetGlobalHotkeysEnabled(false);
            sec3.Children.Add(hkCheck);

            sec3.Children.Add(new TextBlock
            {
                Text = "窗口内快捷键：Ctrl+E 展卷/折叠月历  ·  Ctrl+H / Ctrl+W 隐藏至托盘  ·  Ctrl+, 设置",
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 10,
                Foreground = OrchardTheme.Brush(palette.InkFaint),
                Margin = new Thickness(0, 0, 0, 7)
            });

            var verRow = new Grid();
            verRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            verRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });

            var verTb = new TextBlock
            {
                Text = $"版本 v{_store.AppVersion} · GitHub: {GitHubReleaseChecker.RepoSlug}",
                FontFamily = OrchardTheme.MonoFont,
                FontSize = 10.5,
                FontWeight = FontWeights.Medium,
                Foreground = OrchardTheme.Brush(palette.InkSoft),
                VerticalAlignment = VerticalAlignment.Center
            };
            Grid.SetColumn(verTb, 0);
            verRow.Children.Add(verTb);

            var checkUpBtn = BuildMiniActionPill("检查更新", palette, isPrimary: false, CheckGitHubUpdateAsync);
            Grid.SetColumn(checkUpBtn, 1);
            verRow.Children.Add(checkUpBtn);
            sec3.Children.Add(verRow);

            if (!string.IsNullOrEmpty(_versionCheckMessage))
            {
                var verMsgRow = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 5, 0, 0) };
                verMsgRow.Children.Add(new TextBlock
                {
                    Text = _versionCheckMessage,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10,
                    Foreground = OrchardTheme.Brush(palette.Brand),
                    VerticalAlignment = VerticalAlignment.Center
                });
                if (!string.IsNullOrEmpty(_latestReleaseUrl))
                {
                    var openRel = OrchardTheme.CreateBareButton(
                        new TextBlock
                        {
                            Text = "  打开下载页 ↗",
                            FontFamily = OrchardTheme.PrimaryFont,
                            FontSize = 10,
                            FontWeight = FontWeights.Bold,
                            Foreground = OrchardTheme.Brush(palette.Brand)
                        },
                        onClick: () =>
                        {
                            try { Process.Start(new ProcessStartInfo(_latestReleaseUrl) { UseShellExecute = true }); }
                            catch { }
                        });
                    verMsgRow.Children.Add(openRel);
                }
                sec3.Children.Add(verMsgRow);
            }

            bodyCol.Children.Add(WrapSectionBox("桌面驻留与双平台同源维护", sec3, palette));

            scroller.Content = bodyCol;
            OrchardTheme.ApplySleekScrollViewerStyle(scroller, palette);
            Grid.SetRow(scroller, 1);
            rootGrid.Children.Add(scroller);

            var outerCard = OrchardTheme.CreateXuanGlassCard(
                palette,
                _store.CurrentTheme,
                0.97,
                OrchardRadius.L,
                rootGrid,
                trackHoverRim: false,
                includeDropShadow: true);
            outerCard.Margin = new Thickness(12);
            Content = outerCard;
        }

        private static FrameworkElement WrapSectionBox(string title, UIElement content, OrchardPalette palette)
        {
            var col = new StackPanel { Orientation = Orientation.Vertical };
            col.Children.Add(new TextBlock
            {
                Text = title,
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 11,
                FontWeight = FontWeights.Bold,
                Foreground = OrchardTheme.Brush(palette.InkSoft),
                Margin = new Thickness(0, 0, 0, 7)
            });
            col.Children.Add(content);

            return new Border
            {
                CornerRadius = new CornerRadius(OrchardRadius.M),
                Background = OrchardTheme.Brush(palette.Card, 0.90),
                BorderBrush = OrchardTheme.Brush(palette.Line),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(10, 9, 10, 9),
                Margin = new Thickness(0, 0, 0, 10),
                Child = col
            };
        }

        private static FrameworkElement BuildStorageModeCard(
            bool active,
            string title,
            string subtitle,
            OrchardPalette palette,
            Action onClick)
        {
            var col = new StackPanel { Orientation = Orientation.Vertical };
            var head = new StackPanel { Orientation = Orientation.Horizontal };
            head.Children.Add(new Ellipse
            {
                Width = 6,
                Height = 6,
                Fill = OrchardTheme.Brush(active ? palette.Brand : palette.InkFaint),
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(0, 0, 5, 0)
            });
            head.Children.Add(new TextBlock
            {
                Text = title,
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 11,
                FontWeight = FontWeights.SemiBold,
                Foreground = OrchardTheme.Brush(active ? palette.Ink : palette.InkSoft)
            });
            col.Children.Add(head);
            col.Children.Add(new TextBlock
            {
                Text = subtitle,
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 9.5,
                Foreground = OrchardTheme.Brush(palette.InkFaint),
                Margin = new Thickness(0, 2, 0, 0)
            });

            var card = new Border
            {
                CornerRadius = new CornerRadius(OrchardRadius.S),
                Background = OrchardTheme.Brush(active ? palette.BrandSoft : palette.TrayBg),
                BorderBrush = OrchardTheme.Brush(active ? palette.Brand : palette.Line),
                BorderThickness = new Thickness(active ? 1.3 : 1.0),
                Padding = new Thickness(8, 7, 8, 7),
                Child = col
            };
            return OrchardTheme.CreateBareButton(card, title, onClick: onClick);
        }

        private static FrameworkElement BuildMiniActionPill(
            string label,
            OrchardPalette palette,
            bool isPrimary,
            Action onClick)
        {
            var pill = new Border
            {
                CornerRadius = new CornerRadius(5),
                Background = OrchardTheme.Brush(isPrimary ? palette.Brand : palette.CardRaised),
                BorderBrush = OrchardTheme.Brush(isPrimary ? palette.Brand : palette.LineStrong),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(8, 3.5, 8, 3.5),
                VerticalAlignment = VerticalAlignment.Center,
                Child = new TextBlock
                {
                    Text = label,
                    FontFamily = OrchardTheme.PrimaryFont,
                    FontSize = 10,
                    FontWeight = FontWeights.SemiBold,
                    Foreground = OrchardTheme.Brush(isPrimary ? palette.OnBrand : palette.InkSoft)
                }
            };
            return OrchardTheme.CreateBareButton(pill, label, onClick: onClick);
        }

        private static TextBox CreateStyledTextBox(string initialText, OrchardPalette palette, string? tooltip = null)
        {
            return new TextBox
            {
                Text = initialText,
                ToolTip = tooltip,
                FontFamily = OrchardTheme.PrimaryFont,
                FontSize = 11,
                Foreground = OrchardTheme.Brush(palette.Ink),
                CaretBrush = OrchardTheme.Brush(palette.Brand),
                Background = OrchardTheme.Brush(palette.CardRaised),
                BorderBrush = OrchardTheme.Brush(palette.LineStrong),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(6, 4, 6, 4),
                VerticalContentAlignment = VerticalAlignment.Center
            };
        }

        // =====================================================================
        // 存储操作回调：单机目录迁移保护、JSON 备份导入导出、服务端探活与登录
        // =====================================================================

        private void PickCustomStandaloneDirectory()
        {
            using var dlg = new WinForms.FolderBrowserDialog
            {
                Description = "选择果签单机本地数据库存储目录（可选择 OneDrive / iCloud / 坚果云 同步文件夹）",
                UseDescriptionForTitle = true,
                ShowNewFolderButton = true
            };

            string? curDir = IoPath.GetDirectoryName(_store.StandaloneDbPath);
            if (!string.IsNullOrEmpty(curDir) && Directory.Exists(curDir))
                dlg.InitialDirectory = curDir;

            if (dlg.ShowDialog() != WinForms.DialogResult.OK || string.IsNullOrWhiteSpace(dlg.SelectedPath))
                return;

            string chosenDir = dlg.SelectedPath;
            try
            {
                if (_store.StandaloneDatabaseExists(chosenDir))
                {
                    var res = MessageBox.Show(
                        this,
                        $"所选目录中已存在果签单机数据库（guoqian_local.sqlite）：\n{chosenDir}\n\n" +
                        "• 点击「是(Y)」：直接加载并切换到该目录现有数据库（推荐多设备网盘接入）\n" +
                        "• 点击「否(N)」：自动备份旧库为 .bak 后，用当前窗口数据覆盖过去\n" +
                        "• 点击「取消」：不作任何更改",
                        "检测到已有单机数据库",
                        MessageBoxButton.YesNoCancel,
                        MessageBoxImage.Question);

                    if (res == MessageBoxResult.Cancel) return;
                    bool copyCurrent = (res == MessageBoxResult.No);
                    _store.ChangeStandaloneDirectory(chosenDir, copyCurrentData: copyCurrent, backupExistingFirst: true);
                    _backupIsError = false;
                    _backupStatusMessage = copyCurrent
                        ? "已自动备份目标旧库并迁入当前单机数据"
                        : "已切换并加载目标目录现有单机数据库";
                }
                else
                {
                    _store.ChangeStandaloneDirectory(chosenDir, copyCurrentData: true, backupExistingFirst: true);
                    _backupIsError = false;
                    _backupStatusMessage = "已成功迁移单机数据库至所选目录";
                }
            }
            catch (Exception ex)
            {
                _backupIsError = true;
                _backupStatusMessage = $"更改单机目录失败：{ex.Message}";
            }
            RebuildUi();
        }

        private void ExportBackupJson()
        {
            var dlg = new Microsoft.Win32.SaveFileDialog
            {
                Title = "导出果签 JSON 备份",
                Filter = "JSON 备份文件 (*.json)|*.json",
                FileName = $"guoqian-backup-{_store.TodayYmd}.json"
            };
            if (dlg.ShowDialog(this) != true) return;

            try
            {
                _store.ExportStandaloneJson(dlg.FileName);
                _backupIsError = false;
                _backupStatusMessage = $"已导出备份（含清单、标签、待办与完成打卡日志）：{IoPath.GetFileName(dlg.FileName)}";
            }
            catch (Exception ex)
            {
                _backupIsError = true;
                _backupStatusMessage = $"导出备份失败：{ex.Message}";
            }
            RebuildUi();
        }

        private void ImportBackupJson()
        {
            var dlg = new Microsoft.Win32.OpenFileDialog
            {
                Title = "导入果签 JSON 备份（兼容桌面端快照与服务端 guoqian-backup-v1）",
                Filter = "JSON 备份文件 (*.json)|*.json"
            };
            if (dlg.ShowDialog(this) != true) return;

            try
            {
                var (taskCount, compCount) = _store.ImportStandaloneJson(dlg.FileName);
                _backupIsError = false;
                _backupStatusMessage = $"导入成功：已恢复 {taskCount} 项任务与 {compCount} 条完成记录";
            }
            catch (Exception ex)
            {
                _backupIsError = true;
                _backupStatusMessage = $"导入失败：{ex.Message}";
            }
            RebuildUi();
        }

        private async void ProbeServerHealthAsync()
        {
            _probeText = "正在探测服务可达性…";
            RebuildUi();
            try
            {
                string origin = GuoQianApiClient.NormalizeOrigin(_serverUrlInput, _allowPrivateHttp);
                var (health, ms) = await _store.ApiClient.CheckHealthAsync(origin);
                _probeText = $"服务可达 · 延迟 {ms}ms · 版本 {health.Version ?? "v1"}";
            }
            catch (Exception ex)
            {
                _probeText = ex.Message;
            }
            RebuildUi();
        }

        private async void PerformOnlineConnectAsync()
        {
            if (_isAuthenticating) return;
            if (string.IsNullOrWhiteSpace(_serverUrlInput) || string.IsNullOrWhiteSpace(_usernameInput) || string.IsNullOrEmpty(_passwordInput))
            {
                _authStatusMessage = "请完整填写服务地址、用户名和密码";
                RebuildUi();
                return;
            }

            _isAuthenticating = true;
            _authStatusMessage = null;
            RebuildUi();

            try
            {
                await _store.ConnectOnlineAccountAsync(
                    _serverUrlInput,
                    _allowPrivateHttp,
                    _usernameInput.Trim(),
                    _passwordInput,
                    _isRegisterTab);
                _passwordInput = "";
            }
            catch (Exception ex)
            {
                _authStatusMessage = ex.Message;
            }
            finally
            {
                _isAuthenticating = false;
                RebuildUi();
            }
        }

        private void SaveAiSettings()
        {
            var cfg = new AiProviderConfig
            {
                Enabled = _aiEnabled,
                Preset = _aiPreset,
                ProtocolKind = _aiProtocol,
                BaseUrl = _aiBaseUrl.Trim(),
                Model = _aiModel.Trim(),
                Temperature = 0.2
            };
            _store.UpdateAiConfig(cfg, _aiApiKeyInput.Trim());
            _aiStatusMessage = "✓ 已保存灵犀 AI 配置（API Key 已使用 Windows DPAPI 本地加密保护）";
            RebuildUi();
        }

        private async void TestAiConnectionAsync()
        {
            if (_isTestingAi) return;
            SaveAiSettings();
            _isTestingAi = true;
            _aiStatusMessage = "正在测试大模型接口连通性…";
            RebuildUi();
            try
            {
                _aiStatusMessage = await _store.AiClient.TestDirectConnectionAsync(_store.AiConfig, _aiApiKeyInput.Trim());
            }
            catch (Exception ex)
            {
                _aiStatusMessage = $"连通未通过：{ex.Message}";
            }
            finally
            {
                _isTestingAi = false;
                RebuildUi();
            }
        }

        private async void AddIcsSubscriptionAsync()
        {
            if (_isFetchingIcs || string.IsNullOrWhiteSpace(_icsUrlInput)) return;
            _isFetchingIcs = true;
            _icsStatusMessage = "正在拉取并解析 .ics 日历…";
            RebuildUi();
            string? err = await _store.AddAndFetchCalendarSubscriptionAsync(_icsUrlInput.Trim(), _icsNameInput.Trim());
            _isFetchingIcs = false;
            if (err == null)
            {
                _icsUrlInput = "";
                _icsNameInput = "";
                _icsStatusMessage = "✓ 已订阅并同屏载入外部日历日程";
            }
            else
            {
                _icsStatusMessage = err;
            }
            RebuildUi();
        }

        private void ImportLocalIcsFile()
        {
            var dlg = new Microsoft.Win32.OpenFileDialog
            {
                Title = "导入本地 .ics 日历文件（课表 / 会议日程）",
                Filter = "iCalendar 日历文件 (*.ics)|*.ics|所有文件 (*.*)|*.*"
            };
            if (dlg.ShowDialog(this) != true) return;
            try
            {
                string text = File.ReadAllText(dlg.FileName);
                string defaultName = string.IsNullOrWhiteSpace(_icsNameInput)
                    ? IoPath.GetFileNameWithoutExtension(dlg.FileName)
                    : _icsNameInput.Trim();
                _store.ImportLocalIcsContent(text, defaultName);
                _icsNameInput = "";
                _icsStatusMessage = $"✓ 已导入本地日历：{defaultName}";
            }
            catch (Exception ex)
            {
                _icsStatusMessage = $"导入 .ics 失败：{ex.Message}";
            }
            RebuildUi();
        }

        private async void RefreshAllIcsAsync()
        {
            if (_isFetchingIcs) return;
            _isFetchingIcs = true;
            _icsStatusMessage = "正在刷新全部订阅日历…";
            RebuildUi();
            await _store.RefreshCalendarSubscriptionsAsync();
            _isFetchingIcs = false;
            _icsStatusMessage = "✓ 已完成外部日历刷新";
            RebuildUi();
        }

        private async void CheckGitHubUpdateAsync()
        {
            _versionCheckMessage = "正在查询 GitHub 最新多平台版本…";
            _latestReleaseUrl = null;
            RebuildUi();
            try
            {
                var (latest, hasNewer) = await GitHubReleaseChecker.CheckLatestAsync(_store.AppVersion);
                if (hasNewer)
                {
                    _versionCheckMessage = $"发现新版本 {latest.TagName}（{latest.Name}）";
                    _latestReleaseUrl = latest.HtmlUrl;
                }
                else
                {
                    _versionCheckMessage = $"当前已是最新版本（{latest.TagName}）";
                }
            }
            catch
            {
                _versionCheckMessage = $"可前往 github.com/{GitHubReleaseChecker.RepoSlug}/releases 查看双平台版本";
                _latestReleaseUrl = $"https://github.com/{GitHubReleaseChecker.RepoSlug}/releases";
            }
            RebuildUi();
        }
    }
}
