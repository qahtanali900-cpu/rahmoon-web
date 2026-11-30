import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' show ClientException;
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _nativeEmailConfirmationRedirectUri = 'rahmoon://auth/confirm-email';
const _nativePasswordRecoveryRedirectUri = 'rahmoon://auth/reset-password';

String _authRedirectUri(String nativeRedirectUri) => kIsWeb
    ? Uri.base.replace(query: '', fragment: '').toString()
    : nativeRedirectUri;

String get emailConfirmationRedirectUri =>
    _authRedirectUri(_nativeEmailConfirmationRedirectUri);

String get passwordRecoveryRedirectUri =>
    _authRedirectUri(_nativePasswordRecoveryRedirectUri);

String authErrorMessage(Object error) {
  if (_isConnectionFailure(error)) {
    return _withAuthErrorDetails(
      'تعذر الاتصال بخدمة المصادقة. تحقق من الإنترنت وحاول مجدداً.',
      error,
    );
  }
  if (error is AuthException) {
    final code = (error.code ?? '').toLowerCase();
    final message = error.message.toLowerCase();
    String? localizedMessage;

    if (error is AuthWeakPasswordException || code == 'weak_password') {
      final serverMessage = _safeAuthErrorMessage(error.message);
      localizedMessage =
          'رفضت الخدمة كلمة المرور لأنها لا تستوفي متطلبات الأمان. '
          'اختر كلمة مرور أخرى وحاول مجدداً.'
          '${serverMessage.isEmpty ? '' : ' تفصيل الخدمة: $serverMessage'}';
    } else if (error is AuthSessionMissingException ||
        code == 'session_expired' ||
        code == 'session_missing' ||
        code == 'session_not_found' ||
        code == 'otp_expired' ||
        code == 'bad_jwt' ||
        code == 'invalid_jwt' ||
        code == 'invalid_token' ||
        code == 'token_expired' ||
        code == 'invalid_grant' ||
        message.contains('expired') ||
        message.contains('invalid jwt') ||
        message.contains('invalid token') ||
        message.contains('invalid or expired')) {
      localizedMessage =
          'جلسة الاستعادة غير متاحة أو انتهت صلاحيتها. اطلب رابطاً جديداً.';
    } else if (code == 'invalid_credentials' ||
        message.contains('invalid login credentials')) {
      localizedMessage = 'البريد الإلكتروني أو كلمة المرور غير صحيحة.';
    } else if (code == 'email_not_confirmed' ||
        message.contains('email not confirmed')) {
      localizedMessage = 'يرجى تأكيد البريد الإلكتروني قبل تسجيل الدخول.';
    } else if (code == 'user_already_exists' ||
        message.contains('user already registered') ||
        message.contains('already registered')) {
      localizedMessage =
          'هذا البريد مسجل مسبقاً. سجّل الدخول أو استخدم استعادة كلمة المرور.';
    } else if (code == 'email_address_invalid' ||
        message.contains('invalid email')) {
      localizedMessage = 'صيغة البريد الإلكتروني غير صحيحة.';
    } else if (code == 'over_email_send_rate_limit' ||
        message.contains('email rate limit') ||
        error.statusCode == '429') {
      localizedMessage =
          'تم تجاوز حد الطلبات مؤقتاً. انتظر قليلاً ثم حاول مجدداً.';
    } else if (_hasServerErrorStatus(error)) {
      localizedMessage =
          'حدث خطأ في خادم المصادقة. حاول مجدداً لاحقاً، وإذا تكرر '
          'فالرجاء تزويد الدعم بتفاصيل الخطأ الظاهرة. '
          'تفصيل الخادم: ${_safeAuthErrorMessage(error.message)}';
    } else if (_hasClientErrorStatus(error)) {
      localizedMessage =
          'رفضت خدمة المصادقة الطلب. تفصيل الخادم: '
          '${_safeAuthErrorMessage(error.message)}';
    }

    if (localizedMessage != null) {
      return _withAuthErrorDetails(localizedMessage, error);
    }

    final serverMessage = _safeAuthErrorMessage(error.message);
    final fallbackMessage = serverMessage.isEmpty
        ? 'رفضت خدمة المصادقة الطلب. لم يتوفر تفسير إضافي.'
        : 'رفضت خدمة المصادقة الطلب. تفصيل الخادم: $serverMessage';
    return _withAuthErrorDetails(fallbackMessage, error);
  }

  final fallback = error.toString().toLowerCase();
  if (fallback.contains('user already registered') ||
      fallback.contains('already registered')) {
    return 'هذا البريد مسجل مسبقاً. سجّل الدخول أو استخدم استعادة كلمة المرور.';
  }
  if (fallback.contains('invalid login credentials')) {
    return 'البريد الإلكتروني أو كلمة المرور غير صحيحة.';
  }
  if (fallback.contains('socket') ||
      fallback.contains('network') ||
      fallback.contains('failed host lookup')) {
    return 'تعذر الاتصال بالخدمة. تحقق من الإنترنت وحاول مجدداً.';
  }
  if (fallback.contains('timeout') || fallback.contains('timed out')) {
    return 'انتهت مهلة الاتصال بالخدمة. حاول مجدداً.';
  }
  return 'تعذّر إتمام العملية. حاول مجدداً أو تحقق من الاتصال.';
}

bool _isConnectionFailure(Object error) {
  if (error is TimeoutException ||
      error is SocketException ||
      error is HttpException ||
      error is ClientException ||
      error is AuthRetryableFetchException) {
    return true;
  }
  return error is AuthUnknownException &&
      (error.originalError is SocketException ||
          error.originalError is HttpException ||
          error.originalError is ClientException ||
          error.originalError is TimeoutException);
}

bool _hasServerErrorStatus(AuthException error) {
  final statusCode = int.tryParse(error.statusCode ?? '');
  return statusCode != null && statusCode >= 500 && statusCode <= 599;
}

bool _hasClientErrorStatus(AuthException error) {
  final statusCode = int.tryParse(error.statusCode ?? '');
  return statusCode != null && statusCode >= 400 && statusCode <= 499;
}

String _withAuthErrorDetails(String message, Object error) {
  if (error is! AuthException) return message;

  final details = <String>[];
  final code = error.code;
  if (code != null && RegExp(r'^[a-z][a-z0-9_]{0,47}$').hasMatch(code)) {
    details.add('رمز الخطأ: $code');
  }
  final statusCode = int.tryParse(error.statusCode ?? '');
  if (statusCode != null && statusCode >= 100 && statusCode <= 599) {
    details.add('HTTP: $statusCode');
  }
  return details.isEmpty ? message : '$message (${details.join('، ')})';
}

String _safeAuthErrorMessage(String message) {
  return message
      .replaceAll(
        RegExp(
          r'''\b(password|passwd|access[_ -]?token|refresh[_ -]?token|secret|authorization)\b\s*[:=]\s*(?:"[^"]*"|'[^']*'|[^\s,;]+)''',
          caseSensitive: false,
        ),
        r'$1=[محذوف]',
      )
      .replaceAll(
        RegExp(r'\bBearer\s+[A-Za-z0-9._~+/-]+=*', caseSensitive: false),
        'Bearer [محذوف]',
      )
      .replaceAll(
        RegExp(r'https?://[^\s]+', caseSensitive: false),
        '[رابط محذوف]',
      )
      .replaceAll(
        RegExp(r'\beyJ[A-Za-z0-9_-]*\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\b'),
        '[رمز محذوف]',
      )
      .replaceAll(RegExp(r'[\r\n\t]+'), ' ')
      .trim();
}

void logAuthFailure(String operation, Object error) {
  final type = error.runtimeType.toString().replaceAll(
    RegExp(r'[^A-Za-z0-9_]'),
    '',
  );
  final rawCode = error is AuthException ? error.code : null;
  final code =
      rawCode != null && RegExp(r'^[a-z][a-z0-9_]{0,47}$').hasMatch(rawCode)
      ? rawCode
      : null;
  final statusCode = error is AuthException
      ? int.tryParse(error.statusCode ?? '')
      : null;
  debugPrint(
    '$operation failed: type=$type'
    '${code == null || code.isEmpty ? '' : ', code=$code'}'
    '${statusCode == null ? '' : ', statusCode=$statusCode'}',
  );
}

class AuthPage extends StatefulWidget {
  const AuthPage({super.key, this.client});

  final SupabaseClient? client;

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  SupabaseClient get db => widget.client ?? Supabase.instance.client;
  final name = TextEditingController();
  final username = TextEditingController();
  final email = TextEditingController();
  final phone = TextEditingController();
  final password = TextEditingController();

  bool phoneMode = false;
  bool loginMode = true;
  bool loading = false;

  @override
  void dispose() {
    name.dispose();
    username.dispose();
    email.dispose();
    phone.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (!phoneMode) {
      final emailValue = email.text.trim();
      if (emailValue.isEmpty || !emailValue.contains('@')) {
        message('أدخل بريداً إلكترونياً صحيحاً.');
        return;
      }
      if (password.text.isEmpty) {
        message('أدخل كلمة المرور.');
        return;
      }
    } else if (phone.text.trim().isEmpty ||
        name.text.trim().isEmpty ||
        username.text.trim().isEmpty) {
      message('أدخل الاسم واسم المستخدم ورقم الهاتف.');
      return;
    }

    setState(() => loading = true);
    try {
      if (phoneMode) {
        await db.from('phone_registration_requests').insert({
          'phone_number': phone.text.trim(),
          'username': username.text.trim(),
          'display_name': name.text.trim(),
        });
        if (!mounted) return;
        message('تم إرسال طلب التسجيل، وسيبقى قيد مراجعة الإدارة.');
      } else if (loginMode) {
        await db.auth.signInWithPassword(
          email: email.text.trim(),
          password: password.text,
        );
        if (!mounted) return;
        message('تم تسجيل الدخول بنجاح.');
      } else {
        final response = await db.auth.signUp(
          email: email.text.trim(),
          password: password.text,
          emailRedirectTo: emailConfirmationRedirectUri,
          data: {
            'username': username.text.trim(),
            'display_name': name.text.trim(),
          },
        );
        if (!mounted) return;
        if (response.session == null) {
          message('تم إنشاء طلب الحساب. افتح رسالة تأكيد البريد الإلكتروني.');
        } else {
          message('تم إنشاء الحساب وتسجيل الدخول بنجاح.');
        }
      }
    } catch (e) {
      if (mounted) message(authErrorMessage(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> sendPasswordReset() async {
    final emailValue = email.text.trim();
    if (emailValue.isEmpty || !emailValue.contains('@')) {
      message('أدخل البريد الإلكتروني المسجل أولاً.');
      return;
    }

    setState(() => loading = true);
    try {
      await db.auth.resetPasswordForEmail(
        emailValue,
        redirectTo: passwordRecoveryRedirectUri,
      );
      if (mounted) {
        message('تم إرسال رابط استعادة كلمة المرور إلى بريدك الإلكتروني.');
      }
    } catch (e) {
      if (mounted) message(authErrorMessage(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void message(String value) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));
  }

  Widget field(
    TextEditingController c,
    String label, {
    bool secret = false,
    TextInputType type = TextInputType.text,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: TextField(
        controller: c,
        obscureText: secret,
        keyboardType: type,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                const Icon(Icons.chat, size: 55, color: Colors.teal),
                const Text(
                  'رحمون ويب',
                  style: TextStyle(fontSize: 27, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('البريد الإلكتروني'),
                      selected: !phoneMode,
                      onSelected: (_) => setState(() => phoneMode = false),
                    ),
                    ChoiceChip(
                      label: const Text('رقم الهاتف'),
                      selected: phoneMode,
                      onSelected: (_) => setState(() => phoneMode = true),
                    ),
                  ],
                ),
                if (phoneMode) ...[
                  field(name, 'الاسم الكامل'),
                  field(username, 'اسم المستخدم'),
                  field(phone, 'رقم الهاتف', type: TextInputType.phone),
                  const Text(
                    'سيبقى الطلب قيد المراجعة حتى موافقة الإدارة، ولا يثبت ملكية الرقم.',
                  ),
                ] else ...[
                  if (!loginMode) ...[
                    field(name, 'الاسم الكامل'),
                    field(username, 'اسم المستخدم'),
                  ],
                  field(
                    email,
                    'البريد الإلكتروني',
                    type: TextInputType.emailAddress,
                  ),
                  field(password, 'كلمة المرور', secret: true),
                ],
                const SizedBox(height: 15),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: loading ? null : submit,
                    child: Text(
                      loading
                          ? 'جارٍ تنفيذ الطلب...'
                          : phoneMode
                          ? 'إرسال طلب التسجيل'
                          : loginMode
                          ? 'تسجيل الدخول'
                          : 'إنشاء حساب',
                    ),
                  ),
                ),
                if (!phoneMode)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton(
                        onPressed: loading
                            ? null
                            : () => setState(() => loginMode = !loginMode),
                        child: Text(
                          loginMode
                              ? 'إنشاء حساب جديد'
                              : 'التبديل إلى تسجيل الدخول',
                        ),
                      ),
                      if (loginMode)
                        TextButton(
                          onPressed: loading ? null : sendPasswordReset,
                          child: const Text('نسيت كلمة المرور؟'),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
