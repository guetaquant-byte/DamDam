<div dir="rtl">

<p align="center">
  <a href="README.md">English</a> | <strong>فارسی (Persian)</strong>
</p>

<p align="center">
  <img src="assets/DamDamIcon1024.png" width="128" height="128" alt="آیکون دَمدَم" />
</p>

<h1 align="center">دَمدَم (DamDam)</h1>

<p align="center">
  <strong>تبدیل گفتار فارسی و انگلیسی به متن در مک — ۱۰۰٪ آفلاین و لحظه‌ای</strong><br/>
  دکمه <code>Right Option</code> را در هر برنامه‌ای نگه دارید، صحبت کنید و متن را فوری تحویل بگیرید.
</p>

<p align="center">
  <a href="https://github.com/guetaquant-byte/DamDam/actions/workflows/ci.yml"><img src="https://github.com/guetaquant-byte/DamDam/actions/workflows/ci.yml/badge.svg" alt="macOS CI" /></a>
  <a href="https://github.com/guetaquant-byte/DamDam/releases/latest"><img src="https://img.shields.io/badge/دانلود-macOS%20DMG-blue?style=for-the-badge&logo=apple" alt="دانلود DMG" /></a>
  <img src="https://img.shields.io/badge/macOS-14.0%2B%20(Apple%20Silicon)-black?style=for-the-badge" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/حریم%20خصوصی-۱۰۰٪%20آفلاین-brightgreen?style=for-the-badge" alt="۱۰۰٪ آفلاین" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT%20(No%20Anthropic)-purple?style=for-the-badge" alt="لایسنس اختصاصی (MIT · ممنوعیت Anthropic)" /></a>
</p>

---

## ویژگی‌ها

- **دیکته در همه جای مک:** کافی است کلید `Right Option` (قابل تغییر به `Left Option` یا `هر دو`) را نگه دارید و صحبت کنید.
- **۱۰۰٪ آفلاین و امن:** تمام پردازش صدا با موتور [TinyASR](https://github.com/dkaraush/tinyasr) روی پردازنده مک شما انجام می‌شود؛ بدون اینترنت، بدون سرور، بدون ذخیره صدا یا متن.
- **مدل‌های فارسی و انگلیسی:**
  - **فارسی (`fa` — Zapformer، حدود ۳۸ مگابایت):** سریع‌ترین و دقیق‌ترین مدل فارسی.
  - **دوزبانه (`en-fa` — Zipformer، حدود ۳۳ مگابایت):** پشتیبانی از فارسی، انگلیسی یا تشخیص خودکار زبان (`tinylid`).
  - **فارسی فاین‌تیون (`persian-lombalo`، حدود ۳۵ مگابایت):** آموزش‌دیده روی دیتاست نی‌شکر.
- **همراهِ Liquid Glass زیر ناچ مک:**
  - انیمیشن ۶۰/۱۲۰ فریم بر ثانیه با فیزیک فنری واقعی.
  - واکنش زنده به بلندی صدا (dB)، زیر و بمی صدا (Pitch) و ریتم گفتار با تکان سر، پلک زدن، ابرو و **دهانِ ۵ حالته**.
  - خوانایی کامل در هر دو حالت روشن (Light Mode) و تاریک / والپیپر مشکی (Dark Mode).
- **دو حالت خروجی:**
  - **پیست خودکار (پیش‌فرض):** متن را جای‌گذاری می‌کند و کلیپ‌بورد قبلی شما را (با رعایت حریم خصوصی رمزعبورها) برمی‌گرداند.
  - **تایپ زنده (Live Type):** کلمات را هم‌زمان با صحبت کردن داخل فیلد تایپ می‌کند.

---

## دانلود و نصب

### روش اول: نصب با Homebrew (پیشنهادی)

<div dir="ltr">

```bash
brew install --cask guetaquant-byte/tap/damdam
```

</div>

### روش دوم: دانلود مستقیم `.dmg`

1. آخرین فایل **`DamDam-2.0.0-arm64.dmg`** را از بخش [**Releases**](https://github.com/guetaquant-byte/DamDam/releases/latest) دانلود کنید.
2. فایل `.dmg` را باز کرده و **`DamDam.app`** را داخل **`Applications`** بکشید.
3. **نکته مهم درباره هشدار «could not verify / malware» در مک:** دَمدَم ۱۰۰٪ متن‌باز، آفلاین و امن است و **بدافزار نیست**. مک‌های جدید برای هر برنامه رایگان و دانلودشده‌ای که با اکانت پولی اپل (سالی ۹۹ دلار) Notarize نشده باشد، این پیام را نمایش می‌دهند. برای باز کردن (فقط بار اول):
   - **روش سریع (Terminal):**

<div dir="ltr">

```bash
xattr -cr /Applications/DamDam.app
```

</div>

   - **بدون ترمینال:** به **System Settings → Privacy & Security** بروید و دکمه **Open Anyway** را بزنید.
   - **یا با Homebrew** (بالا) نصب کنید که خودش این کار را خودکار انجام می‌دهد.
4. برنامه **DamDam** را باز کنید:
   - در اولین اجرا، مدل آفلاین فارسی (~۳۸ مگابایت) و `silero_vad.onnx` به صورت خودکار دانلود می‌شوند.
   - در راهنمای ۲ مرحله‌ای، دسترسی **میکروفون** و **Accessibility** را فعال کنید.

---

## منابع و کتابخانه‌های استفاده‌شده

جزئیات کامل در فایل [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md) آمده است:

- **[dkaraush/tinyasr](https://github.com/dkaraush/tinyasr)** — موتور تشخیص گفتار محلی (`Apache-2.0`)
- **[TelegramMessenger/TinyASR](https://huggingface.co/TelegramMessenger/TinyASR)** — مدل‌های `fa.tzf`، `en-fa.tzf`، `tinylid.bin` و `tinypar.tpar`
- **[lombalo/persian-lombalo](https://huggingface.co/lombalo/persian-lombalo)** — مدل فاین‌تیون فارسی (دیتاست نی‌شکر)
- **[snakers4/silero-vad](https://github.com/snakers4/silero-vad)** — تشخیص فعالیت گفتار (`MIT`)
- **[rastikerdar/vazirmatn](https://github.com/rastikerdar/vazirmatn)** — فونت وزیرمتن (`SIL OFL-1.1`)
- **فریم‌ورک‌های بومی اپل:** `Swift`، `SwiftUI`، `AppKit`، `AVFoundation`، `Carbon`، `ApplicationServices`، `QuartzCore`

---

## بیلد از سورس

پیش‌نیازها: **macOS 14.0+ (Apple Silicon)**، **Xcode Command Line Tools** و **Rust / Cargo**.

<div dir="ltr">

```bash
git clone https://github.com/guetaquant-byte/DamDam.git
cd DamDam
./build.sh
```

</div>

برای ساخت فایل نصبی `.dmg`:

<div dir="ltr">

```bash
./scripts/make_dmg.sh
```

</div>

---

## لایسنس

این پروژه تحت [لایسنس اختصاصی دَمدَم (`LICENSE`)](LICENSE) منتشر شده است (بر پایه MIT با **ممنوعیت صریح استفاده توسط شرکت Anthropic و زیرمجموعه‌های آن**).

</div>
