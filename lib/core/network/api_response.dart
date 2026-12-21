class ApiResponse<T> {
  final bool success;
  final String message;
  final String? code;
  final T? data;
  final dynamic errors;
  final int? statusCode;
  final bool isRetryable;

  ApiResponse({
    required this.success,
    required this.message,
    this.code,
    this.data,
    this.errors,
    this.statusCode,
    this.isRetryable = false,
  });

  factory ApiResponse.fromJson(
    Map<String, dynamic> json,
    T Function(dynamic json)? fromJsonT, {
    int? statusCode,
  }) {
    final success = json['success'] as bool? ?? false;
    final message = json['message'] as String? ?? '';
    final code = json['code'] as String?;
    final rawData = json['data'];

    T? parsedData;
    if (rawData != null && fromJsonT != null) {
      parsedData = fromJsonT(rawData);
    } else if (rawData != null && rawData is T) {
      parsedData = rawData;
    }

    return ApiResponse<T>(
      success: success,
      message: message,
      code: code,
      data: parsedData,
      errors: json['errors'],
      statusCode: statusCode,
      isRetryable: false,
    );
  }

  factory ApiResponse.error(
    String errorMessage, {
    String? code,
    dynamic errors,
    int? statusCode,
    T? data,
    bool isRetryable = false,
  }) {
    return ApiResponse<T>(
      success: false,
      message: errorMessage,
      code: code,
      data: data,
      errors: errors,
      statusCode: statusCode,
      isRetryable: isRetryable,
    );
  }

  factory ApiResponse.success(
    T data, {
    String message = 'Success',
    String? code,
    int? statusCode,
  }) {
    return ApiResponse<T>(
      success: true,
      message: message,
      code: code,
      data: data,
      statusCode: statusCode,
      isRetryable: false,
    );
  }
}
