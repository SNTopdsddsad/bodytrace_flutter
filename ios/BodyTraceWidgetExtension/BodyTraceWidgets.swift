import SwiftUI
import WidgetKit

/// BodyTrace 小组件套件入口（共 4 类主题、6 张桌面与锁屏卡片）。
@main
struct BodyTraceWidgetBundle: WidgetBundle {
  var body: some Widget {
    BodyTraceJournalWidget()
    BodyTraceCalorieBalanceWidget()
    BodyTraceSupplementWidget()
    BodyTraceLockScreenWidget()
    // TODO(Phase 2): BodyTraceBuddyCheckInWidget() —— 预留双人搭子打卡桌面小组件插槽
  }
}

// MARK: - 1. 今日食光小组件（Small + Medium，共 2 张卡片）

struct BodyTraceJournalWidget: Widget {
  let kind: String = "BodyTraceJournalWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: BodyTraceTimelineProvider()) { entry in
      BodyTraceJournalWidgetView(entry: entry)
    }
    .configurationDisplayName("今日食光")
    .description("一眼查看今日剩余热量、三大营养素与补剂打卡进度，支持一键拍记。")
    .supportedFamilies([.systemSmall, .systemMedium])
  }
}

private struct BodyTraceJournalWidgetView: View {
  @Environment(\.widgetFamily) private var family
  @Environment(\.colorScheme) private var colorScheme
  let entry: BodyTraceWidgetEntry

  var body: some View {
    let palette = BodyTraceWidgetPalette(colorScheme: colorScheme)
    Group {
      if !entry.snapshot.isAuthenticated {
        BodyTraceUnauthenticatedCardView(title: "今日食光", palette: palette)
      } else if family == .systemMedium {
        mediumContent(palette: palette, data: entry.snapshot)
      } else {
        smallContent(palette: palette, data: entry.snapshot)
      }
    }
    .widgetURL(URL(string: "bodytrace://journal"))
    .bodyTraceSurfaceBackground(palette: palette, wash: .green)
  }

  private func smallContent(palette: BodyTraceWidgetPalette, data: BodyTraceWidgetSnapshot) -> some View {
    let isOver = data.remainingKcal < 0
    let displayKcal = abs(data.remainingKcal)
    return VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 4) {
        Text("今日食光")
          .font(.system(size: 11, weight: .medium))
          .foregroundColor(palette.inkSecondary)
        Spacer(minLength: 0)
        Text(isOver ? "超出" : "剩余")
          .font(.system(size: 10, weight: .medium))
          .foregroundColor(isOver ? palette.coral : palette.sage)
      }

      Spacer(minLength: 2)

      HStack(alignment: .firstTextBaseline, spacing: 3) {
        Text("\(displayKcal)")
          .font(.system(size: 30, weight: .bold, design: .rounded))
          .monospacedDigit()
          .foregroundColor(isOver ? palette.coral : palette.inkPrimary)
          .minimumScaleFactor(0.72)
          .lineLimit(1)
        Text("kcal")
          .font(.system(size: 11, weight: .regular))
          .foregroundColor(palette.inkMuted)
      }

      BodyTraceSilkProgressBar(
        progress: data.calorieProgress,
        trackColor: palette.pillMuted,
        fillColor: isOver ? palette.coral : palette.sage
      )

      Spacer(minLength: 2)

      if data.isMidnightReset {
        Text("新的一天 · 轻点记录第一餐")
          .font(.system(size: 10, weight: .medium))
          .foregroundColor(palette.inkSecondary)
          .lineLimit(1)
          .minimumScaleFactor(0.85)
      } else if data.supplementPlanned > 0 {
        HStack(spacing: 5) {
          Circle()
            .fill(palette.honey)
            .frame(width: 5, height: 5)
          Text("补剂 \(data.supplementDone)/\(data.supplementPlanned)")
            .font(.system(size: 11, weight: .medium))
            .monospacedDigit()
            .foregroundColor(palette.inkSecondary)
            .lineLimit(1)
        }
      } else {
        Text("已摄入 \(data.consumedKcal) / \(data.goalKcal)")
          .font(.system(size: 10, weight: .regular))
          .monospacedDigit()
          .foregroundColor(palette.inkMuted)
          .lineLimit(1)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
  }

  private func mediumContent(palette: BodyTraceWidgetPalette, data: BodyTraceWidgetSnapshot) -> some View {
    let isOver = data.remainingKcal < 0
    let displayKcal = abs(data.remainingKcal)
    return HStack(spacing: 14) {
      // 左栏：核心剩余热量数字 + 4pt 鼠尾草丝线 + 空气感三列宏量营养素
      VStack(alignment: .leading, spacing: 6) {
        HStack(spacing: 6) {
          Text("今日食光")
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(palette.inkSecondary)
          Text(isOver ? "超出目标" : "剩余热量")
            .font(.system(size: 10, weight: .regular))
            .foregroundColor(isOver ? palette.coral : palette.inkMuted)
        }

        HStack(alignment: .firstTextBaseline, spacing: 4) {
          Text("\(displayKcal)")
            .font(.system(size: 31, weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundColor(isOver ? palette.coral : palette.inkPrimary)
            .minimumScaleFactor(0.75)
            .lineLimit(1)
          Text("kcal")
            .font(.system(size: 12, weight: .regular))
            .foregroundColor(palette.inkMuted)
        }

        BodyTraceSilkProgressBar(
          progress: data.calorieProgress,
          trackColor: palette.pillMuted,
          fillColor: isOver ? palette.coral : palette.sage
        )

        Spacer(minLength: 2)

        if data.isMidnightReset {
          Text("新的一天 · 轻点记录第一餐")
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(palette.inkSecondary)
            .lineLimit(1)
        } else {
          HStack(spacing: 12) {
            macroPill(label: "碳水", grams: data.carbsG, dot: palette.honey, palette: palette)
            macroPill(label: "蛋白", grams: data.proteinG, dot: palette.sage, palette: palette)
            macroPill(label: "脂肪", grams: data.fatG, dot: palette.peach, palette: palette)
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)

      // 右栏：哑光深炭黑 `+ 拍记` 直达胶囊 + 补剂节律与热量差/体重副标
      VStack(alignment: .trailing, spacing: 8) {
        Link(destination: URL(string: "bodytrace://capture")!) {
          HStack(spacing: 4) {
            Text("+")
              .font(.system(size: 13, weight: .bold, design: .rounded))
            Text("拍记")
              .font(.system(size: 12, weight: .semibold))
          }
          .foregroundColor(palette.inkOnCharcoal)
          .padding(.horizontal, 12)
          .padding(.vertical, 6)
          .background(Capsule().fill(palette.charcoal))
        }

        Spacer(minLength: 0)

        VStack(alignment: .trailing, spacing: 5) {
          if data.supplementPlanned > 0 {
            HStack(spacing: 4) {
              Circle()
                .fill(palette.honey)
                .frame(width: 5, height: 5)
              Text("补剂 \(data.supplementDone)/\(data.supplementPlanned)")
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .foregroundColor(palette.inkPrimary)
            }
          }

          if let secondaryTag = mediumSecondaryTag(data: data) {
            Text(secondaryTag.text)
              .font(.system(size: 10, weight: .medium))
              .monospacedDigit()
              .foregroundColor(secondaryTag.isWarm ? palette.peach : palette.sage)
              .padding(.horizontal, 8)
              .padding(.vertical, 3)
              .background(
                Capsule().fill(secondaryTag.isWarm ? palette.honeySoft : palette.sageSoft)
              )
              .lineLimit(1)
          }
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private func macroPill(
    label: String,
    grams: Double,
    dot: Color,
    palette: BodyTraceWidgetPalette
  ) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack(spacing: 3) {
        Circle()
          .fill(dot)
          .frame(width: 4, height: 4)
        Text(label)
          .font(.system(size: 10, weight: .regular))
          .foregroundColor(palette.inkMuted)
      }
      Text("\(Int(grams.rounded()))g")
        .font(.system(size: 13, weight: .semibold, design: .rounded))
        .monospacedDigit()
        .foregroundColor(palette.inkPrimary)
        .lineLimit(1)
    }
  }

  private func mediumSecondaryTag(
    data: BodyTraceWidgetSnapshot
  ) -> (text: String, isWarm: Bool)? {
    if data.hasCalorieBalance, let bal = data.calorieBalanceKcal {
      if bal < -50 {
        return ("缺口 \(abs(bal)) kcal", false)
      } else if bal > 50 {
        return ("盈余 +\(bal) kcal", true)
      } else {
        return ("热量平衡", false)
      }
    }
    if let weight = data.latestWeightKg, weight > 0 {
      return (String(format: "%.1f kg", weight), false)
    }
    return nil
  }
}

// MARK: - 2. 身体与每日热量差小组件（Small，1 张卡片）

struct BodyTraceCalorieBalanceWidget: Widget {
  let kind: String = "BodyTraceCalorieBalanceWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: BodyTraceTimelineProvider()) { entry in
      BodyTraceCalorieBalanceWidgetView(entry: entry)
    }
    .configurationDisplayName("身体与热量差")
    .description("结合饮食摄入与 Apple 健康消耗，追踪每日热量缺口与最新体重。")
    .supportedFamilies([.systemSmall])
  }
}

private struct BodyTraceCalorieBalanceWidgetView: View {
  @Environment(\.colorScheme) private var colorScheme
  let entry: BodyTraceWidgetEntry

  var body: some View {
    let palette = BodyTraceWidgetPalette(colorScheme: colorScheme)
    Group {
      if !entry.snapshot.isAuthenticated {
        BodyTraceUnauthenticatedCardView(title: "身体变化", palette: palette)
      } else if entry.snapshot.hasCalorieBalance, let balance = entry.snapshot.calorieBalanceKcal {
        calorieBalanceContent(palette: palette, data: entry.snapshot, balance: balance)
      } else {
        weightFallbackContent(palette: palette, data: entry.snapshot)
      }
    }
    .widgetURL(URL(string: "bodytrace://body"))
    .bodyTraceSurfaceBackground(palette: palette, wash: .sage)
  }

  private func calorieBalanceContent(
    palette: BodyTraceWidgetPalette,
    data: BodyTraceWidgetSnapshot,
    balance: Int
  ) -> some View {
    let isDeficit = balance < -50
    let isSurplus = balance > 50
    let badgeTitle = isDeficit ? "热量缺口" : (isSurplus ? "热量盈余" : "热量平衡")
    let formattedValue = balance > 0 ? "+\(balance)" : "\(balance)"

    return VStack(alignment: .leading, spacing: 6) {
      HStack {
        Text(badgeTitle)
          .font(.system(size: 10, weight: .semibold))
          .foregroundColor(isSurplus ? palette.peach : palette.sage)
          .padding(.horizontal, 8)
          .padding(.vertical, 3)
          .background(
            Capsule().fill(isSurplus ? palette.honeySoft : palette.sageSoft)
          )
        Spacer(minLength: 0)
      }

      Spacer(minLength: 2)

      HStack(alignment: .firstTextBaseline, spacing: 3) {
        Text(formattedValue)
          .font(.system(size: 28, weight: .bold, design: .rounded))
          .monospacedDigit()
          .foregroundColor(palette.inkPrimary)
          .minimumScaleFactor(0.72)
          .lineLimit(1)
        Text("kcal")
          .font(.system(size: 11, weight: .regular))
          .foregroundColor(palette.inkMuted)
      }

      Spacer(minLength: 2)

      VStack(alignment: .leading, spacing: 2) {
        if let weight = data.latestWeightKg, weight > 0 {
          Text(String(format: "体重 %.1f kg", weight))
            .font(.system(size: 11, weight: .medium))
            .monospacedDigit()
            .foregroundColor(palette.inkSecondary)
            .lineLimit(1)
        }
        Text(activityFooterText(data: data))
          .font(.system(size: 10, weight: .regular))
          .monospacedDigit()
          .foregroundColor(palette.inkMuted)
          .lineLimit(1)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
  }

  private func weightFallbackContent(
    palette: BodyTraceWidgetPalette,
    data: BodyTraceWidgetSnapshot
  ) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("身体变化")
        .font(.system(size: 11, weight: .medium))
        .foregroundColor(palette.inkSecondary)

      Spacer(minLength: 2)

      if let weight = data.latestWeightKg, weight > 0 {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
          Text(String(format: "%.1f", weight))
            .font(.system(size: 30, weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundColor(palette.inkPrimary)
            .minimumScaleFactor(0.75)
            .lineLimit(1)
          Text("kg")
            .font(.system(size: 12, weight: .regular))
            .foregroundColor(palette.inkMuted)
        }
      } else {
        Text("轻点记录体重")
          .font(.system(size: 16, weight: .semibold, design: .rounded))
          .foregroundColor(palette.inkPrimary)
      }

      Spacer(minLength: 2)

      if data.isMidnightReset {
        Text("新的一天 · 轻点记录今日体重")
          .font(.system(size: 10, weight: .medium))
          .foregroundColor(palette.inkSecondary)
          .lineLimit(1)
          .minimumScaleFactor(0.85)
      } else if let target = data.targetWeightKg, target > 0 {
        Text(String(format: "目标 %.1f kg", target))
          .font(.system(size: 11, weight: .regular))
          .monospacedDigit()
          .foregroundColor(palette.inkMuted)
          .lineLimit(1)
      } else {
        Text("关联健康可算每日热量差")
          .font(.system(size: 10, weight: .regular))
          .foregroundColor(palette.inkMuted)
          .lineLimit(1)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
  }

  private func activityFooterText(data: BodyTraceWidgetSnapshot) -> String {
    let active = data.activeBurnedKcal ?? 0
    let stepCount = data.steps ?? 0
    if stepCount > 0 && active > 0 {
      return "动态 \(active) kcal · \(stepCount) 步"
    } else if active > 0 {
      return "动态消耗 \(active) kcal"
    } else if stepCount > 0 {
      return "今日 \(stepCount) 步"
    }
    return "消耗 \(data.totalBurnedKcal ?? 0) kcal"
  }
}

// MARK: - 3. 每日补剂节律小组件（Small，1 张卡片）

struct BodyTraceSupplementWidget: Widget {
  let kind: String = "BodyTraceSupplementWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: BodyTraceTimelineProvider()) { entry in
      BodyTraceSupplementWidgetView(entry: entry)
    }
    .configurationDisplayName("每日补剂")
    .description("柔和跟进今日补剂打卡完成度与下一时段提醒。")
    .supportedFamilies([.systemSmall])
  }
}

private struct BodyTraceSupplementWidgetView: View {
  @Environment(\.colorScheme) private var colorScheme
  let entry: BodyTraceWidgetEntry

  var body: some View {
    let palette = BodyTraceWidgetPalette(colorScheme: colorScheme)
    Group {
      if !entry.snapshot.isAuthenticated {
        BodyTraceUnauthenticatedCardView(title: "每日补剂", palette: palette)
      } else {
        supplementContent(palette: palette, data: entry.snapshot)
      }
    }
    .widgetURL(URL(string: "bodytrace://supplements"))
    .bodyTraceSurfaceBackground(palette: palette, wash: .yellow)
  }

  private func supplementContent(
    palette: BodyTraceWidgetPalette,
    data: BodyTraceWidgetSnapshot
  ) -> some View {
    let allDone = data.supplementPlanned > 0 && data.supplementDone >= data.supplementPlanned
    return VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 5) {
        Text("今日补剂")
          .font(.system(size: 11, weight: .medium))
          .foregroundColor(palette.inkSecondary)
        Spacer(minLength: 0)
        Circle()
          .fill(allDone ? palette.sage : palette.lavender)
          .frame(width: 6, height: 6)
      }

      Spacer(minLength: 2)

      HStack(alignment: .firstTextBaseline, spacing: 2) {
        Text("\(data.supplementDone)")
          .font(.system(size: 30, weight: .bold, design: .rounded))
          .monospacedDigit()
          .foregroundColor(palette.inkPrimary)
        Text("/\(data.supplementPlanned)")
          .font(.system(size: 17, weight: .medium, design: .rounded))
          .monospacedDigit()
          .foregroundColor(palette.inkMuted)
      }

      BodyTraceSilkProgressBar(
        progress: data.supplementProgress,
        trackColor: palette.pillMuted,
        fillColor: allDone ? palette.sage : palette.honey
      )

      Spacer(minLength: 2)

      Text(supplementHintText(data: data, allDone: allDone))
        .font(.system(size: 11, weight: .medium))
        .foregroundColor(allDone ? palette.sage : palette.inkSecondary)
        .lineLimit(1)
        .minimumScaleFactor(0.82)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
  }

  private func supplementHintText(data: BodyTraceWidgetSnapshot, allDone: Bool) -> String {
    if data.isMidnightReset {
      return "新的一天 · 轻点开启今日打卡"
    }
    if data.supplementPlanned == 0 {
      return "轻点添加每日补剂清单"
    }
    if !data.nextSupplementHint.isEmpty {
      return data.nextSupplementHint
    }
    return allDone ? "今日计划已全部完成" : "轻点完成今日打卡"
  }
}

// MARK: - 4. 锁屏小组件（Circular + Rectangular，共 2 张卡片）

struct BodyTraceLockScreenWidget: Widget {
  let kind: String = "BodyTraceLockScreenWidget"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: BodyTraceTimelineProvider()) { entry in
      BodyTraceLockScreenWidgetView(entry: entry)
    }
    .configurationDisplayName("食光锁屏速览")
    .description("在锁屏界面随时查看今日剩余热量、补剂打卡与热量缺口。")
    .supportedFamilies([.accessoryCircular, .accessoryRectangular])
  }
}

private struct BodyTraceLockScreenWidgetView: View {
  @Environment(\.widgetFamily) private var family
  let entry: BodyTraceWidgetEntry

  var body: some View {
    Group {
      switch family {
      case .accessoryCircular:
        circularView(data: entry.snapshot)
      default:
        rectangularView(data: entry.snapshot)
      }
    }
    .widgetURL(URL(string: "bodytrace://journal"))
    .bodyTraceLockScreenBackground()
  }

  private func circularView(data: BodyTraceWidgetSnapshot) -> some View {
    Group {
      if !data.isAuthenticated {
        Gauge(value: 0.0) {
          Text("kcal")
        } currentValueLabel: {
          Text("BT")
            .font(.system(size: 13, weight: .bold, design: .rounded))
        }
        .gaugeStyle(.accessoryCircular)
      } else {
        Gauge(value: data.calorieProgress) {
          Text("kcal")
            .font(.system(size: 9, weight: .medium))
        } currentValueLabel: {
          Text("\(max(0, data.remainingKcal))")
            .font(.system(size: 13, weight: .bold, design: .rounded))
            .monospacedDigit()
            .minimumScaleFactor(0.65)
        }
        .gaugeStyle(.accessoryCircular)
      }
    }
  }

  private func rectangularView(data: BodyTraceWidgetSnapshot) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      if !data.isAuthenticated {
        Text("BodyTrace")
          .font(.system(size: 13, weight: .semibold, design: .rounded))
        Text("轻点打开 BodyTrace")
          .font(.system(size: 12, weight: .regular))
          .foregroundStyle(.secondary)
          .lineLimit(1)
      } else {
        let primaryLine = data.remainingKcal >= 0
          ? "剩余 \(data.remainingKcal) kcal"
          : "超出 \(abs(data.remainingKcal)) kcal"
        Text(primaryLine)
          .font(.system(size: 14, weight: .bold, design: .rounded))
          .monospacedDigit()
          .lineLimit(1)

        Text(rectangularSubtitle(data: data))
          .font(.system(size: 12, weight: .medium, design: .rounded))
          .monospacedDigit()
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  private func rectangularSubtitle(data: BodyTraceWidgetSnapshot) -> String {
    if data.isMidnightReset {
      return "新的一天 · 轻点记录第一餐"
    }
    let suppSegment = data.supplementPlanned > 0
      ? "补剂 \(data.supplementDone)/\(data.supplementPlanned)"
      : "目标 \(data.goalKcal) kcal"

    if data.hasCalorieBalance, let bal = data.calorieBalanceKcal {
      if bal < -50 {
        return "\(suppSegment) · 缺口 \(abs(bal)) kcal"
      } else if bal > 50 {
        return "\(suppSegment) · 盈余 +\(bal) kcal"
      } else {
        return "\(suppSegment) · 热量平衡"
      }
    }
    if let weight = data.latestWeightKg, weight > 0 {
      return String(format: "%@ · %.1f kg", suppSegment, weight)
    }
    return suppSegment
  }
}
