import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AuthPage extends StatefulWidget {
  const AuthPage({super.key});

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  late final db = Supabase.instance.client;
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
    setState(() => loading = true);
    try {
      if (phoneMode) {
        await db.from('phone_registration_requests').insert({
          'phone_number': phone.text.trim(),
          'username': username.text.trim(),
          'display_name': name.text.trim(),
        });
        message('\u062a\u0645');
      } else if (loginMode) {
        await db.auth.signInWithPassword(
          email: email.text.trim(),
          password: password.text,
        );
      } else {
        await db.auth.signUp(
          email: email.text.trim(),
          password: password.text,
          data: {
            'username': username.text.trim(),
            'display_name': name.text.trim(),
          },
        );
        message('تم إنشاء الحساب بنجاح.');
      }
    } catch (e) {
      message('تعذّر إتمام العملية: $e');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void message(String value) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(value)),
    );
  }

  Widget field(TextEditingController c, String label,
      {bool secret = false, TextInputType type = TextInputType.text}) {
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
                  field(
                    phone,
                    'رقم الهاتف',
                    type: TextInputType.phone,
                  ),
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
                  TextButton(
                    onPressed: () => setState(() => loginMode = !loginMode),
                    child: const Text('التبديل بين تسجيل الدخول وإنشاء حساب'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
