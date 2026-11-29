# رحمون ويب

تطبيق Android عربي مبني بـ Flutter وSupabase. واجهة التطبيق واتجاهها الأساسي
عربي من اليمين إلى اليسار.

## إعداد Supabase

عنوان المشروع مضبوط افتراضياً على:
`https://iszkmesrxfouugloasbg.supabase.co`

يلزم تمرير مفتاح `publishable` العام من إعدادات مشروع Supabase عند البناء. لا
تستخدم مفتاح `service_role` في التطبيق:

```sh
flutter build apk --release \
  --dart-define=SUPABASE_URL=https://iszkmesrxfouugloasbg.supabase.co \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=YOUR_PUBLISHABLE_KEY
```

لتأكيد البريد، أضف `rahmoon://auth/confirm-email` إلى قائمة إعادة التوجيه
المسموح بها في إعدادات Auth في Supabase. لاستعادة كلمة المرور، أضف
`rahmoon://auth/reset-password`. يستخدم التطبيق مسارًا منفصلًا لكل تدفق حتى لا
يُعامل تأكيد البريد كرابط استعادة. يجب أن يطابق كل عنوان إعدادات المشروع.
عند تشغيل نسخة الويب، أضف أيضًا عنوان النسخة المنشورة إلى القائمة؛ يستخدم
الويب عنوان الصفحة الحالية بعد حذف معاملات الرابط لكلا التدفقين.

إذا لم يُمرر مفتاح عام، يعرض التطبيق تعليمات إعداد باللغة العربية بدلاً من
التعطل. سير عمل GitHub Actions يستخدم السر
`SUPABASE_PUBLISHABLE_KEY` لبناء APK تصحيحي ورفعه كـ artifact.

## ما هو موجود حالياً

- تسجيل الدخول بالبريد وكلمة المرور، وإنشاء الحساب، ورسالة أخطاء عربية.
- طلب تسجيل هاتفي عبر جدول `phone_registration_requests` الموجود في المشروع؛
  يتطلب ذلك صلاحية الإدراج وسياسات RLS متوافقة في Supabase.
- طلب استعادة كلمة المرور ومعالجة رابط التطبيق `rahmoon://auth/reset-password`.
- اختبار واجهة أساسي، وتحليل Flutter، وبناء Android APK.

## ما لم يكتمل

واجهة المحادثات والحالات الحالية ليست خدمة مراسلة فعلية. لم تتوفر بيانات
اعتماد Supabase أو صلاحية قراءة مخطط قاعدة البيانات في بيئة التطوير، لذلك لم
يتم فحص الجداول وسياسات RLS الموجودة أو اختبار عمليات Auth/REST/Realtime
الحقيقية. لم تُنشأ جداول أو سياسات جديدة ولم تُمس بيانات المشروع.

المحادثات والملفات والحالات والإعدادات والمكالمات WebRTC تحتاج مخططاً متحققاً
منه وسياسات RLS وتكويناً على مشروع Supabase قبل تنفيذها بأمان. الاتصال المباشر
عبر WebRTC قد لا يعمل خلف بعض شبكات NAT أو الجدران النارية دون خادم TURN؛
لا يتضمن التطبيق حالياً مكالمات أو خدمة TURN.

## البناء والاختبارات

```sh
flutter pub get
flutter analyze
flutter test
flutter build apk --debug \
  --dart-define=SUPABASE_URL=https://iszkmesrxfouugloasbg.supabase.co \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=YOUR_PUBLISHABLE_KEY
```

ينتج APK التصحيح في
`build/app/outputs/flutter-apk/app-debug.apk`. يمكن تثبيته مباشرة على Android
أو مشاركته كملف؛ لا يحتاج إلى Google Play.
