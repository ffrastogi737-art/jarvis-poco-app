/// The user's plan, read from Supabase `entitlements` (the server is the only one who can change it).
class Entitlement {
  final String plan; // trial | free | pro
  final DateTime? trialEndsAt, proExpiresAt, lastAiCallDate;
  final int aiCallsToday;
  const Entitlement({this.plan = 'trial', this.trialEndsAt, this.proExpiresAt, this.aiCallsToday = 0, this.lastAiCallDate});
  static const freeDailyLimit = 3;

  factory Entitlement.fromRow(Map<String, dynamic> r) {
    DateTime? d(Object? v) => v == null ? null : DateTime.tryParse('$v');
    return Entitlement(
      plan: '${r['plan'] ?? 'trial'}', trialEndsAt: d(r['trial_ends_at']), proExpiresAt: d(r['pro_expires_at']),
      aiCallsToday: (r['ai_calls_today'] as num?)?.toInt() ?? 0, lastAiCallDate: d(r['last_ai_call_date']),
    );
  }

  bool isPro(DateTime now) => plan == 'pro' && (proExpiresAt == null || proExpiresAt!.isAfter(now));
  bool isTrial(DateTime now) => plan == 'trial' && trialEndsAt != null && trialEndsAt!.isAfter(now);
  bool unlimited(DateTime now) => isPro(now) || isTrial(now);

  /// Whole days left in the trial, rounded up (so "12 hours left" shows "1 day left", never "0 days").
  int trialDaysLeft(DateTime now) => trialEndsAt == null ? 0 : (trialEndsAt!.difference(now).inMinutes / 1440).ceil().clamp(0, 9999);

  String label(DateTime now) {
    if (isPro(now)) {
      final e = proExpiresAt;
      return e == null ? 'Pro' : 'Pro — until ${e.toLocal().day} ${_m[e.toLocal().month - 1]} ${e.toLocal().year}';
    }
    if (isTrial(now)) {
      final n = trialDaysLeft(now);
      return 'Pro Trial — $n ${n == 1 ? 'day' : 'days'} left';
    }
    final utc = now.toUtc();
    final today = lastAiCallDate != null && lastAiCallDate!.toUtc().year == utc.year && lastAiCallDate!.toUtc().month == utc.month && lastAiCallDate!.toUtc().day == utc.day;
    final left = (freeDailyLimit - (today ? aiCallsToday : 0)).clamp(0, freeDailyLimit);
    return 'Free plan — $left of $freeDailyLimit AI calls left today';
  }

  static const _m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
}
