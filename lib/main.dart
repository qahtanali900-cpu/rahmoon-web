import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_page.dart';
import 'profile_access.dart';
import 'reset_password_page.dart';

const _defaultSupabaseUrl = 'https://iszkmesrxfouugloasbg.supabase.co';

class _PendingRecoverySessionCheck {
  const _PendingRecoverySessionCheck({
    required this.session,
    required this.completer,
  });

  final Session session;
  final Completer<bool> completer;
}

class RecoveryFlowState extends ChangeNotifier {
  bool recoveryMode = false;
  Session? recoverySession;
  bool recoveryLinkPending = false;
  bool passwordUpdateSucceeded = false;
  String? recoveryError;
  String? _pendingRecoveryError;
  Timer? _pendingRecoveryErrorTimer;

  StreamSubscription<AuthState>? _authSubscription;
  StreamSubscription<Uri>? _linkSubscription;
  final List<_PendingRecoverySessionCheck> _pendingSessionChecks = [];
  final Set<String> _retiredRecoveryAccessTokens = {};

  void listenForRecoveryLinks() {
    final appLinks = AppLinks();
    _linkSubscription = appLinks.uriLinkStream.listen(
      handleRecoveryUri,
      onError: (_) => _handleRecoveryLinkError(),
    );
    appLinks.getInitialLink().then(handleRecoveryUri).catchError((
      Object error,
    ) {
      debugPrint('Failed to read the initial app link: ${error.runtimeType}');
      return null;
    });
  }

  void listenForAuthChanges(Stream<AuthState> events) {
    _authSubscription = events.listen(
      handleAuthState,
      onError: (Object error, StackTrace _) => handleAuthError(error),
    );
  }

  void handleAuthState(AuthState data) {
    if (data.event == AuthChangeEvent.passwordRecovery) {
      _resolvePendingSessionChecks((_) => false);
      _clearPendingRecoveryError();
      _retiredRecoveryAccessTokens.clear();
      recoveryMode = true;
      recoverySession = data.session;
      recoveryLinkPending = false;
      passwordUpdateSucceeded = false;
      recoveryError = data.session == null
          ? 'تعذّر التحقق من جلسة الاستعادة. اطلب رابطاً جديداً.'
          : null;
      notifyListeners();
    } else if (data.event == AuthChangeEvent.signedIn) {
      _clearPendingRecoveryError();
      _clearRecovery();
    } else if (data.event == AuthChangeEvent.signedOut) {
      _clearPendingRecoveryError();
      _resolvePendingSessionChecks((_) => false);
      if (passwordUpdateSucceeded) {
        recoverySession = null;
        recoveryLinkPending = false;
        recoveryError = null;
        notifyListeners();
      } else {
        _clearRecovery();
      }
    } else if (data.event == AuthChangeEvent.tokenRefreshed &&
        recoverySession != null) {
      final refreshedSession = data.session;
      if (refreshedSession == null ||
          refreshedSession.user.id != recoverySession!.user.id) {
        _clearRecovery();
        return;
      }
      _retiredRecoveryAccessTokens.add(recoverySession!.accessToken);
      recoverySession = refreshedSession;
      _resolvePendingSessionChecks(
        (session) =>
            session.user.id == refreshedSession.user.id &&
            session.accessToken == refreshedSession.accessToken,
      );
      notifyListeners();
    }
  }

  void handleAuthError(Object error) {
    logAuthFailure('Auth state stream', error);
    final linkError = _recoveryLinkErrorMessage(error);
    if (linkError == null) return;
    if (!recoveryLinkPending) {
      if (!recoveryMode && recoverySession == null) {
        _storePendingRecoveryError(linkError);
      }
      return;
    }
    recoveryMode = true;
    recoverySession = null;
    recoveryLinkPending = false;
    recoveryError = linkError;
    notifyListeners();
  }

  void handleRecoveryUri(Uri? uri) {
    if (uri == null) return;
    if (uri.scheme != 'rahmoon' ||
        uri.host != 'auth' ||
        uri.path != '/reset-password') {
      _clearPendingRecoveryError();
      return;
    }
    final pendingError = _pendingRecoveryError;
    _clearPendingRecoveryError();
    recoveryMode = true;
    recoveryLinkPending = recoverySession == null && pendingError == null;
    recoveryError = recoverySession == null ? pendingError : null;
    notifyListeners();
  }

  void _handleRecoveryLinkError() {
    if (!recoveryLinkPending) return;
    recoveryMode = true;
    recoverySession = null;
    recoveryLinkPending = false;
    recoveryError = 'تعذّر فتح رابط الاستعادة.';
    notifyListeners();
  }

  Future<bool> isCurrentRecoverySession(Session session) {
    final activeRecoverySession = recoverySession;
    if (!recoveryMode ||
        activeRecoverySession == null ||
        session.user.id != activeRecoverySession.user.id) {
      return Future.value(false);
    }
    if (session.accessToken == activeRecoverySession.accessToken) {
      return Future.value(true);
    }
    if (_retiredRecoveryAccessTokens.contains(session.accessToken)) {
      return Future.value(false);
    }

    final completer = Completer<bool>();
    _pendingSessionChecks.add(
      _PendingRecoverySessionCheck(session: session, completer: completer),
    );
    return completer.future;
  }

  void onPasswordUpdated() {
    passwordUpdateSucceeded = true;
    notifyListeners();
  }

  void finishRecovery() {
    _resolvePendingSessionChecks((_) => false);
    _clearPendingRecoveryError();
    recoveryMode = false;
    recoverySession = null;
    recoveryLinkPending = false;
    passwordUpdateSucceeded = false;
    recoveryError = null;
    notifyListeners();
  }

  void _clearRecovery() {
    _resolvePendingSessionChecks((_) => false);
    _clearPendingRecoveryError();
    _retiredRecoveryAccessTokens.clear();
    recoveryMode = false;
    recoverySession = null;
    recoveryLinkPending = false;
    passwordUpdateSucceeded = false;
    recoveryError = null;
    notifyListeners();
  }

  void _resolvePendingSessionChecks(bool Function(Session session) resolve) {
    final pendingChecks = List<_PendingRecoverySessionCheck>.of(
      _pendingSessionChecks,
    );
    _pendingSessionChecks.clear();
    for (final check in pendingChecks) {
      if (!check.completer.isCompleted) {
        check.completer.complete(resolve(check.session));
      }
    }
  }

  void _storePendingRecoveryError(String message) {
    _pendingRecoveryError = message;
    _pendingRecoveryErrorTimer?.cancel();
    _pendingRecoveryErrorTimer = Timer(const Duration(minutes: 1), () {
      _pendingRecoveryError = null;
      _pendingRecoveryErrorTimer = null;
    });
  }

  void _clearPendingRecoveryError() {
    _pendingRecoveryErrorTimer?.cancel();
    _pendingRecoveryErrorTimer = null;
    _pendingRecoveryError = null;
  }

  String? _recoveryLinkErrorMessage(Object error) {
    if (error is AuthPKCEGrantCodeExchangeError) {
      return authErrorMessage(error);
    }
    if (error is AuthRetryableFetchException || error is AuthUnknownException) {
      return authErrorMessage(error);
    }
    if (error is! AuthException) return null;

    const recoveryErrorCodes = {
      'access_denied',
      'bad_code_verifier',
      'flow_state_expired',
      'flow_state_not_found',
      'invalid_grant',
      'otp_expired',
    };
    if (recoveryErrorCodes.contains(error.code)) {
      return authErrorMessage(error);
    }

    const recoveryErrorMessages = {
      'Code verifier could not be found in local storage.',
      'No access_token detected.',
      'No code detected in query parameters.',
      'No expires_in detected.',
      'No refresh_token detected.',
      'No token_type detected.',
      'No user found.',
    };
    return recoveryErrorMessages.contains(error.message)
        ? authErrorMessage(error)
        : null;
  }

  @override
  void dispose() {
    _resolvePendingSessionChecks((_) => false);
    _clearPendingRecoveryError();
    unawaited(_authSubscription?.cancel());
    unawaited(_linkSubscription?.cancel());
    super.dispose();
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final supabaseUrl = const String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: _defaultSupabaseUrl,
  );
  final publishableKey = const String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
  );
  String? configurationError;
  final recoveryFlow = RecoveryFlowState();

  if (Uri.tryParse(supabaseUrl)?.scheme != 'https') {
    configurationError = 'عنوان خدمة Supabase غير صالح.';
  } else if (publishableKey.trim().isEmpty) {
    configurationError =
        'لم يُضَف مفتاح Supabase العام إلى نسخة التطبيق. أعد بناء APK '
        'باستخدام مفتاح publishable من إعدادات المشروع.';
  } else {
    try {
      final initialization = Supabase.initialize(
        url: supabaseUrl,
        publishableKey: publishableKey,
        authOptions: const FlutterAuthClientOptions(
          authFlowType: AuthFlowType.pkce,
        ),
      );
      recoveryFlow.listenForAuthChanges(
        Supabase.instance.client.auth.onAuthStateChange,
      );
      await initialization;
    } catch (error) {
      debugPrint('Supabase initialization failed: ${error.runtimeType}');
      configurationError = 'تعذّر تهيئة الاتصال بالخدمة. تحقق من إعدادات البناء.';
    }
  }

  runApp(
    RahmoonApp(
      recoveryFlow: recoveryFlow,
      configurationError: configurationError,
    ),
  );
}

class RahmoonApp extends StatefulWidget {
  const RahmoonApp({
    super.key,
    required this.recoveryFlow,
    this.configurationError,
  });

  final RecoveryFlowState recoveryFlow;
  final String? configurationError;

  @override
  State<RahmoonApp> createState() => _RahmoonAppState();
}

class _RahmoonAppState extends State<RahmoonApp> {
  @override
  void initState() {
    super.initState();
    widget.recoveryFlow.addListener(_handleRecoveryFlowChange);
    if (widget.configurationError == null) {
      widget.recoveryFlow.listenForRecoveryLinks();
    }
  }

  @override
  void dispose() {
    widget.recoveryFlow.removeListener(_handleRecoveryFlowChange);
    widget.recoveryFlow.dispose();
    super.dispose();
  }

  void _handleRecoveryFlowChange() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final recoveryFlow = widget.recoveryFlow;
    Session? session;
    if (widget.configurationError == null && !recoveryFlow.recoveryMode) {
      session = Supabase.instance.client.auth.currentSession;
    }
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'رحمون ويب',
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF087E70)),
        useMaterial3: true,
      ),
      home: widget.configurationError != null
          ? _ConfigurationRequiredPage(message: widget.configurationError!)
          : recoveryFlow.recoveryMode
          ? ResetPasswordPage(
              initialError: recoveryFlow.recoveryError,
              recoverySession: recoveryFlow.recoverySession,
              isRecoverySession: recoveryFlow.isCurrentRecoverySession,
              onPasswordUpdated: recoveryFlow.onPasswordUpdated,
              onFinished: recoveryFlow.finishRecovery,
            )
          : session == null
          ? const AuthPage()
          : HomePage(
              profileAccess: ProfileAccess(Supabase.instance.client),
              userId: session.user.id,
            ),
    );
  }
}

class _ConfigurationRequiredPage extends StatelessWidget {
  const _ConfigurationRequiredPage({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.cloud_off_outlined,
                    size: 64,
                    color: Color(0xFF087E70),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'رحمون ويب',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  Text(message, textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  const Text(
                    'يلزم مفتاح publishable العام فقط. لا تضع service_role '
                    'داخل التطبيق.',
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.profileAccess,
    required this.userId,
  });

  final ProfileAccess profileAccess;
  final String userId;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int selectedIndex = 0;
  int _profileAccessRequestId = 0;
  ProfileAccessResult? profileAccessResult;
  bool _isLoadingProfileAccess = true;
  String? _profileAccessError;

  final titles = ['المحادثات', 'الحالات', 'الإعدادات'];

  @override
  void initState() {
    super.initState();
    unawaited(_loadProfileAccess());
  }

  @override
  void didUpdateWidget(covariant HomePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId == widget.userId) return;

    profileAccessResult = null;
    _isLoadingProfileAccess = true;
    _profileAccessError = null;
    unawaited(_loadProfileAccess());
  }

  Future<void> _loadProfileAccess({bool retry = false}) async {
    final requestId = ++_profileAccessRequestId;
    final userId = widget.userId;
    if (retry) {
      setState(() {
        _isLoadingProfileAccess = true;
        _profileAccessError = null;
      });
    }

    try {
      final result = await widget.profileAccess
          .load(userId)
          .timeout(const Duration(seconds: 20));
      if (!mounted ||
          requestId != _profileAccessRequestId ||
          widget.userId != userId) {
        return;
      }
      setState(() {
        profileAccessResult = result;
        _isLoadingProfileAccess = false;
      });
    } catch (error) {
      debugPrint('Failed to load profile access: ${error.runtimeType}');
      if (!mounted ||
          requestId != _profileAccessRequestId ||
          widget.userId != userId) {
        return;
      }
      setState(() {
        profileAccessResult = null;
        _isLoadingProfileAccess = false;
        _profileAccessError =
            'تعذّر تحميل بيانات الحساب. تحقق من الاتصال ثم أعد المحاولة.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoadingProfileAccess) {
      return Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(),
                const SizedBox(height: 16),
                const Text('جارٍ تحميل الملف الشخصي والصلاحيات...'),
              ],
            ),
          ),
        ),
      );
    }

    if (_profileAccessError != null) {
      return Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _profileAccessError!,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton.icon(
                    onPressed: () => _loadProfileAccess(retry: true),
                    icon: const Icon(Icons.refresh),
                    label: const Text('إعادة المحاولة'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(titles[selectedIndex]),
              if (profileAccessResult?.isAdmin == true) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text(
                    'مدير النظام',
                    style: TextStyle(
                      color: Color(0xFF087E70),
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ],
          ),
          backgroundColor: const Color(0xFF087E70),
          foregroundColor: Colors.white,
        ),
        body: IndexedStack(
          index: selectedIndex,
          children: [
            const Center(child: Text('المحادثات ستظهر هنا')),
            const Center(child: Text('الحالات ستظهر هنا')),
            Center(
              child: ElevatedButton.icon(
                onPressed: () async {
                  await Supabase.instance.client.auth.signOut();
                },
                icon: const Icon(Icons.logout),
                label: const Text('تسجيل الخروج'),
              ),
            ),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: selectedIndex,
          onDestinationSelected: (index) {
            setState(() => selectedIndex = index);
          },
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.chat_bubble_outline),
              selectedIcon: Icon(Icons.chat_bubble),
              label: 'المحادثات',
            ),
            NavigationDestination(
              icon: Icon(Icons.circle_outlined),
              label: 'الحالات',
            ),
            NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              label: 'الإعدادات',
            ),
          ],
        ),
      ),
    );
  }
}
