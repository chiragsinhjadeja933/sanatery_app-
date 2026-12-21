class ApiResponse<T> {
  final bool success;
  final String message;
  final T? data;
  final dynamic errors;
  final int? statusCode;
  final String? code;
  final bool isRetryable;

  ApiResponse({
    required this.success,
    required this.message,
    this.data,
    this.errors,
    this.statusCode,
    this.code,
    this.isRetryable = false,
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
      code: code,
      isRetryable: false,
    );
  }

  factory ApiResponse.error(
    String errorMessage, {
    dynamic errors,
    int? statusCode,
    String? code,
    T? data,
    bool isRetryable = false,
  }) {
    return ApiResponse<T>(
      success: false,
      message: errorMessage,
      data: data,
      errors: errors,
      statusCode: statusCode,
      code: code,
      isRetryable: isRetryable,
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

  /// Returns a user-friendly message including DRF field validation errors when present.
  String get detailedMessage {
    final err = errors;
    if (err is Map) {
      final parts = <String>[];
      err.forEach((key, value) {
        final keyStr = key.toString();
        if (keyStr == 'success' || keyStr == 'code') return;
        String text;
        if (value is List && value.isNotEmpty) {
          text = value.map((e) => e.toString()).join(' ');
        } else if (value is Map) {
          return;
        } else {
          text = value?.toString() ?? '';
        }
        text = text.trim();
        if (text.isEmpty) return;
        if (keyStr == 'detail' || keyStr == 'non_field_errors' || keyStr == 'message') {
          parts.add(text);
        } else {
          final label = keyStr
              .split('_')
              .where((w) => w.isNotEmpty)
              .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
              .join(' ');
          parts.add('$label: $text');
        }
      });
      if (parts.isNotEmpty) {
        return parts.join('\n');
      }
    }
    return message.trim().isNotEmpty
        ? message.trim()
        : 'Unable to complete the request. Please try again.';
  }
}
