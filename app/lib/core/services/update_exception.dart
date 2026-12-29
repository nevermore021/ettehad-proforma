class UpdateException implements Exception {
  UpdateException(this.message, {this.code});
  final String message;
  final String? code;
  @override
  String toString() => message;
}
