import 'dart:async';
import 'package:dio/dio.dart';
import '../services/firebase_auth_service.dart';
import '../storage/token_storage.dart';

/// Injects fresh Firebase ID tokens into API requests and performs single-flight
/// token refresh on 401 responses.
class ApiInterceptor extends Interceptor {
  final FirebaseAuthService _firebaseAuthService;
  Completer<String?>? _refreshCompleter;

  ApiInterceptor({FirebaseAuthService? firebaseAuthService})
    : _firebaseAuthService = firebaseAuthService ?? FirebaseAuthService();

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    if (!options.headers.containsKey('Authorization')) {
      String? token = await _firebaseAuthService.getIdToken(
        forceRefresh: false,
      );
      if (token != null && token.isNotEmpty) {
        await TokenStorage.saveIdToken(token);
      } else {
        token = await TokenStorage.getAccessToken();
      }

      if (token != null && token.isNotEmpty) {
        options.headers['Authorization'] = 'Bearer $token';
      }
    }

    options.headers['Accept'] = 'application/json';
    options.headers['Content-Type'] = 'application/json';
    return handler.next(options);
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    return handler.next(response);
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final alreadyRetried = err.requestOptions.extra['_retried'] == true;
    final skipRefresh = err.requestOptions.extra['_skipAuthRefresh'] == true;

    if (err.response?.statusCode == 401 && !alreadyRetried && !skipRefresh) {
      final newToken = await _synchronizedRefreshToken();
      if (newToken != null && newToken.isNotEmpty) {
        final options = err.requestOptions;
        options.headers['Authorization'] = 'Bearer $newToken';
        options.extra['_retried'] = true;

        try {
          final retryDio = Dio(
            BaseOptions(
              baseUrl: options.baseUrl,
              connectTimeout: options.connectTimeout,
              receiveTimeout: options.receiveTimeout,
            ),
          );
          final retryResponse = await retryDio.fetch(options);
          return handler.resolve(retryResponse);
        } on DioException catch (retryErr) {
          if (retryErr.response?.statusCode == 401) {
            await TokenStorage.clearAll();
          }
          return handler.next(retryErr);
        } catch (_) {
          return handler.next(err);
        }
      } else {
        await TokenStorage.clearAll();
      }
    }

    return handler.next(err);
  }

  Future<String?> _synchronizedRefreshToken() async {
    if (_refreshCompleter != null) {
      return _refreshCompleter!.future;
    }

    final completer = Completer<String?>();
    _refreshCompleter = completer;
    try {
      final freshToken = await _firebaseAuthService.getIdToken(
        forceRefresh: true,
      );
      if (freshToken != null && freshToken.isNotEmpty) {
        await TokenStorage.saveIdToken(freshToken);
      }
      completer.complete(freshToken);
      return freshToken;
    } catch (_) {
      completer.complete(null);
      return null;
    } finally {
      _refreshCompleter = null;
    }
  }
}
