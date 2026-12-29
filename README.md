<div dir="rtl">

# MY Pod

مشغّل صوت لـ iPhone بواجهة Liquid Glass. يشغّل ملفاتك الصوتية كأنها بودكاست، ويعمل دون إنترنت.

يتطلب iOS 26 أو أحدث.

**[تنزيل ملف IPA](../../releases/latest)**

![الرئيسية، والمشغّل، ومؤقت النوم، وDynamic Island](docs/screens.jpg)

## ما فيه

**ملفاتك الصوتية**
- إضافة ملفات أو مجلد كامل، أو نسخها إلى مجلد MY Pod في تطبيق الملفات. والملفات التي تختارها معًا توضع في مجلد واحد.
- يكمل كل ملف من حيث توقفت، وتُحفظ السرعة لكل مجلد.
- قسم منفصل للموسيقى فيه العشوائي والتكرار.
- يصلح أسماء ملفات MP3 العربية القديمة التي تظهر برموز غريبة.

**مؤقت النوم**
- من 5 دقائق إلى ساعتين، أو عند نهاية المقطع أو الفصل.
- يخفض الصوت تدريجيًا في آخر 30 ثانية، وهزّ الهاتف في الدقيقة الأخيرة يضيف 10 دقائق.
- بعد أن يوقف التشغيل، يعيدك إلى اللحظة التي ضبطته فيها.

**Dynamic Island وشاشة القفل**
- المقطع الحالي ووقت مؤقت النوم، مع أزرار التشغيل والتقديم والرجوع وتمديد المؤقت.

**أثناء الاستماع**
- سرعة من 0.5× إلى 3×، وتعزيز للتسجيلات الخافتة، ورجوع ذكي بعد التوقف.
- فصول، وعلامات مع ملاحظات، وقائمة انتظار، وAirPlay.

## التثبيت

ملف IPA غير موقّع، فيلزم توقيعه بحساب Apple الخاص بك:

1. نزّل `MY-Pod.ipa` من [الإصدارات](../../releases/latest).
2. افتحه في [Sideloadly](https://sideloadly.io) أو AltStore على الكمبيوتر والهاتف موصول به.
3. لا تفعّل خيار إزالة الإضافات (Remove app extensions)، وإلا اختفت بطاقة Dynamic Island.
4. على الهاتف: الإعدادات ← عام ← VPN وإدارة الجهاز، ثم ثِق بحسابك. وفعّل وضع المطوّر إن طُلب منك.

مع حساب Apple المجاني ينتهي التوقيع بعد 7 أيام، فيلزم تثبيته مجددًا. بياناتك تبقى إن ثبّتّه فوق النسخة القديمة.

</div>

## Development

`App` is the SwiftUI app, `Island` the Live Activity extension, and `Shared` holds what both use. Open `MyPod.xcodeproj` in Xcode 26 or later. Folders are synchronized, so new files need no project changes.

Every push builds the unsigned IPA, runs the tests, and takes a picture of every screen on an iPhone 14 Pro Max simulator. Look under Actions.
