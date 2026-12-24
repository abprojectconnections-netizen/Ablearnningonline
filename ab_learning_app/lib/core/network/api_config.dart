/// Build-time API configuration.
///
/// Override with `--dart-define`, e.g.
/// `flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8080/api/v1`
/// (10.0.2.2 is the host machine when running on an Android emulator).
class ApiConfig {
  static const baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://localhost:8080/api/v1',
  );

  /// One switch for the in-memory demo: `--dart-define=USE_MOCK_API=true`
  /// selects the mock repositories and the mock API together. The older
  /// `USE_MOCK_AUTH` flag still turns it on.
  static const useMockApi = bool.fromEnvironment(
    'USE_MOCK_API',
    defaultValue: bool.fromEnvironment('USE_MOCK_AUTH'),
  );
}
