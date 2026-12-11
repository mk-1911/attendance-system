/* ============================================================
   تبديل اللغة — يعمل على كل الصفحات بدون تعديل نصوصها
   ============================================================ */
(function () {
  const KEY = 'uni_lang';
  let lang = localStorage.getItem(KEY) === 'en' ? 'en' : 'ar';

  /* قاموس مشترك: النصوص الثابتة في القوالب */
  const D = {
    'نظام الحضور الجامعي': 'University Attendance',
    'بوابة هيئة التدريس': 'Staff Portal',
    'لوحة التحكم': 'Dashboard',
    'نظرة سريعة على مقرراتك وحضور طلابك': 'A quick look at your courses and student attendance',
    'مقرراتي': 'My Courses',
    'الشعب المسندة إليك هذا الفصل': 'Sections assigned to you this term',
    'المحاضرات': 'Lectures',
    'كل محاضراتك وجلسات الحضور': 'All your lectures and attendance sessions',
    'التقارير': 'Reports',
    'ملخص الغياب لكل شعبة وتصدير CSV': 'Absence summary per section and CSV export',
    'الإعدادات': 'Settings',
    'بيانات حسابك وكلمة المرور': 'Your account and password',
    'القائمة': 'Menu',
    'الحساب': 'Account',
    'تحديث': 'Refresh',
    'خروج': 'Sign out',
    'دخول': 'Sign in',
    'تسجيل الدخول': 'Sign in',
    'كلمة المرور': 'Password',
    'الرقم الوظيفي': 'Staff ID',
    'الرقم الجامعي': 'University number',
    'الرقم السري': 'PIN',
    'تفاصيل الشعبة': 'Section details',
    'كشف الطلاب والمحاضرات': 'Roster and lectures',
    'جلسة الحضور': 'Attendance session',
    'تسجيل الحضور المباشر': 'Live check-in',
    'الطلاب': 'Students',
    'الهيكل الأكاديمي': 'Academic structure',
    'شؤون الطلاب': 'Student Affairs',
    'حاضر': 'Present',
    'غائب': 'Absent',
    'منتظم': 'On track',
    'تجاوز حد الإنذار': 'Above warning limit',
    'تجاوز حد الحرمان': 'Above block limit',
    'لا محاضرات بعد': 'No lectures yet',
    'مفتوحة الآن': 'Open now',
    'مغلقة': 'Closed',
    'لم تبدأ': 'Not started',
    'ملغاة': 'Cancelled',
    'طالب': 'Student',
    'طلاب': 'Students',
    'الاسم': 'Name',
    'الشعبة': 'Section',
    'المقرر': 'Course',
    'القاعة': 'Room',
    'التاريخ': 'Date',
    'الوقت': 'Time',
    'الحالة': 'Status',
    'الغياب': 'Absences',
    'النسبة': 'Percent',
    'حفظ': 'Save',
    'إلغاء': 'Cancel',
    'إضافة': 'Add',
    'تعديل': 'Edit',
    'أرشفة': 'Archive',
    'استعادة': 'Restore',
    'حذف': 'Remove',
    'بحث': 'Search',
    'تصدير CSV': 'Export CSV',
    'جارٍ التحميل…': 'Loading…',
    'لا توجد بيانات': 'No data',
    'تم': 'Done',
    'جديد': 'New',
    'نشط': 'Active',
    'موقوف': 'Inactive',
    'الفصل الدراسي': 'Term',
    'الكلية': 'Faculty',
    'القسم': 'Department',
    'الكود': 'Code',
    'الساعات': 'Credits',
    'المستوى': 'Level',
    'اليوم': 'Day',
    'من': 'From',
    'إلى': 'To',
    'خط العرض': 'Latitude',
    'خط الطول': 'Longitude',
    'نطاق الحضور (م)': 'Radius (m)',
    'حد الإنذار %': 'Warning %',
    'حد الحرمان %': 'Block %',
    'مدة المحاضرة (دقيقة)': 'Session length (min)',
    'اسم المادة': 'Course name',
    'كلمة المرور الحالية': 'Current password',
    'كلمة المرور الجديدة': 'New password',
    'تغيير كلمة المرور': 'Change password',
    'الأحد': 'Sunday', 'الاثنين': 'Monday', 'الثلاثاء': 'Tuesday', 'الأربعاء': 'Wednesday',
    'الخميس': 'Thursday', 'الجمعة': 'Friday', 'السبت': 'Saturday'
  };

  /* قواعد للنصوص التي تحتوي أرقاماً أو أسماء */
  const R = [
    [/^(\d+)\s*طلاب$/, '$1 students'],
    [/^(\d+)\s*طالب$/, '$1 student'],
    [/^(\d+)\s*شعبة$/, '$1 sections'],
    [/^(\d+)\s*شعب$/, '$1 sections'],
    [/^(\d+)\s*محاضرة$/, '$1 lectures'],
    [/^(\d+)\s*محاضرات$/, '$1 lectures'],
    [/^شعبة\s*(\d+)$/, 'Section $1'],
    [/^(\d+(?:\.\d+)?)%$/, '$1%'],
    [/^من\s+(.+)\s+إلى\s+(.+)$/, 'From $1 to $2'],
    [/^(\d+)\s*دقيقة$/, '$1 min'],
    [/^(\d+)\s*م$/, '$1 m']
  ];

  function tr(s) {
    if (!s || lang === 'ar') return s;
    const key = s.trim();
    if (!key) return s;
    if (D[key]) return s.replace(key, D[key]);
    for (const [re, rep] of R) { if (re.test(key)) return s.replace(key, key.replace(re, rep)); }
    return s;
  }

  const SKIP = new Set(['SCRIPT', 'STYLE', 'NOSCRIPT', 'TEXTAREA']);
  function walk(root) {
    if (!root) return;
    const w = document.createTreeWalker(root, NodeFilter.SHOW_TEXT | NodeFilter.SHOW_ELEMENT, {
      acceptNode(n) {
        if (n.nodeType === 3) return n.parentElement && SKIP.has(n.parentElement.tagName) ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_ACCEPT;
        if (n.nodeType === 1 && (SKIP.has(n.tagName) || n.hasAttribute('data-no-i18n'))) return NodeFilter.FILTER_REJECT;
        return NodeFilter.FILTER_SKIP;
      }
    });
    const nodes = [];
    while (w.nextNode()) nodes.push(w.currentNode);
    nodes.forEach((n) => {
      if (n.nodeType === 3) {
        const v = tr(n.nodeValue);
        if (v !== n.nodeValue) n.nodeValue = v;
      }
    });
    root.querySelectorAll?.('[placeholder],[title],[aria-label]').forEach((el) => {
      ['placeholder', 'title', 'aria-label'].forEach((a) => {
        const v = el.getAttribute(a);
        if (v) { const t = tr(v); if (t !== v) el.setAttribute(a, t); }
      });
    });
    root.querySelectorAll?.('option').forEach((o) => {
      const t = tr(o.textContent);
      if (t !== o.textContent) o.textContent = t;
    });
  }

  function dir() {
    document.documentElement.lang = lang;
    document.documentElement.dir = lang === 'en' ? 'ltr' : 'rtl';
    document.body?.classList.toggle('lang-en', lang === 'en');
    const b = document.getElementById('langBtn');
    if (b) b.textContent = lang === 'en' ? 'ع' : 'EN';
  }

  function apply() { if (lang === 'en') walk(document.body); dir(); }

  function setLang(l) {
    const next = l === 'en' ? 'en' : 'ar';
    if (next === lang) { apply(); return; }
    lang = next;
    localStorage.setItem(KEY, lang);
    if (lang === 'ar') { location.reload(); return; }
    apply();
    document.dispatchEvent(new CustomEvent('langchange', { detail: lang }));
  }

  function mount() {
    if (document.getElementById('langBtn')) return;
    const b = document.createElement('button');
    b.id = 'langBtn';
    b.type = 'button';
    b.setAttribute('data-no-i18n', '');
    b.title = 'Language / اللغة';
    b.textContent = lang === 'en' ? 'ع' : 'EN';
    b.style.cssText = 'position:fixed;bottom:14px;left:14px;z-index:9999;border:1px solid #d7e3e1;background:#fff;color:#0f766e;border-radius:999px;padding:7px 12px;font:600 12px/1 Cairo,system-ui;box-shadow:0 6px 18px rgba(15,23,42,.12);cursor:pointer';
    b.addEventListener('click', () => setLang(lang === 'en' ? 'ar' : 'en'));
    document.body.appendChild(b);
  }

  window.I18N = { t: tr, apply, setLang, extend: (o) => Object.assign(D, o), lang: () => lang };

  const start = () => {
    mount(); dir(); apply();
    new MutationObserver((ms) => {
      if (lang !== 'en') return;
      for (const m of ms) for (const n of m.addedNodes) if (n.nodeType === 1 || n.nodeType === 3) walk(n.nodeType === 3 ? n.parentElement : n);
    }).observe(document.body, { childList: true, subtree: true });
  };
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', start);
  else start();
})();
