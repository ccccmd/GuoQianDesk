import AppKit
import Combine
import GuoQianDeskCore
import SwiftUI

/// 原生 `@State` 薄封装视图状态包装器：
/// 直接基于 SwiftUI 内置 `State<Value>`（非宏，CommandLineTools `swift build` 100% 原生支持），
/// 完整保留 `Binding` 的 `Transaction` 动画上下文传播与 AttributeGraph 细粒度节点插值。
@MainActor
@propertyWrapper
public struct ViewState<Value>: DynamicProperty {
    private var storage: SwiftUI.State<Value>

    public init(wrappedValue: Value) {
        self.storage = SwiftUI.State(initialValue: wrappedValue)
    }

    public init(initialValue: Value) {
        self.storage = SwiftUI.State(initialValue: initialValue)
    }

    public var wrappedValue: Value {
        get { storage.wrappedValue }
        nonmutating set { storage.wrappedValue = newValue }
    }

    public var projectedValue: Binding<Value> {
        storage.projectedValue
    }
}

/// 统一动效曲线令牌（遵循 `accessibilityReduceMotion`，克制跟手，零果冻回弹）：
public enum OrchardMotion {
    /// 悬停态微反馈（130ms）
    public static let microHover: Animation = .easeOut(duration: 0.13)
    /// 胶囊切换、浮卡展开、内联抽屉伸缩（190ms 指数减速）
    public static let snappy: Animation = .timingCurve(0.16, 1.0, 0.30, 1.0, duration: 0.19)
    /// 列表新建滑入、完成归位、子任务展开（260ms 临界阻尼弹簧）
    public static let listSpring: Animation = .spring(response: 0.26, dampingFraction: 0.86)
    /// 勾选完成第一拍原地弹亮（210ms 轻灵弹簧）
    public static let checkBounce: Animation = .spring(response: 0.21, dampingFraction: 0.72)
    /// 窗口阶段切换（220ms 柔和减速）
    public static let stageMorph: Animation = .timingCurve(0.22, 1.0, 0.36, 1.0, duration: 0.22)
}

/// OKLCH 和谐现代桌面设计令牌唯一真源（6 套主题 × 四果植物矿物色盘）：
/// - 废除浅色画布上突兀的死黑斑块与刺眼荧光绿，深墨归字、柔彩归底、四果和谐共生；
/// - 全主题正文对比度 `>= 13.5:1`，次级与占位文字对比度 `>= 4.9:1`，语义状态色对比度 `>= 4.8:1`。
public struct OrchardPalette: Equatable, Sendable {
    public let style: WorkspaceCoordinator.ThemeStyle
    public let isDark: Bool
    public let isHighGlass: Bool
    public let isFestiveGilded: Bool

    // 温润磨砂表面与墨阶
    public let bg: Color
    public let card: Color
    public let cardRaised: Color
    public let trayBg: Color
    public let recessedTop: Color
    public let recessedBottom: Color
    public let ink: Color
    public let inkSoft: Color
    public let inkFaint: Color
    public let line: Color
    public let lineStrong: Color

    // 主强调色、状态色与已完成静谧色
    public let brand: Color
    public let brandHex: String
    public let brandDeep: Color
    public let brandSoft: Color
    public let onBrand: Color
    public let sealVermilion: Color
    public let onSeal: Color
    public let goldAccent: Color
    public let goldSoft: Color
    public let goldInk: Color
    public let statusJade: Color
    public let completedFill: Color
    public let completedStroke: Color

    // 顶栏流光状态胶囊（Dynamic Island Pill & Popover）同源协调色
    public let islandBg: Color
    public let islandCardBg: Color
    public let islandWellBg: Color
    public let islandRim: Color
    public let islandTrack: Color
    public let islandGlowStart: Color
    public let islandGlowEnd: Color
    public let islandInk: Color
    public let islandMuted: Color

    // 边缘细高光
    public let rimSheen: Color
    public let rimStroke: Color

    // 四果微标绘制色
    public let fruitLine: Color
    public let fruitGloss: Color
    public let fruitSeam: Color
    public let fruitCrust: Color
    public let fruitLeaf: Color
    public let stickCore: Color
    public let stickLight: Color
    public let stickDeep: Color

    public static func resolve(_ style: WorkspaceCoordinator.ThemeStyle) -> OrchardPalette {
        switch style {
        case .solarPaper:
            // 1. 温润瓷白（默认：暖瓷白底 + 浮白瓷签层次 + 温润珊瑚朱砂点睛 + 青玉状态色）
            return OrchardPalette(
                style: style,
                isDark: false,
                isHighGlass: false,
                isFestiveGilded: false,
                bg: Color(hex: "#FAF8F4"),
                card: Color(hex: "#FDFCFA"),
                cardRaised: Color(hex: "#FFFFFF"),
                trayBg: Color(hex: "#EFEAE1"),
                recessedTop: Color(hex: "#ECE7DD"),
                recessedBottom: Color(hex: "#E5DFD4"),
                ink: Color(hex: "#1F1D1A"),
                inkSoft: Color(hex: "#4A453E"),
                inkFaint: Color(hex: "#686158"),
                line: Color(hex: "#E7E2D8"),
                lineStrong: Color(hex: "#D5CEC2"),
                brand: Color(hex: "#BE4436"),
                brandHex: "#BE4436",
                brandDeep: Color(hex: "#962F23"),
                brandSoft: Color(hex: "#F9EAE7"),
                onBrand: Color(hex: "#FFFFFF"),
                sealVermilion: Color(hex: "#C4382B"),
                onSeal: Color(hex: "#FFFFFF"),
                goldAccent: Color(hex: "#C88422"),
                goldSoft: Color(hex: "#FBF0D9"),
                goldInk: Color(hex: "#85530E"),
                statusJade: Color(hex: "#2A7D60"),
                completedFill: Color(hex: "#DFEFE8"),
                completedStroke: Color(hex: "#9CCBB9"),
                islandBg: Color(hex: "#EFECE6"),
                islandCardBg: Color(hex: "#FCFBF8"),
                islandWellBg: Color(hex: "#F3EFE9"),
                islandRim: Color(hex: "#D8D2C7"),
                islandTrack: Color(hex: "#DFDBD3"),
                islandGlowStart: Color(hex: "#2A7D60"),
                islandGlowEnd: Color(hex: "#47A483"),
                islandInk: Color(hex: "#1F1D1A"),
                islandMuted: Color(hex: "#5F5950"),
                rimSheen: Color.white,
                rimStroke: Color.white,
                fruitLine: Color(hex: "#27221E"),
                fruitGloss: Color(hex: "#FFF8F0"),
                fruitSeam: Color(hex: "#FFFDF2"),
                fruitCrust: Color(hex: "#EED5A5"),
                fruitLeaf: Color(hex: "#6E9436"),
                stickCore: Color(hex: "#B89664"),
                stickLight: Color(hex: "#D6BA8E"),
                stickDeep: Color(hex: "#917246")
            )

        case .morningGlass:
            // 2. 雾透冰青（清透石板冰青 + 霁蓝点睛）
            return OrchardPalette(
                style: style,
                isDark: false,
                isHighGlass: true,
                isFestiveGilded: false,
                bg: Color(hex: "#F2F5F9"),
                card: Color(hex: "#F9FBFD"),
                cardRaised: Color(hex: "#FFFFFF"),
                trayBg: Color(hex: "#E6ECF3"),
                recessedTop: Color(hex: "#E8EEF5"),
                recessedBottom: Color(hex: "#DCE5F0"),
                ink: Color(hex: "#17212E"),
                inkSoft: Color(hex: "#3E4E63"),
                inkFaint: Color(hex: "#54657A"),
                line: Color(hex: "#DEE5EE"),
                lineStrong: Color(hex: "#C8D3E1"),
                brand: Color(hex: "#356399"),
                brandHex: "#356399",
                brandDeep: Color(hex: "#254A75"),
                brandSoft: Color(hex: "#E5EEF9"),
                onBrand: Color(hex: "#FFFFFF"),
                sealVermilion: Color(hex: "#C4382B"),
                onSeal: Color(hex: "#FFFFFF"),
                goldAccent: Color(hex: "#C88422"),
                goldSoft: Color(hex: "#FBF0D9"),
                goldInk: Color(hex: "#85530E"),
                statusJade: Color(hex: "#247A70"),
                completedFill: Color(hex: "#DDF0ED"),
                completedStroke: Color(hex: "#96C8C1"),
                islandBg: Color(hex: "#E5ECF4"),
                islandCardBg: Color(hex: "#FAFBFD"),
                islandWellBg: Color(hex: "#EDF2F8"),
                islandRim: Color(hex: "#CBD6E4"),
                islandTrack: Color(hex: "#D3DCE8"),
                islandGlowStart: Color(hex: "#356399"),
                islandGlowEnd: Color(hex: "#39968C"),
                islandInk: Color(hex: "#17212E"),
                islandMuted: Color(hex: "#526378"),
                rimSheen: Color.white,
                rimStroke: Color.white,
                fruitLine: Color(hex: "#1E293B"),
                fruitGloss: Color(hex: "#FFF8F0"),
                fruitSeam: Color(hex: "#FFFDF2"),
                fruitCrust: Color(hex: "#EED5A5"),
                fruitLeaf: Color(hex: "#6E9436"),
                stickCore: Color(hex: "#8FA1B5"),
                stickLight: Color(hex: "#BCC9D6"),
                stickDeep: Color(hex: "#67798E")
            )

        case .bambooGrove:
            // 3. 茗烟苔青（宋瓷茶绿 + 护眼苔青）
            return OrchardPalette(
                style: style,
                isDark: false,
                isHighGlass: false,
                isFestiveGilded: false,
                bg: Color(hex: "#F2F6F3"),
                card: Color(hex: "#FAFCFA"),
                cardRaised: Color(hex: "#FFFFFF"),
                trayBg: Color(hex: "#E5EDE7"),
                recessedTop: Color(hex: "#E7EFE9"),
                recessedBottom: Color(hex: "#DAE5DD"),
                ink: Color(hex: "#18221C"),
                inkSoft: Color(hex: "#3D4F44"),
                inkFaint: Color(hex: "#53675A"),
                line: Color(hex: "#DCE6DF"),
                lineStrong: Color(hex: "#C5D4CA"),
                brand: Color(hex: "#2F6F55"),
                brandHex: "#2F6F55",
                brandDeep: Color(hex: "#20523D"),
                brandSoft: Color(hex: "#E2EFE8"),
                onBrand: Color(hex: "#FFFFFF"),
                sealVermilion: Color(hex: "#C4382B"),
                onSeal: Color(hex: "#FFFFFF"),
                goldAccent: Color(hex: "#C88422"),
                goldSoft: Color(hex: "#FBF0D9"),
                goldInk: Color(hex: "#85530E"),
                statusJade: Color(hex: "#2F6F55"),
                completedFill: Color(hex: "#DFEFE6"),
                completedStroke: Color(hex: "#9BC4AE"),
                islandBg: Color(hex: "#E4EDE7"),
                islandCardBg: Color(hex: "#F9FCFA"),
                islandWellBg: Color(hex: "#ECF3EE"),
                islandRim: Color(hex: "#C6D5CB"),
                islandTrack: Color(hex: "#D0DDD4"),
                islandGlowStart: Color(hex: "#2F6F55"),
                islandGlowEnd: Color(hex: "#4B9978"),
                islandInk: Color(hex: "#18221C"),
                islandMuted: Color(hex: "#516458"),
                rimSheen: Color.white,
                rimStroke: Color.white,
                fruitLine: Color(hex: "#1E2A22"),
                fruitGloss: Color(hex: "#FFF8F0"),
                fruitSeam: Color(hex: "#FFFDF2"),
                fruitCrust: Color(hex: "#EED5A5"),
                fruitLeaf: Color(hex: "#6E9436"),
                stickCore: Color(hex: "#8DA393"),
                stickLight: Color(hex: "#BACBBE"),
                stickDeep: Color(hex: "#637A6A")
            )

        case .festiveGilded:
            // 4. 暖砂琥珀（亚麻暖石白 + 琥珀焦糖棕）
            return OrchardPalette(
                style: style,
                isDark: false,
                isHighGlass: false,
                isFestiveGilded: false,
                bg: Color(hex: "#F6F3ED"),
                card: Color(hex: "#FCFBF8"),
                cardRaised: Color(hex: "#FFFFFF"),
                trayBg: Color(hex: "#ECE6DC"),
                recessedTop: Color(hex: "#EDE8DF"),
                recessedBottom: Color(hex: "#E2DBD0"),
                ink: Color(hex: "#221D17"),
                inkSoft: Color(hex: "#4E453B"),
                inkFaint: Color(hex: "#675C4F"),
                line: Color(hex: "#E5DFD3"),
                lineStrong: Color(hex: "#D2C9B9"),
                brand: Color(hex: "#9E5A24"),
                brandHex: "#9E5A24",
                brandDeep: Color(hex: "#7A4317"),
                brandSoft: Color(hex: "#F5E9D9"),
                onBrand: Color(hex: "#FFFFFF"),
                sealVermilion: Color(hex: "#C4382B"),
                onSeal: Color(hex: "#FFFFFF"),
                goldAccent: Color(hex: "#B8731A"),
                goldSoft: Color(hex: "#F9ECD2"),
                goldInk: Color(hex: "#7C4B0B"),
                statusJade: Color(hex: "#2E785D"),
                completedFill: Color(hex: "#E2EFE8"),
                completedStroke: Color(hex: "#9EC5B4"),
                islandBg: Color(hex: "#EBE5DB"),
                islandCardBg: Color(hex: "#FCFBF8"),
                islandWellBg: Color(hex: "#F2EDE5"),
                islandRim: Color(hex: "#D3CABA"),
                islandTrack: Color(hex: "#DDD6CA"),
                islandGlowStart: Color(hex: "#9E5A24"),
                islandGlowEnd: Color(hex: "#C77D3B"),
                islandInk: Color(hex: "#221D17"),
                islandMuted: Color(hex: "#63584C"),
                rimSheen: Color.white,
                rimStroke: Color.white,
                fruitLine: Color(hex: "#29231D"),
                fruitGloss: Color(hex: "#FFF8F0"),
                fruitSeam: Color(hex: "#FFFDF2"),
                fruitCrust: Color(hex: "#EED5A5"),
                fruitLeaf: Color(hex: "#6E9436"),
                stickCore: Color(hex: "#B59465"),
                stickLight: Color(hex: "#D4B88E"),
                stickDeep: Color(hex: "#8C6E43")
            )

        case .emberNight:
            // 5. 灯下曜石（微暖胡桃曜石夜读 + 真实下沉内凹槽 + 暖珊瑚点睛 + 月影青玉）
            return OrchardPalette(
                style: style,
                isDark: true,
                isHighGlass: false,
                isFestiveGilded: false,
                bg: Color(hex: "#171615"),
                card: Color(hex: "#1F1E1C"),
                cardRaised: Color(hex: "#2A2825"),
                trayBg: Color(hex: "#121211"),
                recessedTop: Color(hex: "#111110"),
                recessedBottom: Color(hex: "#0D0D0C"),
                ink: Color(hex: "#EFECE6"),
                inkSoft: Color(hex: "#BDB7AD"),
                inkFaint: Color(hex: "#9A948A"),
                line: Color(hex: "#2E2D2A"),
                lineStrong: Color(hex: "#403E3A"),
                brand: Color(hex: "#E2755E"),
                brandHex: "#E2755E",
                brandDeep: Color(hex: "#F0927E"),
                brandSoft: Color(hex: "#34211D"),
                onBrand: Color(hex: "#1A0E0B"),
                sealVermilion: Color(hex: "#F0796B"),
                onSeal: Color(hex: "#1C0907"),
                goldAccent: Color(hex: "#E6B44C"),
                goldSoft: Color(hex: "#2D2414"),
                goldInk: Color(hex: "#F5D996"),
                statusJade: Color(hex: "#58B895"),
                completedFill: Color(hex: "#1F332B"),
                completedStroke: Color(hex: "#366352"),
                islandBg: Color(hex: "#121211"),
                islandCardBg: Color(hex: "#22211E"),
                islandWellBg: Color(hex: "#151413"),
                islandRim: Color(hex: "#363430"),
                islandTrack: Color(hex: "#2C2B27"),
                islandGlowStart: Color(hex: "#388E6F"),
                islandGlowEnd: Color(hex: "#58B895"),
                islandInk: Color(hex: "#F2EFE9"),
                islandMuted: Color(hex: "#A39D93"),
                rimSheen: Color.white,
                rimStroke: Color.white,
                fruitLine: Color(hex: "#0E0D0C"),
                fruitGloss: Color(hex: "#FFF8F0"),
                fruitSeam: Color(hex: "#FFFDF2"),
                fruitCrust: Color(hex: "#EED5A5"),
                fruitLeaf: Color(hex: "#88B346"),
                stickCore: Color(hex: "#8F7650"),
                stickLight: Color(hex: "#AE936A"),
                stickDeep: Color(hex: "#6B5638")
            )

        case .indigoStarlight:
            // 6. 星夜黛蓝（深空岩黛灰蓝 + 真实下沉内凹槽 + 星辉霁蓝）
            return OrchardPalette(
                style: style,
                isDark: true,
                isHighGlass: false,
                isFestiveGilded: false,
                bg: Color(hex: "#121721"),
                card: Color(hex: "#1A212E"),
                cardRaised: Color(hex: "#252F42"),
                trayBg: Color(hex: "#0D121A"),
                recessedTop: Color(hex: "#0C1018"),
                recessedBottom: Color(hex: "#090C12"),
                ink: Color(hex: "#EBF0F7"),
                inkSoft: Color(hex: "#B2BFD1"),
                inkFaint: Color(hex: "#91A1B7"),
                line: Color(hex: "#283346"),
                lineStrong: Color(hex: "#394760"),
                brand: Color(hex: "#6EA4E8"),
                brandHex: "#6EA4E8",
                brandDeep: Color(hex: "#93BEF2"),
                brandSoft: Color(hex: "#1C2D45"),
                onBrand: Color(hex: "#091423"),
                sealVermilion: Color(hex: "#F0796B"),
                onSeal: Color(hex: "#1C0907"),
                goldAccent: Color(hex: "#E6B44C"),
                goldSoft: Color(hex: "#282317"),
                goldInk: Color(hex: "#F5D996"),
                statusJade: Color(hex: "#58BFA0"),
                completedFill: Color(hex: "#193232"),
                completedStroke: Color(hex: "#2E615B"),
                islandBg: Color(hex: "#0D121A"),
                islandCardBg: Color(hex: "#1C2432"),
                islandWellBg: Color(hex: "#111722"),
                islandRim: Color(hex: "#303E55"),
                islandTrack: Color(hex: "#263245"),
                islandGlowStart: Color(hex: "#3D7CC9"),
                islandGlowEnd: Color(hex: "#58BFA0"),
                islandInk: Color(hex: "#EDF2F8"),
                islandMuted: Color(hex: "#96A6BC"),
                rimSheen: Color.white,
                rimStroke: Color.white,
                fruitLine: Color(hex: "#0A0E14"),
                fruitGloss: Color(hex: "#FFF8F0"),
                fruitSeam: Color(hex: "#FFFDF2"),
                fruitCrust: Color(hex: "#EED5A5"),
                fruitLeaf: Color(hex: "#88B346"),
                stickCore: Color(hex: "#5B6D82"),
                stickLight: Color(hex: "#798CA3"),
                stickDeep: Color(hex: "#415063")
            )
        }
    }

    // 四果微标实色（自然植物/烘焙色域，与 6 套明暗底板温润共生）
    public func fruitFill(_ kind: FruitKind) -> Color {
        if isDark {
            switch kind {
            case .tanghulu: return Color(hex: "#EB6A5B")
            case .tennis:   return Color(hex: "#AED14D")
            case .bread:    return Color(hex: "#DA9E5B")
            case .lemon:    return Color(hex: "#F0C451")
            }
        } else {
            switch kind {
            case .tanghulu: return Color(hex: "#D4483B")
            case .tennis:   return Color(hex: "#8FB82E")
            case .bread:    return Color(hex: "#C48845")
            case .lemon:    return Color(hex: "#E5B23A")
            }
        }
    }

    // 四果线稿未完成浅填色（不透明预混色，保持线稿 45% 浓度与实色清晰区分）
    public func fruitLineFill(_ kind: FruitKind) -> Color {
        if isDark {
            switch kind {
            case .tanghulu: return Color(hex: "#3E2220")
            case .tennis:   return Color(hex: "#2D381B")
            case .bread:    return Color(hex: "#3B2D1E")
            case .lemon:    return Color(hex: "#3E3419")
            }
        } else {
            switch kind {
            case .tanghulu: return Color(hex: "#FAE6E3")
            case .tennis:   return Color(hex: "#EEF5D8")
            case .bread:    return Color(hex: "#F6EAD9")
            case .lemon:    return Color(hex: "#FBF0D1")
            }
        }
    }

    // 四果深色描边辅助色
    public func fruitDeep(_ kind: FruitKind) -> Color {
        if isDark {
            switch kind {
            case .tanghulu: return Color(hex: "#C4483B")
            case .tennis:   return Color(hex: "#82A32B")
            case .bread:    return Color(hex: "#AE773A")
            case .lemon:    return Color(hex: "#C79828")
            }
        } else {
            switch kind {
            case .tanghulu: return Color(hex: "#A93329")
            case .tennis:   return Color(hex: "#6A8D1B")
            case .bread:    return Color(hex: "#96632B")
            case .lemon:    return Color(hex: "#B88618")
            }
        }
    }

    // 四果文字与描边安全色（全主题对比度 >= 5.3:1）
    public func fruitCat(_ kind: FruitKind) -> Color {
        if isDark {
            switch kind {
            case .tanghulu: return Color(hex: "#F59B90")
            case .tennis:   return Color(hex: "#C7E37B")
            case .bread:    return Color(hex: "#EBC08D")
            case .lemon:    return Color(hex: "#F7D983")
            }
        } else {
            switch kind {
            case .tanghulu: return Color(hex: "#B4372C")
            case .tennis:   return Color(hex: "#526E14")
            case .bread:    return Color(hex: "#8A5A24")
            case .lemon:    return Color(hex: "#8C620A")
            }
        }
    }

    // 四果柔和胶囊浅底
    public func fruitTone(_ kind: FruitKind) -> Color {
        if isDark {
            switch kind {
            case .tanghulu: return Color(hex: "#291A19")
            case .tennis:   return Color(hex: "#1F2616")
            case .bread:    return Color(hex: "#272018")
            case .lemon:    return Color(hex: "#282315")
            }
        } else {
            switch kind {
            case .tanghulu: return Color(hex: "#FDF2F0")
            case .tennis:   return Color(hex: "#F5F9E9")
            case .bread:    return Color(hex: "#FBF5EC")
            case .lemon:    return Color(hex: "#FEF9EA")
            }
        }
    }

    // MARK: - 语义辅助令牌（三层精密微高差：柔和铣削内凹槽 wellBg + 贴地纯黑柔和阴影，严禁暗色用亮色 ink 画阴影）

    /// 铣削内凹轨道底色（在浅色与深色主题下均严格比主画布 `bg` 更深/更暗，用于分段器底槽、灵动岛槽与次级凹槽）
    public var wellBg: Color {
        isDark ? recessedTop : trayBg
    }

    /// 浮起控件贴地微影（恒为纯黑透明色，彻底根除暗色模式下的灰白雾晕）
    public var raisedShadowColor: Color {
        Color.black.opacity(isDark ? 0.36 : 0.055)
    }

    /// 悬浮弹卡立体投影
    public var popoverShadowColor: Color {
        Color.black.opacity(isDark ? 0.48 : 0.11)
    }

    public var statusJadeFill: Color {
        statusJade
    }

    public var onStatusJade: Color {
        isDark ? Color(hex: "#071A13") : Color(hex: "#FFFFFF")
    }

    /// 重要优先级温润朱砂掺墨语义色（深浅色均 >= 5.6:1 对比度，严守 AGENTS.md 归属朱砂系）
    public var priorityImportantInk: Color {
        isDark ? Color(hex: "#EE9B7A") : Color(hex: "#9A581C")
    }

    public var focusBrocadeTop: Color { islandBg }
    public var focusBrocadeBottom: Color { islandCardBg }
    public var focusBrocadePlaque: Color { islandWellBg }
    public var focusBrocadeInk: Color { islandInk }

    public var eraserBodyTop: Color { trayBg }
    public var eraserBodyBottom: Color { trayBg }
    public var eraserInk: Color { inkSoft }
}

public enum OrchardRadius {
    public static let xs: CGFloat = 5
    public static let s: CGFloat = 8
    public static let m: CGFloat = 12
    public static let l: CGFloat = 16
}

extension Color {
    public init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch cleaned.count {
        case 3:
            (a, r, g, b) = (255, ((int >> 8) & 0xF) * 17, ((int >> 4) & 0xF) * 17, (int & 0xF) * 17)
        case 6:
            (a, r, g, b) = (255, (int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        case 8:
            (a, r, g, b) = ((int >> 24) & 0xFF, (int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 120, 124, 130)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: Double(a) / 255.0
        )
    }
}
