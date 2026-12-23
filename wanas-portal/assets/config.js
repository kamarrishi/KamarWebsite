// =====================================================================
// وَنَس | بوابة الإدارة الداخلية — إعدادات الاتصال
// =====================================================================
// هذا الملف يحتوي على المفتاح *العام* فقط (anon). هذا المفتاح مصمَّم
// ليكون ظاهرًا في المتصفح، وحده لا يفتح أي باب: كل جدول محمي بسياسات
// RLS تمنع دور anon من قراءة صف واحد.
//
// ممنوع منعًا باتًا وضع مفتاح service_role هنا أو في أي ملف واجهة.
// العمليات التي تحتاجه تُنفَّذ في Edge Function على الخادم.
// =====================================================================

export const CONFIG = {
  // رابط مشروع Supabase
  SUPABASE_URL: 'https://uezbwrqgbnqawgxkoaqp.supabase.co',

  // المفتاح العام (Project Settings ← API).
  // الصيغة الجديدة sb_publishable_… بديلة للـ anon القديم وتعمل مكانه.
  SUPABASE_ANON_KEY: 'sb_publishable_rzAjpWCY6FGjfGxt57d--A_jVR-WKhB',

  // مسار Edge Function لإدارة الحسابات
  ADMIN_FN: '/functions/v1/admin-users',

  // كل كم ثانية نتحقق من أن الحساب ما زال مفعّلًا
  SESSION_CHECK_SECONDS: 60,

  // عمر الرابط الموقّع لتحميل الملفات (ثانية)
  SIGNED_URL_TTL: 60,

  BRAND: {
    name: 'وَنَس',
    system: 'بوابة الإدارة الداخلية',
    tagline: 'رفيقة النفس في وحدتها',
  },
};

export const IS_CONFIGURED =
  !CONFIG.SUPABASE_URL.startsWith('PUT_YOUR') &&
  !CONFIG.SUPABASE_ANON_KEY.startsWith('PUT_YOUR');
