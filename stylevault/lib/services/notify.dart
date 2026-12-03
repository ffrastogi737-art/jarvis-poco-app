import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// Daily 8 AM reminder in the user's own timezone (from their profile). shortcut: generic text; a personalised
/// body needs a background task. Safe to call on every start: it replaces the previous schedule.
Future<void> scheduleMorningNotification(String timezone, String name) async {
  try {
    final plugin = FlutterLocalNotificationsPlugin();
    await plugin.initialize(settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')));
    await plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission();
    tzdata.initializeTimeZones();
    late final tz.Location loc;
    try {
      loc = tz.getLocation(timezone);
    } catch (_) {
      loc = tz.local; // unknown name: use the phone's timezone
    }
    final now = tz.TZDateTime.now(loc);
    var t = tz.TZDateTime(loc, now.year, now.month, now.day, 8);
    if (t.isBefore(now)) t = t.add(const Duration(days: 1));
    await plugin.zonedSchedule(
      id: 1, title: 'StyleVault', body: name.isEmpty ? 'Your look for today is ready 👑' : '$name, your look for today is ready 👑', scheduledDate: t,
      notificationDetails: const NotificationDetails(android: AndroidNotificationDetails('daily_look', 'Daily look', importance: Importance.defaultImportance)),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.time,
    );
  } catch (_) {/* notifications are optional; never block startup */}
}

Future<void> cancelMorningNotification() async {
  try {
    await FlutterLocalNotificationsPlugin().cancel(id: 1);
  } catch (_) {}
}
