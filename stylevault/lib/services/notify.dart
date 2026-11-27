import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// Daily 8 AM reminder. shortcut: fixed generic text and Asia/Kolkata; a personalised body needs a background task.
Future<void> scheduleMorningNotification() async {
  try {
    final plugin = FlutterLocalNotificationsPlugin();
    await plugin.initialize(settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
    await plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
    tzdata.initializeTimeZones();
    final loc = tz.getLocation('Asia/Kolkata');
    var t = tz.TZDateTime(loc, tz.TZDateTime.now(loc).year, tz.TZDateTime.now(loc).month, tz.TZDateTime.now(loc).day, 8);
    if (t.isBefore(tz.TZDateTime.now(loc))) t = t.add(const Duration(days: 1));
    await plugin.zonedSchedule(
      id: 1, title: 'StyleVault', body: 'Your look for today is ready 👑', scheduledDate: t,
      notificationDetails: const NotificationDetails(android: AndroidNotificationDetails('daily_look', 'Daily look', importance: Importance.defaultImportance)),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.time,
    );
  } catch (_) {/* notifications are optional; never block startup */}
}
