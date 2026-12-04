/// The 30-day AI Stylist pass has run out (server answered 402): the UI should open the unlock-code screen.
class AiLimitException implements Exception {
  static const renew = 'Your AI Stylist is paused. Visit Shri Radha Krishna Jewellers (6 Netaji Street, Tilak Road) for ₹100+ shopping to get your 6-digit unlock code!';
  final String message;
  const AiLimitException([this.message = renew]);
  @override
  String toString() => message;
}

/// Any other AI failure, with a message that is safe to show the user.
class AiException implements Exception {
  final String message;
  const AiException(this.message);
  @override
  String toString() => message;
}

/// A sign-in / sign-up failure with a readable message.
class AuthFailure implements Exception {
  final String message;
  const AuthFailure(this.message);
  @override
  String toString() => message;
}
