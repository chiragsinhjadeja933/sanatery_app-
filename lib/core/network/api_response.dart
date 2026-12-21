class ApiResponse<T> {
  final bool success;
  final String message;
  final T? data;
  final dynamic errors;
  final int? statusCode;
  final bool isRetryable;
  final String? code;

  ApiResponse({
    required this.success,
    required this.message,
    this.data,
    this.errors,
    this.statusCode,
    this.isRetryable = false,
    this.code,
  });

  factory ApiResponse.fromJson(
    Map<String, dynamic> json,
    T Function(dynamic json)? fromJsonT, {
    int? statusCode,
  }) {
    final success = json['success'] as bool? ?? false;
    final message = json['message'] as String? ?? '';
    final rawData = json['data'];
    final code = json['code'] as String?;

    T? parsedData;
    if (rawData != null && fromJsonT != null) {
      parsedData = fromJsonT(rawData);
    } else if (rawData != null && rawData is T) {
      parsedData = rawData;
    }

    return ApiResponse<T>(
      success: success,
      message: message,
      data: parsedData,
      errors: json['errors'],
      statusCode: statusCode,
      isRetryable: false,
      code: code,
    );
  }

  factory ApiResponse.error(
    String errorMessage, {
    dynamic errors,
    int? statusCode,
    bool isRetryable = false,
    String? code,
    T? data,
  }) {
    return ApiResponse<T>(
      success: false,
      message: errorMessage,
      data: data,
      errors: errors,
      statusCode: statusCode,
      isRetryable: isRetryable,
      code: code,
    );
  }

  factory ApiResponse.success(
    T data, {
    String message = 'Success',
    int? statusCode,
  }) {
    return ApiResponse<T>(
      success: true,
      message: message,
      data: data,
      statusCode: statusCode,
      isRetryable: false,
    );
  }
}
