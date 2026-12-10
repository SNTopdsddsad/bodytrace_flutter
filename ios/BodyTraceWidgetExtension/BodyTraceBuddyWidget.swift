import AppIntents
import SwiftUI
import WidgetKit

/// 5. 饭搭子共享食光小组件（方案 A · 手账双栏明信片，支持 Medium + Large，共 2 张卡片）。
///
/// 视觉严格对齐 `docs/design.md` 五条铁律：
/// - 彻底去边框，靠顶部粉彩渐变 + 纯白浮卡 + 1pt 发丝分隔线建立呼吸感；
/// - 有餐照展示圆角实拍缩略图，关闭餐照或未拍照时自动无缝回退为写实白边食物贴纸；
/// - iOS 17+ 支持桌面原位点击「提醒 TA ✦」/ 底部 3 枚快捷胶囊直接发 APNs 提醒；iOS 16 自动降级深链。
struct BodyTraceBuddyWidget: Widget {
  let kind: String = BodyTraceBuddySharedStore.buddyWidgetKind

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: BodyTraceBuddyTimelineProvider()) { entry in
      BodyTraceBuddyWidgetView(entry: entry)
    }
    .configurationDisplayName("饭搭子食光")
    .description("绑定一位专属饭搭子，在桌面共享彼此日常饮食与打卡进度，并支持一键温柔提醒打卡。")
    .supportedFamilies([.systemMedium, .systemLarge])
  }
}

private struct BodyTraceBuddyWidgetView: View {
  @Environment(\.widgetFamily) private var family
  @Environment(\.colorScheme) private var colorScheme
  let entry: BodyTraceBuddyWidgetEntry

  var body: some View {
    let palette = BodyTraceWidgetPalette(colorScheme: colorScheme)
    let data = entry.snapshot
    let wash: BodyTraceWidgetWash = (data.isAuthenticated && !data.isBound) ? .peach : .green

    Group {
      if !data.isAuthenticated {
        BodyTraceUnauthenticatedCardView(title: "饭搭子食光", palette: palette)
      } else if !data.isBound || data.buddy == nil {
        unboundContent(palette: palette, isLarge: family == .systemLarge)
      } else if family == .systemLarge {
        largeContent(palette: palette, data: data, buddy: data.buddy!)
      } else {
        mediumContent(palette: palette, data: data, buddy: data.buddy!)
      }
    }
    .widgetURL(URL(string: "bodytrace://buddy"))
    .bodyTraceSurfaceBackground(palette: palette, wash: wash)
  }

  // MARK: - 未绑定双贴纸引导态

  private func unboundContent(palette: BodyTraceWidgetPalette, isLarge: Bool) -> some View {
    VStack(alignment: .leading, spacing: isLarge ? 14 : 8) {
      HStack {
        Text("饭搭子 · 共享食光")
          .font(.system(size: 11, weight: .semibold))
          .foregroundColor(palette.inkSecondary)
        Spacer(minLength: 0)
        Text("✦")
          .font(.system(size: 11))
          .foregroundColor(palette.peach)
      }

      Spacer(minLength: 0)

      if isLarge {
        VStack(spacing: 12) {
          dualStickerPair(size: 72)
          Text("绑定一位专属饭搭子")
            .font(.system(size: 16, weight: .bold, design: .rounded))
            .foregroundColor(palette.inkPrimary)
          Text("在桌面共享彼此日常饮食贴纸，还能一键温柔提醒打卡")
            .font(.system(size: 12, weight: .regular))
            .foregroundColor(palette.inkSecondary)
            .multilineTextAlignment(.center)
            .lineLimit(2)
        }
        .frame(maxWidth: .infinity)
      } else {
        HStack(spacing: 12) {
          dualStickerPair(size: 48)
          VStack(alignment: .leading, spacing: 3) {
            Text("绑定一位专属饭搭子")
              .font(.system(size: 14, weight: .bold, design: .rounded))
              .foregroundColor(palette.inkPrimary)
              .lineLimit(1)
            Text("共享日常饮食并温柔提醒打卡")
              .font(.system(size: 11, weight: .regular))
              .foregroundColor(palette.inkSecondary)
              .lineLimit(2)
          }
          Spacer(minLength: 0)
        }
      }

      Spacer(minLength: 0)

      HStack {
        Text("仅共享饮食 · 隐私隔离")
          .font(.system(size: 10, weight: .regular))
          .foregroundColor(palette.inkMuted)
        Spacer(minLength: 0)
        Text("去绑定 →")
          .font(.system(size: 11, weight: .semibold))
          .foregroundColor(palette.inkOnCharcoal)
          .padding(.horizontal, 12)
          .padding(.vertical, 5)
          .background(Capsule().fill(palette.charcoal))
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
  }

  private func dualStickerPair(size: CGFloat) -> some View {
    HStack(spacing: -size * 0.24) {
      stickerOrFallback(mealType: "dinner", size: size)
      stickerOrFallback(mealType: "lunch", size: size)
    }
  }

  // MARK: - 方案 A · Medium (4×2) 手账双栏明信片

  private func mediumContent(
    palette: BodyTraceWidgetPalette,
    data: BodyTraceBuddyWidgetSnapshot,
    buddy: BodyTraceBuddyPerson
  ) -> some View {
    let cooling = data.isCoolingDown(at: entry.date)
    let actionLabel = data.needsRemindBuddy ? "催打卡" : "提醒 TA"

    return VStack(alignment: .leading, spacing: 8) {
      // 顶栏：左侧饭搭子 + 连签胶囊 + 可选未读纸条；右侧轻圆刷新钮 + 炭黑提醒胶囊
      HStack(spacing: 5) {
        Text("饭搭子")
          .font(.system(size: 11, weight: .semibold))
          .foregroundColor(palette.inkSecondary)
          .lineLimit(1)

        if data.streakDays > 0 {
          Text("连续 \(data.streakDays) 天")
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundColor(palette.sage)
            .padding(.horizontal, 6.5)
            .padding(.vertical, 2.5)
            .background(Capsule().fill(palette.sageSoft))
            .lineLimit(1)
        }

        if data.incomingNudge != nil {
          Text("💌 戳了你")
            .font(.system(size: 10, weight: .semibold))
            .foregroundColor(palette.peach)
            .padding(.horizontal, 6.5)
            .padding(.vertical, 2.5)
            .background(Capsule().fill(palette.peachSoft))
            .lineLimit(1)
        }

        Spacer(minLength: 4)

        refreshActionButton(
          size: 22,
          iconSize: 9.5,
          justRefreshed: entry.justRefreshed,
          palette: palette
        )

        nudgeActionPill(
          label: actionLabel,
          presetKey: "remind_meal",
          cooling: cooling,
          palette: palette
        )
        .fixedSize(horizontal: true, vertical: false)
      }

      // 下半部左右对称双栏（极细 1pt 发丝线分隔）
      HStack(spacing: 10) {
        mediumPersonColumn(
          person: buddy,
          photoImage: entry.buddyImage,
          isMe: false,
          accentColor: palette.peach,
          isMidnightReset: data.isMidnightReset,
          palette: palette
        )

        Rectangle()
          .fill(palette.hairline)
          .frame(width: 1)
          .padding(.vertical, 4)

        mediumPersonColumn(
          person: data.me,
          photoImage: entry.meImage,
          isMe: true,
          accentColor: palette.sage,
          isMidnightReset: data.isMidnightReset,
          palette: palette
        )
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private func mediumPersonColumn(
    person: BodyTraceBuddyPerson,
    photoImage: UIImage?,
    isMe: Bool,
    accentColor: Color,
    isMidnightReset: Bool,
    palette: BodyTraceWidgetPalette
  ) -> some View {
    let isOver = person.caloriesShared && (person.remainingKcal ?? 0) < 0
    let kcalLabel: String = {
      if isMidnightReset { return "新的一天" }
      if !person.caloriesShared { return "\(person.mealsCount)/4 餐" }
      if isMe, let remain = person.remainingKcal {
        return remain < 0 ? "超 \(abs(remain))" : "余 \(remain)"
      }
      return "\(person.consumedKcal ?? 0) kcal"
    }()
    let foodTitle: String = {
      if isMidnightReset { return "轻点记第一餐" }
      if let food = person.latestFoodName, !food.isEmpty { return food }
      return isMe ? "今天还没记餐" : "暂未记餐"
    }()

    return VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 7) {
        mealThumbnailView(
          photo: person.photosShared ? photoImage : nil,
          mealType: person.latestMealType,
          size: 40,
          cornerRadius: 11,
          palette: palette
        )

        VStack(alignment: .leading, spacing: 2) {
          HStack(spacing: 3) {
            Text(isMe ? "我" : person.displayName)
              .font(.system(size: 12, weight: .bold))
              .foregroundColor(palette.inkPrimary)
              .lineLimit(1)
            if let time = person.latestTimeHHmm, !time.isEmpty, !isMidnightReset {
              Text(time)
                .font(.system(size: 9.5, weight: .regular))
                .monospacedDigit()
                .foregroundColor(palette.inkMuted)
                .lineLimit(1)
            }
          }
          Text(foodTitle)
            .font(.system(size: 11, weight: .regular))
            .foregroundColor(palette.inkSecondary)
            .lineLimit(1)
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
      }

      Spacer(minLength: 2)

      HStack(spacing: 4) {
        mealDotsRow(slots: person.mealSlots, withLabels: false, palette: palette)
        Spacer(minLength: 2)
        Text(kcalLabel)
          .font(.system(size: 10, weight: .semibold, design: .rounded))
          .monospacedDigit()
          .btNumericTransition()
          .foregroundColor(isOver ? palette.coral : (isMe ? palette.sage : palette.inkSecondary))
          .lineLimit(1)
          .minimumScaleFactor(0.8)
      }

      BodyTraceSilkProgressBar(
        progress: person.progress,
        trackColor: palette.pillMuted,
        fillColor: isOver ? palette.coral : accentColor
      )
    }
    .btInvalidatableContent()
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
  }

  // MARK: - 方案 A · Large (4×4) 双人浮卡 + 桌面三枚一键提醒胶囊

  private func largeContent(
    palette: BodyTraceWidgetPalette,
    data: BodyTraceBuddyWidgetSnapshot,
    buddy: BodyTraceBuddyPerson
  ) -> some View {
    let cooling = data.isCoolingDown(at: entry.date)

    return VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        Text("双人今日食光")
          .font(.system(size: 13.5, weight: .bold))
          .foregroundColor(palette.inkPrimary)
        if data.streakDays > 0 {
          Text("共同打卡 \(data.streakDays) 天")
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundColor(palette.sage)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(palette.sageSoft))
        }
        Spacer(minLength: 0)
        Text(
          entry.justRefreshed
            ? "已同步 · \(shanghaiHHmm(from: data.updatedAtUtc))"
            : largeHeaderTimeText(bizDate: data.bizDate, updatedAtUtc: data.updatedAtUtc)
        )
        .font(.system(size: 10.5, weight: entry.justRefreshed ? .semibold : .regular))
        .monospacedDigit()
        .btNumericTransition()
        .btInvalidatableContent()
        .foregroundColor(entry.justRefreshed ? palette.sage : palette.inkMuted)
        .lineLimit(1)
        refreshActionButton(
          size: 24,
          iconSize: 10.5,
          justRefreshed: entry.justRefreshed,
          palette: palette
        )
      }

      if let nudge = data.incomingNudge {
        Link(destination: URL(string: "bodytrace://capture")!) {
          HStack(spacing: 6) {
            Text("💌 \(nudge.senderName)：\(nudge.message)")
              .font(.system(size: 11, weight: .medium))
              .foregroundColor(palette.peach)
              .lineLimit(1)
            Spacer(minLength: 4)
            Text("去拍记 →")
              .font(.system(size: 10, weight: .bold))
              .foregroundColor(palette.peach)
          }
          .padding(.horizontal, 11)
          .padding(.vertical, 7)
          .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
              .fill(palette.peachSoft)
          )
        }
      }

      largePersonCard(
        person: buddy,
        photoImage: entry.buddyImage,
        isMe: false,
        accentColor: palette.peach,
        badgeText: data.needsRemindBuddy
          ? "待打卡"
          : mealBadgeText(for: buddy, isMidnightReset: data.isMidnightReset),
        isMidnightReset: data.isMidnightReset,
        palette: palette
      )

      largePersonCard(
        person: data.me,
        photoImage: entry.meImage,
        isMe: true,
        accentColor: palette.sage,
        badgeText: mealBadgeText(for: data.me, isMidnightReset: data.isMidnightReset),
        isMidnightReset: data.isMidnightReset,
        palette: palette
      )

      Spacer(minLength: 0)

      // 底部 3 枚桌面一键温柔提醒胶囊
      HStack(spacing: 7) {
        largeQuickNudgeButton(
          title: "🥗 提醒吃饭",
          presetKey: "remind_meal",
          emphasized: false,
          cooling: cooling,
          palette: palette
        )
        largeQuickNudgeButton(
          title: "📸 晒晒餐照",
          presetKey: "share_photo",
          emphasized: false,
          cooling: cooling,
          palette: palette
        )
        largeQuickNudgeButton(
          title: cooling ? "✓ 已提醒" : "✨ 夸一夸",
          presetKey: "cheer",
          emphasized: !cooling,
          cooling: cooling,
          palette: palette
        )
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  private func largePersonCard(
    person: BodyTraceBuddyPerson,
    photoImage: UIImage?,
    isMe: Bool,
    accentColor: Color,
    badgeText: String,
    isMidnightReset: Bool,
    palette: BodyTraceWidgetPalette
  ) -> some View {
    let isOver = person.caloriesShared && (person.remainingKcal ?? 0) < 0
    let foodLine: String = {
      if isMidnightReset { return "新的一天 · 轻点记录第一餐" }
      guard let name = person.latestFoodName, !name.isEmpty else {
        return isMe ? "今天还没记餐 · 轻点记录" : "今天还没记录第一餐"
      }
      if person.caloriesShared, let kcal = person.latestMealKcal {
        return "\(name) · \(kcal) kcal"
      }
      return name
    }()
    let trailingStat: String = {
      if !person.caloriesShared { return "\(person.mealsCount)/4 餐" }
      if isMe, let rem = person.remainingKcal {
        return rem < 0 ? "超 \(abs(rem)) kcal" : "余 \(rem) kcal"
      }
      return "\(person.consumedKcal ?? 0)/\(person.goalKcal ?? 1800)"
    }()

    return HStack(spacing: 11) {
      mealThumbnailView(
        photo: person.photosShared ? photoImage : nil,
        mealType: person.latestMealType,
        size: 62,
        cornerRadius: 15,
        palette: palette
      )

      VStack(alignment: .leading, spacing: 5) {
        HStack {
          Text(isMe ? "我" : person.displayName)
            .font(.system(size: 13, weight: .bold))
            .foregroundColor(palette.inkPrimary)
            .lineLimit(1)
          Spacer(minLength: 4)
          Text(badgeText)
            .font(.system(size: 10, weight: .medium))
            .monospacedDigit()
            .foregroundColor(isMe ? palette.sage : palette.peach)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(Capsule().fill(isMe ? palette.sageSoft : palette.peachSoft))
        }

        Text(foodLine)
          .font(.system(size: 11.5, weight: .medium))
          .foregroundColor(palette.inkSecondary)
          .lineLimit(1)

        HStack {
          mealDotsRow(slots: person.mealSlots, withLabels: true, palette: palette)
          Spacer(minLength: 4)
          Text(trailingStat)
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .btNumericTransition()
            .foregroundColor(isOver ? palette.coral : palette.inkMuted)
            .lineLimit(1)
        }

        BodyTraceSilkProgressBar(
          progress: person.progress,
          trackColor: palette.pillMuted,
          fillColor: isOver ? palette.coral : accentColor
        )
      }
      .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
    }
    .btInvalidatableContent()
    .padding(11)
    .background(
      RoundedRectangle(cornerRadius: 20, style: .continuous)
        .fill(palette.card)
    )
  }

  // MARK: - 共用微型子视图（贴纸/照片降级、4 餐圆点、iOS 17+ AppIntent 互动胶囊）

  @ViewBuilder
  private func mealThumbnailView(
    photo: UIImage?,
    mealType: String?,
    size: CGFloat,
    cornerRadius: CGFloat,
    palette: BodyTraceWidgetPalette
  ) -> some View {
    ZStack {
      RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        .fill(palette.pill)
      if let photo = photo {
        Image(uiImage: photo)
          .resizable()
          .scaledToFill()
      } else {
        stickerOrFallback(mealType: mealType, size: size - 6)
      }
    }
    .frame(width: size, height: size)
    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
  }

  @ViewBuilder
  private func stickerOrFallback(mealType: String?, size: CGFloat) -> some View {
    if let img = BodyTraceWidgetStickerLoader.sticker(forMealType: mealType) {
      Image(uiImage: img)
        .resizable()
        .scaledToFit()
        .frame(width: size, height: size)
    } else {
      Text("🥗")
        .font(.system(size: size * 0.55))
    }
  }

  private func mealDotsRow(
    slots: BodyTraceBuddyMealSlots,
    withLabels: Bool,
    palette: BodyTraceWidgetPalette
  ) -> some View {
    let items: [(Bool, String, Color)] = [
      (slots.breakfast, "早", palette.honey),
      (slots.lunch, "午", palette.sage),
      (slots.dinner, "晚", palette.peach),
      (slots.snack, "加", palette.lavender),
    ]
    return HStack(spacing: withLabels ? 6 : 4.5) {
      ForEach(0..<items.count, id: \.self) { idx in
        let item = items[idx]
        HStack(spacing: 2) {
          Circle()
            .fill(item.0 ? item.2 : palette.pillMuted)
            .frame(width: withLabels ? 5.5 : 6.5, height: withLabels ? 5.5 : 6.5)
          if withLabels {
            Text(item.1)
              .font(.system(size: 9.5, weight: item.0 ? .semibold : .regular))
              .foregroundColor(item.0 ? palette.inkSecondary : palette.inkMuted)
          }
        }
      }
    }
  }

  @ViewBuilder
  private func refreshActionButton(
    size: CGFloat,
    iconSize: CGFloat,
    justRefreshed: Bool,
    palette: BodyTraceWidgetPalette
  ) -> some View {
    if #available(iOSApplicationExtension 17.0, *) {
      Button(intent: RefreshBuddyWidgetIntent()) {
        Image(systemName: justRefreshed ? "checkmark" : "arrow.clockwise")
          .font(.system(size: iconSize, weight: .bold))
          .foregroundColor(justRefreshed ? palette.sage : palette.inkSecondary)
          .contentTransition(.symbolEffect(.replace))
          .frame(width: size, height: size)
          .background(
            Circle().fill(justRefreshed ? palette.sageSoft : palette.pill)
          )
      }
      .buttonStyle(.plain)
      .invalidatableContent()
      .accessibilityLabel(justRefreshed ? "已同步最新饭搭子食光" : "刷新饭搭子食光")
    }
  }

  private func shanghaiHHmm(from updatedAtUtc: String) -> String {
    guard !updatedAtUtc.isEmpty else { return "刚刚" }
    let iso = ISO8601DateFormatter()
    iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    var parsed = iso.date(from: updatedAtUtc)
    if parsed == nil {
      iso.formatOptions = [.withInternetDateTime]
      parsed = iso.date(from: updatedAtUtc)
    }
    guard let date = parsed else { return "刚刚" }
    let hhmm = DateFormatter()
    hhmm.calendar = Calendar(identifier: .gregorian)
    hhmm.locale = Locale(identifier: "en_US_POSIX")
    hhmm.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? TimeZone(secondsFromGMT: 8 * 3600)
    hhmm.dateFormat = "HH:mm"
    return hhmm.string(from: date)
  }

  private func largeHeaderTimeText(bizDate: String, updatedAtUtc: String) -> String {
    let md = shortMonthDay(from: bizDate)
    guard !updatedAtUtc.isEmpty else { return md }
    let time = shanghaiHHmm(from: updatedAtUtc)
    return md.isEmpty ? time : "\(md) · \(time)"
  }

  @ViewBuilder
  private func nudgeActionPill(
    label: String,
    presetKey: String,
    cooling: Bool,
    palette: BodyTraceWidgetPalette
  ) -> some View {
    if cooling {
      Text("✓ 已提醒")
        .font(.system(size: 10, weight: .semibold))
        .foregroundColor(palette.sage)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Capsule().fill(palette.sageSoft))
    } else if #available(iOSApplicationExtension 17.0, *) {
      Button(intent: SendBuddyNudgeIntent(presetKey: presetKey)) {
        HStack(spacing: 3) {
          Text(label)
          Text("✦")
        }
        .font(.system(size: 10.5, weight: .semibold))
        .foregroundColor(palette.inkOnCharcoal)
        .padding(.horizontal, 10)
        .padding(.vertical, 4.5)
        .background(Capsule().fill(palette.charcoal))
      }
      .buttonStyle(.plain)
    } else {
      Link(destination: URL(string: "bodytrace://buddy")!) {
        HStack(spacing: 3) {
          Text(label)
          Text("✦")
        }
        .font(.system(size: 10.5, weight: .semibold))
        .foregroundColor(palette.inkOnCharcoal)
        .padding(.horizontal, 10)
        .padding(.vertical, 4.5)
        .background(Capsule().fill(palette.charcoal))
      }
    }
  }

  @ViewBuilder
  private func largeQuickNudgeButton(
    title: String,
    presetKey: String,
    emphasized: Bool,
    cooling: Bool,
    palette: BodyTraceWidgetPalette
  ) -> some View {
    let bg = emphasized ? palette.charcoal : palette.pill
    let fg = emphasized ? palette.inkOnCharcoal : (cooling ? palette.inkMuted : palette.inkPrimary)

    if cooling {
      Text(title)
        .font(.system(size: 11, weight: .medium))
        .foregroundColor(fg)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 7.5)
        .background(Capsule().fill(bg))
        .lineLimit(1)
    } else if #available(iOSApplicationExtension 17.0, *) {
      Button(intent: SendBuddyNudgeIntent(presetKey: presetKey)) {
        Text(title)
          .font(.system(size: 11, weight: emphasized ? .semibold : .medium))
          .foregroundColor(fg)
          .frame(maxWidth: .infinity)
          .padding(.vertical, 7.5)
          .background(Capsule().fill(bg))
          .lineLimit(1)
      }
      .buttonStyle(.plain)
    } else {
      Link(destination: URL(string: "bodytrace://buddy")!) {
        Text(title)
          .font(.system(size: 11, weight: emphasized ? .semibold : .medium))
          .foregroundColor(fg)
          .frame(maxWidth: .infinity)
          .padding(.vertical, 7.5)
          .background(Capsule().fill(bg))
          .lineLimit(1)
      }
    }
  }

  private func mealBadgeText(for person: BodyTraceBuddyPerson, isMidnightReset: Bool) -> String {
    if isMidnightReset { return "新的一天" }
    if let label = person.latestMealLabel, let time = person.latestTimeHHmm, !time.isEmpty {
      return "\(label) · \(time)"
    }
    return person.mealsCount > 0 ? "已记 \(person.mealsCount) 餐" : "暂未记餐"
  }

  private func shortMonthDay(from ymd: String) -> String {
    let parts = ymd.split(separator: "-")
    guard parts.count == 3, let m = Int(parts[1]), let d = Int(parts[2]) else { return ymd }
    return "\(m)月\(d)日"
  }
}

private extension View {
  /// iOS 17+ 交互小组件点击瞬间给予系统级瞬态衰减反馈，表明正在后台拉取最新数据。
  @ViewBuilder
  func btInvalidatableContent() -> some View {
    if #available(iOSApplicationExtension 17.0, *) {
      self.invalidatableContent()
    } else {
      self
    }
  }

  /// 热量与同步时间变更时启用原生滚轮数字过渡动效。
  @ViewBuilder
  func btNumericTransition() -> some View {
    if #available(iOSApplicationExtension 17.0, *) {
      self.contentTransition(.numericText())
    } else {
      self
    }
  }
}
