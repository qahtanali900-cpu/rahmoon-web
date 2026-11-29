import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_page.dart';
import 'reset_password_page.dart';

const _defaultSupabaseUrl = 'https://iszkmesrxfouugloasbg.supabase.co';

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

  if (Uri.tryParse(supabaseUrl)?.scheme != 'https') {
    configurationError = 'عنوان خدمة Supabase غير صالح.';
  } else if (publishableKey.trim().isEmpty) {
    configurationError =
        'لم يُضَف مفتاح Supabase العام إلى نسخة التطبيق. أعد بناء APK '
        'باستخدام مفتاح publishable من إعدادات المشروع.';
  } else {
    try {
      await Supabase.initialize(
        url: supabaseUrl,
        publishableKey: publishableKey,
        authOptions: const FlutterAuthClientOptions(
          authFlowType: AuthFlowType.pkce,
        ),
      );
    } catch (error, stackTrace) {
      debugPrint('Supabase initialization failed: $error\n$stackTrace');
      configurationError = 'تعذّر تهيئة الاتصال بالخدمة. تحقق من إعدادات البناء.';
    }
  }

  runApp(RahmoonApp(configurationError: configurationError));
}

class RahmoonApp extends StatefulWidget {
  const RahmoonApp({super.key, this.configurationError});

  final String? configurationError;

  @override
  State<RahmoonApp> createState() => _RahmoonAppState();
}

class _RahmoonAppState extends State<RahmoonApp> {
  final _appLinks = AppLinks();
  StreamSubscription<AuthState>? _authSubscription;
  StreamSubscription<Uri>? _linkSubscription;
  bool _recoveryMode = false;
  String? _recoveryError;

  @override
  void initState() {
    super.initState();
    if (widget.configurationError == null) {
      _listenForAuthChanges();
      _listenForRecoveryLinks();
    }
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    _linkSubscription?.cancel();
    super.dispose();
  }

  void _listenForAuthChanges() {
    _authSubscription = Supabase.instance.client.auth.onAuthStateChange.listen((
      data,
    ) {
      if (!mounted) return;
      if (data.event == AuthChangeEvent.passwordRecovery) {
        setState(() {
          _recoveryMode = true;
          _recoveryError = null;
        });
      } else if (data.event == AuthChangeEvent.signedOut) {
        if (!_recoveryMode) {
          setState(() {
            _recoveryMode = false;
            _recoveryError = null;
          });
        }
      } else if (data.event == AuthChangeEvent.signedIn) {
        setState(() {});
      }
    });
  }

  void _listenForRecoveryLinks() {
    _linkSubscription = _appLinks.uriLinkStream.listen(
      _handleRecoveryUri,
      onError: (_) {
        if (!mounted) return;
        setState(() {
          _recoveryMode = true;
          _recoveryError = 'تعذّر فتح رابط الاستعادة.';
        });
      },
    );
    _appLinks.getInitialLink().then(_handleRecoveryUri).catchError((
      Object error,
    ) {
      debugPrint('Failed to read the initial app link: $error');
      return null;
    });
  }

  Future<void> _handleRecoveryUri(Uri? uri) async {
    if (!mounted || uri == null) return;
    if (uri.scheme != 'rahmoon' ||
        uri.host != 'auth' ||
        uri.path != '/reset-password') {
      return;
    }

    setState(() {
      _recoveryMode = true;
      _recoveryError = null;
    });

    try {
      await Supabase.instance.client.auth.getSessionFromUrl(uri);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _recoveryMode = true;
        _recoveryError = 'رابط استعادة كلمة المرور غير صالح أو انتهت صلاحيته. اطلب رابطاً جديداً.';
      });
    }
  }

  void _finishPasswordRecovery() {
    setState(() {
      _recoveryMode = false;
      _recoveryError = null;
    });
  }

  @override
  Widget build(BuildContext context) {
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
          : _recoveryMode
          ? ResetPasswordPage(
              initialError: _recoveryError,
              onFinished: _finishPasswordRecovery,
            )
          : Supabase.instance.client.auth.currentSession == null
          ? const AuthPage()
          : const HomePage(),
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
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int selectedIndex = 0;

  final titles = ['المحادثات', 'الحالات', 'الإعدادات'];

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text(titles[selectedIndex]),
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
