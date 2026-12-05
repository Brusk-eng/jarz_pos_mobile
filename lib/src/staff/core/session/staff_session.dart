import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/cookie_manager.dart';
import '../../../core/session/session_manager.dart';
import '../api/staff_api.dart';

enum StaffAuthStatus { checking, loggedOut, loggedIn }

class StaffAuthState {
  const StaffAuthState(this.status, {this.error});
  final StaffAuthStatus status;
  final String? error; // 'BAD_CREDENTIALS' | 'NETWORK' | server text
}

/// Login state. Session cookie handling is the POS session interceptor's job;
/// this only drives the screens.
class StaffAuthController extends StateNotifier<StaffAuthState> {
  StaffAuthController(this._ref)
    : super(const StaffAuthState(StaffAuthStatus.checking)) {
    _ref.read(staffDeadSessionProvider.notifier).state = onSessionExpired;
  }

  final Ref _ref;

  Future<void> restore() async {
    final dio = _ref.read(staffDioProvider);
    try {
      if (!kIsWeb && !await SessionManager().hasValidSession()) {
        state = const StaffAuthState(StaffAuthStatus.loggedOut);
        return;
      }
      final r = await dio.get('/api/method/frappe.auth.get_logged_user');
      final user = r.data is Map ? '${(r.data as Map)['message'] ?? ''}' : '';
      state = StaffAuthState(
        user.isEmpty || user.toLowerCase() == 'guest'
            ? StaffAuthStatus.loggedOut
            : StaffAuthStatus.loggedIn,
      );
    } on DioException catch (e) {
      final s = e.response?.statusCode;
      if (s == 401 || s == 403) {
        state = const StaffAuthState(StaffAuthStatus.loggedOut);
      } else {
        // Offline / deploy restart: keep the stored session (native only).
        state = StaffAuthState(
          kIsWeb ? StaffAuthStatus.loggedOut : StaffAuthStatus.loggedIn,
        );
      }
    } catch (_) {
      state = const StaffAuthState(StaffAuthStatus.loggedOut);
    }
  }

  Future<bool> login(String user, String password) async {
    final dio = _ref.read(staffDioProvider);
    try {
      final r = await dio.post(
        '/api/method/login',
        data: {'usr': user.trim(), 'pwd': password},
      );
      if (r.statusCode == 200) {
        _ref.invalidate(staffBootstrapProvider);
        state = const StaffAuthState(StaffAuthStatus.loggedIn);
        return true;
      }
      state = const StaffAuthState(
        StaffAuthStatus.loggedOut,
        error: 'BAD_CREDENTIALS',
      );
    } on DioException catch (e) {
      final s = e.response?.statusCode;
      state = StaffAuthState(
        StaffAuthStatus.loggedOut,
        error: (s == 401 || s == 403) ? 'BAD_CREDENTIALS' : 'NETWORK',
      );
    }
    return false;
  }

  void onSessionExpired() {
    if (state.status == StaffAuthStatus.loggedIn) {
      _clearLocal();
      state = const StaffAuthState(StaffAuthStatus.loggedOut);
    }
  }

  Future<void> logout() async {
    try {
      await _ref.read(staffDioProvider).post('/api/method/logout');
    } catch (_) {}
    await _clearLocal();
    _ref.invalidate(staffBootstrapProvider);
    state = const StaffAuthState(StaffAuthStatus.loggedOut);
  }

  Future<void> _clearLocal() async {
    await SessionManager().clearSession();
    await CookieManager.clearCookies();
  }
}

final staffAuthProvider =
    StateNotifierProvider<StaffAuthController, StaffAuthState>(
      (ref) => StaffAuthController(ref),
    );

/// `jarz_pos.api.staff.get_staff_bootstrap` result. [linked] is false when the
/// account has no Active Employee.
final staffBootstrapProvider = FutureProvider<Map<String, dynamic>>((ref) async {
  final api = ref.watch(staffApiProvider);
  return api.get('jarz_pos.api.staff.get_staff_bootstrap');
});

extension StaffBootstrapX on Map<String, dynamic> {
  bool get linked =>
      this['ok'] != false && '${this['employee'] ?? ''}'.trim().isNotEmpty;
  bool get isApprover => this['is_approver'] == true;
  String get displayName =>
      '${this['employee_name'] ?? this['full_name'] ?? ''}'.trim();
  Map<String, dynamic> get features {
    final f = this['features'];
    return f is Map ? Map<String, dynamic>.from(f) : const {};
  }
}
