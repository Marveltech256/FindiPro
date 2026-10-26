/// Enable only after the staged migrations, functions and Firebase integration
/// pass their deployment checks. Legacy production is never silently upgraded.
class BackendCapabilities {
  static const secureBackend = bool.fromEnvironment('FINDIPRO_SECURE_BACKEND');
}
