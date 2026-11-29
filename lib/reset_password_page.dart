import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_page.dart';

class ResetPasswordPage extends StatefulWidget {
  const ResetPasswordPage({
    super.key,
    required this.onFinished,
    this.initialError,
  });

  final VoidCallback onFinished;
  final String? initialError;

  @override
  State<ResetPasswordPage> createState() => _ResetPasswordPageState();
}

class _ResetPasswordPageState extends State<ResetPasswordPage> {
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  bool _loading = false;
  bool _success = false;
  bool _signOutFailed = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _error = widget.initialError;
  }

  @override
  void dispose() {
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> updatePassword() async {
    if (_password.text.length < 6) {
      setState(() {
        _error = 'يجب أن تتكون كلمة المرور من 6 أحرف على الأقل.';
      });
      return;
    }
    if (_password.text != _confirmation.text) {
      setState(() {
        _error = 'كلمتا المرور غير متطابقتين.';
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      await Supabase.instance.client.auth.updateUser(
        UserAttributes(password: _password.text),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = authErrorMessage(error);
      });
      return;
    }

    var signOutFailed = false;
    try {
      await Supabase.instance.client.auth.signOut();
    } catch (error, stackTrace) {
      debugPrint('Sign out after password update failed: $error\n$stackTrace');
      signOutFailed = true;
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _success = true;
      _signOutFailed = signOutFailed;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('استعادة كلمة المرور'),
          backgroundColor: const Color(0xFF087E70),
          foregroundColor: Colors.white,
        ),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: _success
                  ? _SuccessView(
                      onFinished: widget.onFinished,
                      signOutFailed: _signOutFailed,
                    )
                  : widget.initialError != null
                  ? _InvalidLinkView(
                      message: widget.initialError!,
                      onFinished: widget.onFinished,
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Icon(
                          Icons.lock_reset,
                          size: 64,
                          color: Color(0xFF087E70),
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'إنشاء كلمة مرور جديدة',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 24),
                        TextField(
                          controller: _password,
                          obscureText: true,
                          decoration: const InputDecoration(
                            labelText: 'كلمة المرور الجديدة',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _confirmation,
                          obscureText: true,
                          onSubmitted: (_) =>
                              _loading ? null : updatePassword(),
                          decoration: const InputDecoration(
                            labelText: 'تأكيد كلمة المرور',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            _error!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.red),
                          ),
                        ],
                        const SizedBox(height: 20),
                        ElevatedButton(
                          onPressed: _loading ? null : updatePassword,
                          child: Text(
                            _loading ? 'جارٍ الحفظ...' : 'تغيير كلمة المرور',
                          ),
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

class _SuccessView extends StatelessWidget {
  const _SuccessView({required this.onFinished, required this.signOutFailed});

  final VoidCallback onFinished;
  final bool signOutFailed;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const Icon(Icons.check_circle, size: 72, color: Colors.green),
        const SizedBox(height: 16),
        const Text(
          'تم تغيير كلمة المرور بنجاح.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Text(
          signOutFailed
              ? 'تم تغيير كلمة المرور، لكن تعذّر تأكيد تسجيل الخروج تلقائياً. إذا بقيت مسجلاً، سجّل الخروج يدوياً.'
              : 'سجّل الدخول بكلمة المرور الجديدة.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: onFinished,
            child: Text(signOutFailed ? 'متابعة' : 'العودة إلى تسجيل الدخول'),
          ),
        ),
      ],
    );
  }
}

class _InvalidLinkView extends StatelessWidget {
  const _InvalidLinkView({required this.message, required this.onFinished});

  final String message;
  final VoidCallback onFinished;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const Icon(Icons.link_off, size: 72, color: Colors.red),
        const SizedBox(height: 16),
        Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 17),
        ),
        const SizedBox(height: 24),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: onFinished,
            child: const Text('العودة إلى تسجيل الدخول'),
          ),
        ),
      ],
    );
  }
}
