# NazzelOne iOS (نزّل — نسخة الآيفون)

نسخة iOS أصلية (Native SwiftUI + AVFoundation) من تطبيق **NazzelOne**، تعمل بالكامل على جهاز الآيفون بدون أي سيرفر خارجي، ومُعدّة للبناء والتثبيت من Windows عبر **xtool + WSL**.

## الميزات
- **محرك محلي 100% على الجهاز (`On-Device`):**
  - استخراج مباشر للفيديو والصوت من **YouTube** (InnerTube API) و**TikTok** و**Instagram** (المحتوى العام) والروابط المباشرة (`MP4 / M4A / MP3 / HLS .m3u8`).
  - دمج تلقائي للفيديو عالي الدقة مع الصوت (`AVMutableComposition` / `AVAssetExportSession`) واستخراج الصوت `.m4a` بدون سيرفر.
- **واجهة NazzelOne الكاملة بـ SwiftUI:**
  - الشاشة الرئيسية (اكتشاف رابط الحافظة تلقائياً، تحليل واختيار الجودة، تحميل سريع، منع التكرار، نظرة سريعة، مركز الإشعارات).
  - شاشة التنزيلات (شريط التقدم، السرعة، الوقت المتبقي، إيقاف مؤقت / استكمال / إعادة محاولة / حذف السجل أو الملف).
  - شاشة مكتبتي (تشغيل مباشر عبر `AVPlayer`، **حفظ في ألبوم الصور Photos**، مشاركة وحفظ في تطبيق **الملفات Files**، بحث وفرز).
  - الإعدادات (الوضع الفاتح / الداكن OLED / التلقائي، اللغة العربية RTL / الإنجليزية LTR، الجودة الافتراضية، الصوت فقط، الحفظ التلقائي في الصور، عدد التنزيلات المتزامنة، تنظيف الكاش).

---

## خطوات التثبيت على جهاز iPhone XR

### 1. ربط الآيفون بـ WSL (في PowerShell كمسؤول)
```powershell
winget install --exact dorssel.usbipd-win
```
بعد توصيل الآيفون بالكمبيوتر والضغط على **Trust**:
```powershell
usbipd list
usbipd bind --busid <BUSID>
usbipd attach --wsl --busid <BUSID>
```

### 2. تحميل `Xcode.xip` وإعداد `xtool` (مرة واحدة)
1. حمّل **Xcode 27.1** من: https://developer.apple.com/download/all/?q=Xcode
2. افتح `wsl` وشغّل:
```bash
xtool setup
```
سجّل الدخول بحساب Apple ID، وأدخل مسار الملف مثلاً:
`/mnt/c/Users/vfiin/Downloads/Xcode_27.1.xip`

### 3. البناء والتثبيت على الآيفون
```bash
cd /mnt/c/Users/vfiin/.gemini/antigravity/scratch/NazzelOne-iOS
bash scripts/deploy-iphone.sh
```
> على الآيفون بعد أول تثبيت: فعّل **Developer Mode** من `الإعدادات > الخصوصية والأمن > نمط المطور`، ووثّق شهادة المطور من `الإعدادات > عام > إدارة الأجهزة والـ VPN`.
