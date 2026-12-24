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

        // 纸与墨（三层光学景深：WellBg < Bg < Card < CardRaised，暗色下凹槽绝不比底色更亮）
        public Color Bg { get; init; }
        public Color Card { get; init; }
        public Color CardRaised { get; init; }
        public Color TrayBg { get; init; }
        public Color WellBg => TrayBg;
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
        public Color OnStatusJade { get; init; }
        public Color CompletedFill { get; init; }
        public Color CompletedStroke { get; init; }
        public Color SealVermilion { get; init; }
        public Color OnSeal { get; init; }
        public Color PriorityImportant { get; init; }

        // 灵动岛（Dynamic Island）同源协调色令牌
        public Color IslandBg { get; init; }
        public Color IslandCardBg { get; init; }
        public Color IslandWellBg { get; init; }
        public Color IslandRim { get; init; }
        public Color IslandTrack { get; init; }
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
            switch (style)
            {
                case WorkspaceCoordinator.ThemeStyle.MorningGlass:
                    return new OrchardPalette
                    {
                        IsDark = false,
                        IsHighGlass = true,
                        Bg = OrchardTheme.Hex("#F2F5F9"),
                        Card = OrchardTheme.Hex("#F9FBFD"),
                        CardRaised = OrchardTheme.Hex("#FFFFFF"),
                        TrayBg = OrchardTheme.Hex("#E6ECF3"),
                        Ink = OrchardTheme.Hex("#17212E"),
                        InkSoft = OrchardTheme.Hex("#3E4E63"),
                        InkFaint = OrchardTheme.Hex("#54657A"),
                        Line = OrchardTheme.Hex("#DEE5EE"),
                        LineStrong = OrchardTheme.Hex("#C8D3E1"),
                        Brand = OrchardTheme.Hex("#356399"),
                        BrandDeep = OrchardTheme.Hex("#254A75"),
                        BrandSoft = OrchardTheme.Hex("#E5EEF9"),
                        OnBrand = OrchardTheme.Hex("#FFFFFF"),
                        StatusJade = OrchardTheme.Hex("#247A70"),
                        OnStatusJade = OrchardTheme.Hex("#FFFFFF"),
                        CompletedFill = OrchardTheme.Hex("#DDF0ED"),
                        CompletedStroke = OrchardTheme.Hex("#96C8C1"),
                        SealVermilion = OrchardTheme.Hex("#C4382B"),
                        OnSeal = OrchardTheme.Hex("#FFFFFF"),
                        PriorityImportant = OrchardTheme.Hex("#9A581C"),
                        IslandBg = OrchardTheme.Hex("#E5ECF4"),
                        IslandCardBg = OrchardTheme.Hex("#FAFBFD"),
                        IslandWellBg = OrchardTheme.Hex("#EDF2F8"),
                        IslandRim = OrchardTheme.Hex("#CBD6E4"),
                        IslandTrack = OrchardTheme.Hex("#D3DCE8"),
                        IslandGlowStart = OrchardTheme.Hex("#356399"),
                        IslandGlowEnd = OrchardTheme.Hex("#39968C"),
                        IslandInk = OrchardTheme.Hex("#17212E"),
                        IslandMuted = OrchardTheme.Hex("#526378"),
                        FruitLine = OrchardTheme.Hex("#1E293B"),
                        FruitGloss = OrchardTheme.Hex("#FFF8F0"),
                        FruitSeam = OrchardTheme.Hex("#FFFDF2"),
                        FruitCrust = OrchardTheme.Hex("#EED5A5"),
                        FruitLeaf = OrchardTheme.Hex("#6E9436"),
                        StickCore = OrchardTheme.Hex("#8FA1B5"),
                        StickLight = OrchardTheme.Hex("#BCC9D6"),
                        StickDeep = OrchardTheme.Hex("#67798E")
                    };

                case WorkspaceCoordinator.ThemeStyle.BambooGrove:
                    return new OrchardPalette
                    {
                        IsDark = false,
                        IsHighGlass = false,
                        Bg = OrchardTheme.Hex("#F2F6F3"),
                        Card = OrchardTheme.Hex("#FAFCFA"),
                        CardRaised = OrchardTheme.Hex("#FFFFFF"),
                        TrayBg = OrchardTheme.Hex("#E5EDE7"),
                        Ink = OrchardTheme.Hex("#18221C"),
                        InkSoft = OrchardTheme.Hex("#3D4F44"),
                        InkFaint = OrchardTheme.Hex("#53675A"),
                        Line = OrchardTheme.Hex("#DCE6DF"),
                        LineStrong = OrchardTheme.Hex("#C5D4CA"),
                        Brand = OrchardTheme.Hex("#2F6F55"),
                        BrandDeep = OrchardTheme.Hex("#20523D"),
                        BrandSoft = OrchardTheme.Hex("#E2EFE8"),
                        OnBrand = OrchardTheme.Hex("#FFFFFF"),
                        StatusJade = OrchardTheme.Hex("#2F6F55"),
                        OnStatusJade = OrchardTheme.Hex("#FFFFFF"),
                        CompletedFill = OrchardTheme.Hex("#DFEFE6"),
                        CompletedStroke = OrchardTheme.Hex("#9BC4AE"),
                        SealVermilion = OrchardTheme.Hex("#C4382B"),
                        OnSeal = OrchardTheme.Hex("#FFFFFF"),
                        PriorityImportant = OrchardTheme.Hex("#9A581C"),
                        IslandBg = OrchardTheme.Hex("#E4EDE7"),
                        IslandCardBg = OrchardTheme.Hex("#F9FCFA"),
                        IslandWellBg = OrchardTheme.Hex("#ECF3EE"),
                        IslandRim = OrchardTheme.Hex("#C6D5CB"),
                        IslandTrack = OrchardTheme.Hex("#D0DDD4"),
                        IslandGlowStart = OrchardTheme.Hex("#2F6F55"),
                        IslandGlowEnd = OrchardTheme.Hex("#4B9978"),
                        IslandInk = OrchardTheme.Hex("#18221C"),
                        IslandMuted = OrchardTheme.Hex("#516458"),
                        FruitLine = OrchardTheme.Hex("#1E2A22"),
                        FruitGloss = OrchardTheme.Hex("#FFF8F0"),
                        FruitSeam = OrchardTheme.Hex("#FFFDF2"),
                        FruitCrust = OrchardTheme.Hex("#EED5A5"),
                        FruitLeaf = OrchardTheme.Hex("#6E9436"),
                        StickCore = OrchardTheme.Hex("#8DA393"),
                        StickLight = OrchardTheme.Hex("#BACBBE"),
                        StickDeep = OrchardTheme.Hex("#637A6A")
                    };

                case WorkspaceCoordinator.ThemeStyle.FestiveGilded:
                    return new OrchardPalette
                    {
                        IsDark = false,
                        IsHighGlass = false,
                        Bg = OrchardTheme.Hex("#F6F3ED"),
                        Card = OrchardTheme.Hex("#FCFBF8"),
                        CardRaised = OrchardTheme.Hex("#FFFFFF"),
                        TrayBg = OrchardTheme.Hex("#ECE6DC"),
                        Ink = OrchardTheme.Hex("#221D17"),
                        InkSoft = OrchardTheme.Hex("#4E453B"),
                        InkFaint = OrchardTheme.Hex("#675C4F"),
                        Line = OrchardTheme.Hex("#E5DFD3"),
                        LineStrong = OrchardTheme.Hex("#D2C9B9"),
                        Brand = OrchardTheme.Hex("#9E5A24"),
                        BrandDeep = OrchardTheme.Hex("#7A4317"),
                        BrandSoft = OrchardTheme.Hex("#F5E9D9"),
                        OnBrand = OrchardTheme.Hex("#FFFFFF"),
                        StatusJade = OrchardTheme.Hex("#2E785D"),
                        OnStatusJade = OrchardTheme.Hex("#FFFFFF"),
                        CompletedFill = OrchardTheme.Hex("#E2EFE8"),
                        CompletedStroke = OrchardTheme.Hex("#9EC5B4"),
                        SealVermilion = OrchardTheme.Hex("#C4382B"),
                        OnSeal = OrchardTheme.Hex("#FFFFFF"),
                        PriorityImportant = OrchardTheme.Hex("#8F5119"),
                        IslandBg = OrchardTheme.Hex("#EBE5DB"),
                        IslandCardBg = OrchardTheme.Hex("#FCFBF8"),
                        IslandWellBg = OrchardTheme.Hex("#F2EDE5"),
                        IslandRim = OrchardTheme.Hex("#D3CABA"),
                        IslandTrack = OrchardTheme.Hex("#DDD6CA"),
                        IslandGlowStart = OrchardTheme.Hex("#9E5A24"),
                        IslandGlowEnd = OrchardTheme.Hex("#C77D3B"),
                        IslandInk = OrchardTheme.Hex("#221D17"),
                        IslandMuted = OrchardTheme.Hex("#63584C"),
                        FruitLine = OrchardTheme.Hex("#29231D"),
                        FruitGloss = OrchardTheme.Hex("#FFF8F0"),
                        FruitSeam = OrchardTheme.Hex("#FFFDF2"),
                        FruitCrust = OrchardTheme.Hex("#EED5A5"),
                        FruitLeaf = OrchardTheme.Hex("#6E9436"),
                        StickCore = OrchardTheme.Hex("#B59465"),
                        StickLight = OrchardTheme.Hex("#D4B88E"),
                        StickDeep = OrchardTheme.Hex("#8C6E43")
                    };

                case WorkspaceCoordinator.ThemeStyle.EmberNight:
                    return new OrchardPalette
                    {
                        IsDark = true,
                        IsHighGlass = false,
                        Bg = OrchardTheme.Hex("#161615"),
                        Card = OrchardTheme.Hex("#1F1E1C"),
                        CardRaised = OrchardTheme.Hex("#282724"),
                        TrayBg = OrchardTheme.Hex("#111110"),
                        Ink = OrchardTheme.Hex("#EFECE6"),
                        InkSoft = OrchardTheme.Hex("#BDB7AD"),
                        InkFaint = OrchardTheme.Hex("#9A948A"),
                        Line = OrchardTheme.Hex("#2A2926"),
                        LineStrong = OrchardTheme.Hex("#3C3A36"),
                        Brand = OrchardTheme.Hex("#E2755E"),
                        BrandDeep = OrchardTheme.Hex("#F0927E"),
                        BrandSoft = OrchardTheme.Hex("#34211D"),
                        OnBrand = OrchardTheme.Hex("#1A0E0B"),
                        StatusJade = OrchardTheme.Hex("#58B895"),
                        OnStatusJade = OrchardTheme.Hex("#071A13"),
                        CompletedFill = OrchardTheme.Hex("#1F332B"),
                        CompletedStroke = OrchardTheme.Hex("#366352"),
                        SealVermilion = OrchardTheme.Hex("#F0796B"),
                        OnSeal = OrchardTheme.Hex("#1C0907"),
                        PriorityImportant = OrchardTheme.Hex("#EE9B7A"),
                        IslandBg = OrchardTheme.Hex("#10100F"),
                        IslandCardBg = OrchardTheme.Hex("#1F1E1C"),
                        IslandWellBg = OrchardTheme.Hex("#121211"),
                        IslandRim = OrchardTheme.Hex("#32302C"),
                        IslandTrack = OrchardTheme.Hex("#2B2926"),
                        IslandGlowStart = OrchardTheme.Hex("#388E6F"),
                        IslandGlowEnd = OrchardTheme.Hex("#58B895"),
                        IslandInk = OrchardTheme.Hex("#F2EFE9"),
                        IslandMuted = OrchardTheme.Hex("#A39D93"),
                        FruitLine = OrchardTheme.Hex("#0E0D0C"),
                        FruitGloss = OrchardTheme.Hex("#FFF8F0"),
                        FruitSeam = OrchardTheme.Hex("#FFFDF2"),
                        FruitCrust = OrchardTheme.Hex("#EED5A5"),
                        FruitLeaf = OrchardTheme.Hex("#88B346"),
                        StickCore = OrchardTheme.Hex("#8F7650"),
                        StickLight = OrchardTheme.Hex("#AE936A"),
                        StickDeep = OrchardTheme.Hex("#6B5638")
                    };

                case WorkspaceCoordinator.ThemeStyle.IndigoStarlight:
                    return new OrchardPalette
                    {
                        IsDark = true,
                        IsHighGlass = false,
                        Bg = OrchardTheme.Hex("#121721"),
                        Card = OrchardTheme.Hex("#1A212E"),
                        CardRaised = OrchardTheme.Hex("#232C3D"),
                        TrayBg = OrchardTheme.Hex("#0D121A"),
                        Ink = OrchardTheme.Hex("#EBF0F7"),
                        InkSoft = OrchardTheme.Hex("#B2BFD1"),
                        InkFaint = OrchardTheme.Hex("#91A1B7"),
                        Line = OrchardTheme.Hex("#253042"),
                        LineStrong = OrchardTheme.Hex("#36445C"),
                        Brand = OrchardTheme.Hex("#6EA4E8"),
                        BrandDeep = OrchardTheme.Hex("#93BEF2"),
                        BrandSoft = OrchardTheme.Hex("#1C2D45"),
                        OnBrand = OrchardTheme.Hex("#091423"),
                        StatusJade = OrchardTheme.Hex("#58BFA0"),
                        OnStatusJade = OrchardTheme.Hex("#061915"),
                        CompletedFill = OrchardTheme.Hex("#193232"),
                        CompletedStroke = OrchardTheme.Hex("#2E615B"),
                        SealVermilion = OrchardTheme.Hex("#F0796B"),
                        OnSeal = OrchardTheme.Hex("#1C0907"),
                        PriorityImportant = OrchardTheme.Hex("#EE9B7A"),
                        IslandBg = OrchardTheme.Hex("#0C1018"),
                        IslandCardBg = OrchardTheme.Hex("#1A212E"),
                        IslandWellBg = OrchardTheme.Hex("#0E131C"),
                        IslandRim = OrchardTheme.Hex("#2E3B50"),
                        IslandTrack = OrchardTheme.Hex("#263144"),
                        IslandGlowStart = OrchardTheme.Hex("#3D7CC9"),
                        IslandGlowEnd = OrchardTheme.Hex("#58BFA0"),
                        IslandInk = OrchardTheme.Hex("#EDF2F8"),
                        IslandMuted = OrchardTheme.Hex("#96A6BC"),
                        FruitLine = OrchardTheme.Hex("#0A0E14"),
                        FruitGloss = OrchardTheme.Hex("#FFF8F0"),
                        FruitSeam = OrchardTheme.Hex("#FFFDF2"),
                        FruitCrust = OrchardTheme.Hex("#EED5A5"),
                        FruitLeaf = OrchardTheme.Hex("#88B346"),
                        StickCore = OrchardTheme.Hex("#5B6D82"),
                        StickLight = OrchardTheme.Hex("#798CA3"),
                        StickDeep = OrchardTheme.Hex("#415063")
                    };

                default:
                    // 温润瓷白（SolarPaper · 默认）
                    return new OrchardPalette
                    {
                        IsDark = false,
                        IsHighGlass = false,
                        Bg = OrchardTheme.Hex("#FAF8F5"),
                        Card = OrchardTheme.Hex("#FDFCFA"),
                        CardRaised = OrchardTheme.Hex("#FFFFFF"),
                        TrayBg = OrchardTheme.Hex("#EFEAE1"),
                        Ink = OrchardTheme.Hex("#1F1D1A"),
                        InkSoft = OrchardTheme.Hex("#4A453E"),
                        InkFaint = OrchardTheme.Hex("#686158"),
                        Line = OrchardTheme.Hex("#E7E2D8"),
                        LineStrong = OrchardTheme.Hex("#D5CEC2"),
                        Brand = OrchardTheme.Hex("#BE4436"),
                        BrandDeep = OrchardTheme.Hex("#962F23"),
                        BrandSoft = OrchardTheme.Hex("#F9EAE7"),
                        OnBrand = OrchardTheme.Hex("#FFFFFF"),
                        StatusJade = OrchardTheme.Hex("#2A7D60"),
                        OnStatusJade = OrchardTheme.Hex("#FFFFFF"),
                        CompletedFill = OrchardTheme.Hex("#DFEFE8"),
                        CompletedStroke = OrchardTheme.Hex("#9CCBB9"),
                        SealVermilion = OrchardTheme.Hex("#C4382B"),
                        OnSeal = OrchardTheme.Hex("#FFFFFF"),
                        PriorityImportant = OrchardTheme.Hex("#9A581C"),
                        IslandBg = OrchardTheme.Hex("#EFECE6"),
                        IslandCardBg = OrchardTheme.Hex("#FCFBF8"),
                        IslandWellBg = OrchardTheme.Hex("#F3EFE9"),
                        IslandRim = OrchardTheme.Hex("#D8D2C7"),
                        IslandTrack = OrchardTheme.Hex("#DFDBD3"),
                        IslandGlowStart = OrchardTheme.Hex("#2A7D60"),
                        IslandGlowEnd = OrchardTheme.Hex("#47A483"),
                        IslandInk = OrchardTheme.Hex("#1F1D1A"),
                        IslandMuted = OrchardTheme.Hex("#5F5950"),
                        FruitLine = OrchardTheme.Hex("#27221E"),
                        FruitGloss = OrchardTheme.Hex("#FFF8F0"),
                        FruitSeam = OrchardTheme.Hex("#FFFDF2"),
                        FruitCrust = OrchardTheme.Hex("#EED5A5"),
                        FruitLeaf = OrchardTheme.Hex("#6E9436"),
                        StickCore = OrchardTheme.Hex("#B89664"),
                        StickLight = OrchardTheme.Hex("#D6BA8E"),
                        StickDeep = OrchardTheme.Hex("#917246")
                    };
            }
        }

        public Color FruitFill(FruitKind kind)
        {
            if (IsDark)
            {
                return kind switch
                {
                    FruitKind.Tanghulu => OrchardTheme.Hex("#EB6A5B"),
                    FruitKind.Tennis => OrchardTheme.Hex("#AED14D"),
                    FruitKind.Bread => OrchardTheme.Hex("#DA9E5B"),
                    FruitKind.Lemon => OrchardTheme.Hex("#F0C451"),
                    _ => OrchardTheme.Hex("#EB6A5B")
                };
            }
            return kind switch
            {
                FruitKind.Tanghulu => OrchardTheme.Hex("#D4483B"),
                FruitKind.Tennis => OrchardTheme.Hex("#8FB82E"),
                FruitKind.Bread => OrchardTheme.Hex("#C48845"),
                FruitKind.Lemon => OrchardTheme.Hex("#E5B23A"),
                _ => OrchardTheme.Hex("#D4483B")
            };
        }

        public Color FruitDeep(FruitKind kind)
        {
            if (IsDark)
            {
                return kind switch
                {
                    FruitKind.Tanghulu => OrchardTheme.Hex("#C4483B"),
                    FruitKind.Tennis => OrchardTheme.Hex("#82A32B"),
                    FruitKind.Bread => OrchardTheme.Hex("#AE773A"),
                    FruitKind.Lemon => OrchardTheme.Hex("#C79828"),
                    _ => OrchardTheme.Hex("#C4483B")
                };
            }
            return kind switch
            {
                FruitKind.Tanghulu => OrchardTheme.Hex("#A93329"),
                FruitKind.Tennis => OrchardTheme.Hex("#6A8D1B"),
                FruitKind.Bread => OrchardTheme.Hex("#96632B"),
                FruitKind.Lemon => OrchardTheme.Hex("#B88618"),
                _ => OrchardTheme.Hex("#A93329")
            };
        }

        public Color FruitCat(FruitKind kind)
        {
            if (IsDark)
            {
                return kind switch
                {
                    FruitKind.Tanghulu => OrchardTheme.Hex("#F59B90"),
                    FruitKind.Tennis => OrchardTheme.Hex("#C7E37B"),
                    FruitKind.Bread => OrchardTheme.Hex("#EBC08D"),
                    FruitKind.Lemon => OrchardTheme.Hex("#F7D983"),
                    _ => OrchardTheme.Hex("#F59B90")
                };
            }
            return kind switch
            {
                FruitKind.Tanghulu => OrchardTheme.Hex("#B4372C"),
                FruitKind.Tennis => OrchardTheme.Hex("#526E14"),
                FruitKind.Bread => OrchardTheme.Hex("#8A5A24"),
                FruitKind.Lemon => OrchardTheme.Hex("#8C620A"),
                _ => OrchardTheme.Hex("#B4372C")
            };
        }

        public Color FruitTone(FruitKind kind)
        {
            if (IsDark)
            {
                return kind switch
                {
                    FruitKind.Tanghulu => OrchardTheme.Hex("#291A19"),
                    FruitKind.Tennis => OrchardTheme.Hex("#1F2616"),
                    FruitKind.Bread => OrchardTheme.Hex("#272018"),
                    FruitKind.Lemon => OrchardTheme.Hex("#282315"),
                    _ => OrchardTheme.Hex("#291A19")
                };
            }
            return kind switch
            {
                FruitKind.Tanghulu => OrchardTheme.Hex("#FDF2F0"),
                FruitKind.Tennis => OrchardTheme.Hex("#F5F9E9"),
                FruitKind.Bread => OrchardTheme.Hex("#FBF5EC"),
                FruitKind.Lemon => OrchardTheme.Hex("#FEF9EA"),
                _ => OrchardTheme.Hex("#FDF2F0")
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
                string thumbHex = palette.IsDark ? "#5594A3B8" : "#558A847A";
                string xaml =
                    "<Style xmlns=\"http://schemas.microsoft.com/winfx/2006/xaml/presentation\" " +
                    "xmlns:x=\"http://schemas.microsoft.com/winfx/2006/xaml\" TargetType=\"ScrollBar\">" +
                    "<Setter Property=\"Width\" Value=\"4\"/>" +
                    "<Setter Property=\"MinWidth\" Value=\"4\"/>" +
                    "<Setter Property=\"Background\" Value=\"Transparent\"/>" +
                    "<Setter Property=\"Template\">" +
                    "<Setter.Value>" +
                    "<ControlTemplate TargetType=\"ScrollBar\">" +
                    "<Grid Background=\"Transparent\" Width=\"4\">" +
                    "<Track x:Name=\"PART_Track\" IsDirectionReversed=\"True\">" +
                    "<Track.Thumb>" +
                    "<Thumb>" +
                    "<Thumb.Template>" +
                    "<ControlTemplate TargetType=\"Thumb\">" +
                    $"<Border CornerRadius=\"2\" Background=\"{thumbHex}\" Margin=\"0.5,2,0.5,2\"/>" +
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

            var pressScale = new ScaleTransform(1.0, 1.0);
            var btn = new Button
            {
                Content = content,
                Template = _bareButtonTemplate,
                Background = Brushes.Transparent,
                BorderThickness = new Thickness(0),
                Padding = new Thickness(0),
                Cursor = Cursors.Hand,
                FocusVisualStyle = null,
                Focusable = true,
                RenderTransformOrigin = new Point(0.5, 0.5),
                RenderTransform = pressScale
            };
            btn.PreviewMouseLeftButtonDown += (_, _) =>
            {
                if (!ReduceMotion && btn.IsEnabled)
                {
                    pressScale.ScaleX = 0.968;
                    pressScale.ScaleY = 0.968;
                }
            };
            btn.PreviewMouseLeftButtonUp += (_, _) =>
            {
                pressScale.ScaleX = 1.0;
                pressScale.ScaleY = 1.0;
            };
            btn.MouseLeave += (_, _) =>
            {
                pressScale.ScaleX = 1.0;
                pressScale.ScaleY = 1.0;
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
        /// 无直角穿刺的圆角输入框容器（外层圆角 Border 承载描边与聚焦高亮，内层 TextBox 零边框透明贴合）。
        /// </summary>
        public static (Border Host, TextBox Input) CreateRoundedTextBoxHost(
            string initialText,
            OrchardPalette palette,
            string? placeholder = null,
            double cornerRadius = 6.0,
            bool multiline = false,
            double? fixedHeight = null)
        {
            var innerGrid = new Grid();
            TextBlock? hintTb = null;
            if (!string.IsNullOrEmpty(placeholder))
            {
                hintTb = new TextBlock
                {
                    Text = placeholder,
                    FontFamily = PrimaryFont,
                    FontSize = 11,
                    Foreground = Brush(palette.InkFaint),
                    IsHitTestVisible = false,
                    VerticalAlignment = multiline ? VerticalAlignment.Top : VerticalAlignment.Center,
                    Margin = new Thickness(1, multiline ? 1 : 0, 0, 0),
                    TextTrimming = TextTrimming.CharacterEllipsis,
                    Visibility = string.IsNullOrEmpty(initialText) ? Visibility.Visible : Visibility.Collapsed
                };
                innerGrid.Children.Add(hintTb);
            }

            var tb = new TextBox
            {
                Text = initialText,
                FontFamily = PrimaryFont,
                FontSize = 11.5,
                Foreground = Brush(palette.Ink),
                CaretBrush = Brush(palette.Brand),
                Background = Brushes.Transparent,
                BorderThickness = new Thickness(0),
                Padding = new Thickness(0),
                AcceptsReturn = multiline,
                TextWrapping = multiline ? TextWrapping.Wrap : TextWrapping.NoWrap,
                VerticalContentAlignment = multiline ? VerticalAlignment.Top : VerticalAlignment.Center,
                VerticalScrollBarVisibility = multiline ? ScrollBarVisibility.Auto : ScrollBarVisibility.Disabled
            };
            if (hintTb != null)
            {
                tb.TextChanged += (_, _) =>
                {
                    hintTb.Visibility = string.IsNullOrEmpty(tb.Text) ? Visibility.Visible : Visibility.Collapsed;
                };
            }
            innerGrid.Children.Add(tb);

            var host = new Border
            {
                CornerRadius = new CornerRadius(cornerRadius),
                Background = Brush(palette.CardRaised),
                BorderBrush = Brush(palette.LineStrong),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(7, multiline ? 5 : 4.5, 7, multiline ? 5 : 4.5),
                Child = innerGrid
            };
            if (fixedHeight.HasValue)
                host.Height = fixedHeight.Value;

            tb.GotFocus += (_, _) => host.BorderBrush = Brush(palette.Brand, 0.72);
            tb.LostFocus += (_, _) => host.BorderBrush = Brush(palette.LineStrong);
            return (host, tb);
        }

        /// <summary>
        /// 双圈高光光学边圈磨砂卡片容器（支持 72%–98% 全行程不透明度调节与顶部柔光氛围）。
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
            double clamped = Math.Clamp(paperOpacity, 0.72, 0.98);
            double effectiveAlpha = style == WorkspaceCoordinator.ThemeStyle.MorningGlass
                ? Math.Clamp(clamped * 0.94, 0.68, 0.96)
                : Math.Clamp(clamped, palette.IsDark ? 0.76 : 0.72, 0.98);

            var bgBrush = Brush(palette.Bg, effectiveAlpha);
            var rimBrush = palette.IsDark
                ? Brush(Colors.White, 0.11)
                : Brush(Colors.Black, 0.085);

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
                    Opacity = palette.IsDark ? 0.44 : 0.14,
                    BlurRadius = 16,
                    ShadowDepth = 5,
                    Direction = 270
                };
            }

            var stackGrid = new Grid();
            if (visualIntensity == WorkspaceCoordinator.AmbientVisualIntensity.Full)
            {
                var ambientStops = new GradientStopCollection
                {
                    new GradientStop(WithAlpha(palette.Brand, palette.IsDark ? 0.075 : 0.045), 0.0),
                    new GradientStop(WithAlpha(palette.Brand, 0.0), 0.36)
                };
                stackGrid.Children.Add(new Border
                {
                    CornerRadius = new CornerRadius(Math.Max(1, cornerRadius - 1)),
                    Background = new LinearGradientBrush(ambientStops, new Point(0.5, 0.0), new Point(0.5, 1.0)),
                    IsHitTestVisible = false
                });
            }

            var innerOpticalRim = new Border
            {
                CornerRadius = new CornerRadius(Math.Max(1, cornerRadius - 1)),
                BorderThickness = new Thickness(1),
                BorderBrush = Brush(Colors.White, palette.IsDark ? 0.055 : 0.62),
                IsHitTestVisible = false
            };

            stackGrid.Children.Add(innerOpticalRim);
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
