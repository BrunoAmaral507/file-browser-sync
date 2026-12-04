/// Thrown by [LvApiClient] on any non-2xx response.
class LvApiException implements Exception {
  LvApiException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  @override
  String toString() => 'LvApiException($statusCode): $message';
}
