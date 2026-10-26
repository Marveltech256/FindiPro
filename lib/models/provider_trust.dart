enum IdentityReviewState {
  verified,
  pending,
  unverified,
  rejected,
  suspended,
  unavailable
}

class ProviderTrust {
  final IdentityReviewState identity;
  final bool businessCredentialsReviewed;
  final int? completedJobs;
  final int? eligibleRequests;
  final int? answeredRequests;
  final int? completedJobReviews;
  final double? rating;
  final DateTime? reviewedAt;
  const ProviderTrust(
      {this.identity = IdentityReviewState.unavailable,
      this.businessCredentialsReviewed = false,
      this.completedJobs,
      this.eligibleRequests,
      this.answeredRequests,
      this.completedJobReviews,
      this.rating,
      this.reviewedAt});
  static IdentityReviewState parseState(String? value) =>
      switch (value?.trim().toLowerCase()) {
        'approved' || 'verified' => IdentityReviewState.verified,
        'pending' => IdentityReviewState.pending,
        'rejected' => IdentityReviewState.rejected,
        'suspended' => IdentityReviewState.suspended,
        'unverified' => IdentityReviewState.unverified,
        _ => IdentityReviewState.unavailable,
      };
  double? get responseRate => eligibleRequests != null &&
          eligibleRequests! > 0 &&
          answeredRequests != null &&
          answeredRequests! >= 0 &&
          answeredRequests! <= eligibleRequests!
      ? answeredRequests! / eligibleRequests!
      : null;
  String get identityLabel => switch (identity) {
        IdentityReviewState.verified => 'Identity reviewed',
        IdentityReviewState.pending => 'Identity review pending',
        IdentityReviewState.unverified => 'Identity not verified',
        IdentityReviewState.rejected => 'Identity review not approved',
        IdentityReviewState.suspended => 'Verification suspended',
        IdentityReviewState.unavailable => 'Verification evidence unavailable',
      };
  static double? _rating(Object? value) {
    final n = double.tryParse('$value');
    return n != null && n.isFinite && n >= 1 && n <= 5 ? n : null;
  }

  factory ProviderTrust.fromMap(Map<String, dynamic> m) {
    int? count(String key) {
      final n = int.tryParse('${m[key]}');
      return n != null && n >= 0 ? n : null;
    }

    return ProviderTrust(
        identity: parseState(m['identity_status']?.toString()),
        businessCredentialsReviewed: m['business_credentials_reviewed'] == true,
        completedJobs: count('completed_jobs'),
        eligibleRequests: count('eligible_requests'),
        answeredRequests: count('answered_requests'),
        completedJobReviews: count('completed_job_reviews'),
        rating: _rating(m['completed_job_rating']),
        reviewedAt: DateTime.tryParse('${m['reviewed_at']}'));
  }
}
