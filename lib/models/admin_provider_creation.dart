class AdminProviderCreation {
  final String uid;
  final Map<String, String> invitations;
  const AdminProviderCreation({required this.uid, this.invitations = const {}});

  factory AdminProviderCreation.fromMap(Map data) => AdminProviderCreation(
        uid: data['uid'] as String,
        invitations: {
          'email': data['invitations'] is Map
              ? ((data['invitations'] as Map)['email']?.toString() ??
                  'unavailable')
              : 'unavailable'
        },
      );

  bool get canRetry => invitations.values.any((s) => [
        'failed',
        'not_configured',
        'pending',
        'unavailable',
        'rate_limited'
      ].contains(s));

  static String describe(String status) {
    const name = 'Email';
    return switch (status) {
      'submitted' => '$name invitation submitted for delivery.',
      'not_configured' =>
        '$name invitation not sent: messaging is not configured yet.',
      'failed' =>
        '$name invitation was rejected. Check the contact details or messaging configuration and retry.',
      'unknown' =>
        '$name delivery could not be confirmed. Check the recipient before sending another invitation.',
      'pending' => '$name invitation is being processed. Check again shortly.',
      'rate_limited' =>
        '$name invitation retry limit reached. Try again in an hour.',
      _ =>
        '$name invitation status unavailable. Update the backend invitation service and retry.',
    };
  }
}
