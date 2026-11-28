import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rahmoon_web/auth_page.dart';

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

    await tester.tap(find.text('التبديل بين تسجيل الدخول وإنشاء حساب'));
    await tester.pumpAndSettle();
    expect(find.text('إنشاء حساب'), findsOneWidget);

    await tester.tap(find.text('رقم الهاتف'));
    await tester.pumpAndSettle();

    expect(find.text('إرسال طلب التسجيل'), findsOneWidget);
    expect(find.textContaining('سيبقى الطلب قيد المراجعة'), findsOneWidget);
  });
}
