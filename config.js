/* إعدادات المشروع — نفس القالب، مع ثوابت الجامعة */
const SUPABASE_URL = "https://jtwkudxfcsranfshvdrb.supabase.co";
const SUPABASE_KEY = "sb_publishable_yaJ1NJ2h_QGTeAUeaDm8JA_DT9P6sly";

/* بوابة الطالب (المرحلة 2): النطاق الذي يُبنى عليه رابط QR */
const PUBLIC_SITE_URL = window.location.origin + window.location.pathname.replace(/[^/]*$/, "");

/* الحدود الافتراضية للغياب — تُقرأ من قاعدة البيانات إن وُجدت لكل شعبة */
const DEFAULT_ABSENCE_WARNING_PERCENT = 10;
const DEFAULT_ABSENCE_BLOCK_PERCENT = 25;
