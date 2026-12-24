import AppKit
import Combine
import GuoQianDeskCore
import SwiftUI

/// CommandLineTools 原生兼容视图状态包装器：
/// 规避无完整 Xcode 时缺失 `libSwiftUIMacros.dylib` 的问题，生命周期与响应式刷新语义同 `@State` 100% 一致。
@MainActor
@propertyWrapper
public struct ViewState<Value>: DynamicProperty {
    fileprivate final class StorageBox: ObservableObject {
        @Published var value: Value
        init(_ value: Value) { self.value = value }
    }

    @StateObject private var box: StorageBox

    public init(wrappedValue: Value) {
        self._box = StateObject(wrappedValue: StorageBox(wrappedValue))
    }

    public init(initialValue: Value) {
        self._box = StateObject(wrappedValue: StorageBox(initialValue))
    }

    public var wrappedValue: Value {
        get { box.value }
        nonmutating set { box.value = newValue }
    }

    public var projectedValue: Binding<Value> {
        Binding(get: { box.value }, set: { box.value = $0 })
    }
}

/// 现代极简设计令牌唯一真源（`Atlas` 纯净浅色 / `Lumina` 曜石深色）：
/// - 高信噪比低彩度中性色基底 + 灵动岛翠绿流光焦点色 + 轻量四果分类微标语义色；
/// - 全主题正文对比度 `>= 13:1`、次级与占位文字对比度 `>= 5.3:1`。
public struct OrchardPalette: Equatable, Sendable {
    public let style: WorkspaceCoordinator.ThemeStyle
    public let isDark: Bool
    public let isHighGlass: Bool
    public let isFestiveGilded: Bool

    // 纯净磨砂表面与墨阶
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

    // 主强调色、状态色与灵动岛流光令牌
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

    // 灵动岛（Dynamic Island Status Pill & Popover）专属黑曜石与流光色
    public let islandBg: Color
    public let islandCardBg: Color
    public let islandWellBg: Color
    public let islandRim: Color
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
            // 1. 纯净浅白（Atlas Light · 默认现代极简高对比白）
            return OrchardPalette(
                style: style,
                isDark: false,
                isHighGlass: false,
                isFestiveGilded: false,
                bg: Color(hex: "#F8F9FA"),
                card: Color(hex: "#FFFFFF"),
                cardRaised: Color(hex: "#FFFFFF"),
                trayBg: Color(hex: "#0F172A").opacity(0.048),
                recessedTop: Color(hex: "#EEF0F3"),
                recessedBottom: Color(hex: "#E4E7EC"),
                ink: Color(hex: "#111315"),
                inkSoft: Color(hex: "#3F464E"),
                inkFaint: Color(hex: "#5C646E"),
                line: Color(hex: "#E5E7EB"),
                lineStrong: Color(hex: "#D0D5DD"),
                brand: Color(hex: "#181A19"),
                brandHex: "#181A19",
                brandDeep: Color(hex: "#0B0D0C"),
                brandSoft: Color(hex: "#ECEFF2"),
                onBrand: Color(hex: "#FFFFFF"),
                sealVermilion: Color(hex: "#DC2626"),
                onSeal: Color(hex: "#FFFFFF"),
                goldAccent: Color(hex: "#D97706"),
                goldSoft: Color(hex: "#FEF3C7"),
                goldInk: Color(hex: "#92400E"),
                statusJade: Color(hex: "#10B981"),
                islandBg: Color(hex: "#161817"),
                islandCardBg: Color(hex: "#141615"),
                islandWellBg: Color(hex: "#0D0F0E"),
                islandRim: Color.white.opacity(0.11),
                islandGlowStart: Color(hex: "#16A34A"),
                islandGlowEnd: Color(hex: "#34D399"),
                islandInk: Color(hex: "#F4F7F5"),
                islandMuted: Color(hex: "#9CA5A0"),
                rimSheen: Color.white,
                rimStroke: Color.white,
                fruitLine: Color(hex: "#1F2428"),
                fruitGloss: Color(hex: "#FFFFFF"),
                fruitSeam: Color(hex: "#FFFDF7"),
                fruitCrust: Color(hex: "#E8CFA0"),
                fruitLeaf: Color(hex: "#65A30D"),
                stickCore: Color(hex: "#94A3B8"),
                stickLight: Color(hex: "#CBD5E1"),
                stickDeep: Color(hex: "#64748B")
            )

        case .morningGlass:
            // 2. 雾透冰灰（冷调清透冰灰）
            return OrchardPalette(
                style: style,
                isDark: false,
                isHighGlass: true,
                isFestiveGilded: false,
                bg: Color(hex: "#F1F5F9"),
                card: Color(hex: "#F8FAFC"),
                cardRaised: Color(hex: "#FFFFFF"),
                trayBg: Color(hex: "#0F172A").opacity(0.052),
                recessedTop: Color(hex: "#E2E8F0"),
                recessedBottom: Color(hex: "#CBD5E1"),
                ink: Color(hex: "#0F172A"),
                inkSoft: Color(hex: "#334155"),
                inkFaint: Color(hex: "#526071"),
                line: Color(hex: "#DCE3EC"),
                lineStrong: Color(hex: "#C3CEDB"),
                brand: Color(hex: "#0F172A"),
                brandHex: "#0F172A",
                brandDeep: Color(hex: "#020617"),
                brandSoft: Color(hex: "#E2E8F0"),
                onBrand: Color(hex: "#FFFFFF"),
                sealVermilion: Color(hex: "#DC2626"),
                onSeal: Color(hex: "#FFFFFF"),
                goldAccent: Color(hex: "#D97706"),
                goldSoft: Color(hex: "#FEF3C7"),
                goldInk: Color(hex: "#92400E"),
                statusJade: Color(hex: "#059669"),
                islandBg: Color(hex: "#15191E"),
                islandCardBg: Color(hex: "#13171C"),
                islandWellBg: Color(hex: "#0B0E12"),
                islandRim: Color.white.opacity(0.12),
                islandGlowStart: Color(hex: "#16A34A"),
                islandGlowEnd: Color(hex: "#34D399"),
                islandInk: Color(hex: "#F4F7FA"),
                islandMuted: Color(hex: "#98A4B0"),
                rimSheen: Color.white,
                rimStroke: Color.white,
                fruitLine: Color(hex: "#1E293B"),
                fruitGloss: Color(hex: "#FFFFFF"),
                fruitSeam: Color(hex: "#FFFDF7"),
                fruitCrust: Color(hex: "#E8CFA0"),
                fruitLeaf: Color(hex: "#65A30D"),
                stickCore: Color(hex: "#94A3B8"),
                stickLight: Color(hex: "#CBD5E1"),
                stickDeep: Color(hex: "#64748B")
            )

        case .bambooGrove:
            // 3. 薄荷微光（低饱和薄荷灰白）
            return OrchardPalette(
                style: style,
                isDark: false,
                isHighGlass: false,
                isFestiveGilded: false,
                bg: Color(hex: "#F2F7F4"),
                card: Color(hex: "#F9FCFA"),
                cardRaised: Color(hex: "#FFFFFF"),
                trayBg: Color(hex: "#0F2418").opacity(0.048),
                recessedTop: Color(hex: "#E3ECE7"),
                recessedBottom: Color(hex: "#D3E0D9"),
                ink: Color(hex: "#111C16"),
                inkSoft: Color(hex: "#36483E"),
                inkFaint: Color(hex: "#51655A"),
                line: Color(hex: "#DCE7E0"),
                lineStrong: Color(hex: "#C2D3C9"),
                brand: Color(hex: "#15803D"),
                brandHex: "#15803D",
                brandDeep: Color(hex: "#166534"),
                brandSoft: Color(hex: "#DCFCE7"),
                onBrand: Color(hex: "#FFFFFF"),
                sealVermilion: Color(hex: "#DC2626"),
                onSeal: Color(hex: "#FFFFFF"),
                goldAccent: Color(hex: "#D97706"),
                goldSoft: Color(hex: "#FEF3C7"),
                goldInk: Color(hex: "#92400E"),
                statusJade: Color(hex: "#10B981"),
                islandBg: Color(hex: "#151A17"),
                islandCardBg: Color(hex: "#131715"),
                islandWellBg: Color(hex: "#0B0E0C"),
                islandRim: Color.white.opacity(0.11),
                islandGlowStart: Color(hex: "#16A34A"),
                islandGlowEnd: Color(hex: "#34D399"),
                islandInk: Color(hex: "#F4F7F5"),
                islandMuted: Color(hex: "#9CA7A0"),
                rimSheen: Color.white,
                rimStroke: Color.white,
                fruitLine: Color(hex: "#1C2820"),
                fruitGloss: Color(hex: "#FFFFFF"),
                fruitSeam: Color(hex: "#FFFDF7"),
                fruitCrust: Color(hex: "#E8CFA0"),
                fruitLeaf: Color(hex: "#65A30D"),
                stickCore: Color(hex: "#8BA394"),
                stickLight: Color(hex: "#C4D6CB"),
                stickDeep: Color(hex: "#5D7567")
            )

        case .festiveGilded:
            // 4. 暖砂微白（克制现代中性石白）
            return OrchardPalette(
                style: style,
                isDark: false,
                isHighGlass: false,
                isFestiveGilded: false,
                bg: Color(hex: "#F6F5F3"),
                card: Color(hex: "#FCFBFA"),
                cardRaised: Color(hex: "#FFFFFF"),
                trayBg: Color(hex: "#18181B").opacity(0.048),
                recessedTop: Color(hex: "#ECEAE6"),
                recessedBottom: Color(hex: "#E0DDD7"),
                ink: Color(hex: "#18181B"),
                inkSoft: Color(hex: "#3F3F46"),
                inkFaint: Color(hex: "#5A5A63"),
                line: Color(hex: "#E5E4E0"),
                lineStrong: Color(hex: "#D0CEC7"),
                brand: Color(hex: "#27272A"),
                brandHex: "#27272A",
                brandDeep: Color(hex: "#18181B"),
                brandSoft: Color(hex: "#ECEBE8"),
                onBrand: Color(hex: "#FFFFFF"),
                sealVermilion: Color(hex: "#DC2626"),
                onSeal: Color(hex: "#FFFFFF"),
                goldAccent: Color(hex: "#D97706"),
                goldSoft: Color(hex: "#FEF3C7"),
                goldInk: Color(hex: "#92400E"),
                statusJade: Color(hex: "#10B981"),
                islandBg: Color(hex: "#181819"),
                islandCardBg: Color(hex: "#151516"),
                islandWellBg: Color(hex: "#0D0D0E"),
                islandRim: Color.white.opacity(0.11),
                islandGlowStart: Color(hex: "#16A34A"),
                islandGlowEnd: Color(hex: "#34D399"),
                islandInk: Color(hex: "#F5F5F6"),
                islandMuted: Color(hex: "#A1A1AA"),
                rimSheen: Color.white,
                rimStroke: Color.white,
                fruitLine: Color(hex: "#27272A"),
                fruitGloss: Color(hex: "#FFFFFF"),
                fruitSeam: Color(hex: "#FFFDF7"),
                fruitCrust: Color(hex: "#E8CFA0"),
                fruitLeaf: Color(hex: "#65A30D"),
                stickCore: Color(hex: "#A1A1AA"),
                stickLight: Color(hex: "#D4D4D8"),
                stickDeep: Color(hex: "#71717A")
            )

        case .emberNight:
            // 5. 曜石暗夜（Lumina Dark · 现代高对比深曜石）
            return OrchardPalette(
                style: style,
                isDark: true,
                isHighGlass: false,
                isFestiveGilded: false,
                bg: Color(hex: "#111312"),
                card: Color(hex: "#171A19"),
                cardRaised: Color(hex: "#1F2321"),
                trayBg: Color.white.opacity(0.058),
                recessedTop: Color(hex: "#1B1F1D"),
                recessedBottom: Color(hex: "#0D0F0E"),
                ink: Color(hex: "#F2F5F3"),
                inkSoft: Color(hex: "#B0B8B4"),
                inkFaint: Color(hex: "#8A948F"),
                line: Color(hex: "#262B29"),
                lineStrong: Color(hex: "#363D3A"),
                brand: Color(hex: "#34D399"),
                brandHex: "#34D399",
                brandDeep: Color(hex: "#6EE7B7"),
                brandSoft: Color(hex: "#132B22"),
                onBrand: Color(hex: "#061A12"),
                sealVermilion: Color(hex: "#F87171"),
                onSeal: Color(hex: "#1A0808"),
                goldAccent: Color(hex: "#FBBF24"),
                goldSoft: Color(hex: "#2A2212"),
                goldInk: Color(hex: "#FDE68A"),
                statusJade: Color(hex: "#34D399"),
                islandBg: Color(hex: "#1B1F1D"),
                islandCardBg: Color(hex: "#161918"),
                islandWellBg: Color(hex: "#0C0E0D"),
                islandRim: Color.white.opacity(0.14),
                islandGlowStart: Color(hex: "#16A34A"),
                islandGlowEnd: Color(hex: "#34D399"),
                islandInk: Color(hex: "#F4F7F5"),
                islandMuted: Color(hex: "#9DA7A2"),
                rimSheen: Color.white,
                rimStroke: Color.white,
                fruitLine: Color(hex: "#0A0C0B"),
                fruitGloss: Color(hex: "#FFFFFF"),
                fruitSeam: Color(hex: "#FFFDF7"),
                fruitCrust: Color(hex: "#E8CFA0"),
                fruitLeaf: Color(hex: "#84CC16"),
                stickCore: Color(hex: "#525B56"),
                stickLight: Color(hex: "#6E7A74"),
                stickDeep: Color(hex: "#3B423E")
            )

        case .indigoStarlight:
            // 6. 深空午夜（现代冷灰深空蓝夜）
            return OrchardPalette(
                style: style,
                isDark: true,
                isHighGlass: false,
                isFestiveGilded: false,
                bg: Color(hex: "#0D1117"),
                card: Color(hex: "#151B23"),
                cardRaised: Color(hex: "#1D2530"),
                trayBg: Color.white.opacity(0.06),
                recessedTop: Color(hex: "#19202B"),
                recessedBottom: Color(hex: "#0A0D12"),
                ink: Color(hex: "#ECF2F8"),
                inkSoft: Color(hex: "#A8B5C4"),
                inkFaint: Color(hex: "#8594A6"),
                line: Color(hex: "#26303D"),
                lineStrong: Color(hex: "#384658"),
                brand: Color(hex: "#38BDF8"),
                brandHex: "#38BDF8",
                brandDeep: Color(hex: "#7DD3FC"),
                brandSoft: Color(hex: "#13293D"),
                onBrand: Color(hex: "#061523"),
                sealVermilion: Color(hex: "#F87171"),
                onSeal: Color(hex: "#1A0808"),
                goldAccent: Color(hex: "#FBBF24"),
                goldSoft: Color(hex: "#292214"),
                goldInk: Color(hex: "#FDE68A"),
                statusJade: Color(hex: "#34D399"),
                islandBg: Color(hex: "#181F29"),
                islandCardBg: Color(hex: "#141A22"),
                islandWellBg: Color(hex: "#0B0E14"),
                islandRim: Color.white.opacity(0.14),
                islandGlowStart: Color(hex: "#16A34A"),
                islandGlowEnd: Color(hex: "#34D399"),
                islandInk: Color(hex: "#F2F6FA"),
                islandMuted: Color(hex: "#98A6B5"),
                rimSheen: Color.white,
                rimStroke: Color.white,
                fruitLine: Color(hex: "#080B10"),
                fruitGloss: Color(hex: "#FFFFFF"),
                fruitSeam: Color(hex: "#FFFDF7"),
                fruitCrust: Color(hex: "#E8CFA0"),
                fruitLeaf: Color(hex: "#84CC16"),
                stickCore: Color(hex: "#4E5B6B"),
                stickLight: Color(hex: "#6B7B8F"),
                stickDeep: Color(hex: "#374250")
            )
        }
    }

    // 四果微标实色（现代清晰语义色）
    public func fruitFill(_ kind: FruitKind) -> Color {
        if isDark {
            switch kind {
            case .tanghulu: return Color(hex: "#F87171")
            case .tennis:   return Color(hex: "#A3E635")
            case .bread:    return Color(hex: "#F59E0B")
            case .lemon:    return Color(hex: "#FACC15")
            }
        } else {
            switch kind {
            case .tanghulu: return Color(hex: "#E5484D")
            case .tennis:   return Color(hex: "#84CC16")
            case .bread:    return Color(hex: "#D97706")
            case .lemon:    return Color(hex: "#EAB308")
            }
        }
    }

    // 四果线稿未完成浅填色（不透明预混色，保持线稿与实色清晰区分）
    public func fruitLineFill(_ kind: FruitKind) -> Color {
        if isDark {
            switch kind {
            case .tanghulu: return Color(hex: "#4C2326")
            case .tennis:   return Color(hex: "#364A1E")
            case .bread:    return Color(hex: "#4A3319")
            case .lemon:    return Color(hex: "#4D4117")
            }
        } else {
            switch kind {
            case .tanghulu: return Color(hex: "#FCE7E8")
            case .tennis:   return Color(hex: "#ECFCCB")
            case .bread:    return Color(hex: "#FEF3C7")
            case .lemon:    return Color(hex: "#FEF9C3")
            }
        }
    }

    // 四果深色描边辅助色
    public func fruitDeep(_ kind: FruitKind) -> Color {
        if isDark {
            switch kind {
            case .tanghulu: return Color(hex: "#DC2626")
            case .tennis:   return Color(hex: "#65A30D")
            case .bread:    return Color(hex: "#B45309")
            case .lemon:    return Color(hex: "#CA8A04")
            }
        } else {
            switch kind {
            case .tanghulu: return Color(hex: "#BE123C")
            case .tennis:   return Color(hex: "#4D7C0F")
            case .bread:    return Color(hex: "#B45309")
            case .lemon:    return Color(hex: "#A16207")
            }
        }
    }

    // 四果文字与描边安全色（全主题对比度 >= 5.0:1）
    public func fruitCat(_ kind: FruitKind) -> Color {
        if isDark {
            switch kind {
            case .tanghulu: return Color(hex: "#FCA5A5")
            case .tennis:   return Color(hex: "#BEF264")
            case .bread:    return Color(hex: "#FCD34D")
            case .lemon:    return Color(hex: "#FDE047")
            }
        } else {
            switch kind {
            case .tanghulu: return Color(hex: "#C81E1E")
            case .tennis:   return Color(hex: "#3F6212")
            case .bread:    return Color(hex: "#92400E")
            case .lemon:    return Color(hex: "#854D0E")
            }
        }
    }

    // 四果柔和胶囊底色
    public func fruitTone(_ kind: FruitKind) -> Color {
        if isDark {
            switch kind {
            case .tanghulu: return Color(hex: "#2D181A")
            case .tennis:   return Color(hex: "#1E2916")
            case .bread:    return Color(hex: "#2B2013")
            case .lemon:    return Color(hex: "#2B2613")
            }
        } else {
            switch kind {
            case .tanghulu: return Color(hex: "#FEF2F2")
            case .tennis:   return Color(hex: "#F7FEE7")
            case .bread:    return Color(hex: "#FFFBEB")
            case .lemon:    return Color(hex: "#FEFCE8")
            }
        }
    }

    // MARK: - 语义辅助令牌

    public var statusJadeFill: Color {
        isDark ? Color(hex: "#34D399") : Color(hex: "#059669")
    }

    public var onStatusJade: Color {
        isDark ? Color(hex: "#061A12") : Color(hex: "#FFFFFF")
    }

    /// 重要优先级语义色（深浅色均保持 >= 5.2:1 对比度）
    public var priorityImportantInk: Color {
        isDark ? Color(hex: "#FDBA74") : Color(hex: "#B45309")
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
