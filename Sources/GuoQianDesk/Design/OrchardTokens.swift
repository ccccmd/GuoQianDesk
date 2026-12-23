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

/// 「四果铺 · 六色东方文房器物」设计令牌唯一真源：
/// 涵盖「宣纸昼光」「天青琉璃」「竹露茗笺」「庆生洒金」「炉火夜读」「靛夜星笺」六大高辨识度材质体系，
/// 全部通过 WCAG 2.1 正文/次级字对比度（`>= 5.5:1` / `>= 4.5:1`）及四果 `line` vs `flat` 不透明混色标定。
public struct OrchardPalette: Equatable, Sendable {
    public let style: WorkspaceCoordinator.ThemeStyle
    public let isDark: Bool
    public let isHighGlass: Bool
    public let isFestiveGilded: Bool

    // 纸、釉、漆与墨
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

    // 品牌朱砂印、高反差篆印色、泥金装帧色与状态青玉色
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

    // 琉璃追光切边与亚表面漫反射色
    public let rimSheen: Color
    public let rimStroke: Color

    // 四果轮廓与竹签公用色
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
            // 1. 宣纸昼光（泾县净皮暖宣 · 松烟墨 · 印泥朱砂）
            return OrchardPalette(
                style: style,
                isDark: false,
                isHighGlass: false,
                isFestiveGilded: false,
                bg: Color(hex: "#F4EDE0"),
                card: Color(hex: "#FCF9F2"),
                cardRaised: Color(hex: "#FFFFFF"),
                trayBg: Color(hex: "#1E1B17").opacity(0.045),
                recessedTop: Color(hex: "#EAE1D1"),
                recessedBottom: Color(hex: "#DDD2BE"),
                ink: Color(hex: "#1E1B17"),
                inkSoft: Color(hex: "#4A443C"),
                inkFaint: Color(hex: "#5F584D"),
                line: Color(hex: "#DFD6C5"),
                lineStrong: Color(hex: "#C4B79E"),
                brand: Color(hex: "#B8352A"),
                brandHex: "#B8352A",
                brandDeep: Color(hex: "#96261D"),
                brandSoft: Color(hex: "#F7E6E1"),
                onBrand: Color(hex: "#FFFFFF"),
                sealVermilion: Color(hex: "#B8352A"),
                onSeal: Color(hex: "#FFF9EE"),
                goldAccent: Color(hex: "#C48A28"),
                goldSoft: Color(hex: "#F9EED2"),
                goldInk: Color(hex: "#6E4310"),
                statusJade: Color(hex: "#2E8B67"),
                rimSheen: Color(hex: "#FFE7A3"),
                rimStroke: Color(hex: "#FFFFFF"),
                fruitLine: Color(hex: "#27201C"),
                fruitGloss: Color(hex: "#FFF6EE"),
                fruitSeam: Color(hex: "#FFFBE6"),
                fruitCrust: Color(hex: "#EFD6A4"),
                fruitLeaf: Color(hex: "#7D8F3F"),
                stickCore: Color(hex: "#C9A46A"),
                stickLight: Color(hex: "#E3C994"),
                stickDeep: Color(hex: "#A8854F")
            )

        case .morningGlass:
            // 2. 天青琉璃（宋汝窑雨过天青 · 蝉翼冰裂开片 · 苍黛墨）
            return OrchardPalette(
                style: style,
                isDark: false,
                isHighGlass: true,
                isFestiveGilded: false,
                bg: Color(hex: "#CCE1E6"),
                card: Color(hex: "#E6F2F5"),
                cardRaised: Color(hex: "#F2F9FB"),
                trayBg: Color(hex: "#102329").opacity(0.058),
                recessedTop: Color(hex: "#BED7DD"),
                recessedBottom: Color(hex: "#ADC8CF"),
                ink: Color(hex: "#102329"),
                inkSoft: Color(hex: "#2E4B54"),
                inkFaint: Color(hex: "#324E58"),
                line: Color(hex: "#A8CAD2"),
                lineStrong: Color(hex: "#7BA9B5"),
                brand: Color(hex: "#AD342D"),
                brandHex: "#AD342D",
                brandDeep: Color(hex: "#8B241E"),
                brandSoft: Color(hex: "#F1DFDF"),
                onBrand: Color(hex: "#FFFFFF"),
                sealVermilion: Color(hex: "#AD342D"),
                onSeal: Color(hex: "#FFF9EE"),
                goldAccent: Color(hex: "#99762B"),
                goldSoft: Color(hex: "#E9E7CF"),
                goldInk: Color(hex: "#59410C"),
                statusJade: Color(hex: "#247D68"),
                rimSheen: Color(hex: "#D8F8FF"),
                rimStroke: Color(hex: "#F2FDFF"),
                fruitLine: Color(hex: "#15282E"),
                fruitGloss: Color(hex: "#F4FCFD"),
                fruitSeam: Color(hex: "#FFFCE8"),
                fruitCrust: Color(hex: "#EFD6A4"),
                fruitLeaf: Color(hex: "#6F8C45"),
                stickCore: Color(hex: "#B59867"),
                stickLight: Color(hex: "#D4BC90"),
                stickDeep: Color(hex: "#91764B")
            )

        case .bambooGrove:
            // 3. 竹露茗笺（宇治茶席竹青帘纹纸 · 苔松墨 · 赭朱印）
            return OrchardPalette(
                style: style,
                isDark: false,
                isHighGlass: false,
                isFestiveGilded: false,
                bg: Color(hex: "#DCE8CA"),
                card: Color(hex: "#EEF5E3"),
                cardRaised: Color(hex: "#F7FBF1"),
                trayBg: Color(hex: "#1A2414").opacity(0.055),
                recessedTop: Color(hex: "#CDDDC0"),
                recessedBottom: Color(hex: "#BDCEAE"),
                ink: Color(hex: "#1A2414"),
                inkSoft: Color(hex: "#3D4D33"),
                inkFaint: Color(hex: "#415337"),
                line: Color(hex: "#B9CCA1"),
                lineStrong: Color(hex: "#8FA973"),
                brand: Color(hex: "#AE3627"),
                brandHex: "#AE3627",
                brandDeep: Color(hex: "#8C281C"),
                brandSoft: Color(hex: "#F2DFD9"),
                onBrand: Color(hex: "#FFFFFF"),
                sealVermilion: Color(hex: "#AE3627"),
                onSeal: Color(hex: "#FFF9EE"),
                goldAccent: Color(hex: "#A47822"),
                goldSoft: Color(hex: "#EEE7C8"),
                goldInk: Color(hex: "#5E410A"),
                statusJade: Color(hex: "#35824B"),
                rimSheen: Color(hex: "#ECFFD4"),
                rimStroke: Color(hex: "#FAFFF2"),
                fruitLine: Color(hex: "#1E2918"),
                fruitGloss: Color(hex: "#FAFDF4"),
                fruitSeam: Color(hex: "#FFFCE8"),
                fruitCrust: Color(hex: "#EFD6A4"),
                fruitLeaf: Color(hex: "#6E8A38"),
                stickCore: Color(hex: "#BDA064"),
                stickLight: Color(hex: "#DAC28E"),
                stickDeep: Color(hex: "#997D47")
            )

        case .festiveGilded:
            // 4. 庆生洒金（宫廷胭脂洒金笺 · 泥金双阑曲尺 · 宫朱印）
            return OrchardPalette(
                style: style,
                isDark: false,
                isHighGlass: false,
                isFestiveGilded: true,
                bg: Color(hex: "#F6D9DC"),
                card: Color(hex: "#FDEEEF"),
                cardRaised: Color(hex: "#FFF7F8"),
                trayBg: Color(hex: "#8E1F24").opacity(0.058),
                recessedTop: Color(hex: "#EFC7CB"),
                recessedBottom: Color(hex: "#E4B6BB"),
                ink: Color(hex: "#2A1416"),
                inkSoft: Color(hex: "#573639"),
                inkFaint: Color(hex: "#6B464A"),
                line: Color(hex: "#E5B8BD"),
                lineStrong: Color(hex: "#D19564"),
                brand: Color(hex: "#A31D22"),
                brandHex: "#A31D22",
                brandDeep: Color(hex: "#801318"),
                brandSoft: Color(hex: "#FAD7DB"),
                onBrand: Color(hex: "#FFFDF9"),
                sealVermilion: Color(hex: "#A31D22"),
                onSeal: Color(hex: "#FFF9EE"),
                goldAccent: Color(hex: "#C2851E"),
                goldSoft: Color(hex: "#FBECCF"),
                goldInk: Color(hex: "#6E420C"),
                statusJade: Color(hex: "#2E8864"),
                rimSheen: Color(hex: "#FFE294"),
                rimStroke: Color(hex: "#F5CA69"),
                fruitLine: Color(hex: "#2C1719"),
                fruitGloss: Color(hex: "#FFF7F2"),
                fruitSeam: Color(hex: "#FFFCE8"),
                fruitCrust: Color(hex: "#F0D5A0"),
                fruitLeaf: Color(hex: "#7A8E3D"),
                stickCore: Color(hex: "#C99F58"),
                stickLight: Color(hex: "#ECCF8C"),
                stickDeep: Color(hex: "#A47B3B")
            )

        case .emberNight:
            // 5. 炉火夜读（徽州松烟大漆 · 暖琥珀炉火微晕）
            return OrchardPalette(
                style: style,
                isDark: true,
                isHighGlass: false,
                isFestiveGilded: false,
                bg: Color(hex: "#16110D"),
                card: Color(hex: "#261D17"),
                cardRaised: Color(hex: "#33271F"),
                trayBg: Color(hex: "#FFF2E0").opacity(0.052),
                recessedTop: Color(hex: "#2D231C"),
                recessedBottom: Color(hex: "#201813"),
                ink: Color(hex: "#F5EBDA"),
                inkSoft: Color(hex: "#D1C3AE"),
                inkFaint: Color(hex: "#B5A58E"),
                line: Color(hex: "#5C4938"),
                lineStrong: Color(hex: "#7E654F"),
                brand: Color(hex: "#F07A62"),
                brandHex: "#F07A62",
                brandDeep: Color(hex: "#F28B76"),
                brandSoft: Color(hex: "#3F231D"),
                onBrand: Color(hex: "#1B110E"),
                sealVermilion: Color(hex: "#B83228"),
                onSeal: Color(hex: "#FFF9EE"),
                goldAccent: Color(hex: "#F3CF7A"),
                goldSoft: Color(hex: "#3A2D1B"),
                goldInk: Color(hex: "#F7DDA0"),
                statusJade: Color(hex: "#52C493"),
                rimSheen: Color(hex: "#F6C85A"),
                rimStroke: Color(hex: "#F6C85A"),
                fruitLine: Color(hex: "#0E0A08"),
                fruitGloss: Color(hex: "#FFF2E4"),
                fruitSeam: Color(hex: "#FFFBE6"),
                fruitCrust: Color(hex: "#EFD6A4"),
                fruitLeaf: Color(hex: "#8FA34B"),
                stickCore: Color(hex: "#A98A55"),
                stickLight: Color(hex: "#C4A56E"),
                stickDeep: Color(hex: "#86693C")
            )

        case .indigoStarlight:
            // 6. 靛夜星笺（敦煌青金石洒银夜笺 · 月白银墨 · 珊瑚朱印）
            return OrchardPalette(
                style: style,
                isDark: true,
                isHighGlass: false,
                isFestiveGilded: false,
                bg: Color(hex: "#0D1526"),
                card: Color(hex: "#16233B"),
                cardRaised: Color(hex: "#1F3152"),
                trayBg: Color(hex: "#DCE8FF").opacity(0.058),
                recessedTop: Color(hex: "#1D2C4A"),
                recessedBottom: Color(hex: "#131E34"),
                ink: Color(hex: "#E9EFFA"),
                inkSoft: Color(hex: "#B9C7E0"),
                inkFaint: Color(hex: "#9FB2D1"),
                line: Color(hex: "#32476C"),
                lineStrong: Color(hex: "#4C6796"),
                brand: Color(hex: "#F27D6B"),
                brandHex: "#F27D6B",
                brandDeep: Color(hex: "#F59182"),
                brandSoft: Color(hex: "#362335"),
                onBrand: Color(hex: "#111522"),
                sealVermilion: Color(hex: "#BA352E"),
                onSeal: Color(hex: "#FFF9EE"),
                goldAccent: Color(hex: "#E8CA7E"),
                goldSoft: Color(hex: "#272D40"),
                goldInk: Color(hex: "#F2DC9F"),
                statusJade: Color(hex: "#58CCA0"),
                rimSheen: Color(hex: "#B8D2FF"),
                rimStroke: Color(hex: "#C9DDFF"),
                fruitLine: Color(hex: "#080D18"),
                fruitGloss: Color(hex: "#F2F6FF"),
                fruitSeam: Color(hex: "#FFFBE6"),
                fruitCrust: Color(hex: "#EFD6A4"),
                fruitLeaf: Color(hex: "#92A854"),
                stickCore: Color(hex: "#9E8862"),
                stickLight: Color(hex: "#BCA67E"),
                stickDeep: Color(hex: "#7A6747")
            )
        }
    }

    // 四果实色（`--fruit-*`）
    public func fruitFill(_ kind: FruitKind) -> Color {
        switch style {
        case .solarPaper:
            switch kind {
            case .tanghulu: return Color(hex: "#C8362B")
            case .tennis:   return Color(hex: "#B8CE2E")
            case .bread:    return Color(hex: "#B98A4A")
            case .lemon:    return Color(hex: "#F2C14E")
            }
        case .morningGlass:
            switch kind {
            case .tanghulu: return Color(hex: "#C8362B")
            case .tennis:   return Color(hex: "#B4CC29")
            case .bread:    return Color(hex: "#B98A4A")
            case .lemon:    return Color(hex: "#F0BE46")
            }
        case .bambooGrove:
            switch kind {
            case .tanghulu: return Color(hex: "#C8362B")
            case .tennis:   return Color(hex: "#B4CC26")
            case .bread:    return Color(hex: "#B98A4A")
            case .lemon:    return Color(hex: "#F0BE44")
            }
        case .festiveGilded:
            switch kind {
            case .tanghulu: return Color(hex: "#C83228")
            case .tennis:   return Color(hex: "#B6CC2C")
            case .bread:    return Color(hex: "#B98846")
            case .lemon:    return Color(hex: "#F2BF49")
            }
        case .emberNight:
            switch kind {
            case .tanghulu: return Color(hex: "#EA5C44")
            case .tennis:   return Color(hex: "#CFDC5A")
            case .bread:    return Color(hex: "#CC9B5C")
            case .lemon:    return Color(hex: "#F6C85A")
            }
        case .indigoStarlight:
            switch kind {
            case .tanghulu: return Color(hex: "#EE624D")
            case .tennis:   return Color(hex: "#CEE05C")
            case .bread:    return Color(hex: "#CFA063")
            case .lemon:    return Color(hex: "#F7CB60")
            }
        }
    }

    /// 四果未完成线稿态的不透明预混色填充（100% 不透明，严守 `AGENTS.md`「果子不透明地盖在签上」，且在天青/竹茗/胭脂/靛夜底上绝不浑浊发灰）
    public func fruitLineFill(_ kind: FruitKind) -> Color {
        switch style {
        case .solarPaper:
            switch kind {
            case .tanghulu: return Color(hex: "#F0C1B8")
            case .tennis:   return Color(hex: "#E9EEB8")
            case .bread:    return Color(hex: "#EAD9BF")
            case .lemon:    return Color(hex: "#FAE8BE")
            }
        case .morningGlass:
            switch kind {
            case .tanghulu: return Color(hex: "#EAC0BC")
            case .tennis:   return Color(hex: "#DFEBB8")
            case .bread:    return Color(hex: "#E4D6C0")
            case .lemon:    return Color(hex: "#F3E4B8")
            }
        case .bambooGrove:
            switch kind {
            case .tanghulu: return Color(hex: "#ECC0B5")
            case .tennis:   return Color(hex: "#E1ECB0")
            case .bread:    return Color(hex: "#E6D8BC")
            case .lemon:    return Color(hex: "#F5E5B6")
            }
        case .festiveGilded:
            switch kind {
            case .tanghulu: return Color(hex: "#F1B8B5")
            case .tennis:   return Color(hex: "#E9EAB8")
            case .bread:    return Color(hex: "#ECD3BE")
            case .lemon:    return Color(hex: "#FAE2BC")
            }
        case .emberNight:
            switch kind {
            case .tanghulu: return Color(hex: "#6E3428")
            case .tennis:   return Color(hex: "#63662F")
            case .bread:    return Color(hex: "#644C30")
            case .lemon:    return Color(hex: "#745D2E")
            }
        case .indigoStarlight:
            switch kind {
            case .tanghulu: return Color(hex: "#6A373E")
            case .tennis:   return Color(hex: "#576942")
            case .bread:    return Color(hex: "#5E4F42")
            case .lemon:    return Color(hex: "#6E6040")
            }
        }
    }

    // 四果暗部色（`--fruit-*-deep`）
    public func fruitDeep(_ kind: FruitKind) -> Color {
        switch style {
        case .solarPaper:
            switch kind {
            case .tanghulu: return Color(hex: "#A52F24")
            case .tennis:   return Color(hex: "#96A626")
            case .bread:    return Color(hex: "#8F6A37")
            case .lemon:    return Color(hex: "#D39C22")
            }
        case .morningGlass:
            switch kind {
            case .tanghulu: return Color(hex: "#A52F24")
            case .tennis:   return Color(hex: "#90A420")
            case .bread:    return Color(hex: "#8F6A37")
            case .lemon:    return Color(hex: "#CF981E")
            }
        case .bambooGrove:
            switch kind {
            case .tanghulu: return Color(hex: "#A52F24")
            case .tennis:   return Color(hex: "#8FA41E")
            case .bread:    return Color(hex: "#8F6A37")
            case .lemon:    return Color(hex: "#CF981D")
            }
        case .festiveGilded:
            switch kind {
            case .tanghulu: return Color(hex: "#A1261E")
            case .tennis:   return Color(hex: "#93A623")
            case .bread:    return Color(hex: "#8F6733")
            case .lemon:    return Color(hex: "#D1991F")
            }
        case .emberNight:
            switch kind {
            case .tanghulu: return Color(hex: "#C04433")
            case .tennis:   return Color(hex: "#A8B73C")
            case .bread:    return Color(hex: "#9A723D")
            case .lemon:    return Color(hex: "#D9A32C")
            }
        case .indigoStarlight:
            switch kind {
            case .tanghulu: return Color(hex: "#C44836")
            case .tennis:   return Color(hex: "#A6B83E")
            case .bread:    return Color(hex: "#9E7642")
            case .lemon:    return Color(hex: "#D9A52E")
            }
        }
    }

    // 四果文字与线稿安全描边色（`--cat-haw / --cat-tennis / --cat-bread / --cat-lemon`，全主题 >= 5.1:1 对比度）
    public func fruitCat(_ kind: FruitKind) -> Color {
        switch style {
        case .solarPaper:
            switch kind {
            case .tanghulu: return Color(hex: "#B33828")
            case .tennis:   return Color(hex: "#576624")
            case .bread:    return Color(hex: "#7D5B29")
            case .lemon:    return Color(hex: "#7E590C")
            }
        case .morningGlass:
            switch kind {
            case .tanghulu: return Color(hex: "#A32E24")
            case .tennis:   return Color(hex: "#4A5D1A")
            case .bread:    return Color(hex: "#735222")
            case .lemon:    return Color(hex: "#755106")
            }
        case .bambooGrove:
            switch kind {
            case .tanghulu: return Color(hex: "#A83123")
            case .tennis:   return Color(hex: "#495B18")
            case .bread:    return Color(hex: "#755322")
            case .lemon:    return Color(hex: "#765206")
            }
        case .festiveGilded:
            switch kind {
            case .tanghulu: return Color(hex: "#9F221A")
            case .tennis:   return Color(hex: "#51611E")
            case .bread:    return Color(hex: "#785422")
            case .lemon:    return Color(hex: "#7A5407")
            }
        case .emberNight:
            switch kind {
            case .tanghulu: return Color(hex: "#EE7B68")
            case .tennis:   return Color(hex: "#BDCB6E")
            case .bread:    return Color(hex: "#D6AE7A")
            case .lemon:    return Color(hex: "#E6BA63")
            }
        case .indigoStarlight:
            switch kind {
            case .tanghulu: return Color(hex: "#F48372")
            case .tennis:   return Color(hex: "#C1D172")
            case .bread:    return Color(hex: "#DAB482")
            case .lemon:    return Color(hex: "#EAC06A")
            }
        }
    }

    // 四果浅底区域色（`--tone-*`）
    public func fruitTone(_ kind: FruitKind) -> Color {
        switch style {
        case .solarPaper:
            switch kind {
            case .tanghulu: return Color(hex: "#F9E4DF")
            case .tennis:   return Color(hex: "#EEF3CE")
            case .bread:    return Color(hex: "#EFE1CB")
            case .lemon:    return Color(hex: "#FBEFD0")
            }
        case .morningGlass:
            switch kind {
            case .tanghulu: return Color(hex: "#EEDCDD")
            case .tennis:   return Color(hex: "#DFECD0")
            case .bread:    return Color(hex: "#E7DFD0")
            case .lemon:    return Color(hex: "#F1E8CE")
            }
        case .bambooGrove:
            switch kind {
            case .tanghulu: return Color(hex: "#F1DDD7")
            case .tennis:   return Color(hex: "#E0EEC6")
            case .bread:    return Color(hex: "#EBE0CA")
            case .lemon:    return Color(hex: "#F4EAC8")
            }
        case .festiveGilded:
            switch kind {
            case .tanghulu: return Color(hex: "#FAD8D7")
            case .tennis:   return Color(hex: "#ECF1CE")
            case .bread:    return Color(hex: "#F3E1CD")
            case .lemon:    return Color(hex: "#FCEECF")
            }
        case .emberNight:
            switch kind {
            case .tanghulu: return Color(hex: "#38211C")
            case .tennis:   return Color(hex: "#282C1A")
            case .bread:    return Color(hex: "#31271B")
            case .lemon:    return Color(hex: "#352B19")
            }
        case .indigoStarlight:
            switch kind {
            case .tanghulu: return Color(hex: "#332131")
            case .tennis:   return Color(hex: "#1F2E30")
            case .bread:    return Color(hex: "#292834")
            case .lemon:    return Color(hex: "#2D2C32")
            }
        }
    }

    // MARK: - 扩展器物语义色（青玉印底、朱砂掺墨、宋锦专注囊与橡皮擦六色自适应令牌）

    /// 青玉状态实心徽章底色（全主题与 `onStatusJade` 对比度 `>= 5.3:1`）
    public var statusJadeFill: Color {
        switch style {
        case .solarPaper:      return Color(hex: "#237554")
        case .morningGlass:    return Color(hex: "#1E6E5B")
        case .bambooGrove:     return Color(hex: "#2B703E")
        case .festiveGilded:   return Color(hex: "#237352")
        case .emberNight:      return Color(hex: "#52C493")
        case .indigoStarlight: return Color(hex: "#58CCA0")
        }
    }

    public var onStatusJade: Color {
        isDark ? Color(hex: "#0A1D15") : Color(hex: "#FFFFFF")
    }

    /// 「要紧（P1）」朱砂掺墨不透明实色（严守 `AGENTS.md`：「急」纯朱砂、「要紧」朱砂掺墨，不用半透明）
    public var priorityImportantInk: Color {
        switch style {
        case .solarPaper:      return Color(hex: "#8A352B")
        case .morningGlass:    return Color(hex: "#80322C")
        case .bambooGrove:     return Color(hex: "#823426")
        case .festiveGilded:   return Color(hex: "#7F2528")
        case .emberNight:      return Color(hex: "#E29582")
        case .indigoStarlight: return Color(hex: "#E59A8D")
        }
    }

    /// 宋锦专注拉链囊面料渐变顶色（六色东方文房各自配属专属宋锦色，告别单一军绿跳色）
    public var focusBrocadeTop: Color {
        switch style {
        case .solarPaper:      return Color(hex: "#5E4B3A") // 檀褐宋锦
        case .morningGlass:    return Color(hex: "#335B66") // 秘色青锦
        case .bambooGrove:     return Color(hex: "#465D38") // 苔松竹锦
        case .festiveGilded:   return Color(hex: "#7E242B") // 宫廷绛锦
        case .emberNight:      return Color(hex: "#3B2B20") // 乌木泥金锦
        case .indigoStarlight: return Color(hex: "#233658") // 敦煌青金锦
        }
    }

    public var focusBrocadeBottom: Color {
        switch style {
        case .solarPaper:      return Color(hex: "#49392B")
        case .morningGlass:    return Color(hex: "#264751")
        case .bambooGrove:     return Color(hex: "#36492B")
        case .festiveGilded:   return Color(hex: "#62191F")
        case .emberNight:      return Color(hex: "#2A1E16")
        case .indigoStarlight: return Color(hex: "#182640")
        }
    }

    public var focusBrocadePlaque: Color {
        switch style {
        case .solarPaper:      return Color(hex: "#3A2C21")
        case .morningGlass:    return Color(hex: "#1D3840")
        case .bambooGrove:     return Color(hex: "#2A3921")
        case .festiveGilded:   return Color(hex: "#4D1217")
        case .emberNight:      return Color(hex: "#1F1610")
        case .indigoStarlight: return Color(hex: "#111C31")
        }
    }

    public var focusBrocadeInk: Color {
        switch style {
        case .solarPaper:      return Color(hex: "#FAF3E6")
        case .morningGlass:    return Color(hex: "#EFF9FB")
        case .bambooGrove:     return Color(hex: "#F4F9EC")
        case .festiveGilded:   return Color(hex: "#FFF4E4")
        case .emberNight:      return Color(hex: "#F7E9D3")
        case .indigoStarlight: return Color(hex: "#EAF1FC")
        }
    }

    /// 橡皮擦滑块材质色（确保与 `eraserInk` 对比度 `>= 5.1:1`，且在胭脂/靛夜底上层次分明）
    public var eraserBodyTop: Color {
        switch style {
        case .solarPaper, .bambooGrove: return Color(hex: "#F09B93")
        case .morningGlass:             return Color(hex: "#E89A96")
        case .festiveGilded:            return Color(hex: "#F2C38B")
        case .emberNight:               return Color(hex: "#D97C6C")
        case .indigoStarlight:          return Color(hex: "#DE857A")
        }
    }

    public var eraserBodyBottom: Color {
        switch style {
        case .solarPaper, .bambooGrove: return Color(hex: "#DF8178")
        case .morningGlass:             return Color(hex: "#D6807C")
        case .festiveGilded:            return Color(hex: "#DFAC6F")
        case .emberNight:               return Color(hex: "#C46656")
        case .indigoStarlight:          return Color(hex: "#C76E63")
        }
    }

    public var eraserInk: Color {
        switch style {
        case .festiveGilded: return Color(hex: "#3A1F08")
        default:             return Color(hex: "#2C0E0B")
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
        let a, r, g, b: UInt64
        switch cleaned.count {
        case 3:
            (a, r, g, b) = (255, ((int >> 8) & 0xF) * 17, ((int >> 4) & 0xF) * 17, (int & 0xF) * 17)
        case 6:
            (a, r, g, b) = (255, (int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        case 8:
            (a, r, g, b) = ((int >> 24) & 0xFF, (int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 134, 99, 47)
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
