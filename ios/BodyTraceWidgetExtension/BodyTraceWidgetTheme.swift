import SwiftUI
import WidgetKit

/// 小组件顶部粉彩渐变氛围枚举（严格对齐 `docs/design.md` §2.2 与 `BodyTraceTokens`）。
enum BodyTraceWidgetWash {
  case green
  case sage
  case yellow
  case peach
  case lavender
}

/// BodyTrace 极简写实贴纸手账风（v2）SwiftUI 设计令牌。
///
/// 遵守五条视觉铁律：
/// - 彻底去边框（零 `1px` 描边）；
/// - 顶部极淡马卡龙粉彩氛围晕染，自然融进浅色 `#F9F8F6` / 暗夜暖炭纸 `#141312`；
/// - 空气感无框圆润等宽数字（`.monospacedDigit()`）；
/// - `4pt` 极细圆角丝线进度条；
/// - 克制哑光深炭黑胶囊操作按钮。
struct BodyTraceWidgetPalette {
  let isDark: Bool

  let canvas: Color
  let card: Color
  let pill: Color
  let pillMuted: Color
  let inkPrimary: Color
  let inkSecondary: Color
  let inkMuted: Color
  let charcoal: Color
  let inkOnCharcoal: Color
  let sage: Color
  let sageSoft: Color
  let honey: Color
  let peach: Color
  let lavender: Color
  let coral: Color

  init(colorScheme: ColorScheme) {
    let dark = (colorScheme == .dark)
    self.isDark = dark
    if dark {
      canvas = Color(hex: 0x141312)
      card = Color(hex: 0x1E1C1A)
      pill = Color(hex: 0x2A2724)
      pillMuted = Color(hex: 0x35312D)
      inkPrimary = Color(hex: 0xF2EFEA)
      inkSecondary = Color(hex: 0xAEA8A0)
      inkMuted = Color(hex: 0x8A847C)
      charcoal = Color(hex: 0xF2EFEA)
      inkOnCharcoal = Color(hex: 0x1A1917)
      sage = Color(hex: 0x82B96D)
      sageSoft = Color(hex: 0x222E1F)
      honey = Color(hex: 0xEBC878)
      peach = Color(hex: 0xE79272)
      lavender = Color(hex: 0xA998DC)
      coral = Color(hex: 0xE0766A)
    } else {
      canvas = Color(hex: 0xF9F8F6)
      card = Color(hex: 0xFFFFFF)
      pill = Color(hex: 0xF3F1ED)
      pillMuted = Color(hex: 0xEAE9E6)
      inkPrimary = Color(hex: 0x262422)
      inkSecondary = Color(hex: 0x6B6760)
      inkMuted = Color(hex: 0xA29E97)
      charcoal = Color(hex: 0x1E1D1B)
      inkOnCharcoal = Color(hex: 0xFFFFFF)
      sage = Color(hex: 0x689E54)
      sageSoft = Color(hex: 0xEEF6E6)
      honey = Color(hex: 0xE5C272)
      peach = Color(hex: 0xD97E5C)
      lavender = Color(hex: 0x8B79C2)
      coral = Color(hex: 0xC85A4E)
    }
  }

  /// 生成与主应用一致的 `0% -> 28% -> 56% -> 100%` 顶部极淡氛围线性渐变。
  func ambientGradient(_ wash: BodyTraceWidgetWash) -> LinearGradient {
    let top: Color
    let mid: Color
    if isDark {
      switch wash {
      case .green:
        top = Color(hex: 0x1B261B)
        mid = Color(hex: 0x171D17)
      case .sage:
        top = Color(hex: 0x1A241A)
        mid = Color(hex: 0x171C17)
      case .yellow:
        top = Color(hex: 0x282216)
        mid = Color(hex: 0x1D1A14)
      case .peach:
        top = Color(hex: 0x291D19)
        mid = Color(hex: 0x1E1815)
      case .lavender:
        top = Color(hex: 0x221D2B)
        mid = Color(hex: 0x1B181F)
      }
    } else {
      switch wash {
      case .green:
        top = Color(hex: 0xEAF6DE)
        mid = Color(hex: 0xF4F9EE)
      case .sage:
        top = Color(hex: 0xE8F4E7)
        mid = Color(hex: 0xF3F8F2)
      case .yellow:
        top = Color(hex: 0xFFF2CF)
        mid = Color(hex: 0xFDF8EA)
      case .peach:
        top = Color(hex: 0xFDE8DC)
        mid = Color(hex: 0xFDF4EE)
      case .lavender:
        top = Color(hex: 0xEFEAFA)
        mid = Color(hex: 0xF6F4FB)
      }
    }
    return LinearGradient(
      stops: [
        .init(color: top, location: 0.0),
        .init(color: mid, location: 0.28),
        .init(color: canvas, location: 0.58),
        .init(color: canvas, location: 1.0),
      ],
      startPoint: .top,
      endPoint: .bottom
    )
  }

  /// 暖金柔底胶囊色（用于热量盈余等非焦虑提醒）。
  var honeySoft: Color {
    isDark ? Color(hex: 0x2D2618) : Color(hex: 0xFBF3DE)
  }

  /// 蜜桃柔底胶囊色（用于饭搭子提醒纸条与晚餐高亮）。
  var peachSoft: Color {
    isDark ? Color(hex: 0x2D221D) : Color(hex: 0xFDEFE7)
  }

  /// 卡片内 1pt 极细发丝分隔线。
  var hairline: Color {
    isDark ? Color(hex: 0x2D2A27) : Color(hex: 0xF1EFEA)
  }
}

extension Color {
  init(hex: UInt32, opacity: Double = 1.0) {
    let red = Double((hex >> 16) & 0xFF) / 255.0
    let green = Double((hex >> 8) & 0xFF) / 255.0
    let blue = Double(hex & 0xFF) / 255.0
    self.init(.sRGB, red: red, green: green, blue: blue, opacity: opacity)
  }
}

// MARK: - 跨 iOS 16 ~ iOS 18+ 容器背景与边距无告警适配

extension View {
  /// 为桌面小组件卡片铺设氛围渐变背景：iOS 17+ 走 `containerBackground`，iOS 16 自动回退至内边距 + 背景层。
  @ViewBuilder
  func bodyTraceSurfaceBackground(
    palette: BodyTraceWidgetPalette,
    wash: BodyTraceWidgetWash
  ) -> some View {
    if #available(iOSApplicationExtension 17.0, *) {
      self.containerBackground(for: .widget) {
        palette.ambientGradient(wash)
      }
    } else {
      self
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.ambientGradient(wash))
    }
  }

  /// 锁屏小组件透明背景容器适配，消除 iOS 17+ WidgetKit 容器告警。
  @ViewBuilder
  func bodyTraceLockScreenBackground() -> some View {
    if #available(iOSApplicationExtension 17.0, *) {
      self.containerBackground(for: .widget) {
        Color.clear
      }
    } else {
      self
    }
  }
}

// MARK: - 可复用无框微型视觉组件

/// `4pt` 极细圆角丝线进度条（遵循 `docs/design.md` 拒绝厚重粗条）。
struct BodyTraceSilkProgressBar: View {
  let progress: Double
  let trackColor: Color
  let fillColor: Color

  var body: some View {
    GeometryReader { proxy in
      let clamped = min(max(progress, 0.0), 1.0)
      ZStack(alignment: .leading) {
        Capsule()
          .fill(trackColor)
          .frame(height: 4)
        if clamped > 0 {
          Capsule()
            .fill(fillColor)
            .frame(width: max(6, proxy.size.width * clamped), height: 4)
        }
      }
    }
    .frame(height: 4)
  }
}

/// 未登录或会话已清场时的温和空白引导视图。
struct BodyTraceUnauthenticatedCardView: View {
  let title: String
  let palette: BodyTraceWidgetPalette

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 4) {
        Text(title)
          .font(.system(size: 11, weight: .medium))
          .foregroundColor(palette.inkMuted)
        Spacer(minLength: 0)
        Text("✦")
          .font(.system(size: 10))
          .foregroundColor(palette.honey.opacity(0.75))
      }
      Spacer(minLength: 0)
      Text("轻点打开 BodyTrace")
        .font(.system(size: 14, weight: .semibold, design: .rounded))
        .foregroundColor(palette.inkPrimary)
        .lineLimit(2)
      Text("记录今日食光与身体节律")
        .font(.system(size: 11, weight: .regular))
        .foregroundColor(palette.inkMuted)
        .lineLimit(1)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
  }
}
