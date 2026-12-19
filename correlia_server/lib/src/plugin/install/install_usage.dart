final class InstallUsage implements Exception {
  const InstallUsage(this.message);
  final String message;
  @override
  String toString() => message;
}
