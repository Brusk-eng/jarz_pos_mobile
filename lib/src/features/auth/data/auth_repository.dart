import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/dio_provider.dart';
import '../../../core/session/session_manager.dart';
import '../../../core/network/cookie_manager.dart';
import '../../../core/constants/api_endpoints.dart';

class AuthRepository {
  AuthRepository(this._dio, this._sessionManager);

  final Dio _dio;
  final SessionManager _sessionManager;

  Future<bool> login(String username, String password) async {
    try {
      if (kDebugMode) {
        debugPrint('🔐 AUTH: Attempting login for user: $username');
      }
      final response = await _dio.post(
        ApiEndpoints.login,
        data: {'usr': username, 'pwd': password},
      );
      if (kDebugMode) {
        debugPrint('🔐 AUTH: Login response status: ${response.statusCode}');
        debugPrint('🔐 AUTH: Login response data: ${response.data}');
      }
      
      if (response.statusCode == 200) {
        // ERPNext returns {"message": "Logged In"} on success
        // Session cookie is automatically stored by SessionInterceptor
        if (kDebugMode) {
          debugPrint('🔐 AUTH: Login successful');
        }
        return true;
      }
      if (kDebugMode) {
        debugPrint('🔐 AUTH: Login failed - unexpected status code');
      }
      return false;
    } on DioException catch (e) {
      if (kDebugMode) {
        debugPrint('🔐 AUTH: Login DioException - type: ${e.type}, statusCode: ${e.response?.statusCode}');
        debugPrint('🔐 AUTH: Login error message: ${e.message}');
        debugPrint('🔐 AUTH: Login error response: ${e.response?.data}');
      }
      if (e.response?.statusCode == 401) {
        return false;
      }
      rethrow;
    } catch (e, stackTrace) {
      if (kDebugMode) {
        debugPrint('🔐 AUTH: Login unexpected error: $e');
        debugPrint('🔐 AUTH: Stack trace: $stackTrace');
      }
      rethrow;
    }
  }

  /// Whether the stored session still works, asked once at app start.
  ///
  /// Only a definite "no" from the server ends it: a 401, a Guest 403, or the
  /// server naming the caller Guest. A timeout, a 502 while a deploy restarts
  /// the backend, or a 426 from the update gate says nothing about the
  /// session, so the phone keeps it (2026-12-03: a cold start during a deploy
  /// sent the owner to the login screen). A session that really is dead is
  /// still caught by the first refused call through the session-expired gate.
  Future<bool> validateSession() async {
    try {
      final response = await _dio.post(
        ApiEndpoints.getLoggedUser,
      );
      if (response.statusCode != 200 || response.data == null) return false;
      final data = response.data;
      final user = data is Map ? '${data['message'] ?? ''}'.trim() : '';
      return user.toLowerCase() != 'guest';
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status == 401 || looksLikeDeadSession(status, e.response?.data)) {
        return false;
      }
      // The web has no stored session to fall back on: the browser holds it.
      return !kIsWeb;
    } catch (e) {
      return false;
    }
  }

  Future<void> logout() async {
    try {
      await _dio.post(ApiEndpoints.logout);
    } catch (e) {
      // Ignore logout errors
    } finally {
      await _sessionManager.clearSession();
      await CookieManager.clearCookies();
    }
  }
}

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final dio = ref.watch(dioProvider);
  final sessionManager = ref.watch(sessionManagerProvider);
  return AuthRepository(dio, sessionManager);
});
