import Foundation

struct L10n {
    let isArabic: Bool

    // Brand & Navigation
    var appBrand: String { isArabic ? "نزّل" : "Nazzel" }
    var appSlogan: String { isArabic ? "كل وسائطك بمكان واحد" : "All your media in one place" }
    var navHome: String { isArabic ? "الرئيسية" : "Home" }
    var navDownloads: String { isArabic ? "التنزيلات" : "Downloads" }
    var navLibrary: String { isArabic ? "مكتبتي" : "My Library" }
    var navSettings: String { isArabic ? "الإعدادات" : "Settings" }

    // Home
    var smartInputTitle: String { isArabic ? "تنزيل وسائط ذكي" : "Smart Media Downloader" }
    var smartInputSubtitle: String {
        isArabic
            ? "الصق أي رابط فيديو أو صوت للتحليل الفوري واختيار الجودة المناسبة"
            : "Paste any video or audio link for instant analysis and format selection"
    }
    var hintPasteLink: String { isArabic ? "الصق رابط الفيديو أو الملف هنا…" : "Paste video or file link here…" }
    var actionPaste: String { isArabic ? "لصق" : "Paste" }
    var actionAnalyze: String { isArabic ? "تحليل" : "Analyze" }
    var actionQuickDownload: String { isArabic ? "تحميل سريع" : "Quick Download" }
    var actionStartDownload: String { isArabic ? "بدء التنزيل الآن" : "Download Now" }
    var actionCancel: String { isArabic ? "إلغاء" : "Cancel" }
    var analyzingWait: String {
        isArabic
            ? "جارٍ تحليل الرابط واستخراج الجودات المتاحة…"
            : "Analyzing link and extracting available qualities…"
    }
    var clipboardDetectedTitle: String { isArabic ? "رابط جاهز في الحافظة" : "Link detected in clipboard" }
    var previewCardTitle: String { isArabic ? "معاينة الوسائط" : "Media Preview" }
    var availableQualities: String { isArabic ? "الجودات المتاحة" : "Available Qualities" }
    var typeVideo: String { isArabic ? "فيديو" : "Video" }
    var typeAudio: String { isArabic ? "صوت فقط" : "Audio Only" }
    var sectionActiveDownload: String { isArabic ? "تنزيل نشط" : "Active Download" }
    var noActiveDownload: String { isArabic ? "لا يوجد تنزيل جارٍ حالياً" : "No downloads currently running" }
    var actionViewAll: String { isArabic ? "عرض الكل" : "View all" }
    var sectionQuickOverview: String { isArabic ? "نظرة سريعة" : "Quick Overview" }
    var statCompleted: String { isArabic ? "المكتملة" : "Completed" }
    var statVideos: String { isArabic ? "الفيديوهات" : "Videos" }
    var statAudios: String { isArabic ? "الصوتيات" : "Audios" }
    var quickActionsTitle: String { isArabic ? "المنصات المدعومة" : "Supported Platforms" }
    var platformYouTube: String { isArabic ? "يوتيوب" : "YouTube" }
    var platformTikTok: String { isArabic ? "تيك توك" : "TikTok" }
    var platformInstagram: String { isArabic ? "إنستغرام" : "Instagram" }
    var platformFacebook: String { isArabic ? "فيسبوك" : "Facebook" }
    var platformDirect: String { isArabic ? "روابط مباشرة" : "Direct Links" }
    var quickYouTubeSub: String { isArabic ? "فيديو وصوت مباشر" : "Videos & audio" }
    var quickTikTokSub: String { isArabic ? "فيديوهات وصوت" : "Videos & audio" }
    var quickInstagramSub: String { isArabic ? "ريلز ومنشورات عامة" : "Public reels & posts" }
    var quickFacebookSub: String { isArabic ? "ريلز وفيديوهات HD" : "Reels & HD videos" }
    var quickDirectSub: String { isArabic ? "MP4 / M4A / HLS" : "MP4 / M4A / HLS" }

    // Duplicate
    var duplicateTitle: String { isArabic ? "تم تنزيل هذا المقطع مسبقًا" : "Already Downloaded" }
    var duplicateMessage: String {
        isArabic
            ? "هذا المقطع موجود بالفعل على جهازك. هل تريد فتح الملف الموجود أم تنزيل نسخة جديدة؟"
            : "This item is already downloaded on your device. Open existing file or download again?"
    }
    var actionOpenExisting: String { isArabic ? "فتح الموجود" : "Open Existing" }
    var actionDownloadAgain: String { isArabic ? "تنزيل مرة أخرى" : "Download Again" }

    // Downloads
    var downloadsTitle: String { isArabic ? "التنزيلات" : "Downloads" }
    var hintSearchDownloads: String { isArabic ? "بحث في التنزيلات…" : "Search downloads…" }
    var tabAll: String { isArabic ? "الكل" : "All" }
    var tabActive: String { isArabic ? "النشطة" : "Active" }
    var tabCompleted: String { isArabic ? "المكتملة" : "Completed" }
    var tabFailed: String { isArabic ? "الفاشلة" : "Failed" }
    var emptyDownloadsTitle: String { isArabic ? "لا توجد تنزيلات" : "No downloads yet" }
    var emptyDownloadsSubtitle: String {
        isArabic
            ? "ستظهر التنزيلات هنا بمجرد بدئها من الشاشة الرئيسية"
            : "Downloads will appear here once started from Home"
    }
    var statusQueued: String { isArabic ? "في الانتظار…" : "Queued…" }
    var statusDownloading: String { isArabic ? "جارٍ التنزيل…" : "Downloading…" }
    var statusProcessing: String { isArabic ? "جارٍ المعالجة والدمج…" : "Processing & muxing…" }
    var statusPaused: String { isArabic ? "متوقف مؤقتًا" : "Paused" }
    var statusCompleted: String { isArabic ? "مكتمل" : "Completed" }
    var statusFailed: String { isArabic ? "فشل التنزيل" : "Failed" }
    var actionPause: String { isArabic ? "إيقاف مؤقت" : "Pause" }
    var actionResume: String { isArabic ? "استكمال" : "Resume" }
    var actionRetry: String { isArabic ? "إعادة محاولة" : "Retry" }
    var actionDelete: String { isArabic ? "حذف" : "Delete" }
    var deleteSheetTitle: String { isArabic ? "خيارات حذف التنزيل" : "Delete Download" }
    var deleteHistoryOnly: String { isArabic ? "إزالة من السجل فقط" : "Remove from history only" }
    var deleteFileAndHistory: String { isArabic ? "حذف الملف والسجل" : "Delete file and history" }

    // Library
    var libraryTitle: String { isArabic ? "مكتبتي" : "My Library" }
    var hintSearchLibrary: String { isArabic ? "بحث في المكتبة…" : "Search library…" }
    var chipVideo: String { isArabic ? "فيديو" : "Video" }
    var chipAudio: String { isArabic ? "صوت" : "Audio" }
    var sortNewest: String { isArabic ? "الأحدث" : "Newest" }
    var sortName: String { isArabic ? "الاسم" : "Name" }
    var sortSize: String { isArabic ? "الحجم" : "Size" }
    var emptyLibraryTitle: String { isArabic ? "لا توجد ملفات في المكتبة" : "No files in library" }
    var emptyLibrarySubtitle: String {
        isArabic
            ? "الملفات المكتملة تنزيلها ستظهر هنا تلقائياً"
            : "Completed downloads will automatically appear here"
    }
    var actionPlay: String { isArabic ? "تشغيل" : "Play" }
    var actionShare: String { isArabic ? "مشاركة" : "Share" }
    var actionSaveToPhotos: String { isArabic ? "حفظ في الصور" : "Save to Photos" }
    var savedToPhotosSuccess: String { isArabic ? "تم حفظ الفيديو في ألبوم الصور" : "Saved to Photos library" }
    var fileDetailsTitle: String { isArabic ? "تفاصيل الملف" : "File Details" }

    // Notifications
    var notificationsCenterTitle: String { isArabic ? "مركز الإشعارات" : "Notification Center" }
    var actionClearNotifications: String { isArabic ? "مسح الكل" : "Clear All" }
    var actionMarkAllRead: String { isArabic ? "تحديد الكل كمقروء" : "Mark All Read" }
    var emptyNotificationsTitle: String { isArabic ? "لا توجد إشعارات حالياً" : "No Notifications" }
    var emptyNotificationsSubtitle: String {
        isArabic
            ? "ستصلك إشعارات عند بدء التنزيلات واكتمالها أو توقفها"
            : "You will receive updates when downloads start, finish, or fail"
    }

    // Settings
    var settingsTitle: String { isArabic ? "الإعدادات" : "Settings" }
    var settingsGroupAppearance: String { isArabic ? "المظهر واللغة" : "Appearance & Language" }
    var settingThemeTitle: String { isArabic ? "الوضع" : "Theme" }
    var themeSystem: String { isArabic ? "تلقائي" : "System" }
    var themeLight: String { isArabic ? "فاتح" : "Light" }
    var themeDark: String { isArabic ? "داكن" : "Dark" }
    var settingLanguageTitle: String { isArabic ? "اللغة" : "Language" }
    var settingsGroupDownload: String { isArabic ? "إعدادات التنزيل" : "Download" }
    var settingDefaultQuality: String { isArabic ? "الجودة الافتراضية" : "Default Quality" }
    var settingAudioOnly: String { isArabic ? "استخراج الصوت فقط افتراضياً" : "Extract Audio Only by Default" }
    var settingAutoSavePhotos: String { isArabic ? "حفظ الفيديوهات تلقائياً في الصور" : "Auto-Save Videos to Photos" }
    var settingConcurrency: String { isArabic ? "التنزيلات المتزامنة" : "Concurrent Downloads" }
    var settingNotifications: String { isArabic ? "إشعارات التنزيل" : "Download Notifications" }
    var settingsGroupStorage: String { isArabic ? "التخزين" : "Storage" }
    var settingStorageSpace: String { isArabic ? "المساحة المتوفرة" : "Available Space" }
    var settingCleanCache: String { isArabic ? "تنظيف الملفات المؤقتة" : "Clean Temporary Cache" }
    var cleanCacheSuccess: String { isArabic ? "تم تنظيف الملفات المؤقتة بنجاح" : "Temporary cache cleaned" }
    var settingsGroupAbout: String { isArabic ? "حول نزّل" : "About Nazzel" }
    var aboutDescription: String {
        isArabic
            ? "نسخة iOS أصلية تعمل بالكامل على جهازك بـ Swift وAVFoundation بدون أي خوادم خارجية."
            : "Native on-device iOS edition built with Swift and AVFoundation with zero external servers."
    }
    var privacyTitle: String { isArabic ? "الخصوصية (محلي بالكامل)" : "Privacy (100% On-Device)" }
    var privacyDesc: String {
        isArabic
            ? "يعمل تطبيق «نزّل» محلياً بالكامل على جهازك ولا يجمع أو يرسل أي روابط أو ملفات لأي خادم خارجي."
            : "Nazzel runs entirely on your device. No URLs, media, or analytics are sent to third-party servers."
    }
    var drmTitle: String { isArabic ? "حماية المحتوى (DRM)" : "Content Protection (DRM)" }
    var drmDesc: String {
        isArabic
            ? "التطبيق لا يدعم تنزيل المحتوى المشفر أو المحمي بحقوق DRM."
            : "Nazzel does not support downloading DRM-protected or encrypted media."
    }

    // Errors
    var errorEmptyUrl: String { isArabic ? "يرجى إدخال أو لصق رابط أولاً" : "Please enter or paste a link first" }
    var errorInvalidUrl: String { isArabic ? "يرجى إدخال رابط صالح" : "Please enter a valid URL" }
    var errorUnsupportedUrl: String {
        isArabic
            ? "تعذر استخراج الوسائط من هذا الرابط على الجهاز. تأكد أن المحتوى عام وغير محمي."
            : "Could not extract media on-device from this link. Make sure the content is public."
    }
    var errorNetwork: String {
        isArabic
            ? "تعذر الاتصال بالإنترنت. تحقق من الشبكة وحاول مجدداً."
            : "Network error. Please check your connection and try again."
    }
}
