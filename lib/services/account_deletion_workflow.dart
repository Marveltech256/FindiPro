/// Runs deletion in order and never reports a failed step as successful.
/// Cleanup must be retryable: authentication deletion can still fail after it.
class AccountDeletionWorkflow {
  static Future<void> run({
    required Future<void> Function() checkAuthentication,
    required Future<void> Function() cleanUpAccount,
    required Future<void> Function() deleteAuthentication,
    required Future<void> Function() signOut,
  }) async {
    await checkAuthentication();
    await cleanUpAccount();
    await deleteAuthentication();
    await signOut();
  }
}
