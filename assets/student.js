/* بوابة الطالب: دخول بالرقم الجامعي والرقم السري، ثم عرض السجل */
const SKEY = 'uni_student_token';
const SKNOWN = 'uni_student_name';
const app = $('#app');

I18N.extend({
  'سجلي الدراسي': 'My record',
  'حضورك وغيابك في كل مقرر': 'Your attendance and absences per course',
  'أدخل رقمك الجامعي والرقم السري': 'Enter your university number and PIN',
  'عرض سجلي': 'Show my record',
  'المحاضرات': 'Lectures',
  'الحضور': 'Attended',
  'الغياب': 'Absent',
  'النسبة': 'Percent',
  'المحاضرة القادمة': 'Next lecture',
  'لا توجد محاضرات قادمة': 'No upcoming lectures',
  'أستاذ المادة': 'Instructor',
  'لا توجد مقررات مسجّلة': 'No registered courses',
  'تم تسجيل الخروج': 'Signed out',
  'جارٍ التحميل…': 'Loading…',
  'الدخول': 'Sign in',
  'تغيير الرقم السري': 'Change PIN', 'الرقم الحالي': 'Current PIN', 'الرقم الجديد': 'New PIN', 'تغيير': 'Change',
  'جارٍ الدخول…': 'Signing in…'
});

function stateToken() { return localStorage.getItem(SKEY) || ''; }
function logout() {
  const t = stateToken();
  if (t) rpc('student_logout', { p_token: t }).catch(() => {});
  localStorage.removeItem(SKEY);
  renderLogin();
  toast('تم تسجيل الخروج');
}

function renderLogin() {
  $('#logoutBtn').classList.add('hidden');
  app.innerHTML = `
    <div class="card card-pad" style="max-width:420px;margin:24px auto">
      <div style="font-weight:700;margin-bottom:12px">أدخل رقمك الجامعي والرقم السري</div>
      <form id="loginForm">
        <div class="field"><label>الرقم الجامعي</label>
          <input id="no" inputmode="numeric" maxlength="10" data-no-i18n placeholder="الرقم الجامعي من سجلك"></div>
        <div class="field"><label>الرقم السري</label>
          <input id="pin" type="password" inputmode="numeric" maxlength="6" data-no-i18n placeholder="••••••"></div>
        <div id="err" class="form-error" style="display:none"></div>
        <button class="btn" style="width:100%;margin-top:10px" type="submit">عرض سجلي</button>
      </form>
      <div class="auth-foot" style="margin-top:14px;font-size:12.5px">
        ليس لديك رقم؟ <a href="./register.html">سجّل في المقررات</a>
      </div>
    </div>`;
  I18N.apply();
  $('#loginForm').addEventListener('submit', async (ev) => {
    ev.preventDefault();
    const no = $('#no').value.trim(), pin = $('#pin').value.trim();
    const errEl = $('#err');
    errEl.style.display = 'none';
    const btn = ev.target.querySelector('button');
    btn.disabled = true; btn.textContent = 'جارٍ الدخول…';
    try {
      const res = await rpc('student_login', { p_number: no, p_pin: pin });
      const r = Array.isArray(res) ? res[0] : res;
      if (!r || !r.token) {
        // الخادم يعيد سبب الفشل في status (قفل المحاولات يحتاج صفاً لا استثناءً)
        throw new Error((r && r.status) || 'تعذّر الدخول. تحقق من الرقم والرقم السري.');
      }
      localStorage.setItem(SKEY, r.token);
      localStorage.setItem(SKNOWN, r.full_name || '');
      renderRecord();
    } catch (e) {
      btn.disabled = false; btn.textContent = 'عرض سجلي';
      errEl.textContent = e.message; errEl.style.display = 'block';
    }
  });
}

const BADGE = {
  ok: '<span class="badge ok">منتظم</span>',
  warning: '<span class="badge warn">تجاوز حد الإنذار</span>',
  blocked: '<span class="badge bad">تجاوز حد الحرمان</span>',
  no_sessions: '<span class="badge muted">لا محاضرات بعد</span>'
};

function pct(n) {
  const num = new Intl.NumberFormat('ar-EG-u-nu-latn', { maximumFractionDigits: 1 }).format(Number(n || 0));
  return `<span dir="ltr" style="unicode-bidi:isolate">${num}%</span>`;
}

async function renderRecord() {
  app.innerHTML = '<div class="empty">جارٍ التحميل…</div>';
  try {
    const rec = await rpc('student_record', { p_token: stateToken() });
    draw(rec);
  } catch (e) {
    if (/28000|انتهت الجلسة|سجّل الدخول/.test(e.message + ' ' + (e.code || ''))) {
      localStorage.removeItem(SKEY);
      renderLogin();
      toast(e.message, 'err');
    } else {
      app.innerHTML = `<div class="form-error">${escapeHtml(e.message)}</div>`;
    }
  }
}

function draw(rec) {
  $('#logoutBtn').classList.remove('hidden');
  const s = rec.student || {};
  const courses = rec.courses || [];
  const nx = rec.next_session;

  const cards = courses.length ? courses.map((c) => {
    const p = Number(c.percent || 0);
    // اللون يتبع حدود الغياب: حرمان، إنذار، طبيعي
    const color = p >= Number(c.block || 25) ? '#dc2626' : p >= Number(c.warning || 10) ? '#c2760a' : '#0f9488';
    return `
      <div class="course-card">
        <div class="cc-top">
          <div>
            <div class="cc-code">${escapeHtml(c.course_code)} — شعبة ${c.section_no}</div>
            <div class="cc-name">${escapeHtml(c.course_name)}</div>
            <div class="cc-meta">${c.room ? escapeHtml(c.room) : ''}${c.teacher ? ' · ' + escapeHtml(c.teacher) : ''}</div>
          </div>
          <div>${BADGE[c.state] || ''}</div>
        </div>
        <div class="cc-stats">
          <div class="stat"><b>${fmtInt(c.sessions)}</b><span>المحاضرات</span></div>
          <div class="stat"><b>${fmtInt(c.attended)}</b><span>الحضور</span></div>
          <div class="stat"><b>${fmtInt(c.absent)}</b><span>الغياب</span></div>
          <div class="stat"><b style="color:${color}">${pct(p)}</b><span>النسبة</span></div>
        </div>
        <div class="bar"><i style="width:${Math.min(100, p)}%;background:${color}"></i></div>
        <div class="muted" style="font-size:11.5px;margin-top:6px">
          حد الإنذار ${pct(c.warning)} · حد الحرمان ${pct(c.block)}
        </div>
      </div>`;
  }).join('') : '<div class="empty">لا توجد مقررات مسجّلة</div>';

  const nextHtml = nx ? `
    <div class="card card-pad" style="margin-bottom:16px;border-right:4px solid #14b8a6">
      <div class="muted" style="font-size:12px">المحاضرة القادمة</div>
      <div style="font-weight:800;margin-top:2px">${escapeHtml(nx.course_code)} — ${escapeHtml(nx.course_name)}</div>
      <div class="muted" style="font-size:13px;margin-top:2px">
        ${dayName(nx.day_of_week)} · ${fmtDateShort(nx.date)}${nx.starts_at ? ' · ' + hhmm(nx.starts_at) : ''}${nx.room ? ' · ' + escapeHtml(nx.room) : ''}
      </div>
    </div>` : '';

  app.innerHTML = `
    <div class="card card-pad" style="margin-bottom:16px">
      <div style="display:flex;justify-content:space-between;gap:10px;flex-wrap:wrap">
        <div>
          <div style="font-weight:800;font-size:16px">${escapeHtml(s.name || '')}</div>
          <div class="muted" style="font-size:13px">الرقم الجامعي: ${s.id}</div>
        </div>
        <div class="muted" style="font-size:12.5px;text-align:left">
          ${s.governorate ? escapeHtml(s.governorate) + ' · ' : ''}${s.phone ? escapeHtml(s.phone) : ''}
        </div>
      </div>
    </div>
    ${nextHtml}
    ${cards}
    <div class="card card-pad" style="margin-top:16px">
      <div style="font-weight:700;font-size:13.5px;margin-bottom:8px">تغيير الرقم السري</div>
      <form id="pinForm" style="display:flex;gap:8px;flex-wrap:wrap;align-items:flex-end">
        <div class="field" style="flex:1;min-width:140px"><label>الرقم الحالي</label>
          <input id="curPin" type="password" inputmode="numeric" maxlength="6" data-no-i18n></div>
        <div class="field" style="flex:1;min-width:140px"><label>الرقم الجديد</label>
          <input id="newPin" type="password" inputmode="numeric" maxlength="6" data-no-i18n></div>
        <button class="btn sm" type="submit">تغيير</button>
      </form>
      <div id="pinMsg" class="muted" style="font-size:12.5px;margin-top:6px"></div>
    </div>`;
  I18N.apply();
  const pf = $('#pinForm');
  if (pf) pf.addEventListener('submit', async (ev) => {
    ev.preventDefault();
    const msg = $('#pinMsg');
    msg.className = 'muted'; msg.textContent = '';
    try {
      const r = await rpc('student_change_pin', { p_token: stateToken(), p_current: $('#curPin').value.trim(), p_new: $('#newPin').value.trim() });
      msg.textContent = r || 'تم تغيير الرقم السري';
      msg.style.color = '#0f766e';
      $('#curPin').value = ''; $('#newPin').value = '';
    } catch (e) {
      msg.textContent = e.message; msg.style.color = '#b91c1c';
    }
  });
}

$('#logoutBtn').addEventListener('click', logout);
if (stateToken()) renderRecord(); else renderLogin();
