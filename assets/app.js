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

/* اسم الجامعة: يُقرأ مرة ويُخزَّن، ويظهر تحت Hudoori */
async function institutionName() {
  try {
    const cached = localStorage.getItem('inst_name');
    if (cached) return cached;
  } catch (e) {}
  try {
    const rows = await rpc('system_settings_public', {});
    const nm = (rows && rows[0] && rows[0].institution_name_ar) || '';
    if (nm) { try { localStorage.setItem('inst_name', nm); } catch (e) {} }
    return nm;
  } catch (e) { return ''; }
}

async function paintInstitution() {
  const nm = await institutionName();
  const el = document.getElementById('instName');
  if (el) { el.textContent = nm || ''; el.style.display = nm ? '' : 'none'; }
  const bi = document.querySelector('.brand-inst');
  if (bi && nm) bi.textContent = nm;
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

if (document.getElementById('instName') || document.querySelector('.brand-inst')) paintInstitution();

/* ---------- رمز الحضور الحيّ: مصدر واحد لبوابة التدريس وشاشة مدير النظام ---------- */
function checkinUrl(token) {
  const base = (typeof PUBLIC_SITE_URL === 'string' && PUBLIC_SITE_URL) ? PUBLIC_SITE_URL : (location.origin + '/');
  return `${base.replace(/\/?$/, '/')}checkin.html?t=${encodeURIComponent(token || '')}`;
}

function qrDataUrl(text) {
  if (typeof window.qrcode !== 'function') return '';
  try {
    const qr = window.qrcode(0, 'M');
    qr.addData(text);
    qr.make();
    const count = qr.getModuleCount();
    const quiet = 4, scale = 8;
    const size = (count + quiet * 2) * scale;
    const canvas = document.createElement('canvas');
    canvas.width = size; canvas.height = size;
    const ctx = canvas.getContext('2d');
    ctx.fillStyle = '#ffffff'; ctx.fillRect(0, 0, size, size);
    ctx.fillStyle = '#101a2b';
    for (let r = 0; r < count; r++) {
      for (let c = 0; c < count; c++) {
        if (qr.isDark(r, c)) ctx.fillRect((c + quiet) * scale, (r + quiet) * scale, scale, scale);
      }
    }
    return canvas.toDataURL('image/png');
  } catch (e) { return ''; }
}

/* الرمز الحيّ: يُصدر من قاعدة البيانات ويُحدَّث كل نصف دقيقة. لا يطول عمره من الواجهة. */
async function liveQr(p_token, sessionId) {
  try {
    const rows = await rpc('staff_session_token', { p_token, p_session_id: Number(sessionId) });
    const r = rows && rows[0];
    if (!r) return { img: '', hint: 'الرمز غير متاح', url: '' };
    const url = checkinUrl(r.token);
    return { img: qrDataUrl(url), url, hint: 'رمز الحضور الحيّ — يتغيّر كل نصف دقيقة', seconds: Number(r.seconds_left) || 30 };
  } catch (e) {
    return { img: '', hint: e.message, url: '' };
  }
}

let qrLoopTimer = null;

function startQrLoop(p_token, sessionId) {
  stopQrLoop();
  const tick = async () => {
    if (!document.getElementById('qrBox')) return stopQrLoop();
    const q = await liveQr(p_token, sessionId);
    const box = document.getElementById('qrBox');
    if (!box) return stopQrLoop();
    if (q.img) box.innerHTML = `<img src="${q.img}" alt="QR">`;
    const hint = document.getElementById('qrHint');
    const urlEl = document.getElementById('qrUrl');
    if (hint) hint.textContent = q.hint;
    if (urlEl && q.url) { urlEl.textContent = q.url; urlEl.title = q.url; }
    const cp = document.getElementById('qrCopy');
    if (cp && q.url) cp.setAttribute('data-url', q.url);
    const bar = document.getElementById('qrBar');
    if (bar && q.seconds) {
      bar.style.transition = 'none';
      bar.style.width = '100%';
      requestAnimationFrame(() => {
        bar.style.transition = `width ${Math.max(5, q.seconds)}s linear`;
        bar.style.width = '0%';
      });
    }
    qrLoopTimer = setTimeout(tick, 3000);
  };
  tick();
}

function stopQrLoop() {
  if (qrLoopTimer) { clearTimeout(qrLoopTimer); qrLoopTimer = null; }
}

/* ---------- جمع عربي صحيح: 1 / 2 / 3-10 / 11+ ---------- */
function arPlural(n, one, few, many, two) {
  const v = Math.abs(Number(n) || 0);
  if (v === 1) return one;
  if (v === 2) return two || few;
  if (v >= 3 && v <= 10) return few;
  return many;
}
function arStudents(n) { return `${fmtInt(n)} ${arPlural(n, 'طالب', 'طلاب', 'طالباً', 'طالبان')}`; }
function arSections(n) { return `${fmtInt(n)} ${arPlural(n, 'شعبة', 'شعب', 'شعبة', 'شعبتان')}`; }
function arPages(n) { return `${fmtInt(n)} ${arPlural(n, 'صفحة', 'صفحات', 'صفحة', 'صفحتان')}`; }
function arLectures(n) { return `${fmtInt(n)} ${arPlural(n, 'محاضرة', 'محاضرات', 'محاضرة', 'محاضرتان')}`; }

/* ---------- على الهاتف: كل صف جدول يصبح بطاقة بعناوين ظاهرة ---------- */
function labelTables(root) {
  (root || document).querySelectorAll('table:not([data-labelled])').forEach((t) => {
    const heads = Array.from(t.querySelectorAll('thead th')).map((th) => th.textContent.trim());
    if (!heads.length) return;
    t.querySelectorAll('tbody tr').forEach((tr) => {
      Array.from(tr.children).forEach((td, i) => {
        if (heads[i] && !td.hasAttribute('data-label') && !td.hasAttribute('colspan')) td.setAttribute('data-label', heads[i]);
      });
    });
    t.setAttribute('data-labelled', '1');
    t.classList.add('table-cards');
  });
}
(function watchTables() {
  const run = () => labelTables(document);
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', run);
  else run();
  const mo = new MutationObserver(() => { clearTimeout(mo._t); mo._t = setTimeout(run, 60); });
  const start = () => mo.observe(document.body, { childList: true, subtree: true });
  if (document.body) start(); else document.addEventListener('DOMContentLoaded', start);
})();
