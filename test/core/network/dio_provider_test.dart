import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jarz_pos/src/core/network/dio_provider.dart';
import 'package:jarz_pos/src/core/network/session_expired_signal.dart';

import '../../helpers/mock_services.dart';

/// The exact shape Frappe returns when the request ran as Guest because the
/// session is gone: `_server_messages` is a JSON string holding JSON strings.
Map<String, dynamic> _guestBody() => <String, dynamic>{
  'exc_type': 'PermissionError',
  '_server_messages': jsonEncode([
    jsonEncode({
      'message':
          'You are not permitted to access this resource. Login to access',
      'title': 'Message',
    }),
    jsonEncode({
      'message':
          'Function jarz_pos.api.notifications.get_pending_alerts is not '
          'whitelisted.',
      'title': 'Message',
    }),
  ]),
};

void main() {
  group('clearStoredSessionAfterUnauthorized', () {
    test('should skip local cleanup when running on web', () async {
      final sessionManager = MockSessionManager();
      var cookiesCleared = false;

      await sessionManager.saveSessionId('session-123');

      await clearStoredSessionAfterUnauthorized(
        isWeb: true,
        sessionManager: sessionManager,
        clearCookies: () async {
          cookiesCleared = true;
        },
      );

      expect(await sessionManager.getSessionId(), 'session-123');
      expect(cookiesCleared, isFalse);
    });

    test('should clear session and cookies when running natively', () async {
      final sessionManager = MockSessionManager();
      var cookiesCleared = false;

      await sessionManager.saveSessionId('session-123');

      await clearStoredSessionAfterUnauthorized(
        isWeb: false,
        sessionManager: sessionManager,
        clearCookies: () async {
          cookiesCleared = true;
        },
      );

      expect(await sessionManager.getSessionId(), isNull);
      expect(cookiesCleared, isTrue);
    });
  });

  // The discriminator that decides whether a 403 ends the session. Getting it
  // wrong in the permissive direction logs a supervisor-less user out of a
  // live till mid-shift; getting it wrong the other way leaves the poll flood
  // in place. Both directions are asserted here.
  group('looksLikeDeadSession', () {
    test('is true for the Guest 403 the alert poll actually receives', () {
      expect(looksLikeDeadSession(403, _guestBody()), isTrue);
    });

    test('is false for a plain role-denial 403', () {
      // THE regression guard: fleet_repository maps 403 to
      // FleetPermissionDeniedException and manager_providers uses it to hide
      // the manager menu. Neither may sign the operator out.
      final body = <String, dynamic>{
        'exc_type': 'PermissionError',
        '_server_messages': jsonEncode([
          jsonEncode({
            'message': 'Not permitted to view Fleet Vehicle',
            'title': 'Message',
          }),
        ]),
      };

      expect(looksLikeDeadSession(403, body), isFalse);
    });

    test('is false for a 403 with no body at all', () {
      expect(looksLikeDeadSession(403, null), isFalse);
      expect(looksLikeDeadSession(403, const <String, dynamic>{}), isFalse);
    });

    test('is false for a bare "not whitelisted" without the Guest sentence', () {
      // An authenticated call to a genuinely un-whitelisted method is a client
      // bug, not a dead session. Signing out on it would loop:
      // sign in -> poll -> sign out.
      final body = <String, dynamic>{
        'exc_type': 'PermissionError',
        '_server_messages': jsonEncode([
          jsonEncode({
            'message': 'Function jarz_pos.api.x.y is not whitelisted.',
            'title': 'Message',
          }),
        ]),
      };

      expect(looksLikeDeadSession(403, body), isFalse);
    });

    test('is true for an explicit session-expired exc_type', () {
      expect(
        looksLikeDeadSession(403, const {'exc_type': 'SessionExpired'}),
        isTrue,
      );
    });

    test('is true for 401 regardless of body', () {
      expect(looksLikeDeadSession(401, null), isTrue);
    });

    test('is false for every other status', () {
      for (final status in [200, 400, 404, 417, 426, 500, 502, null]) {
        expect(
          looksLikeDeadSession(status, _guestBody()),
          isFalse,
          reason: 'status $status must not end the session',
        );
      }
    });

    test('survives a non-Map body from an upstream proxy', () {
      expect(
        looksLikeDeadSession(403, '<html><body>Login to access</body></html>'),
        isTrue,
      );
      expect(looksLikeDeadSession(403, '<html>403 Forbidden</html>'), isFalse);
    });
  });

  // The wiring, not just the predicate: the interceptor is what actually
  // raises the gate, and it sits on the single Dio serving the whole app.
  group('SessionInterceptor reports a dead session', () {
    setUp(SessionExpiredSignal.instance.clear);
    tearDown(SessionExpiredSignal.instance.clear);

    Future<void> feedError({int? status, Object? body}) async {
      final interceptor = SessionInterceptor(
        MockSessionManager(),
        MockOfflineQueue(),
        '',
        isWebOverride: true,
      );
      final options = RequestOptions(
        path: '/api/method/jarz_pos.api.notifications.get_pending_alerts',
      );
      final completer = Completer<void>();
      interceptor.onError(
        DioException(
          requestOptions: options,
          type: DioExceptionType.badResponse,
          response: Response<dynamic>(
            requestOptions: options,
            statusCode: status,
            data: body,
          ),
        ),
        _CapturingErrorHandler(completer),
      );
      await completer.future;
    }

    test('latches the signal on the Guest 403 from the alert poll', () async {
      await feedError(status: 403, body: _guestBody());

      expect(SessionExpiredSignal.instance.expired.value, isTrue);
    });

    test('leaves the signal alone for a role-denial 403', () async {
      await feedError(
        status: 403,
        body: const {'message': 'Not permitted to view Fleet Vehicle'},
      );

      expect(SessionExpiredSignal.instance.expired.value, isFalse);
    });

    test('leaves the signal alone for a 500', () async {
      await feedError(status: 500, body: const {'message': 'boom'});

      expect(SessionExpiredSignal.instance.expired.value, isFalse);
    });
  });

  // 2026-12-03: the owner was logged out twice in 30 s after an update. Frappe
  // echoes the caller's sid (or sid=Guest) on every response, and the app
  // adopted every one, so requests that left before the login put the old
  // session / Guest back and their Guest 403s then ended the fresh login.
  group('a login is not undone by answers to older requests', () {
    setUp(SessionExpiredSignal.instance.clear);
    tearDown(SessionExpiredSignal.instance.clear);

    Response<dynamic> responseFor(
      String path,
      List<String> setCookie, {
      int status = 200,
    }) {
      final options = RequestOptions(path: path);
      return Response<dynamic>(
        requestOptions: options,
        statusCode: status,
        data: const {'message': 'ok'},
        headers: Headers.fromMap({'set-cookie': setCookie}),
      );
    }

    test('only the login answer carries a new session', () {
      expect(
        loginSessionIdFrom(
          responseFor('/api/method/login', ['sid=abc123; Path=/; HttpOnly']),
        ),
        'abc123',
      );
      expect(
        loginSessionIdFrom(
          responseFor('/api/method/jarz_pos.api.user.get_current_user_roles', [
            'sid=old999; Path=/',
          ]),
        ),
        isNull,
      );
      expect(
        loginSessionIdFrom(
          responseFor('/api/method/jarz_pos.api.app_release.get_app_requirement',
              ['sid=Guest; Path=/']),
        ),
        isNull,
      );
      expect(
        loginSessionIdFrom(responseFor('/api/method/login', ['sid=Guest'])),
        isNull,
      );
      expect(
        loginSessionIdFrom(
          responseFor('/api/method/login', ['sid=abc'], status: 401),
        ),
        isNull,
      );
    });

    Future<void> feedResponse(
      SessionInterceptor interceptor,
      Response<dynamic> response,
    ) async {
      final completer = Completer<void>();
      interceptor.onResponse(response, _CapturingResponseHandler(completer));
      await completer.future;
    }

    test('a late echo of sid=Guest or the old sid keeps the new login',
        () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final sessions = MockSessionManager();
      final interceptor = SessionInterceptor(
        sessions,
        MockOfflineQueue(),
        '',
        isWebOverride: false,
        sendBuildIdentity: false,
      );

      await feedResponse(
        interceptor,
        responseFor('/api/method/login', ['sid=new-sid; Path=/']),
      );
      expect(await sessions.getSessionId(), 'new-sid');

      await feedResponse(
        interceptor,
        responseFor('/api/method/jarz_pos.api.shift.get_active_shift',
            ['sid=old-sid; Path=/']),
      );
      await feedResponse(
        interceptor,
        responseFor('/api/method/jarz_pos.api.app_release.get_app_requirement',
            ['sid=Guest; Path=/']),
      );

      expect(await sessions.getSessionId(), 'new-sid');
    });

    Future<void> feedGuest403(
      SessionInterceptor interceptor, {
      required String? sentWith,
      int status = 403,
    }) async {
      final options = RequestOptions(
        path: '/api/method/jarz_pos.api.notifications.get_pending_alerts',
      )..extra[kRequestSidExtra] = sentWith;
      final completer = Completer<void>();
      interceptor.onError(
        DioException(
          requestOptions: options,
          type: DioExceptionType.badResponse,
          response: Response<dynamic>(
            requestOptions: options,
            statusCode: status,
            data: _guestBody(),
          ),
        ),
        _CapturingErrorHandler(completer),
      );
      await completer.future;
    }

    test('a Guest 403 sent before the login does not end it', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final sessions = MockSessionManager();
      await sessions.saveSessionId('new-sid');
      final interceptor = SessionInterceptor(
        sessions,
        MockOfflineQueue(),
        '',
        isWebOverride: false,
        sendBuildIdentity: false,
      );

      await feedGuest403(interceptor, sentWith: null);
      await feedGuest403(interceptor, sentWith: 'old-sid');
      await feedGuest403(interceptor, sentWith: 'old-sid', status: 401);

      expect(SessionExpiredSignal.instance.expired.value, isFalse);
      expect(await sessions.getSessionId(), 'new-sid');
    });

    test('a Guest 403 on the current session still ends it', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final sessions = MockSessionManager();
      await sessions.saveSessionId('dead-sid');
      final interceptor = SessionInterceptor(
        sessions,
        MockOfflineQueue(),
        '',
        isWebOverride: false,
        sendBuildIdentity: false,
      );

      await feedGuest403(interceptor, sentWith: 'dead-sid');

      expect(SessionExpiredSignal.instance.expired.value, isTrue);
    });

    test('an unstamped request is judged as before', () {
      expect(
        requestUsedCurrentSession(RequestOptions(path: '/x'), 'any'),
        isTrue,
      );
    });
  });

  // A Task Board mutation the user saw fail is retried by hand; a queued copy
  // replayed later would create a second task. They must never be queued.
  group('offline replay exclusion', () {
    RequestOptions post(String method) =>
        RequestOptions(path: '/api/method/$method', method: 'POST');

    test('still queues an ordinary create POST', () {
      expect(
        shouldQueueForOfflineReplay(
          post('jarz_pos.api.invoices.create_pos_invoice'),
        ),
        isTrue,
      );
    });

    test('never queues a task board call, create_task included', () {
      for (final m in const [
        'create_task',
        'set_status',
        'add_entry',
        'upload_attachment',
      ]) {
        expect(
          shouldQueueForOfflineReplay(post('jarz_pos.api.tasks.$m')),
          isFalse,
          reason: m,
        );
      }
    });

    test('never queues a GET', () {
      expect(
        shouldQueueForOfflineReplay(
          RequestOptions(path: '/api/method/x.create_y', method: 'GET'),
        ),
        isFalse,
      );
    });

    test('the interceptor leaves the queue empty for a dropped create_task',
        () async {
      final queue = MockOfflineQueue();
      final interceptor = SessionInterceptor(
        MockSessionManager(),
        queue,
        '',
        isWebOverride: true,
      );
      final options = post('jarz_pos.api.tasks.create_task');
      final completer = Completer<void>();
      interceptor.onError(
        DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
        ),
        _CapturingErrorHandler(completer),
      );
      await completer.future;

      expect(await queue.getPendingTransactions(), isEmpty);
    });
  });

  group('SessionExpiredSignal', () {
    setUp(SessionExpiredSignal.instance.clear);
    tearDown(SessionExpiredSignal.instance.clear);

    test('stays latched until cleared', () {
      SessionExpiredSignal.instance.report();
      SessionExpiredSignal.instance.report();
      expect(SessionExpiredSignal.instance.expired.value, isTrue);

      SessionExpiredSignal.instance.clear();
      expect(SessionExpiredSignal.instance.expired.value, isFalse);
    });

    test('clear() also lifts a deferred client flip', () {
      SessionExpiredSignal.instance.deferClientFlip();
      expect(SessionExpiredSignal.instance.clientFlipDeferred, isTrue);

      SessionExpiredSignal.instance.clear();
      expect(SessionExpiredSignal.instance.clientFlipDeferred, isFalse);
    });
  });
}

/// Lets the test await the interceptor's async `onResponse`.
class _CapturingResponseHandler extends ResponseInterceptorHandler {
  _CapturingResponseHandler(this._completer);

  final Completer<void> _completer;

  void _finish() {
    if (!_completer.isCompleted) _completer.complete();
  }

  @override
  void next(Response<dynamic> response) => _finish();

  @override
  void resolve(Response<dynamic> response) => _finish();

  @override
  void reject(DioException error, [bool callFollowingErrorInterceptor = false]) =>
      _finish();
}

/// Lets the test await the interceptor's async `onError` without a real Dio.
class _CapturingErrorHandler extends ErrorInterceptorHandler {
  _CapturingErrorHandler(this._completer);

  final Completer<void> _completer;

  void _finish() {
    if (!_completer.isCompleted) _completer.complete();
  }

  @override
  void next(DioException err) => _finish();

  @override
  void reject(DioException error) => _finish();

  @override
  void resolve(Response<dynamic> response) => _finish();
}
