import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../config/app_config.dart';
import 'supplement_reminder_models.dart';

/// Platform abstraction over local OS notification APIs so domain scheduling
/// and Riverpod controller logic can be verified deterministically in tests.
abstract class LocalNotificationGateway {
  /// Whether native local notification scheduling is active on this platform.
  bool get isSupported;

  /// Initializes the underlying plugin without requesting system permissions.
  Future<void> initialize({
    required void Function(String? payload) onNotificationTap,
  });

  /// Returns the notification payload if the app was cold-launched by tapping
  /// a local notification, or `null` otherwise.
  Future<String?> getLaunchPayload();

  /// Queries current OS notification permission without prompting the user.
  Future<ReminderPermissionStatus> checkPermission({
    required bool previouslyPrompted,
  });

  /// Requests OS permission to display alert + sound notifications (no badge).
  Future<bool> requestPermission();

  /// Opens the system notification settings screen for this app when available.
  Future<bool> openSystemSettings();

  /// Returns currently scheduled pending notification IDs.
  Future<Set<int>> pendingIds();

  /// Schedules (or replaces) a single notification by its deterministic ID.
  Future<void> schedule(ScheduledSupplementNotification notification);

  /// Cancels one scheduled/delivered notification by ID.
  Future<void> cancel(int id);

  /// Cancels all scheduled and delivered notifications for this app.
  Future<void> cancelAll();
}

/// iOS-first implementation backed by `flutter_local_notifications` and
/// `timezone` pinned strictly to [AppConfig.appTimeZone] (`Asia/Shanghai`).
///
/// Non-iOS platforms safely report `isSupported == false` and act as no-ops so
/// Android/Desktop/Web builds remain unaffected while iOS notifications are
/// rolled out first.
class IosLocalNotificationGateway implements LocalNotificationGateway {
  IosLocalNotificationGateway({FlutterLocalNotificationsPlugin? plugin})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  bool _initialized = false;
  static tz.Location? _shanghaiLocation;

  @override
  bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  static tz.Location _resolveShanghaiLocation() {
    final cached = _shanghaiLocation;
    if (cached != null) return cached;
    tz_data.initializeTimeZones();
    final loc = tz.getLocation(AppConfig.appTimeZone);
    tz.setLocalLocation(loc);
    _shanghaiLocation = loc;
    return loc;
  }

  IOSFlutterLocalNotificationsPlugin? get _iosPlugin => _plugin
      .resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin
      >();

  @override
  Future<void> initialize({
    required void Function(String? payload) onNotificationTap,
  }) async {
    if (!isSupported || _initialized) return;
    try {
      _resolveShanghaiLocation();
      const settings = InitializationSettings(
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestSoundPermission: false,
          requestBadgePermission: false,
          defaultPresentAlert: true,
          defaultPresentSound: true,
          defaultPresentBadge: false,
          defaultPresentBanner: true,
          defaultPresentList: true,
        ),
      );
      await _plugin.initialize(
        settings: settings,
        onDidReceiveNotificationResponse: (response) {
          onNotificationTap(response.payload);
        },
      );
      _initialized = true;
    } on MissingPluginException {
      // Headless widget tests without registered native plugins stay safe.
    } on PlatformException {
      // Avoid crashing app launch if native notification center is unavailable.
    }
  }

  @override
  Future<String?> getLaunchPayload() async {
    if (!isSupported) return null;
    try {
      final details = await _plugin.getNotificationAppLaunchDetails();
      if (details?.didNotificationLaunchApp == true) {
        return details?.notificationResponse?.payload;
      }
      return null;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  Future<ReminderPermissionStatus> checkPermission({
    required bool previouslyPrompted,
  }) async {
    if (!isSupported) return ReminderPermissionStatus.unsupported;
    try {
      final opts = await _iosPlugin?.checkPermissions();
      if (opts == null) return ReminderPermissionStatus.unknown;
      if (opts.isEnabled || opts.isAlertEnabled || opts.isProvisionalEnabled) {
        return ReminderPermissionStatus.granted;
      }
      return previouslyPrompted
          ? ReminderPermissionStatus.denied
          : ReminderPermissionStatus.unknown;
    } on MissingPluginException {
      return ReminderPermissionStatus.unknown;
    } on PlatformException {
      return ReminderPermissionStatus.unknown;
    }
  }

  @override
  Future<bool> requestPermission() async {
    if (!isSupported) return false;
    try {
      final granted = await _iosPlugin?.requestPermissions(
        alert: true,
        sound: true,
        badge: false,
      );
      return granted == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<bool> openSystemSettings() async {
    if (!isSupported) return false;
    try {
      return await _plugin.openAppNotificationSettings() ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } on UnimplementedError {
      return false;
    }
  }

  @override
  Future<Set<int>> pendingIds() async {
    if (!isSupported) return const <int>{};
    try {
      final requests = await _plugin.pendingNotificationRequests();
      return {for (final r in requests) r.id};
    } on MissingPluginException {
      return const <int>{};
    } on PlatformException {
      return const <int>{};
    }
  }

  @override
  Future<void> schedule(ScheduledSupplementNotification notification) async {
    if (!isSupported) return;
    try {
      final location = _resolveShanghaiLocation();
      final scheduledDate = tz.TZDateTime(
        location,
        notification.year,
        notification.month,
        notification.day,
        notification.hour,
        notification.minute,
        notification.second,
      );
      if (!notification.repeatsWeekly &&
          !scheduledDate.isAfter(tz.TZDateTime.now(location))) {
        // One-shot trigger already elapsed during async queue latency; skip safely.
        return;
      }
      await _plugin.zonedSchedule(
        id: notification.id,
        title: notification.title,
        body: notification.body,
        scheduledDate: scheduledDate,
        notificationDetails: const NotificationDetails(
          iOS: DarwinNotificationDetails(
            presentAlert: true,
            presentBanner: true,
            presentList: true,
            presentSound: true,
            presentBadge: false,
            interruptionLevel: InterruptionLevel.active,
            threadIdentifier: 'bodytrace.supplements',
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: notification.payload,
        matchDateTimeComponents: notification.repeatsWeekly
            ? DateTimeComponents.dayOfWeekAndTime
            : null,
      );
    } on MissingPluginException {
      // Ignore in headless test environments.
    } on PlatformException {
      // Do not propagate native scheduling failures as fatal crashes.
    } on ArgumentError {
      // Guard against clock-tick races on one-shot triggers so one item never
      // aborts the remaining scheduled batch.
    }
  }

  @override
  Future<void> cancel(int id) async {
    if (!isSupported) return;
    try {
      await _plugin.cancel(id: id);
    } on MissingPluginException {
      // Ignore in headless test environments.
    } on PlatformException {
      // Ignore transient OS cancellation errors.
    }
  }

  @override
  Future<void> cancelAll() async {
    if (!isSupported) return;
    try {
      await _plugin.cancelAll();
    } on MissingPluginException {
      // Ignore in headless test environments.
    } on PlatformException {
      // Ignore transient OS cancellation errors.
    }
  }
}
