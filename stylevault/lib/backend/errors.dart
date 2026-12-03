/// The free daily AI quota (or the trial) is used up: the UI should offer an upgrade.
class AiLimitException implements Exception {
  final String message;
  const AiLimitException([this.message = 'Upgrade to Pro to unlock unlimited AI styling']);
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
