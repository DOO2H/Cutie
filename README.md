# Cutie Studio

A SwiftUI iOS app for AI voice conversion, powered by the open-source **Seed-VC** model hosted on Hugging Face. Record or import a voice, pick a reference voice, and convert it; results are saved in an outputs library. Built for iOS 16+ and distributed as a TrollStore `.tipa` or as `.deb` packages for Dopamine rootless and roothide.

Bundle ID: `com.cutie.voicecloner` · Version 1.0.0

## Features

- **Studio**
  - Source options: live microphone recording, an imported audio file, a video (audio is extracted), or typed text converted to speech locally with iOS speech synthesis before conversion.
  - Quality presets (fast, balanced, professional) that map to different diffusion step counts.
  - Uploads to the Seed-VC Gradio API, tracks progress, and downloads the converted audio.
- **Voices library**
  - Stores reference voices with duration, format, size, source and date.
  - Smart trim and normalize, and audio extraction from video.
- **Outputs library**
  - Saves every result, with a built-in player, A/B comparison, export as M4A (AAC) or WAV, and sharing.
- **Logs and settings**
  - Live, color-coded log of each step.
  - Configurable Hugging Face Space URL and optional HF token, with a connection test.

## Build

The project is generated with [XcodeGen](https://github.com/yonaskolb/XcodeGen) from `project.yml` and built with Xcode on macOS. The GitHub Actions workflow (**Build Cutie for iOS 16.6**) builds the app and packages:

- `Cutie_1.0.0_TrollStore.tipa` (also published as `.ipa`)
- `Cutie_1.0.0_rootless_arm64.deb`
- `Cutie_1.0.0_roothide_arm64e.deb`

These packages are attached to the [Releases](https://github.com/DOO2H/Cutie/releases).

## Install

- **TrollStore:** open `Cutie_1.0.0_TrollStore.tipa` with TrollStore.
- **Dopamine rootless:** install `Cutie_1.0.0_rootless_arm64.deb` with Sileo.
- **Dopamine roothide:** install `Cutie_1.0.0_roothide_arm64e.deb` with Sileo.

## Use

1. Open **Cutie** and allow microphone access if you want to record.
2. In **Voices**, add one or more reference voices.
3. In **Studio**, choose a source, select the reference voice and quality, and start the conversion.
4. Find the result in **Outputs** to play, compare, convert or share it.

Only clone voices you have permission to use.

---

<div dir="rtl">

# Cutie Studio (بالعربية)

تطبيق iOS مبني بـ SwiftUI لتحويل الصوت بالذكاء الاصطناعي، يعتمد على نموذج **Seed-VC** مفتوح المصدر المستضاف على Hugging Face. سجّل صوتاً أو استورده، واختر صوتاً مرجعياً، ثم حوّله؛ وتُحفظ النتائج في مكتبة المخرجات. يعمل على iOS 16 فأحدث، ويتوفر كملف `.tipa` لـ TrollStore أو حزم `.deb` لـ Dopamine rootless وroothide.

## المميزات

- **الاستوديو:** تسجيل مباشر، أو ملف صوتي، أو فيديو (يُستخرج منه الصوت)، أو نص يُحوّل إلى كلام محلياً ثم يُحوّل صوته. مستويات جودة (سريع، متوازن، احترافي) بعدد خطوات مختلف.
- **مكتبة الأصوات:** حفظ الأصوات المرجعية مع تفاصيلها، وقص وتحسين تلقائي، واستخراج الصوت من الفيديو.
- **مكتبة المخرجات:** حفظ كل النتائج مع مشغل مدمج، ومقارنة قبل/بعد، وتصدير M4A أو WAV، ومشاركة.
- **السجل والإعدادات:** سجل حي لكل خطوة، وتعديل رابط المساحة ورمز HF اختياري، وفحص الاتصال.

## البناء

يُنشأ المشروع بواسطة XcodeGen من `project.yml` ويُبنى بـ Xcode. الـ workflow على GitHub ينتج حزم TrollStore وrootless وroothide، وهي مرفقة في [Releases](https://github.com/DOO2H/Cutie/releases).

## التثبيت

- **TrollStore:** افتح `Cutie_1.0.0_TrollStore.tipa`.
- **Dopamine rootless:** ثبّت `Cutie_1.0.0_rootless_arm64.deb` عبر Sileo.
- **Dopamine roothide:** ثبّت `Cutie_1.0.0_roothide_arm64e.deb` عبر Sileo.

## الاستخدام

1. افتح **Cutie** واسمح باستخدام الميكروفون إذا أردت التسجيل.
2. أضف صوتاً مرجعياً في **الأصوات**.
3. في **الاستوديو** اختر المصدر والصوت المرجعي والجودة وابدأ التحويل.
4. ستجد النتيجة في **المخرجات**.

استخدم فقط الأصوات التي لديك إذن باستخدامها.

</div>
