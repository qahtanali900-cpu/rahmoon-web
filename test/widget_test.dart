import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rahmoon_web/auth_page.dart';
import 'package:rahmoon_web/main.dart';
import 'package:rahmoon_web/reset_password_page.dart';

void main() {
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

  testWidgets('explains missing Supabase configuration without crashing', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const RahmoonApp(configurationError: 'إعداد ناقص للاختبار.'),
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

  testWidgets('rejects short passwords before contacting Supabase', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: ResetPasswordPage(onFinished: () {})),
    );

    await tester.enterText(find.byType(TextField).first, 'short');
    await tester.enterText(find.byType(TextField).last, 'short');
    await tester.tap(find.text('تغيير كلمة المرور'));
    await tester.pump();

    expect(
      find.text('يجب أن تتكون كلمة المرور من 6 أحرف على الأقل.'),
      findsOneWidget,
    );
  });
}
