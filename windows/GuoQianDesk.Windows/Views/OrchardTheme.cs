using System;
using System.Globalization;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Media.Effects;
using System.Windows.Media.Media3D;
using System.Windows.Shapes;
using GuoQianDesk.Core.Models;
using GuoQianDesk.Core.Store;
using GuoQianDesk.Core.Time;
using GuoQianDesk.Windows.Interop;

namespace GuoQianDesk.Windows.Views
{
    /// <summary>
    /// 「四果铺 · 宣纸琉璃」Windows WPF 设计令牌唯一真源（1:1 映射 `tokens.css` 与 macOS `OrchardTokens.swift`）。
    /// 严禁在视图组件中硬写色值或使用系统默认灰按钮皮肤。
    /// </summary>
    public sealed class OrchardPalette
    {
        public bool IsDark { get; init; }
        public bool IsHighGlass { get; init; }

        // 纸与墨
        public Color Bg { get; init; }
        public Color Card { get; init; }
        public Color CardRaised { get; init; }
        public Color TrayBg { get; init; }
        public Color Ink { get; init; }
        public Color InkSoft { get; init; }
        public Color InkFaint { get; init; }
        public Color Line { get; init; }
        public Color LineStrong { get; init; }

        // 品牌与状态色
        public Color Brand { get; init; }
        public Color BrandDeep { get; init; }
        public Color BrandSoft { get; init; }
        public Color OnBrand { get; init; }
        public Color StatusJade { get; init; }
        public Color SealVermilion { get; init; }
        public Color PriorityImportant { get; init; }

        // 灵动岛（Dynamic Island）黑曜石与流光令牌
        public Color IslandBg { get; init; }
        public Color IslandCardBg { get; init; }
        public Color IslandWellBg { get; init; }
        public Color IslandRim { get; init; }
        public Color IslandGlowStart { get; init; }
        public Color IslandGlowEnd { get; init; }
        public Color IslandInk { get; init; }
        public Color IslandMuted { get; init; }

        // 四果微标公用色
        public Color FruitLine { get; init; }
        public Color FruitGloss { get; init; }
        public Color FruitSeam { get; init; }
        public Color FruitCrust { get; init; }
        public Color FruitLeaf { get; init; }
        public Color StickCore { get; init; }
        public Color StickLight { get; init; }
        public Color StickDeep { get; init; }

        public static OrchardPalette Resolve(WorkspaceCoordinator.ThemeStyle style)
        {
            if (style == WorkspaceCoordinator.ThemeStyle.EmberNight)
            {
                // 曜石暗夜（Lumina Dark）
                return new OrchardPalette
                {
                    IsDark = true,
                    IsHighGlass = false,
                    Bg = OrchardTheme.Hex("#111312"),
                    Card = OrchardTheme.Hex("#171A19"),
                    CardRaised = OrchardTheme.Hex("#1F2321"),
                    TrayBg = Color.FromArgb(15, 255, 255, 255),
                    Ink = OrchardTheme.Hex("#F2F5F3"),
                    InkSoft = OrchardTheme.Hex("#B0B8B4"),
                    InkFaint = OrchardTheme.Hex("#8A948F"),
                    Line = OrchardTheme.Hex("#262B29"),
                    LineStrong = OrchardTheme.Hex("#363D3A"),
                    Brand = OrchardTheme.Hex("#34D399"),
                    BrandDeep = OrchardTheme.Hex("#6EE7B7"),
                    BrandSoft = OrchardTheme.Hex("#132B22"),
                    OnBrand = OrchardTheme.Hex("#061A12"),
                    StatusJade = OrchardTheme.Hex("#34D399"),
                    SealVermilion = OrchardTheme.Hex("#F87171"),
                    PriorityImportant = OrchardTheme.Hex("#FDBA74"),
                    IslandBg = OrchardTheme.Hex("#1B1F1D"),
                    IslandCardBg = OrchardTheme.Hex("#161918"),
                    IslandWellBg = OrchardTheme.Hex("#0C0E0D"),
                    IslandRim = Color.FromArgb(36, 255, 255, 255),
                    IslandGlowStart = OrchardTheme.Hex("#16A34A"),
                    IslandGlowEnd = OrchardTheme.Hex("#34D399"),
                    IslandInk = OrchardTheme.Hex("#F4F7F5"),
                    IslandMuted = OrchardTheme.Hex("#9DA7A2"),
                    FruitLine = OrchardTheme.Hex("#0A0C0B"),
                    FruitGloss = OrchardTheme.Hex("#FFFFFF"),
                    FruitSeam = OrchardTheme.Hex("#FFFDF7"),
                    FruitCrust = OrchardTheme.Hex("#E8CFA0"),
                    FruitLeaf = OrchardTheme.Hex("#84CC16"),
                    StickCore = OrchardTheme.Hex("#525B56"),
                    StickLight = OrchardTheme.Hex("#6E7A74"),
                    StickDeep = OrchardTheme.Hex("#3B423E")
                };
            }

            if (style == WorkspaceCoordinator.ThemeStyle.MorningGlass)
            {
                // 雾透冰灰
                return new OrchardPalette
                {
                    IsDark = false,
                    IsHighGlass = true,
                    Bg = OrchardTheme.Hex("#F1F5F9"),
                    Card = OrchardTheme.Hex("#F8FAFC"),
                    CardRaised = OrchardTheme.Hex("#FFFFFF"),
                    TrayBg = Color.FromArgb(13, 15, 23, 42),
                    Ink = OrchardTheme.Hex("#0F172A"),
                    InkSoft = OrchardTheme.Hex("#334155"),
                    InkFaint = OrchardTheme.Hex("#526071"),
                    Line = OrchardTheme.Hex("#DCE3EC"),
                    LineStrong = OrchardTheme.Hex("#C3CEDB"),
                    Brand = OrchardTheme.Hex("#0F172A"),
                    BrandDeep = OrchardTheme.Hex("#020617"),
                    BrandSoft = OrchardTheme.Hex("#E2E8F0"),
                    OnBrand = OrchardTheme.Hex("#FFFFFF"),
                    StatusJade = OrchardTheme.Hex("#059669"),
                    SealVermilion = OrchardTheme.Hex("#DC2626"),
                    PriorityImportant = OrchardTheme.Hex("#B45309"),
                    IslandBg = OrchardTheme.Hex("#15191E"),
                    IslandCardBg = OrchardTheme.Hex("#13171C"),
                    IslandWellBg = OrchardTheme.Hex("#0B0E12"),
                    IslandRim = Color.FromArgb(30, 255, 255, 255),
                    IslandGlowStart = OrchardTheme.Hex("#16A34A"),
                    IslandGlowEnd = OrchardTheme.Hex("#34D399"),
                    IslandInk = OrchardTheme.Hex("#F4F7FA"),
                    IslandMuted = OrchardTheme.Hex("#98A4B0"),
                    FruitLine = OrchardTheme.Hex("#1E293B"),
                    FruitGloss = OrchardTheme.Hex("#FFFFFF"),
                    FruitSeam = OrchardTheme.Hex("#FFFDF7"),
                    FruitCrust = OrchardTheme.Hex("#E8CFA0"),
                    FruitLeaf = OrchardTheme.Hex("#65A30D"),
                    StickCore = OrchardTheme.Hex("#94A3B8"),
                    StickLight = OrchardTheme.Hex("#CBD5E1"),
                    StickDeep = OrchardTheme.Hex("#64748B")
                };
            }

            // 纯净浅白（Atlas Light · 默认）
            return new OrchardPalette
            {
                IsDark = false,
                IsHighGlass = false,
                Bg = OrchardTheme.Hex("#F8F9FA"),
                Card = OrchardTheme.Hex("#FFFFFF"),
                CardRaised = OrchardTheme.Hex("#FFFFFF"),
                TrayBg = Color.FromArgb(12, 15, 23, 42),
                Ink = OrchardTheme.Hex("#111315"),
                InkSoft = OrchardTheme.Hex("#3F464E"),
                InkFaint = OrchardTheme.Hex("#5C646E"),
                Line = OrchardTheme.Hex("#E5E7EB"),
                LineStrong = OrchardTheme.Hex("#D0D5DD"),
                Brand = OrchardTheme.Hex("#181A19"),
                BrandDeep = OrchardTheme.Hex("#0B0D0C"),
                BrandSoft = OrchardTheme.Hex("#ECEFF2"),
                OnBrand = OrchardTheme.Hex("#FFFFFF"),
                StatusJade = OrchardTheme.Hex("#10B981"),
                SealVermilion = OrchardTheme.Hex("#DC2626"),
                PriorityImportant = OrchardTheme.Hex("#B45309"),
                IslandBg = OrchardTheme.Hex("#161817"),
                IslandCardBg = OrchardTheme.Hex("#141615"),
                IslandWellBg = OrchardTheme.Hex("#0D0F0E"),
                IslandRim = Color.FromArgb(28, 255, 255, 255),
                IslandGlowStart = OrchardTheme.Hex("#16A34A"),
                IslandGlowEnd = OrchardTheme.Hex("#34D399"),
                IslandInk = OrchardTheme.Hex("#F4F7F5"),
                IslandMuted = OrchardTheme.Hex("#9CA5A0"),
                FruitLine = OrchardTheme.Hex("#1F2428"),
                FruitGloss = OrchardTheme.Hex("#FFFFFF"),
                FruitSeam = OrchardTheme.Hex("#FFFDF7"),
                FruitCrust = OrchardTheme.Hex("#E8CFA0"),
                FruitLeaf = OrchardTheme.Hex("#65A30D"),
                StickCore = OrchardTheme.Hex("#94A3B8"),
                StickLight = OrchardTheme.Hex("#CBD5E1"),
                StickDeep = OrchardTheme.Hex("#64748B")
            };
        }

        public Color FruitFill(FruitKind kind)
        {
            if (IsDark)
            {
                return kind switch
                {
                    FruitKind.Tanghulu => OrchardTheme.Hex("#F87171"),
                    FruitKind.Tennis => OrchardTheme.Hex("#A3E635"),
                    FruitKind.Bread => OrchardTheme.Hex("#F59E0B"),
                    FruitKind.Lemon => OrchardTheme.Hex("#FACC15"),
                    _ => OrchardTheme.Hex("#F87171")
                };
            }
            return kind switch
            {
                FruitKind.Tanghulu => OrchardTheme.Hex("#E5484D"),
                FruitKind.Tennis => OrchardTheme.Hex("#84CC16"),
                FruitKind.Bread => OrchardTheme.Hex("#D97706"),
                FruitKind.Lemon => OrchardTheme.Hex("#EAB308"),
                _ => OrchardTheme.Hex("#E5484D")
            };
        }

        public Color FruitDeep(FruitKind kind)
        {
            if (IsDark)
            {
                return kind switch
                {
                    FruitKind.Tanghulu => OrchardTheme.Hex("#DC2626"),
                    FruitKind.Tennis => OrchardTheme.Hex("#65A30D"),
                    FruitKind.Bread => OrchardTheme.Hex("#B45309"),
                    FruitKind.Lemon => OrchardTheme.Hex("#CA8A04"),
                    _ => OrchardTheme.Hex("#DC2626")
                };
            }
            return kind switch
            {
                FruitKind.Tanghulu => OrchardTheme.Hex("#BE123C"),
                FruitKind.Tennis => OrchardTheme.Hex("#4D7C0F"),
                FruitKind.Bread => OrchardTheme.Hex("#B45309"),
                FruitKind.Lemon => OrchardTheme.Hex("#A16207"),
                _ => OrchardTheme.Hex("#BE123C")
            };
        }

        public Color FruitCat(FruitKind kind)
        {
            if (IsDark)
            {
                return kind switch
                {
                    FruitKind.Tanghulu => OrchardTheme.Hex("#FCA5A5"),
                    FruitKind.Tennis => OrchardTheme.Hex("#BEF264"),
                    FruitKind.Bread => OrchardTheme.Hex("#FCD34D"),
                    FruitKind.Lemon => OrchardTheme.Hex("#FDE047"),
                    _ => OrchardTheme.Hex("#FCA5A5")
                };
            }
            return kind switch
            {
                FruitKind.Tanghulu => OrchardTheme.Hex("#C81E1E"),
                FruitKind.Tennis => OrchardTheme.Hex("#3F6212"),
                FruitKind.Bread => OrchardTheme.Hex("#92400E"),
                FruitKind.Lemon => OrchardTheme.Hex("#854D0E"),
                _ => OrchardTheme.Hex("#C81E1E")
            };
        }

        public Color FruitTone(FruitKind kind)
        {
            if (IsDark)
            {
                return kind switch
                {
                    FruitKind.Tanghulu => OrchardTheme.Hex("#2D181A"),
                    FruitKind.Tennis => OrchardTheme.Hex("#1E2916"),
                    FruitKind.Bread => OrchardTheme.Hex("#2B2013"),
                    FruitKind.Lemon => OrchardTheme.Hex("#2B2613"),
                    _ => OrchardTheme.Hex("#2D181A")
                };
            }
            return kind switch
            {
                FruitKind.Tanghulu => OrchardTheme.Hex("#FEF2F2"),
                FruitKind.Tennis => OrchardTheme.Hex("#F7FEE7"),
                FruitKind.Bread => OrchardTheme.Hex("#FFFBEB"),
                FruitKind.Lemon => OrchardTheme.Hex("#FEFCE8"),
                _ => OrchardTheme.Hex("#FEF2F2")
            };
        }
    }

    public static class OrchardRadius
    {
        public const double Xs = 5.0;
        public const double S = 8.0;
        public const double M = 12.0;
        public const double L = 16.0;
    }

    public interface IFocusTickUpdatable
    {
        void UpdateFocusTick(int remainingSeconds, int durationMinutes, string? boundTaskTitle);
    }

    public enum VectorIconKind
    {
        PinFilled,
        PinSlashed,
        EyeSlash,
        DockSidebar,
        ExpandDiagonal,
        CollapseDiagonal,
        Gear,
        ChevronLeft,
        ChevronRight,
        ChevronDown,
        ChevronUp,
        CalendarGrid,
        SubtaskIndent,
        SlidersEdit,
        PencilTip,
        ReturnEnter,
        CloseX,
        PlusCircle,
        Checkmark,
        SunDay,
        FlameEmber,
        SparkleGlass,
        Sundial,
        DragArrows,
        Grid2x2,
        Hourglass,
        MoonStars,
        BellAlert,
        ListBullet,
        PosterCard,
        Ellipsis,
        PlayFilled
    }

    public static class OrchardTheme
    {
        public static readonly FontFamily PrimaryFont = new("Segoe UI Variable, Segoe UI, Microsoft YaHei UI, Microsoft YaHei");
        public static readonly FontFamily MonoFont = new("Cascadia Mono, Consolas, Segoe UI, Microsoft YaHei UI");
        public static readonly FontFamily SerifFont = PrimaryFont;

        private static ControlTemplate? _bareButtonTemplate;
        private static Style? _darkSleekScrollBarStyle;
        private static Style? _lightSleekScrollBarStyle;

        public static bool ReduceMotion => !SystemParameters.ClientAreaAnimation;

        public static DependencyObject? GetSafeParent(DependencyObject? cur)
        {
            if (cur == null) return null;
            if (cur is ContentElement ce)
                return ContentOperations.GetParent(ce) ?? (ce is FrameworkContentElement fce ? fce.Parent : null);
            if (cur is Visual || cur is Visual3D)
                return VisualTreeHelper.GetParent(cur) ?? LogicalTreeHelper.GetParent(cur);
            return LogicalTreeHelper.GetParent(cur);
        }

        public static bool IsInteractiveElement(DependencyObject? source)
        {
            var cur = source;
            while (cur != null)
            {
                if (cur is ButtonBase or TextBoxBase or PasswordBox or Slider or ScrollBar or Thumb or MenuItem)
                    return true;
                if (cur is FrameworkElement fe)
                {
                    if (fe.Tag is string tag && tag.StartsWith("GQ_Interactive", StringComparison.Ordinal))
                        return true;
                    if (fe.Cursor == Cursors.Hand || fe.Cursor == Cursors.SizeAll ||
                        fe.Cursor == Cursors.SizeNS || fe.Cursor == Cursors.IBeam)
                        return true;
                }
                cur = GetSafeParent(cur);
            }
            return false;
        }

        public static void AttachSubWindowWorkAreaClamp(Window subWin, Window? owner)
        {
            void ClampNow()
            {
                if (!subWin.IsLoaded || subWin.ActualWidth <= 1 || subWin.ActualHeight <= 1) return;
                double refX = (owner != null && owner.IsVisible && !double.IsNaN(owner.Left))
                    ? owner.Left + owner.ActualWidth * 0.5
                    : (double.IsNaN(subWin.Left) ? 240 : subWin.Left + subWin.ActualWidth * 0.5);
                double refY = (owner != null && owner.IsVisible && !double.IsNaN(owner.Top))
                    ? owner.Top + owner.ActualHeight * 0.5
                    : (double.IsNaN(subWin.Top) ? 240 : subWin.Top + subWin.ActualHeight * 0.5);
                Rect wa = TrayAndWin32Controller.GetMonitorWorkAreaDipForPoint(subWin, refX, refY);
                double maxL = Math.Max(wa.Left + 4, wa.Right - subWin.ActualWidth - 4);
                double maxT = Math.Max(wa.Top + 4, wa.Bottom - subWin.ActualHeight - 4);
                subWin.Left = Math.Clamp(subWin.Left, wa.Left + 4, maxL);
                subWin.Top = Math.Clamp(subWin.Top, wa.Top + 4, maxT);
            }
            subWin.Loaded += (_, _) => ClampNow();
            subWin.SizeChanged += (_, _) => ClampNow();
        }

        public static Color Hex(string? hex, double opacity = 1.0)
        {
            string cleaned = (hex ?? "").Trim().TrimStart('#');
            byte r = 134, g = 99, b = 47;
            if (cleaned.Length == 6 &&
                uint.TryParse(cleaned, NumberStyles.HexNumber, CultureInfo.InvariantCulture, out uint val))
            {
                r = (byte)((val >> 16) & 0xFF);
                g = (byte)((val >> 8) & 0xFF);
                b = (byte)(val & 0xFF);
            }
            byte a = (byte)Math.Clamp((int)Math.Round(opacity * 255.0), 0, 255);
            return Color.FromArgb(a, r, g, b);
        }

        public static Color WithAlpha(Color c, double opacity)
        {
            byte a = (byte)Math.Clamp((int)Math.Round(opacity * 255.0), 0, 255);
            return Color.FromArgb(a, c.R, c.G, c.B);
        }

        public static SolidColorBrush Brush(Color c, double opacity = 1.0)
        {
            var scb = new SolidColorBrush(opacity >= 0.999 ? c : WithAlpha(c, opacity * (c.A / 255.0)));
            if (scb.CanFreeze) scb.Freeze();
            return scb;
        }

        public static SolidColorBrush HexBrush(string? hex, double opacity = 1.0)
            => Brush(Hex(hex, opacity));

        /// <summary>
        /// 为 ScrollViewer 应用极简宣纸细竹滚动条样式（静态冻结缓存，消除重复 XamlReader.Parse 开销）。
        /// </summary>
        public static void ApplySleekScrollViewerStyle(ScrollViewer sv, OrchardPalette palette)
        {
            Style? cached = palette.IsDark ? _darkSleekScrollBarStyle : _lightSleekScrollBarStyle;
            if (cached == null)
            {
                string thumbHex = palette.IsDark ? "#9E746958" : "#B5C9BFA9";
                string xaml =
                    "<Style xmlns=\"http://schemas.microsoft.com/winfx/2006/xaml/presentation\" " +
                    "xmlns:x=\"http://schemas.microsoft.com/winfx/2006/xaml\" TargetType=\"ScrollBar\">" +
                    "<Setter Property=\"Width\" Value=\"6\"/>" +
                    "<Setter Property=\"MinWidth\" Value=\"6\"/>" +
                    "<Setter Property=\"Background\" Value=\"Transparent\"/>" +
                    "<Setter Property=\"Template\">" +
                    "<Setter.Value>" +
                    "<ControlTemplate TargetType=\"ScrollBar\">" +
                    "<Grid Background=\"Transparent\" Width=\"6\">" +
                    "<Track x:Name=\"PART_Track\" IsDirectionReversed=\"True\">" +
                    "<Track.Thumb>" +
                    "<Thumb>" +
                    "<Thumb.Template>" +
                    "<ControlTemplate TargetType=\"Thumb\">" +
                    $"<Border CornerRadius=\"2.5\" Background=\"{thumbHex}\" Margin=\"1,2,1,2\"/>" +
                    "</ControlTemplate>" +
                    "</Thumb.Template>" +
                    "</Thumb>" +
                    "</Track.Thumb>" +
                    "</Track>" +
                    "</Grid>" +
                    "</ControlTemplate>" +
                    "</Setter.Value>" +
                    "</Setter>" +
                    "</Style>";

                if (XamlReader.Parse(xaml) is Style sbStyle)
                {
                    sbStyle.Seal();
                    cached = sbStyle;
                    if (palette.IsDark)
                        _darkSleekScrollBarStyle = cached;
                    else
                        _lightSleekScrollBarStyle = cached;
                }
            }
            if (cached != null)
            {
                sv.Resources[typeof(ScrollBar)] = cached;
            }
        }

        /// <summary>
        /// 无原生灰壳的素雅纸签按钮（支持键盘焦点、无障碍名称与手型光标）。
        /// </summary>
        public static Button CreateBareButton(
            UIElement content,
            string? tooltip = null,
            string? accessibilityName = null,
            Action? onClick = null)
        {
            if (_bareButtonTemplate == null)
            {
                var tpl = new ControlTemplate(typeof(Button));
                var borderFactory = new FrameworkElementFactory(typeof(Border));
                borderFactory.SetValue(Border.BackgroundProperty, Brushes.Transparent);
                var presenter = new FrameworkElementFactory(typeof(ContentPresenter));
                presenter.SetValue(FrameworkElement.HorizontalAlignmentProperty, HorizontalAlignment.Stretch);
                presenter.SetValue(FrameworkElement.VerticalAlignmentProperty, VerticalAlignment.Stretch);
                borderFactory.AppendChild(presenter);
                tpl.VisualTree = borderFactory;
                tpl.Seal();
                _bareButtonTemplate = tpl;
            }

            var btn = new Button
            {
                Content = content,
                Template = _bareButtonTemplate,
                Background = Brushes.Transparent,
                BorderThickness = new Thickness(0),
                Padding = new Thickness(0),
                Cursor = Cursors.Hand,
                FocusVisualStyle = null,
                Focusable = true
            };
            if (!string.IsNullOrEmpty(tooltip))
                btn.ToolTip = tooltip;
            if (!string.IsNullOrEmpty(accessibilityName))
                AutomationProperties.SetName(btn, accessibilityName);
            else if (!string.IsNullOrEmpty(tooltip))
                AutomationProperties.SetName(btn, tooltip);

            if (onClick != null)
                btn.Click += (_, _) => onClick();

            return btn;
        }

        /// <summary>
        /// 现代极简纯粹磨砂卡片容器（去除宣纸纤维、窗棂光影与飘雪粒子，零持续 GPU 开销）。
        /// </summary>
        public static Border CreateXuanGlassCard(
            OrchardPalette palette,
            WorkspaceCoordinator.ThemeStyle style,
            double paperOpacity,
            double cornerRadius,
            UIElement childContent,
            bool trackHoverRim = false,
            bool includeDropShadow = true,
            WorkspaceCoordinator.AmbientVisualIntensity visualIntensity = WorkspaceCoordinator.AmbientVisualIntensity.Subtle,
            SeasonalSealEngine.AtmosphericParticleKind particleKind = SeasonalSealEngine.AtmosphericParticleKind.WinterSnow,
            TimeZoneInfo? timeZone = null,
            bool animateAtmosphere = false)
        {
            double effectiveAlpha = style == WorkspaceCoordinator.ThemeStyle.MorningGlass
                ? Math.Clamp(paperOpacity * 0.88, 0.72, 0.94)
                : Math.Clamp(paperOpacity + 0.06, 0.86, 0.99);

            var bgBrush = Brush(palette.Bg, effectiveAlpha);
            var rimBrush = palette.IsDark
                ? Brush(Colors.White, 0.09)
                : Brush(Colors.Black, 0.075);

            var outer = new Border
            {
                CornerRadius = new CornerRadius(cornerRadius),
                Background = bgBrush,
                BorderBrush = rimBrush,
                BorderThickness = new Thickness(1.0),
                SnapsToDevicePixels = true
            };

            if (includeDropShadow)
            {
                outer.Effect = new DropShadowEffect
                {
                    Color = Colors.Black,
                    Opacity = palette.IsDark ? 0.38 : 0.12,
                    BlurRadius = 14,
                    ShadowDepth = 4,
                    Direction = 270
                };
            }

            var topHighlight = new Border
            {
                CornerRadius = new CornerRadius(Math.Max(1, cornerRadius - 1)),
                BorderThickness = new Thickness(0, 1, 0, 0),
                BorderBrush = Brush(Colors.White, palette.IsDark ? 0.06 : 0.70),
                IsHitTestVisible = false
            };

            var stackGrid = new Grid();
            stackGrid.Children.Add(topHighlight);
            stackGrid.Children.Add(childContent);
            outer.Child = stackGrid;

            return outer;
        }

        /// <summary>
        /// 零字体依赖纯几何矢量 UI 图标（确保在 Windows 10 / 11 及无头 Server 环境 100% 锐利一致）。
        /// </summary>
        public static FrameworkElement CreateVectorIcon(VectorIconKind kind, double size, Color color, double strokeWidth = 1.6)
        {
            var stroke = Brush(color);
            string pathData = kind switch
            {
                VectorIconKind.PinFilled => "M 6,2.5 L 10,2.5 L 10.5,7 L 12.5,9 L 12.5,10.2 L 8.7,10.2 L 8.7,14.2 L 7.3,14.2 L 7.3,10.2 L 3.5,10.2 L 3.5,9 L 5.5,7 Z",
                VectorIconKind.PinSlashed => "M 6,2.5 L 10,2.5 L 10.4,6.8 L 12.2,8.8 L 3.8,8.8 L 5.6,6.8 Z M 8,9.4 L 8,14 M 2.5,2.5 L 13.5,13.5",
                VectorIconKind.EyeSlash => "M 1.8,8.0 C 3.6,4.7 5.8,3.5 8.0,3.5 C 10.2,3.5 12.4,4.7 14.2,8.0 C 12.4,11.3 10.2,12.5 8.0,12.5 C 5.8,12.5 3.6,11.3 1.8,8.0 Z M 8.0,6.2 A 1.8,1.8 0 1 1 7.99,6.2 Z M 2.6,2.6 L 13.4,13.4",
                VectorIconKind.DockSidebar => "M 2.5,3.2 L 13.5,3.2 L 13.5,12.8 L 2.5,12.8 Z M 10.2,3.2 L 10.2,12.8",
                VectorIconKind.ExpandDiagonal => "M 9.5,2.5 L 13.5,2.5 L 13.5,6.5 M 13.3,2.7 L 9.0,7.0 M 6.5,13.5 L 2.5,13.5 L 2.5,9.5 M 2.7,13.3 L 7.0,9.0",
                VectorIconKind.CollapseDiagonal => "M 13.5,6.5 L 9.5,6.5 L 9.5,2.5 M 9.7,6.3 L 13.6,2.4 M 2.5,9.5 L 6.5,9.5 L 6.5,13.5 M 6.3,9.7 L 2.4,13.6",
                VectorIconKind.Gear => "M 8,6.3 A 1.7,1.7 0 1 1 7.99,6.3 Z M 8,3.6 A 4.4,4.4 0 1 1 7.99,3.6 Z M 8,1.8 L 8,3.5 M 8,12.5 L 8,14.2 M 1.8,8 L 3.5,8 M 12.5,8 L 14.2,8 M 3.6,3.6 L 4.8,4.8 M 11.2,11.2 L 12.4,12.4 M 12.4,3.6 L 11.2,4.8 M 4.8,11.2 L 3.6,12.4",
                VectorIconKind.ChevronLeft => "M 10.2,3.2 L 5.4,8.0 L 10.2,12.8",
                VectorIconKind.ChevronRight => "M 5.8,3.2 L 10.6,8.0 L 5.8,12.8",
                VectorIconKind.ChevronDown => "M 3.5,5.8 L 8.0,10.3 L 12.5,5.8",
                VectorIconKind.ChevronUp => "M 3.5,10.2 L 8.0,5.7 L 12.5,10.2",
                VectorIconKind.CalendarGrid => "M 2.5,4.0 L 13.5,4.0 L 13.5,13.2 L 2.5,13.2 Z M 2.5,7.0 L 13.5,7.0 M 5.5,2.2 L 5.5,4.8 M 10.5,2.2 L 10.5,4.8",
                VectorIconKind.SubtaskIndent => "M 3.0,4.0 L 13.0,4.0 M 6.5,8.0 L 13.0,8.0 M 6.5,12.0 L 13.0,12.0 M 3.0,7.2 L 3.0,10.5 L 5.0,10.5",
                VectorIconKind.SlidersEdit => "M 2.5,4.5 L 13.5,4.5 M 2.5,8.0 L 13.5,8.0 M 2.5,11.5 L 13.5,11.5 M 6.0,3.0 L 6.0,6.0 M 10.5,6.5 L 10.5,9.5 M 7.2,10.0 L 7.2,13.0",
                VectorIconKind.PencilTip => "M 11.2,2.5 L 13.5,4.8 L 6.0,12.3 L 3.0,13.0 L 3.7,10.0 Z M 9.7,4.0 L 12.0,6.3",
                VectorIconKind.ReturnEnter => "M 12.5,3.8 L 12.5,9.2 L 4.0,9.2 M 6.8,6.4 L 3.8,9.2 L 6.8,12.0",
                VectorIconKind.CloseX => "M 3.8,3.8 L 12.2,12.2 M 12.2,3.8 L 3.8,12.2",
                VectorIconKind.PlusCircle => "M 8,2.2 A 5.8,5.8 0 1 1 7.99,2.2 Z M 8,5.2 L 8,10.8 M 5.2,8 L 10.8,8",
                VectorIconKind.Checkmark => "M 3.2,8.4 L 6.6,11.8 L 12.8,4.6",
                VectorIconKind.SunDay => "M 8,5.0 A 3.0,3.0 0 1 1 7.99,5.0 Z M 8,1.6 L 8,3.0 M 8,13.0 L 8,14.4 M 1.6,8 L 3.0,8 M 13.0,8 L 14.4,8 M 3.5,3.5 L 4.5,4.5 M 11.5,11.5 L 12.5,12.5 M 12.5,3.5 L 11.5,4.5 M 4.5,11.5 L 3.5,12.5",
                VectorIconKind.FlameEmber => "M 8.4,2.0 C 10.6,4.8 12.6,6.8 12.2,10.0 C 11.9,12.4 10.1,13.8 8.0,13.8 C 5.6,13.8 3.8,12.0 3.8,9.6 C 3.8,7.7 4.9,6.2 6.0,5.2 C 5.9,6.7 6.8,7.4 7.4,7.4 C 7.1,5.3 7.4,3.4 8.4,2.0 Z",
                VectorIconKind.SparkleGlass => "M 8.0,2.0 L 9.3,6.2 L 13.5,7.5 L 9.3,8.8 L 8.0,13.0 L 6.7,8.8 L 2.5,7.5 L 6.7,6.2 Z",
                VectorIconKind.Sundial => "M 2.5,12.5 L 13.5,12.5 M 4.0,12.5 A 4.0,4.0 0 0 1 12.0,12.5 M 8.0,12.5 L 10.8,6.0 M 8.0,3.2 L 8.0,4.6",
                VectorIconKind.DragArrows => "M 8.0,2.2 L 8.0,13.8 M 2.2,8.0 L 13.8,8.0 M 6.2,4.0 L 8.0,2.2 L 9.8,4.0 M 6.2,12.0 L 8.0,13.8 L 9.8,12.0 M 4.0,6.2 L 2.2,8.0 L 4.0,9.8 M 12.0,6.2 L 13.8,8.0 L 12.0,9.8",
                VectorIconKind.Grid2x2 => "M 2.6,2.6 L 7.2,2.6 L 7.2,7.2 L 2.6,7.2 Z M 8.8,2.6 L 13.4,2.6 L 13.4,7.2 L 8.8,7.2 Z M 2.6,8.8 L 7.2,8.8 L 7.2,13.4 L 2.6,13.4 Z M 8.8,8.8 L 13.4,8.8 L 13.4,13.4 L 8.8,13.4 Z",
                VectorIconKind.Hourglass => "M 4.0,2.5 L 12.0,2.5 M 4.0,13.5 L 12.0,13.5 M 4.6,2.5 L 8.0,8.0 L 11.4,2.5 M 4.6,13.5 L 8.0,8.0 L 11.4,13.5",
                VectorIconKind.MoonStars => "M 10.5,2.8 A 5.2,5.2 0 1 0 13.2,10.8 A 4.2,4.2 0 0 1 10.5,2.8 Z M 12.2,3.4 L 12.2,5.4 M 11.2,4.4 L 13.2,4.4",
                VectorIconKind.BellAlert => "M 8.0,2.3 C 5.6,2.3 4.2,4.1 4.2,6.6 L 4.2,9.6 L 2.8,11.2 L 13.2,11.2 L 11.8,9.6 L 11.8,6.6 C 11.8,4.1 10.4,2.3 8.0,2.3 Z M 6.7,12.5 A 1.4,1.4 0 0 0 9.3,12.5",
                VectorIconKind.ListBullet => "M 3.0,4.5 L 3.8,4.5 M 5.6,4.5 L 13.2,4.5 M 3.0,8.0 L 3.8,8.0 M 5.6,8.0 L 13.2,8.0 M 3.0,11.5 L 3.8,11.5 M 5.6,11.5 L 13.2,11.5",
                VectorIconKind.PosterCard => "M 3.0,2.4 L 13.0,2.4 L 13.0,13.6 L 3.0,13.6 Z M 5.2,5.6 L 10.8,5.6 M 5.2,8.3 L 10.8,8.3 M 5.2,11.0 L 8.8,11.0",
                VectorIconKind.Ellipsis => "M 4.0,8.0 A 1.1,1.1 0 1 1 3.99,8.0 Z M 8.0,8.0 A 1.1,1.1 0 1 1 7.99,8.0 Z M 12.0,8.0 A 1.1,1.1 0 1 1 11.99,8.0 Z",
                VectorIconKind.PlayFilled => "M 5.2,3.4 L 12.4,8.0 L 5.2,12.6 Z",
                _ => "M 3,8 L 13,8"
            };

            bool fillBody = kind is VectorIconKind.PinFilled or VectorIconKind.FlameEmber or VectorIconKind.SparkleGlass or VectorIconKind.Ellipsis or VectorIconKind.PlayFilled;
            var path = new Path
            {
                Data = Geometry.Parse(pathData),
                Stroke = stroke,
                Fill = fillBody ? stroke : Brushes.Transparent,
                StrokeThickness = fillBody ? 0.6 : strokeWidth,
                StrokeStartLineCap = PenLineCap.Round,
                StrokeEndLineCap = PenLineCap.Round,
                StrokeLineJoin = PenLineJoin.Round
            };

            var canvas = new Canvas
            {
                Width = 16,
                Height = 16,
                IsHitTestVisible = false
            };
            canvas.Children.Add(path);

            return new Viewbox
            {
                Width = size,
                Height = size,
                Stretch = Stretch.Uniform,
                Child = canvas,
                IsHitTestVisible = false
            };
        }
    }
}
