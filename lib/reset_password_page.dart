import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_page.dart';

abstract interface class RecoveryPasswordAuth {
  Future<Session?> getSession();

  Session? get currentSession;

  Future<void> updateUser(String password);

  Future<void> signOut();
}

class _SupabaseRecoveryPasswordAuth implements RecoveryPasswordAuth {
  _SupabaseRecoveryPasswordAuth()
    : _auth = Supabase.instance.client.auth;

  final GoTrueClient _auth;

  @override
  Future<Session?> getSession() => _auth.getSession();

  @override
  Session? get currentSession => _auth.currentSession;

  @override
  Future<void> updateUser(String password) async {
    await _auth.updateUser(UserAttributes(password: password));
  }

  @override
  Future<void> signOut() => _auth.signOut();
}

class ResetPasswordPage extends StatefulWidget {
  const ResetPasswordPage({
    super.key,
    required this.onFinished,
    this.recoverySession,
    this.isRecoverySession,
    this.onPasswordUpdated,
    this.initialError,
    this.auth,
  });

  final VoidCallback onFinished;
  final Session? recoverySession;
  final Future<bool> Function(Session session)? isRecoverySession;
  final VoidCallback? onPasswordUpdated;
  final String? initialError;
  final RecoveryPasswordAuth? auth;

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
  void didUpdateWidget(covariant ResetPasswordPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialError != oldWidget.initialError) {
      _error = widget.initialError;
    }
  }

  @override
  void dispose() {
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  void _rejectUnavailableRecoverySession() {
    debugPrint(
      'Password update blocked: reason=recovery_session_unavailable',
    );
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = 'جلسة الاستعادة غير متاحة أو انتهت صلاحيتها. اطلب رابطاً جديداً.';
    });
  }

  Future<void> updatePassword() async {
    final recoverySession = widget.recoverySession;
    if (recoverySession == null) {
      setState(() {
        _error = 'جلسة الاستعادة غير متاحة أو انتهت صلاحيتها. اطلب رابطاً جديداً.';
      });
      return;
    }
    if (_password.text.isEmpty) {
      setState(() {
        _error = 'أدخل كلمة المرور الجديدة.';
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
      final auth = widget.auth ?? _SupabaseRecoveryPasswordAuth();
      final session = await auth.getSession();
      if (!mounted) return;
      final currentSession = auth.currentSession;
      if (session == null ||
          session.isExpired ||
          currentSession?.accessToken != session.accessToken ||
          currentSession?.user.id != session.user.id) {
        _rejectUnavailableRecoverySession();
        return;
      }

      final isRecoverySession =
          await (widget.isRecoverySession?.call(session) ??
              Future<bool>.value(false));
      if (!mounted) return;
      final latestSession = auth.currentSession;
      if (!isRecoverySession ||
          session.isExpired ||
          latestSession?.accessToken != session.accessToken ||
          latestSession?.user.id != session.user.id) {
        _rejectUnavailableRecoverySession();
        return;
      }
      await auth.updateUser(_password.text);
    } catch (error) {
      logAuthFailure('Password update', error);
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = authErrorMessage(error);
      });
      return;
    }

    widget.onPasswordUpdated?.call();
    var signOutFailed = false;
    try {
      await (widget.auth ?? _SupabaseRecoveryPasswordAuth()).signOut();
    } catch (error) {
      logAuthFailure('Sign out after password update', error);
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
                  : widget.recoverySession == null
                  ? _RecoveryPendingView(onFinished: widget.onFinished)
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

class _RecoveryPendingView extends StatelessWidget {
  const _RecoveryPendingView({required this.onFinished});

  final VoidCallback onFinished;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const CircularProgressIndicator(),
        const SizedBox(height: 16),
        const Text(
          'جارٍ التحقق من رابط الاستعادة...',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 17),
        ),
        const SizedBox(height: 24),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton(
            onPressed: onFinished,
            child: const Text('العودة إلى تسجيل الدخول'),
          ),
        ),
      ],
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
