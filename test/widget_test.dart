import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rahmoon_web/auth_page.dart';
import 'package:rahmoon_web/main.dart';
import 'package:rahmoon_web/profile_access.dart';
import 'package:rahmoon_web/reset_password_page.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _MemoryAuthStorage implements GotrueAsyncStorage {
  final Map<String, String> _values = {};

  @override
  Future<String?> getItem({required String key}) async => _values[key];

  @override
  Future<void> setItem({required String key, required String value}) async {
    _values[key] = value;
  }

  @override
  Future<void> removeItem({required String key}) async {
    _values.remove(key);
  }
}

class _MemorySessionStorage implements LocalStorage {
  _MemorySessionStorage(this.value);

  String? value;
  final Completer<void> removed = Completer<void>();
  final Completer<void> recoveryRead = Completer<void>();
  int _accessCount = 0;

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> hasAccessToken() async => value != null;

  @override
  Future<String?> accessToken() async {
    _accessCount++;
    if (_accessCount == 2 && !recoveryRead.isCompleted) {
      recoveryRead.complete();
    }
    return value;
  }

  @override
  Future<void> removePersistedSession() async {
    value = null;
    if (!removed.isCompleted) removed.complete();
  }

  @override
  Future<void> persistSession(String persistSessionString) async {
    value = persistSessionString;
  }
}

({SupabaseClient client, MockClient transport}) _createTestSupabaseClient(
  Future<http.Response> Function(http.Request request) handler,
) {
  final transport = MockClient(handler);
  final client = SupabaseClient(
    'https://unit-test.supabase.co',
    'test-publishable-key',
    httpClient: transport,
    authOptions: AuthClientOptions(
      autoRefreshToken: false,
      pkceAsyncStorage: _MemoryAuthStorage(),
    ),
  );
  return (client: client, transport: transport);
}

Future<void> _disposeTestSupabaseClient(
  ({SupabaseClient client, MockClient transport}) testClient,
) async {
  await testClient.client.realtime.disconnect();
  testClient.client.auth.dispose();
  testClient.transport.close();
}

String _authResponseBody({bool includeSession = true}) {
  final user = {
    'id': 'user-id',
    'app_metadata': <String, dynamic>{},
    'user_metadata': <String, dynamic>{},
    'aud': 'authenticated',
    'created_at': '2026-01-01T00:00:00Z',
    'email': 'test@example.test',
  };
  if (!includeSession) return jsonEncode(user);
  return jsonEncode({
    'access_token': 'test-access-token',
    'refresh_token': 'test-refresh-token',
    'token_type': 'bearer',
    'expires_in': 3600,
    'user': user,
  });
}

Session _session(String token, {String userId = 'user-id'}) {
  return Session(
    accessToken: token,
    refreshToken: 'refresh-$token',
    tokenType: 'bearer',
    user: User(
      id: userId,
      appMetadata: const {},
      userMetadata: null,
      aud: 'authenticated',
      createdAt: '2026-01-01T00:00:00Z',
    ),
  );
}

class _FakeRecoveryPasswordAuth implements RecoveryPasswordAuth {
  _FakeRecoveryPasswordAuth(this.session, {this.updateError});

  final Session? session;
  final Object? updateError;
  int updateUserCalls = 0;
  int signOutCalls = 0;

  @override
  Future<Session?> getSession() async => session;

  @override
  Session? get currentSession => session;

  @override
  Future<void> updateUser(String password) async {
    updateUserCalls++;
    if (updateError case final error?) throw error;
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('shows configuration error before Supabase is initialized', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      RahmoonApp(
        recoveryFlow: RecoveryFlowState(),
        configurationError: 'إعداد ناقص للاختبار.',
      ),
    );

    expect(find.text('رحمون ويب'), findsOneWidget);
    expect(find.text('إعداد ناقص للاختبار.'), findsOneWidget);
  });

  testWidgets('shows Arabic email and phone registration modes', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: AuthPage()));

    expect(find.text('رحمون ويب'), findsOneWidget);
    expect(find.text('تسجيل الدخول'), findsOneWidget);
    expect(
      Directionality.of(tester.element(find.text('رحمون ويب'))),
      TextDirection.rtl,
    );

    await tester.tap(find.text('إنشاء حساب جديد'));
    await tester.pumpAndSettle();
    expect(find.text('إنشاء حساب'), findsOneWidget);

    await tester.tap(find.text('رقم الهاتف'));
    await tester.pumpAndSettle();

    expect(find.text('إرسال طلب التسجيل'), findsOneWidget);
    expect(find.textContaining('سيبقى الطلب قيد المراجعة'), findsOneWidget);
  });

  testWidgets(
    'does not use context after phone registration page is disposed',
    (WidgetTester tester) async {
      final requestStarted = Completer<void>();
      final response = Completer<http.Response>();
      final testClient = _createTestSupabaseClient((_) async {
        requestStarted.complete();
        return response.future;
      });

      try {
        await tester.pumpWidget(
          MaterialApp(home: AuthPage(client: testClient.client)),
        );
        await tester.tap(find.text('رقم الهاتف'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).at(0), 'Test User');
        await tester.enterText(find.byType(TextField).at(1), 'test-user');
        await tester.enterText(find.byType(TextField).at(2), '+15555550123');
        await tester.tap(find.text('إرسال طلب التسجيل'));
        await tester.pump();
        await requestStarted.future.timeout(const Duration(seconds: 2));

        await tester.pumpWidget(const SizedBox.shrink());
        response.complete(http.Response('', 201));
        await tester.pump();

        expect(tester.takeException(), isNull);
      } finally {
        if (!response.isCompleted) {
          response.complete(http.Response('', 201));
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await _disposeTestSupabaseClient(testClient);
      }
    },
  );

  testWidgets('shows the system admin badge only for admin users', (
    WidgetTester tester,
  ) async {
    Future<void> expectAdminBadge(bool isAdmin) async {
      final testClient = _createTestSupabaseClient((request) async {
        if (request.url.path.endsWith('/user_roles')) {
          return http.Response(
            jsonEncode({'role': isAdmin ? 'admin' : 'user'}),
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response(
          jsonEncode({'id': 'user-id', 'display_name': 'Test'}),
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      });

      try {
        await tester.pumpWidget(
          MaterialApp(
            home: HomePage(
              profileAccess: ProfileAccess(testClient.client),
              userId: 'user-id',
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('مدير النظام'),
          isAdmin ? findsOneWidget : findsNothing,
        );
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await _disposeTestSupabaseClient(testClient);
      }
    }

    await expectAdminBadge(true);
    await expectAdminBadge(false);
  });

  testWidgets('shows real-data empty states and account settings', (
    WidgetTester tester,
  ) async {
    final testClient = _createTestSupabaseClient((request) async {
      if (request.url.path.endsWith('/user_roles')) {
        return http.Response(
          jsonEncode({'role': 'user'}),
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response(
        jsonEncode({'id': 'user-id', 'display_name': 'Rahmon User'}),
        200,
        request: request,
        headers: {'content-type': 'application/json'},
      );
    });

    try {
      await tester.pumpWidget(
        MaterialApp(
          home: HomePage(
            profileAccess: ProfileAccess(testClient.client),
            userId: 'user-id',
            userEmail: 'rahmon@example.test',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('رحمون ويب'), findsOneWidget);
      expect(find.text('لا توجد محادثات بعد'), findsOneWidget);
      expect(
        find.textContaining('ستظهر محادثاتك هنا عند تفعيلها.'),
        findsOneWidget,
      );
      expect(find.text('Rahmon User'), findsNothing);

      await tester.tap(find.text('محادثة جديدة'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('خدمة المحادثات وجهات الاتصال غير مفعّلة'),
        findsOneWidget,
      );
      await tester.tap(find.text('حسنًا'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('الحالات'));
      await tester.pumpAndSettle();
      expect(find.text('لا توجد حالات بعد'), findsOneWidget);
      expect(find.textContaining('لن نعرض محتوى تجريبيًا'), findsOneWidget);

      await tester.tap(find.text('المكالمات'));
      await tester.pumpAndSettle();
      expect(find.text('المكالمات غير متاحة بعد'), findsOneWidget);
      expect(
        find.textContaining('لا توجد سجلات مكالمات حقيقية'),
        findsOneWidget,
      );

      await tester.tap(find.text('الإعدادات'));
      await tester.pumpAndSettle();
      expect(find.text('Rahmon User'), findsOneWidget);
      expect(find.text('rahmon@example.test'), findsOneWidget);
      expect(find.text('تسجيل الخروج'), findsOneWidget);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await _disposeTestSupabaseClient(testClient);
    }
  });

  testWidgets('ignores a stale profile load after switching A to B to A', (
    WidgetTester tester,
  ) async {
    final oldRoleRequestStarted = Completer<void>();
    final releaseOldRoleRequest = Completer<http.Response>();
    final bProfileRequestStarted = Completer<void>();
    final latestAProfileRequestStarted = Completer<void>();
    var aRoleRequestCount = 0;
    late http.Request oldRoleRequest;
    final testClient = _createTestSupabaseClient((request) async {
      if (request.url.path.endsWith('/user_roles')) {
        final userId = request.url.queryParameters['user_id'];
        if (userId == 'eq.user-a') {
          aRoleRequestCount++;
          if (aRoleRequestCount == 1) {
            oldRoleRequest = request;
            oldRoleRequestStarted.complete();
            return releaseOldRoleRequest.future;
          }
        }
        return http.Response(
          jsonEncode({'role': 'user'}),
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }

      final userId = request.url.queryParameters['id'];
      if (userId == 'eq.user-b' && !bProfileRequestStarted.isCompleted) {
        bProfileRequestStarted.complete();
      }
      if (userId == 'eq.user-a' &&
          aRoleRequestCount == 2 &&
          !latestAProfileRequestStarted.isCompleted) {
        latestAProfileRequestStarted.complete();
      }
      return http.Response(
        jsonEncode({'id': userId?.substring(3), 'display_name': 'Test'}),
        200,
        request: request,
        headers: {'content-type': 'application/json'},
      );
    });

    var userId = 'user-a';
    late StateSetter updateHomePage;

    try {
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              updateHomePage = setState;
              return HomePage(
                profileAccess: ProfileAccess(testClient.client),
                userId: userId,
              );
            },
          ),
        ),
      );
      await oldRoleRequestStarted.future.timeout(const Duration(seconds: 2));

      updateHomePage(() => userId = 'user-b');
      await tester.pump();
      await bProfileRequestStarted.future.timeout(const Duration(seconds: 2));
      await tester.pumpAndSettle();

      updateHomePage(() => userId = 'user-a');
      await tester.pump();
      await latestAProfileRequestStarted.future.timeout(
        const Duration(seconds: 2),
      );
      await tester.pumpAndSettle();
      expect(find.text('لا توجد محادثات بعد'), findsOneWidget);

      releaseOldRoleRequest.complete(
        http.Response(
          jsonEncode({'message': 'Old request failed'}),
          500,
          request: oldRoleRequest,
          headers: {'content-type': 'application/json'},
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('لا توجد محادثات بعد'), findsOneWidget);
      expect(
        find.text(
          'تعذّر تحميل بيانات الحساب. تحقق من الاتصال ثم أعد المحاولة.',
        ),
        findsNothing,
      );
    } finally {
      if (!releaseOldRoleRequest.isCompleted) {
        releaseOldRoleRequest.complete(
          http.Response(
            jsonEncode({'message': 'Old request cancelled'}),
            500,
            request: oldRoleRequest,
            headers: {'content-type': 'application/json'},
          ),
        );
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await _disposeTestSupabaseClient(testClient);
    }
  });

  testWidgets('shows profile access error after the 20-second timeout', (
    WidgetTester tester,
  ) async {
    final roleRequestStarted = Completer<void>();
    final releaseRoleRequest = Completer<http.Response>();
    final testClient = _createTestSupabaseClient((request) async {
      if (request.url.path.endsWith('/user_roles')) {
        roleRequestStarted.complete();
        return releaseRoleRequest.future;
      }
      return http.Response(
        jsonEncode({'id': 'user-a', 'display_name': 'Test'}),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    try {
      await tester.pumpWidget(
        MaterialApp(
          home: HomePage(
            profileAccess: ProfileAccess(testClient.client),
            userId: 'user-a',
          ),
        ),
      );
      await roleRequestStarted.future.timeout(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 20));
      await tester.pump();

      expect(
        find.text(
          'تعذّر تحميل بيانات الحساب. تحقق من الاتصال ثم أعد المحاولة.',
        ),
        findsOneWidget,
      );
      expect(find.text('إعادة المحاولة'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    } finally {
      if (!releaseRoleRequest.isCompleted) {
        releaseRoleRequest.complete(
          http.Response(
            jsonEncode({'role': 'admin'}),
            200,
            headers: {'content-type': 'application/json'},
          ),
        );
      }
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      await _disposeTestSupabaseClient(testClient);
    }
  });

  testWidgets('ignores a late result after timeout and retry', (
    WidgetTester tester,
  ) async {
    final oldRoleRequestStarted = Completer<void>();
    final releaseOldRoleRequest = Completer<http.Response>();
    final retryRoleRequestStarted = Completer<void>();
    final retryProfileRequestStarted = Completer<void>();
    final oldProfileRequestStarted = Completer<void>();
    final releaseOldProfileRequest = Completer<http.Response>();
    var roleRequestCount = 0;
    var profileRequestCount = 0;
    http.Request? oldRoleHttpRequest;
    http.Request? oldProfileHttpRequest;
    final testClient = _createTestSupabaseClient((request) async {
      if (request.url.path.endsWith('/user_roles')) {
        roleRequestCount++;
        if (roleRequestCount == 1) {
          oldRoleHttpRequest = request;
          oldRoleRequestStarted.complete();
          return releaseOldRoleRequest.future;
        }
        retryRoleRequestStarted.complete();
        return http.Response(
          jsonEncode({'role': 'user'}),
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }

      profileRequestCount++;
      if (profileRequestCount == 1) {
        retryProfileRequestStarted.complete();
        return http.Response(
          jsonEncode({'id': 'user-a', 'display_name': 'Current account'}),
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }
      oldProfileHttpRequest = request;
      oldProfileRequestStarted.complete();
      return releaseOldProfileRequest.future;
    });

    try {
      await tester.pumpWidget(
        MaterialApp(
          home: HomePage(
            profileAccess: ProfileAccess(testClient.client),
            userId: 'user-a',
          ),
        ),
      );
      await oldRoleRequestStarted.future.timeout(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 20));
      await tester.pump();
      expect(
        find.text(
          'تعذّر تحميل بيانات الحساب. تحقق من الاتصال ثم أعد المحاولة.',
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('إعادة المحاولة'));
      await tester.pump();
      await retryRoleRequestStarted.future.timeout(const Duration(seconds: 2));
      await retryProfileRequestStarted.future.timeout(
        const Duration(seconds: 2),
      );
      await tester.pumpAndSettle();
      expect(find.text('لا توجد محادثات بعد'), findsOneWidget);
      dynamic homeState = tester.state(find.byType(HomePage));
      expect(
        homeState.profileAccessResult.profile['display_name'],
        'Current account',
      );
      expect(homeState.profileAccessResult.isAdmin, isFalse);

      releaseOldRoleRequest.complete(
        http.Response(
          jsonEncode({'role': 'admin'}),
          200,
          request: oldRoleHttpRequest!,
          headers: {'content-type': 'application/json'},
        ),
      );
      await oldProfileRequestStarted.future.timeout(const Duration(seconds: 2));
      releaseOldProfileRequest.complete(
        http.Response(
          jsonEncode({'id': 'user-a', 'display_name': 'Stale account'}),
          200,
          request: oldProfileHttpRequest!,
          headers: {'content-type': 'application/json'},
        ),
      );
      await tester.pumpAndSettle();

      homeState = tester.state(find.byType(HomePage));
      expect(find.text('لا توجد محادثات بعد'), findsOneWidget);
      expect(
        homeState.profileAccessResult.profile['display_name'],
        'Current account',
      );
      expect(homeState.profileAccessResult.isAdmin, isFalse);
    } finally {
      if (!releaseOldRoleRequest.isCompleted && oldRoleHttpRequest != null) {
        releaseOldRoleRequest.complete(
          http.Response(
            jsonEncode({'role': 'admin'}),
            200,
            request: oldRoleHttpRequest,
            headers: {'content-type': 'application/json'},
          ),
        );
      }
      if (!releaseOldProfileRequest.isCompleted &&
          oldProfileHttpRequest != null) {
        releaseOldProfileRequest.complete(
          http.Response(
            jsonEncode({'id': 'user-a', 'display_name': 'Stale account'}),
            200,
            request: oldProfileHttpRequest,
            headers: {'content-type': 'application/json'},
          ),
        );
      }
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      await _disposeTestSupabaseClient(testClient);
    }
  });

  testWidgets('email signup uses app callback and assigns no role', (
    WidgetTester tester,
  ) async {
    http.Request? signupRequest;
    final testClient = _createTestSupabaseClient((request) async {
      signupRequest = request;
      return http.Response(
        _authResponseBody(includeSession: false),
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    await tester.pumpWidget(
      MaterialApp(home: AuthPage(client: testClient.client)),
    );
    await tester.tap(find.text('إنشاء حساب جديد'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'New User');
    await tester.enterText(fields.at(1), 'new-user');
    await tester.enterText(fields.at(2), 'new@example.test');
    await tester.enterText(fields.at(3), 'test-password');
    await tester.tap(find.text('إنشاء حساب'));
    await tester.pumpAndSettle();

    expect(signupRequest?.url.path, endsWith('/signup'));
    expect(
      signupRequest?.url.queryParameters['redirect_to'],
      emailConfirmationRedirectUri,
    );
    expect(emailConfirmationRedirectUri, isNot(passwordRecoveryRedirectUri));
    final body = jsonDecode(signupRequest!.body) as Map<String, dynamic>;
    final userMetadata = body['data'] as Map<String, dynamic>;
    expect(userMetadata['display_name'], 'New User');
    expect(userMetadata['username'], 'new-user');
    expect(userMetadata.containsKey('role'), isFalse);
    expect(body.containsKey('role'), isFalse);
    expect(
      find.text('تم إنشاء طلب الحساب. افتح رسالة تأكيد البريد الإلكتروني.'),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await _disposeTestSupabaseClient(testClient);
  });

  testWidgets('email login establishes a session and signout clears it', (
    WidgetTester tester,
  ) async {
    final requests = <http.Request>[];
    final testClient = _createTestSupabaseClient((request) async {
      requests.add(request);
      if (request.url.path.endsWith('/token')) {
        return http.Response(
          _authResponseBody(),
          200,
          headers: {'content-type': 'application/json'},
        );
      }
      if (request.url.path.endsWith('/logout')) {
        return http.Response('', 204);
      }
      return http.Response('{}', 200);
    });

    await tester.pumpWidget(
      MaterialApp(home: AuthPage(client: testClient.client)),
    );
    await tester.enterText(find.byType(TextField).at(0), 'admin@example.test');
    await tester.enterText(find.byType(TextField).at(1), 'test-password');
    await tester.tap(find.text('تسجيل الدخول'));
    await tester.pumpAndSettle();

    expect(testClient.client.auth.currentSession?.user.id, 'user-id');
    expect(
      requests.any(
        (request) =>
            request.url.path.endsWith('/token') &&
            request.url.queryParameters['grant_type'] == 'password',
      ),
      isTrue,
    );

    await testClient.client.auth.signOut();
    expect(testClient.client.auth.currentSession, isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await _disposeTestSupabaseClient(testClient);
  });

  testWidgets('password recovery request uses the app callback', (
    WidgetTester tester,
  ) async {
    http.Request? recoveryRequest;
    final testClient = _createTestSupabaseClient((request) async {
      recoveryRequest = request;
      return http.Response('', 200);
    });

    await tester.pumpWidget(
      MaterialApp(home: AuthPage(client: testClient.client)),
    );
    await tester.enterText(find.byType(TextField).at(0), 'user@example.test');
    await tester.tap(find.text('نسيت كلمة المرور؟'));
    await tester.pumpAndSettle();

    expect(recoveryRequest?.url.path, endsWith('/recover'));
    expect(
      recoveryRequest?.url.queryParameters['redirect_to'],
      passwordRecoveryRedirectUri,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await _disposeTestSupabaseClient(testClient);
  });

  test('Supabase restores and clears a persisted session locally', () async {
    final persistedSession = jsonEncode(_session('persisted-token').toJson());
    final localStorage = _MemorySessionStorage(persistedSession);
    final requests = <String>[];
    final transport = MockClient((request) async {
      requests.add(request.url.path);
      if (request.url.path.endsWith('/logout')) {
        return http.Response('', 204);
      }
      throw StateError('Unexpected mocked HTTP request.');
    });
    var initialized = false;

    try {
      await Supabase.initialize(
        url: 'https://unit-test.supabase.co',
        publishableKey: 'test-publishable-key',
        httpClient: transport,
        authOptions: FlutterAuthClientOptions(
          autoRefreshToken: false,
          detectSessionInUri: false,
          localStorage: localStorage,
          pkceAsyncStorage: _MemoryAuthStorage(),
        ),
      ).timeout(const Duration(seconds: 5));
      initialized = true;

      final client = Supabase.instance.client;
      await localStorage.recoveryRead.future.timeout(
        const Duration(seconds: 2),
      );
      await Future<void>.delayed(Duration.zero);
      expect(client.auth.currentSession?.user.id, 'user-id');
      expect(localStorage.value, isNotNull);

      await client.auth.signOut().timeout(const Duration(seconds: 5));
      await localStorage.removed.future.timeout(const Duration(seconds: 2));

      expect(client.auth.currentSession, isNull);
      expect(localStorage.value, isNull);
      expect(requests, ['/auth/v1/logout']);
    } finally {
      if (initialized) {
        await Supabase.instance.dispose().timeout(const Duration(seconds: 5));
      }
      transport.close();
    }
  });

  testWidgets('explains missing Supabase configuration without crashing', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      RahmoonApp(
        recoveryFlow: RecoveryFlowState(),
        configurationError: 'إعداد ناقص للاختبار.',
      ),
    );

    expect(find.text('رحمون ويب'), findsOneWidget);
    expect(find.text('إعداد ناقص للاختبار.'), findsOneWidget);
    expect(find.textContaining('لا تضع service_role'), findsOneWidget);
  });

  test('maps registered-account error to Arabic', () {
    expect(
      authErrorMessage(Exception('User already registered')),
      'هذا البريد مسجل مسبقاً. سجّل الدخول أو استخدم استعادة كلمة المرور.',
    );
  });

  test('maps invalid credentials to Arabic', () {
    expect(
      authErrorMessage(Exception('Invalid login credentials')),
      'البريد الإلكتروني أو كلمة المرور غير صحيحة.',
    );
  });

  test('shows weak-password code and HTTP status in Arabic', () {
    final message = authErrorMessage(
      AuthWeakPasswordException(
        message: 'Password does not meet requirements',
        statusCode: '422',
        reasons: const [],
      ),
    );

    expect(message, contains('رفضت الخدمة كلمة المرور'));
    expect(message, contains('رمز الخطأ: weak_password'));
    expect(message, contains('HTTP: 422'));
  });

  test('distinguishes an Auth network failure from a server rejection', () {
    expect(
      authErrorMessage(AuthRetryableFetchException()),
      'تعذر الاتصال بخدمة المصادقة. تحقق من الإنترنت وحاول مجدداً.',
    );
    expect(
      authErrorMessage(
        const AuthApiException(
          'Internal server error',
          statusCode: '503',
          code: 'unexpected_failure',
        ),
      ),
      contains('حدث خطأ في خادم المصادقة'),
    );
    expect(
      authErrorMessage(
        const AuthApiException(
          'Request rejected',
          statusCode: '422',
          code: 'validation_failed',
        ),
      ),
      contains('رفضت خدمة المصادقة الطلب'),
    );
  });

  test('auth diagnostic logs contain only safe error metadata', () {
    final capturedLogs = <String>[];
    final previousDebugPrint = debugPrint;
    debugPrint = (message, {wrapWidth}) {
      if (message != null) capturedLogs.add(message);
    };
    try {
      logAuthFailure(
        'Password update',
        const AuthApiException(
          'password=secret-value access_token=private-token',
          statusCode: '503',
          code: 'unexpected_failure',
        ),
      );
    } finally {
      debugPrint = previousDebugPrint;
    }

    final log = capturedLogs.join('\n');
    expect(log, contains('code=unexpected_failure'));
    expect(log, contains('statusCode=503'));
    expect(log, isNot(contains('secret-value')));
    expect(log, isNot(contains('private-token')));
  });

  testWidgets('retains recovery event received before the page is built', (
    WidgetTester tester,
  ) async {
    final recoveryFlow = RecoveryFlowState();
    final authEvents = StreamController<AuthState>.broadcast();
    recoveryFlow.listenForAuthChanges(authEvents.stream);
    final recoverySession = _session('recovery-token');
    authEvents.add(
      AuthState(AuthChangeEvent.passwordRecovery, recoverySession),
    );
    await tester.pump();
    expect(recoveryFlow.recoverySession, same(recoverySession));

    await tester.pumpWidget(
      MaterialApp(
        home: ResetPasswordPage(
          onFinished: () {},
          recoverySession: recoveryFlow.recoverySession,
          isRecoverySession: recoveryFlow.isCurrentRecoverySession,
        ),
      ),
    );

    expect(find.text('إنشاء كلمة مرور جديدة'), findsOneWidget);
    expect(find.text('تغيير كلمة المرور'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await authEvents.close();
    recoveryFlow.dispose();
  });

  testWidgets('stays safe when no recovery event arrives', (
    WidgetTester tester,
  ) async {
    final recoveryFlow = RecoveryFlowState()
      ..handleRecoveryUri(Uri.parse('rahmoon://auth/reset-password'));

    await tester.pumpWidget(
      MaterialApp(
        home: ResetPasswordPage(
          onFinished: () {},
          recoverySession: recoveryFlow.recoverySession,
          isRecoverySession: recoveryFlow.isCurrentRecoverySession,
        ),
      ),
    );

    expect(find.text('جارٍ التحقق من رابط الاستعادة...'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('تغيير كلمة المرور'), findsNothing);
    expect(
      await recoveryFlow.isCurrentRecoverySession(_session('ordinary-token')),
      isFalse,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    recoveryFlow.dispose();
  });

  test('email confirmation callback does not enter recovery mode', () {
    final recoveryFlow = RecoveryFlowState()
      ..handleRecoveryUri(Uri.parse(emailConfirmationRedirectUri));

    expect(recoveryFlow.recoveryMode, isFalse);
    expect(recoveryFlow.recoveryLinkPending, isFalse);
    recoveryFlow.dispose();
  });

  test('ordinary sign-in never grants recovery permission', () async {
    final recoveryFlow = RecoveryFlowState();
    final recoverySession = _session('recovery-token');
    final ordinarySession = _session('ordinary-token');

    recoveryFlow.handleAuthState(
      AuthState(AuthChangeEvent.passwordRecovery, recoverySession),
    );
    final pendingCheck = recoveryFlow.isCurrentRecoverySession(ordinarySession);

    recoveryFlow.handleAuthState(
      AuthState(AuthChangeEvent.signedIn, ordinarySession),
    );

    expect(recoveryFlow.recoveryMode, isFalse);
    expect(recoveryFlow.recoverySession, isNull);
    expect(await pendingCheck, isFalse);
    recoveryFlow.dispose();
  });

  test(
    'waits for tokenRefreshed before accepting a refreshed session',
    () async {
      final recoveryFlow = RecoveryFlowState();
      final recoverySession = _session('recovery-token');
      final refreshedSession = _session('refreshed-token');
      recoveryFlow.handleAuthState(
        AuthState(AuthChangeEvent.passwordRecovery, recoverySession),
      );

      var checkCompleted = false;
      final check = recoveryFlow
          .isCurrentRecoverySession(refreshedSession)
          .then((accepted) {
            checkCompleted = true;
            return accepted;
          });
      await Future<void>.delayed(Duration.zero);
      expect(checkCompleted, isFalse);

      recoveryFlow.handleAuthState(
        AuthState(AuthChangeEvent.tokenRefreshed, refreshedSession),
      );

      expect(recoveryFlow.recoverySession, same(refreshedSession));
      expect(await check, isTrue);
      expect(
        await recoveryFlow.isCurrentRecoverySession(recoverySession),
        isFalse,
      );
      recoveryFlow.dispose();
    },
  );

  test('associates a buffered expiry error with the recovery URI', () {
    final recoveryFlow = RecoveryFlowState();
    recoveryFlow.handleAuthError(
      const AuthApiException(
        'Recovery link expired',
        statusCode: '400',
        code: 'otp_expired',
      ),
    );

    recoveryFlow.handleRecoveryUri(Uri.parse('rahmoon://auth/reset-password'));

    expect(recoveryFlow.recoveryMode, isTrue);
    expect(recoveryFlow.recoveryLinkPending, isFalse);
    expect(
      recoveryFlow.recoveryError,
      'جلسة الاستعادة غير متاحة أو انتهت صلاحيتها. اطلب رابطاً جديداً. '
      '(رمز الخطأ: otp_expired، HTTP: 400)',
    );
    recoveryFlow.dispose();
  });

  test('does not associate an ordinary login error with a recovery URI', () {
    final recoveryFlow = RecoveryFlowState();
    recoveryFlow.handleAuthError(
      const AuthApiException(
        'Invalid login credentials',
        statusCode: '400',
        code: 'invalid_credentials',
      ),
    );

    recoveryFlow.handleRecoveryUri(Uri.parse('rahmoon://auth/reset-password'));

    expect(recoveryFlow.recoveryError, isNull);
    expect(recoveryFlow.recoveryLinkPending, isTrue);
    recoveryFlow.dispose();
  });

  testWidgets('shows an expired-link error without granting a session', (
    WidgetTester tester,
  ) async {
    final recoveryFlow = RecoveryFlowState()
      ..handleRecoveryUri(Uri.parse('rahmoon://auth/reset-password'))
      ..handleAuthError(
        const AuthException(
          'Recovery link expired',
          statusCode: '400',
          code: 'otp_expired',
        ),
      );

    await tester.pumpWidget(
      MaterialApp(
        home: ResetPasswordPage(
          onFinished: () {},
          recoverySession: recoveryFlow.recoverySession,
          isRecoverySession: recoveryFlow.isCurrentRecoverySession,
          initialError: recoveryFlow.recoveryError,
        ),
      ),
    );

    expect(find.textContaining('انتهت صلاحيتها'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(recoveryFlow.recoverySession, isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    recoveryFlow.dispose();
  });

  testWidgets('does not call updateUser when recovery validation fails', (
    WidgetTester tester,
  ) async {
    final recoverySession = _session('recovery-token');
    final ordinarySession = _session('ordinary-token');
    final auth = _FakeRecoveryPasswordAuth(ordinarySession);

    await tester.pumpWidget(
      MaterialApp(
        home: ResetPasswordPage(
          onFinished: () {},
          recoverySession: recoverySession,
          isRecoverySession: (_) async => false,
          auth: auth,
        ),
      ),
    );
    await tester.enterText(find.byType(TextField).first, 'new-password');
    await tester.enterText(find.byType(TextField).last, 'new-password');
    await tester.tap(find.text('تغيير كلمة المرور'));
    await tester.pumpAndSettle();

    expect(auth.updateUserCalls, 0);
    expect(auth.signOutCalls, 0);
    expect(find.textContaining('انتهت صلاحيتها'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('shows safe Supabase update error details to the user', (
    WidgetTester tester,
  ) async {
    final recoverySession = _session('recovery-token');
    final auth = _FakeRecoveryPasswordAuth(
      recoverySession,
      updateError: const AuthApiException(
        'Internal server error access_token=private-token '
        'password=secret-value https://private.example/recovery',
        statusCode: '503',
        code: 'unexpected_failure',
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: ResetPasswordPage(
          onFinished: () {},
          recoverySession: recoverySession,
          isRecoverySession: (_) async => true,
          auth: auth,
        ),
      ),
    );
    await tester.enterText(find.byType(TextField).first, 'new-password');
    await tester.enterText(find.byType(TextField).last, 'new-password');
    await tester.tap(find.text('تغيير كلمة المرور'));
    await tester.pumpAndSettle();

    expect(auth.updateUserCalls, 1);
    expect(find.textContaining('حدث خطأ في خادم المصادقة'), findsOneWidget);
    expect(
      find.textContaining('رمز الخطأ: unexpected_failure'),
      findsOneWidget,
    );
    expect(find.textContaining('HTTP: 503'), findsOneWidget);
    expect(find.textContaining('Internal server error'), findsOneWidget);
    expect(find.textContaining('access_token=private-token'), findsNothing);
    expect(find.textContaining('password=secret-value'), findsNothing);
    expect(find.textContaining('https://private.example'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('maps missing recovery session to Arabic', () {
    expect(
      authErrorMessage(AuthSessionMissingException()),
      'جلسة الاستعادة غير متاحة أو انتهت صلاحيتها. اطلب رابطاً جديداً. '
      '(HTTP: 400)',
    );
  });

  test('maps server-rejected weak password without assuming a length', () {
    expect(
      authErrorMessage(
        AuthWeakPasswordException(
          message: 'Password does not meet requirements',
          statusCode: '422',
          reasons: const [],
        ),
      ),
      'رفضت الخدمة كلمة المرور لأنها لا تستوفي متطلبات الأمان. '
      'اختر كلمة مرور أخرى وحاول مجدداً. '
      'تفصيل الخدمة: Password does not meet requirements '
      '(رمز الخطأ: weak_password، HTTP: 422)',
    );
  });
}
