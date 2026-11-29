import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const recoveryRedirectUri = 'rahmoon://auth/reset-password';

String authErrorMessage(Object error) {
  if (error is TimeoutException) {
    return 'انتهت مهلة الاتصال بالخدمة. تحقق من الإنترنت وحاول مجدداً.';
  }
  if (error is SocketException) {
    return 'تعذر الاتصال بالشبكة. تحقق من الإنترنت وحاول مجدداً.';
  }
  if (error is AuthException) {
    final code = (error.code ?? '').toLowerCase();
    final message = error.message.toLowerCase();

    if (code == 'invalid_credentials' ||
        message.contains('invalid login credentials')) {
      return 'البريد الإلكتروني أو كلمة المرور غير صحيحة.';
    }
    if (code == 'email_not_confirmed' ||
        message.contains('email not confirmed')) {
      return 'يرجى تأكيد البريد الإلكتروني قبل تسجيل الدخول.';
    }
    if (code == 'user_already_exists' ||
        message.contains('user already registered') ||
        message.contains('already registered')) {
      return 'هذا البريد مسجل مسبقاً. سجّل الدخول أو استخدم استعادة كلمة المرور.';
    }
    if (code == 'email_address_invalid' || message.contains('invalid email')) {
      return 'صيغة البريد الإلكتروني غير صحيحة.';
    }
    if (code == 'over_email_send_rate_limit' ||
        message.contains('email rate limit')) {
      return 'تم إرسال عدة طلبات مؤخراً. انتظر قليلاً ثم حاول مجدداً.';
    }
    if (code == 'otp_expired' ||
        code == 'invalid_grant' ||
        message.contains('expired') ||
        message.contains('invalid or expired')) {
      return 'رابط الاستعادة غير صالح أو انتهت صلاحيته. اطلب رابطاً جديداً.';
    }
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

class AuthPage extends StatefulWidget {
  const AuthPage({super.key});

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  SupabaseClient get db => Supabase.instance.client;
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
      if (password.text.isEmpty || (!loginMode && password.text.length < 6)) {
        message(
          loginMode
              ? 'أدخل كلمة المرور.'
              : 'يجب أن تتكون كلمة المرور من 6 أحرف على الأقل.',
        );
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
        message('تم إرسال طلب التسجيل، وسيبقى قيد مراجعة الإدارة.');
      } else if (loginMode) {
        await db.auth.signInWithPassword(
          email: email.text.trim(),
          password: password.text,
        );
        if (mounted) message('تم تسجيل الدخول بنجاح.');
      } else {
        final response = await db.auth.signUp(
          email: email.text.trim(),
          password: password.text,
          data: {
            'username': username.text.trim(),
            'display_name': name.text.trim(),
          },
        );
        if (response.session == null) {
          message('تم إنشاء طلب الحساب. افتح رسالة تأكيد البريد الإلكتروني.');
        } else {
          message('تم إنشاء الحساب وتسجيل الدخول بنجاح.');
        }
      }
    } catch (e) {
      message(authErrorMessage(e));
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
        redirectTo: recoveryRedirectUri,
      );
      if (mounted) {
        message('تم إرسال رابط استعادة كلمة المرور إلى بريدك الإلكتروني.');
      }
    } catch (e) {
      message(authErrorMessage(e));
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
