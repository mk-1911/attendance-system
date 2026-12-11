/* ============================================================
   أدوات مشتركة: عميل Supabase، الجلسة، النداءات، التنسيق
   ============================================================ */
const TOKEN_KEY = 'uni_staff_token';
const STAFF_KEY = 'uni_staff_profile';

const client = window.supabase.createClient(SUPABASE_URL, SUPABASE_KEY, {
  auth: { persistSession: false, autoRefreshToken: false }
});

const $ = (sel, root = document) => root.querySelector(sel);
const $$ = (sel, root = document) => Array.from(root.querySelectorAll(sel));

function getToken() { return localStorage.getItem(TOKEN_KEY) || ''; }
function getStaff() {
  try { return JSON.parse(localStorage.getItem(STAFF_KEY) || 'null'); } catch (e) { return null; }
}
function saveSession(token, staff) {
  localStorage.setItem(TOKEN_KEY, token);
  localStorage.setItem(STAFF_KEY, JSON.stringify(staff || {}));
}
function clearSession() {
  localStorage.removeItem(TOKEN_KEY);
  localStorage.removeItem(STAFF_KEY);
}

/* كل قراءة وكتابة تمر من دوال قاعدة البيانات، ولا وصول مباشر للجداول */
/* كل الجداول والدوال تعيش في مخطط login، وليس public */
const db = client.schema('login');

async function rpc(name, params = {}) {
  const { data, error } = await db.rpc(name, params);
  if (error) {
    const err = new Error(cleanError(error));
    err.code = error.code;
    throw err;
  }
  return data;
}

function cleanError(error) {
  let msg = error.message || 'حدث خطأ غير متوقع. حاول مرة أخرى.';
  if (/JWT|apikey|Invalid API key/i.test(msg)) return 'تعذّر الاتصال بقاعدة البيانات. راجع إعدادات المشروع.';
  if (/Failed to fetch|NetworkError|Load failed|fetch failed/i.test(msg))
    return 'لم يستجب الخادم. الأسباب المحتملة بالترتيب: رابط المشروع في config.js غير صحيح أو المشروع متوقف، ثم انقطاع الاتصال بالإنترنت. راجع config.js أولاً ثم الشبكة.';
  if (/permission denied|42501/.test(msg) && !/مقرراتك/.test(msg)) return 'ليست لديك صلاحية لهذا الإجراء.';
  return msg.replace(/^ERROR:\s*/i, '').trim();
}

/* ---------- تنسيق ---------- */
const AR = 'ar-EG-u-nu-latn';
const fmtInt = (n) => new Intl.NumberFormat(AR).format(Number(n || 0));
const fmtId = (n) => (n === null || n === undefined || n === '') ? '—' : String(n);
/* النسبة: الرقم أولاً ثم ٪ — داخل عزل LTR حتى لا تسبق العلامة الرقم في RTL */
const fmtPct = (n) => `<span dir="ltr" style="unicode-bidi:isolate">${new Intl.NumberFormat(AR, { maximumFractionDigits: 1 }).format(Number(n || 0))}%</span>`;
/* نسبة كنص عادي — للتسميات التي تمرّ عبر escapeHtml */
const fmtPctText = (n) => new Intl.NumberFormat(AR, { maximumFractionDigits: 1 }).format(Number(n || 0)) + '%';
const fmtDate = (d) => d ? new Intl.DateTimeFormat(AR, { day: 'numeric', month: 'long', year: 'numeric', timeZone: 'Africa/Cairo' }).format(new Date(d)) : '—';
const fmtDateShort = (d) => d ? new Intl.DateTimeFormat(AR, { day: '2-digit', month: '2-digit', year: 'numeric', timeZone: 'Africa/Cairo' }).format(new Date(d)) : '—';
const fmtTime = (d) => d ? new Intl.DateTimeFormat(AR, { hour: '2-digit', minute: '2-digit', timeZone: 'Africa/Cairo' }).format(new Date(d)) : '—';
const DAYS = ['الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت'];
const dayName = (i) => (i === null || i === undefined) ? '—' : DAYS[Number(i)] || '—';
const hhmm = (t) => (t || '').slice(0, 5);

function escapeHtml(s) {
  return String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}

let toastTimer = null;
function toast(message, kind = '') {
  let el = $('#toast');
  if (!el) { el = document.createElement('div'); el.id = 'toast'; el.className = 'toast'; document.body.appendChild(el); }
  el.textContent = message;
  el.className = `toast show ${kind}`;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => { el.className = 'toast'; }, 4200);
}

function initials(name) {
  const parts = String(name || '').replace(/^(د\.|أ\.د\.|م\.)\s*/, '').trim().split(/\s+/);
  return (parts[0]?.[0] || '') + (parts[1]?.[0] || '');
}

/* ---------- الوجهة بعد الدخول: مصدر واحد لكل الصفحات ---------- */
function homeFor(me) {
  if (!me) return './index.html';
  if (me.is_system_admin) return './system.html';
  if (me.can_view_all_sections) return './affairs.html';
  if (me.can_manage_settings) return './settings.html';
  return './staff.html';
}

/* ---------- الشعار يعود إلى الصفحة الرئيسية لصاحب الجلسة ---------- */
(function logoHome() {
  function target() {
    const page = (location.pathname.split('/').pop() || 'index.html').toLowerCase();
    switch (page) {
      case 'index.html': return getToken() ? homeFor(getStaff()) : './index.html';
      case 'affairs.html': return './affairs.html';
      case 'checkin.html': return './student.html';
      case 'register.html': return './student.html';
      case 'student.html': return './student.html';
      case 'system.html': return './system.html';
      case 'audit.html':
      case 'analytics.html':
      case 'staff.html':
      case 'settings.html':
      case 'students.html':
      case 'reports.html':
        return homeFor(getStaff());
      default: return './index.html';
    }
  }
  function mount() {
    const el = document.querySelector('.brand-mark, .auth-logo');
    if (!el || el.closest('a')) return;
    const a = document.createElement('a');
    a.href = target();
    a.title = 'الرئيسية';
    a.setAttribute('aria-label', 'الرئيسية');
    a.style.cssText = 'display:inline-flex;align-items:center;text-decoration:none;color:inherit;cursor:pointer';
    el.parentNode.insertBefore(a, el);
    a.appendChild(el);
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', mount);
  else mount();
})();
