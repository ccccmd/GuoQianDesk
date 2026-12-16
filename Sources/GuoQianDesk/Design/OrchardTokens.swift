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

/// 「四果铺 · 宣纸琉璃」设计令牌唯一真源（1:1 映射 `web/src/styles/tokens.css` 浅色宣纸与深色灯下夜读）。
public struct OrchardPalette: Equatable, Sendable {
    public let isDark: Bool
    public let isHighGlass: Bool

    // 纸与墨
    public let bg: Color
    public let card: Color
    public let cardRaised: Color
    public let trayBg: Color
    public let ink: Color
    public let inkSoft: Color
    public let inkFaint: Color
    public let line: Color
    public let lineStrong: Color

    // 品牌朱砂印
    public let brand: Color
    public let brandDeep: Color
    public let brandSoft: Color
    public let onBrand: Color

    // 四果轮廓与细节公用色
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
        case .emberNight:
            return OrchardPalette(
                isDark: true,
                isHighGlass: false,
                bg: Color(hex: "#14110F"),
                card: Color(hex: "#24201B"),
                cardRaised: Color(hex: "#2E2923"),
                trayBg: Color.white.opacity(0.045),
                ink: Color(hex: "#F1E9DC"),
                inkSoft: Color(hex: "#C7BEAC"),
                inkFaint: Color(hex: "#BFB4A2"),
                line: Color(hex: "#544B3E"),
                lineStrong: Color(hex: "#746958"),
                brand: Color(hex: "#EF7A63"),
                brandDeep: Color(hex: "#F07C68"),
                brandSoft: Color(hex: "#3D2420"),
                onBrand: Color(hex: "#1B1210"),
                fruitLine: Color(hex: "#100D0B"),
                fruitGloss: Color(hex: "#FFF2E4"),
                fruitSeam: Color(hex: "#FFFBE6"),
                fruitCrust: Color(hex: "#EFD6A4"),
                fruitLeaf: Color(hex: "#8FA34B"),
                stickCore: Color(hex: "#A98A55"),
                stickLight: Color(hex: "#C4A56E"),
                stickDeep: Color(hex: "#86693C")
            )
        case .solarPaper, .morningGlass:
            return OrchardPalette(
                isDark: false,
                isHighGlass: style == .morningGlass,
                bg: Color(hex: "#F5F0E6"),
                card: Color(hex: "#FFFDF8"),
                cardRaised: Color(hex: "#FFFFFF"),
                trayBg: Color(hex: "#1E1B17").opacity(0.042),
                ink: Color(hex: "#1E1B17"),
                inkSoft: Color(hex: "#4F4A42"),
                inkFaint: Color(hex: "#625B50"),
                line: Color(hex: "#E3DCCD"),
                lineStrong: Color(hex: "#C9BFA9"),
                brand: Color(hex: "#C23A2E"),
                brandDeep: Color(hex: "#9F2B21"),
                brandSoft: Color(hex: "#F8E9E4"),
                onBrand: Color(hex: "#FFFFFF"),
                fruitLine: Color(hex: "#27201C"),
                fruitGloss: Color(hex: "#FFF6EE"),
                fruitSeam: Color(hex: "#FFFBE6"),
                fruitCrust: Color(hex: "#EFD6A4"),
                fruitLeaf: Color(hex: "#7D8F3F"),
                stickCore: Color(hex: "#C9A46A"),
                stickLight: Color(hex: "#E3C994"),
                stickDeep: Color(hex: "#A8854F")
            )
        }
    }

    // 四果实色（`--fruit-*`）
    public func fruitFill(_ kind: FruitKind) -> Color {
        if isDark {
            switch kind {
            case .tanghulu: return Color(hex: "#E85A42")
            case .tennis:   return Color(hex: "#CFDC5A")
            case .bread:    return Color(hex: "#C8985A")
            case .lemon:    return Color(hex: "#F6C85A")
            }
        } else {
            switch kind {
            case .tanghulu: return Color(hex: "#C8362B")
            case .tennis:   return Color(hex: "#BDD232")
            case .bread:    return Color(hex: "#B98A4A")
            case .lemon:    return Color(hex: "#F2C14E")
            }
        }
    }

    // 四果暗部色（`--fruit-*-deep`）
    public func fruitDeep(_ kind: FruitKind) -> Color {
        if isDark {
            switch kind {
            case .tanghulu: return Color(hex: "#C04433")
            case .tennis:   return Color(hex: "#A8B73C")
            case .bread:    return Color(hex: "#9A723D")
            case .lemon:    return Color(hex: "#D9A32C")
            }
        } else {
            switch kind {
            case .tanghulu: return Color(hex: "#A52F24")
            case .tennis:   return Color(hex: "#9CAB2B")
            case .bread:    return Color(hex: "#8F6A37")
            case .lemon:    return Color(hex: "#D39C22")
            }
        }
    }

    // 四果文字与线稿安全描边色（`--cat-haw / --cat-tennis / --cat-bread / --cat-lemon`）
    public func fruitCat(_ kind: FruitKind) -> Color {
        if isDark {
            switch kind {
            case .tanghulu: return Color(hex: "#E4705F")
            case .tennis:   return Color(hex: "#B3C26A")
            case .bread:    return Color(hex: "#CFA672")
            case .lemon:    return Color(hex: "#E0B45C")
            }
        } else {
            switch kind {
            case .tanghulu: return Color(hex: "#C0402F")
            case .tennis:   return Color(hex: "#62712E")
            case .bread:    return Color(hex: "#86632F")
            case .lemon:    return Color(hex: "#8A620F")
            }
        }
    }

    // 四果浅底区域色（`--tone-*`）
    public func fruitTone(_ kind: FruitKind) -> Color {
        if isDark {
            switch kind {
            case .tanghulu: return Color(hex: "#33201D")
            case .tennis:   return Color(hex: "#262A1A")
            case .bread:    return Color(hex: "#2D261C")
            case .lemon:    return Color(hex: "#31291A")
            }
        } else {
            switch kind {
            case .tanghulu: return Color(hex: "#F9E4DF")
            case .tennis:   return Color(hex: "#F0F4D3")
            case .bread:    return Color(hex: "#EFE1CB")
            case .lemon:    return Color(hex: "#FBEFD0")
            }
        }
    }
}

public enum OrchardRadius {
    public static let xs: CGFloat = 6
    public static let s: CGFloat = 8
    public static let m: CGFloat = 12
    public static let l: CGFloat = 16
}

extension Color {
    public init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b) = (134, 99, 47)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: 1.0
        )
    }
}
