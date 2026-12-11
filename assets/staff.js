/* ============================================================
   بوابة هيئة التدريس — التوجيه والعروض
   ============================================================ */
const state = { qrTimer: null, token: '', staff: null, sections: [], view: 'dashboard', sectionId: null, sessionId: null, timer: null };
const content = $('#content');
const modalRoot = $('#modalRoot');

const META = {
  dashboard: { title: 'لوحة التحكم', sub: 'نظرة سريعة على مقرراتك وحضور طلابك' },
  sections: { title: 'مقرراتي', sub: 'الشعب المسندة إليك هذا الفصل' },
  sessions: { title: 'المحاضرات', sub: 'كل محاضراتك وجلسات الحضور' },
  section: { title: 'تفاصيل الشعبة', sub: 'كشف الطلاب والمحاضرات' },
  session: { title: 'جلسة الحضور', sub: 'تسجيل الحضور المباشر' },
  reports: { title: 'التقارير', sub: 'ملخص الغياب لكل شعبة وتصدير CSV' },
  settings: { title: 'الإعدادات', sub: 'بيانات حسابك وكلمة المرور' }
};

const STATE_BADGE = {
  ok: '<span class="badge ok">منتظم</span>',
  warning: '<span class="badge warn">تجاوز حد الإنذار</span>',
  blocked: '<span class="badge bad">تجاوز حد الحرمان</span>',
  no_sessions: '<span class="badge muted">لا محاضرات بعد</span>'
};

const SESSION_BADGE = {
  open: '<span class="badge teal">مفتوحة الآن</span>',
  closed: '<span class="badge muted">مغلقة</span>',
  scheduled: '<span class="badge blue">لم تبدأ</span>',
  cancelled: '<span class="badge bad">ملغاة</span>'
};

/* ---------------- التهيئة ---------------- */
(function init() {
  state.token = getToken();
  state.staff = getStaff();
  if (!state.token || !state.staff) { location.replace('./index.html'); return; }

  $('#userName').textContent = state.staff.full_name || 'عضو هيئة التدريس';
  $('#userRole').textContent = [state.staff.academic_title, state.staff.department_ar].filter(Boolean).join(' · ') || 'هيئة التدريس';
  $('#userInitials').textContent = initials(state.staff.full_name) || '—';
  $('#todayPill').textContent = fmtDate(new Date());

  $('#refreshBtn').addEventListener('click', () => show(state.view, true));
  $('#logoutBtn').addEventListener('click', logout);
  $('#menuBtn').addEventListener('click', openSidebar);

  // القائمة تُبنى من الجلسة لا من الصفحة
  rpc('staff_me', { p_token: state.token }).then((rows) => {
    state.me = rows && rows[0];
    renderNav();
    show('dashboard');
    if (state.me && state.me.must_change_password) {
      toast('كلمة المرور الحالية مؤقتة. غيّرها من الإعدادات.', 'err');
    }
  }).catch((err) => {
    if (authFail(err)) return;
    toast(err.message, 'err');
  });
})();

function renderNav() {
  const root = $('#navRoot');
  if (!root) return;
  root.innerHTML = NAV.render(state.me, state.view, { staffViews: true });
  $$('.nav-item[data-view]', root).forEach((btn) => btn.addEventListener('click', () => {
    closeSidebar();
    show(btn.dataset.view);
  }));
}

function openSidebar() {
  $('#sidebar').classList.add('open');
  const scrim = document.createElement('div');
  scrim.className = 'scrim';
  scrim.id = 'scrim';
  scrim.addEventListener('click', closeSidebar);
  document.body.appendChild(scrim);
}
function closeSidebar() {
  $('#sidebar').classList.remove('open');
  const s = $('#scrim'); if (s) s.remove();
}

function authFail(err) {
  if (err.code === '28000' || /الجلسة|انتهت الجلسة/.test(err.message)) {
    clearSession();
    location.replace('./index.html');
    return true;
  }
  return false;
}

async function logout() {
  try { await rpc('staff_logout', { p_token: state.token }); } catch (e) { /* ignore */ }
  clearSession();
  location.replace('./index.html');
}

/* ---------------- التوجيه ---------------- */
async function show(view, keepScroll) {
  if (state.timer) { clearInterval(state.timer); state.timer = null; }
  state.view = view;
  const meta = META[view] || META.dashboard;
  $('#pageTitle').textContent = meta.title;
  $('#pageSub').textContent = meta.sub;
  const navRoot = $('#navRoot');
  if (navRoot) {
    const activeView = view === 'section' ? 'sections' : view === 'session' ? 'sessions' : view;
    navRoot.innerHTML = NAV.render(state.me, activeView, { staffViews: true });
    $$('.nav-item[data-view]', navRoot).forEach((btn) => btn.addEventListener('click', () => {
      closeSidebar();
      show(btn.dataset.view);
    }));
  }

  content.innerHTML = loadingBlock();
  try {
    if (view === 'dashboard') await renderDashboard();
    else if (view === 'sections') await renderSections();
    else if (view === 'section') await renderSection(state.sectionId);
    else if (view === 'session') await renderSession(state.sessionId);
    else if (view === 'sessions') await renderAllSessions();
    else if (view === 'reports') await renderReports();
    else if (view === 'settings') renderSettings();
  } catch (err) {
    if (authFail(err)) return;
    content.innerHTML = errorBlock(err.message);
  }
  if (!keepScroll) window.scrollTo({ top: 0, behavior: 'smooth' });
}

function loadingBlock() {
  return `<div class="card card-pad" style="display:flex;align-items:center;gap:12px;color:var(--muted)">
    <div class="bar" style="width:120px"><i style="width:40%"></i></div> جاري التحميل…</div>`;
}
function errorBlock(msg) {
  return `<div class="card card-pad">
    <div class="form-error" style="margin-bottom:14px">${escapeHtml(msg)}</div>
    <button class="btn ghost" onclick="show(state.view)">إعادة المحاولة</button></div>`;
}
function emptyBlock(title, sub, icon = '📋') {
  return `<div class="empty"><div class="empty-ico" style="font-size:22px">${icon}</div>
    <div style="font-weight:700;color:var(--ink);margin-bottom:4px">${escapeHtml(title)}</div>
    <div class="small">${escapeHtml(sub || '')}</div></div>`;
}

/* ---------------- لوحة التحكم ---------------- */
async function renderDashboard() {
  const [ov, sections] = await Promise.all([
    rpc('staff_overview', { p_token: state.token }),
    rpc('staff_sections', { p_token: state.token })
  ]);
  state.sections = sections || [];
  const o = (ov && ov[0]) || {};

  const rosters = await Promise.all(state.sections.slice(0, 8).map((s) =>
    rpc('staff_roster', { p_token: state.token, p_section_id: s.section_id })
      .then((rows) => ({ section: s, rows }))
      .catch(() => ({ section: s, rows: [] }))
  ));

  const atRisk = [];
  rosters.forEach(({ section, rows }) => rows.forEach((r) => {
    if (r.state === 'warning' || r.state === 'blocked') atRisk.push({ ...r, section });
  }));
  atRisk.sort((a, b) => Number(b.absence_percent) - Number(a.absence_percent));

  const openNow = state.sections.filter((s) => s.open_session_id);
  const todaySessions = openNow.length ? openNow : state.sections.filter((s) => Number(s.day_of_week) === new Date().getDay());

  content.innerHTML = `
    <div class="grid kpis" style="margin-bottom:18px">
      ${kpi('teal', 'الشعب التي أدرّسها', fmtInt(o.sections), `${fmtInt(o.students)} طالباً مسجّلاً`, 'book')}
      ${kpi('blue', 'محاضرات اليوم', fmtInt(o.today_sessions), openNow.length ? `${fmtInt(openNow.length)} جلسة مفتوحة الآن` : 'لا جلسات مفتوحة', 'cal')}
      ${kpi('warn', 'طلاب تجاوزوا حد الإنذار', fmtInt(o.warnings), 'الحد الافتراضي 10٪ من المحاضرات', 'alert')}
      ${kpi('ok', 'متوسط نسبة الغياب', fmtPct(o.avg_absence), 'لكل طلابك هذا الفصل', 'chart')}
    </div>

    <div class="grid cols-2" style="margin-bottom:18px">
      <section class="card">
        <div class="card-head"><h2>محاضرات اليوم</h2>
          <span class="spacer"></span>
          <button class="btn ghost sm" data-goto="sections">كل المقررات</button></div>
        ${todaySessions.length ? `<div class="list">${todaySessions.map((s) => `
          <div class="list-row">
            <div class="list-main">
              <div class="t-name">${escapeHtml(s.course_name)}</div>
              <div class="t-sub">${escapeHtml(s.course_code)} · شعبة ${fmtInt(s.section_no)} · ${escapeHtml(s.room || 'بدون قاعة')}</div>
            </div>
            ${s.open_session_id ? SESSION_BADGE.open : `<span class="badge blue">${dayName(s.day_of_week)} ${hhmm(s.starts_at)}</span>`}
            <button class="btn sm" data-open-section="${s.section_id}">${s.open_session_id ? 'متابعة الحضور' : 'فتح الشعبة'}</button>
          </div>`).join('')}</div>`
        : emptyBlock('لا محاضرات مجدولة اليوم', 'ستظهر هنا المحاضرات المفتوحة أو المجدولة في يومك.', '🗓️')}
      </section>

      <section class="card">
        <div class="card-head"><h2>أعلى نسب غياب</h2></div>
        ${atRisk.length ? `<div class="table-wrap"><table>
          <thead><tr><th>الطالب</th><th>الغياب</th><th>النسبة</th></tr></thead>
          <tbody>${atRisk.slice(0, 6).map((r) => `<tr>
            <td><div class="t-name">${escapeHtml(r.full_name)}</div><div class="t-sub">${escapeHtml(r.section.course_code)} · شعبة ${fmtInt(r.section.section_no)}</div></td>
            <td class="num">${fmtInt(r.absences)}/${fmtInt(r.sessions_held)}</td>
            <td>${percentCell(r)}</td>
          </tr>`).join('')}</tbody></table></div>`
        : emptyBlock('لا إنذارات حالياً', 'لم يتجاوز أي طالب حد الغياب المقرر.', '✅')}
      </section>
    </div>

    <section class="card" style="margin-bottom:18px">
      <div class="card-head"><h2>مقرراتي</h2><span class="spacer"></span>
        <button class="btn ghost sm" data-goto="sections">عرض الكل</button></div>
      <div class="card-pad"><div class="grid" style="grid-template-columns:repeat(auto-fill,minmax(280px,1fr))">
        ${state.sections.slice(0, 3).map(sectionCard).join('') || emptyBlock('لا شعب مسندة إليك', 'راجع شؤون أعضاء هيئة التدريس.', '📚')}
      </div></div>
    </section>
  `;

  bindCommon();
}

function kpi(tone, label, value, foot, icon) {
  return `<div class="card kpi">
    <div class="kpi-top"><div class="kpi-ico ${tone}">${iconSvg(icon)}</div><div class="kpi-label">${escapeHtml(label)}</div></div>
    <div class="kpi-value">${value}</div>
    <div class="kpi-foot">${escapeHtml(foot)}</div>
  </div>`;
}

function iconSvg(name) {
  const paths = {
    book: '<path d="M4 5.5A2.5 2.5 0 0 1 6.5 3H19a1 1 0 0 1 1 1v16a1 1 0 0 1-1 1H6.5A2.5 2.5 0 0 1 4 18.5Z"/><path d="M8 3v18"/>',
    cal: '<rect x="3" y="5" width="18" height="16" rx="2"/><path d="M8 3v4M16 3v4M3 10h18"/>',
    alert: '<path d="M10.3 3.9 1.8 18a2 2 0 0 0 1.7 3h17a2 2 0 0 0 1.7-3L13.7 3.9a2 2 0 0 0-3.4 0Z"/><path d="M12 9v4M12 17h.01"/>',
    chart: '<path d="M4 20V9M10 20V4M16 20v-7M22 20H2"/>'
  };
  return `<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">${paths[name] || ''}</svg>`;
}

function percentCell(r) {
  const pct = Number(r.absence_percent || 0);
  const tone = r.state === 'blocked' ? 'bad' : r.state === 'warning' ? 'warn' : '';
  return `<div style="display:flex;align-items:center;gap:9px">
    <div class="bar ${tone}"><i style="width:${Math.min(100, pct)}%"></i></div>
    <span class="num small" style="min-width:44px">${fmtPct(pct)}</span></div>`;
}

function sectionCard(s) {
  return `<article class="section-card" data-open-section="${s.section_id}">
    <div style="display:flex;align-items:center;gap:10px">
      <span class="course-code">${escapeHtml(s.course_code)}</span>
      ${s.open_session_id ? SESSION_BADGE.open : ''}
    </div>
    <div>
      <div style="font-weight:800;font-size:16px">${escapeHtml(s.course_name)}</div>
      <div class="small muted">شعبة ${fmtInt(s.section_no)} · ${escapeHtml(s.term_name || '')}</div>
    </div>
    <div class="section-meta">
      <span>👥 ${fmtInt(s.students_count)} طالباً</span>
      <span>🗓️ ${dayName(s.day_of_week)} ${hhmm(s.starts_at)}–${hhmm(s.ends_at)}</span>
      <span>📍 ${escapeHtml(s.room || '—')}</span>
      <span>📊 ${fmtInt(s.sessions_held)} محاضرة</span>
    </div>
  </article>`;
}

function bindCommon() {
  $$('[data-goto]').forEach((el) => el.addEventListener('click', (e) => { e.stopPropagation(); show(el.dataset.goto); }));
  $$('[data-open-section]').forEach((el) => el.addEventListener('click', () => openSection(el.dataset.openSection)));
}

/* ---------------- المقررات ---------------- */
async function renderSections() {
  state.sections = await rpc('staff_sections', { p_token: state.token });
  content.innerHTML = `<div class="grid" style="grid-template-columns:repeat(auto-fill,minmax(300px,1fr))">
    ${state.sections.map(sectionCard).join('') || emptyBlock('لا شعب مسندة إليك هذا الفصل', 'راجع شؤون أعضاء هيئة التدريس.', '📚')}
  </div>`;
  bindCommon();
}

function openSection(sectionId) {
  state.sectionId = sectionId;
  show('section');
}

async function renderSection(sectionId) {
  if (!sectionId) return show('sections');
  const [sections, sessions, roster, news] = await Promise.all([
    rpc('staff_sections', { p_token: state.token }),
    rpc('staff_sessions', { p_token: state.token, p_section_id: sectionId }),
    rpc('staff_roster', { p_token: state.token, p_section_id: sectionId }),
    rpc('staff_new_students', { p_token: state.token, p_section_id: sectionId }).catch(() => [])
  ]);
  state.sections = sections;
  const s = sections.find((x) => String(x.section_id) === String(sectionId));
  if (!s) throw new Error('هذه الشعبة غير متاحة لك.');

  const limit = roster.length ? Number(roster[0].warning_percent) : 10;
  const max = roster.length ? Number(roster[0].max_percent) : 25;
  const warned = roster.filter((r) => r.state === 'warning').length;
  const blocked = roster.filter((r) => r.state === 'blocked').length;
  const avg = roster.length ? roster.reduce((a, r) => a + Number(r.absence_percent || 0), 0) / roster.length : 0;

  content.innerHTML = `
    <div style="display:flex;align-items:center;gap:10px;margin-bottom:16px">
      <button class="btn ghost sm" data-goto="sections">→ مقرراتي</button>
    </div>

    ${(news || []).length ? `
    <section class="card card-pad" style="margin-bottom:16px;border-right:4px solid #f59e0b">
      <div style="display:flex;justify-content:space-between;align-items:center;gap:8px;margin-bottom:8px">
        <div style="font-weight:800;font-size:14px">تسجيلات جديدة (${fmtInt(news.length)})</div>
        <div class="muted" style="font-size:12px">راجعها، وأزل أي تسجيل خاطئ — سجل الحضور يبقى محفوظاً</div>
      </div>
      ${news.map((n) => `
        <div class="list-row" style="display:flex;justify-content:space-between;align-items:center;gap:8px;padding:8px 0;border-top:1px dashed #eef2f5">
          <div class="list-main">
            <div class="t-name">${escapeHtml(n.full_name)} <span class="badge warn">جديد</span></div>
            <div class="t-sub">${escapeHtml(n.phone || '—')}${n.governorate ? ' · ' + escapeHtml(n.governorate) : ''}${n.age ? ' · ' + fmtInt(n.age) + ' سنة' : ''} · غياب ${fmtInt(n.absences)}/${fmtInt(n.sessions_held)}</div>
          </div>
          <div style="display:flex;gap:6px">
            <button class="btn ghost sm" data-newact="ack" data-sid="${n.student_id}">تم الاطلاع</button>
            <button class="btn ghost sm" data-newact="remove" data-sid="${n.student_id}">إزالة</button>
          </div>
        </div>`).join('')}
    </section>` : ''}

    <section class="card" style="margin-bottom:18px">
      <div class="card-pad" style="display:flex;flex-wrap:wrap;gap:18px;align-items:flex-start">
        <div style="flex:1;min-width:240px">
          <div style="display:flex;align-items:center;gap:10px;margin-bottom:6px">
            <span class="course-code">${escapeHtml(s.course_code)}</span>
            <span class="badge muted">شعبة ${fmtInt(s.section_no)}</span>
            ${s.open_session_id ? SESSION_BADGE.open : ''}
          </div>
          <h1 style="font-size:23px;margin-bottom:8px">${escapeHtml(s.course_name)}</h1>
          <div class="section-meta">
            <span>🗓️ ${dayName(s.day_of_week)} · ${hhmm(s.starts_at)}–${hhmm(s.ends_at)}</span>
            <span>📍 ${escapeHtml(s.room || 'بدون قاعة')}</span>
            <span>👥 ${fmtInt(s.students_count)} طالباً</span>
            <span>📊 ${fmtInt(s.sessions_held)} محاضرة مسجّلة</span>
          </div>
        </div>
        <div style="display:flex;flex-direction:column;gap:9px;min-width:200px">
          <button class="btn" id="openTodayBtn">${s.open_session_id ? 'متابعة جلسة اليوم' : 'فتح محاضرة اليوم'}</button>
          <button class="btn ghost" id="exportSectionBtn">تصدير كشف الشعبة CSV</button>
        </div>
      </div>
      <div class="card-pad" style="border-top:1px solid var(--line-2);display:grid;grid-template-columns:repeat(auto-fit,minmax(140px,1fr));gap:14px;padding-top:16px">
        ${miniStat('متوسط الغياب', fmtPct(avg), '')}
        ${miniStat('فوق حد الإنذار (' + fmtPct(limit) + ')', fmtInt(warned), 'warn')}
        ${miniStat('فوق حد الحرمان (' + fmtPct(max) + ')', fmtInt(blocked), 'bad')}
        ${miniStat('داخل الحد', fmtInt(roster.length - warned - blocked), 'ok')}
      </div>
    </section>

    <section class="card" style="margin-bottom:18px">
      <div class="card-head"><h2>المحاضرات</h2><span class="spacer"></span>
        <span class="small muted">تُسجَّل الغيابات تلقائياً عند إغلاق المحاضرة</span></div>
      ${sessions.length ? `<div class="table-wrap"><table>
        <thead><tr><th>التاريخ</th><th>الموضوع</th><th>الحاضرون</th><th>الغائبون</th><th>الحالة</th><th></th></tr></thead>
        <tbody>${sessions.map((x) => `<tr>
          <td class="num">${fmtDateShort(x.session_date)}</td>
          <td>${escapeHtml(x.topic || 'محاضرة')}</td>
          <td class="num">${fmtInt(x.present_count)}</td>
          <td class="num">${fmtInt(x.absent_count)}</td>
          <td>${SESSION_BADGE[x.status] || ''}</td>
          <td><button class="btn ghost sm" data-open-session="${x.session_id}">${x.status === 'open' ? 'متابعة' : 'عرض'}</button></td>
        </tr>`).join('')}</tbody></table></div>`
      : emptyBlock('لا محاضرات بعد', 'افتح محاضرة اليوم ليظهر رمز QR للحضور.', '🗓️')}
    </section>

    <section class="card">
      <div class="card-head"><h2>كشف الطلاب</h2><span class="spacer"></span>
        <span class="small muted">الغياب محسوب على المحاضرات المسجّلة (${fmtInt(s.sessions_held)})</span></div>
      <div class="table-wrap"><table>
        <thead><tr><th>الطالب</th><th>الغياب</th><th>الحالة</th><th class="hide-sm">آخر حضور</th></tr></thead>
        <tbody>${roster.map((r) => `<tr>
          <td><div class="t-name">${escapeHtml(r.full_name)}</div><div class="t-sub num">${fmtId(r.student_id)} · ${escapeHtml(r.phone || '')}</div></td>
          <td><div class="num small" style="margin-bottom:5px">${fmtInt(r.absences)} من ${fmtInt(r.sessions_held)}</div>${percentCell(r)}</td>
          <td>${STATE_BADGE[r.state] || ''}</td>
          <td class="num small hide-sm">${r.last_seen ? fmtDateShort(r.last_seen) : '—'}</td>
        </tr>`).join('') || `<tr><td colspan="4">${emptyBlock('لا طلاب مسجّلين', 'لم يُسجَّل أحد في هذه الشعبة بعد.', '👥')}</td></tr>`}</tbody>
      </table></div>
    </section>
  `;

  bindCommon();
  $('#openTodayBtn').addEventListener('click', () => openToday(s));
  $('#exportSectionBtn').addEventListener('click', () => exportSectionCsv(s, roster, sessions));
  $$('[data-open-session]').forEach((el) => el.addEventListener('click', () => {
    state.sessionId = el.dataset.openSession;
    show('session');
  }));
}

function miniStat(label, value, tone) {
  return `<div><div class="small muted">${escapeHtml(label)}</div>
    <div style="font-size:22px;font-weight:800" class="${tone ? 'badge-' + tone : ''}">${value}</div></div>`;
}

async function openToday(s) {
  const btn = $('#openTodayBtn');
  btn.disabled = true; btn.textContent = 'جاري الفتح...';
  try {
    const rows = await rpc('staff_open_session', {
      p_token: state.token, p_section_id: Number(s.section_id), p_topic: null, p_date: null
    });
    const row = rows && rows[0];
    if (!row) throw new Error('تعذّر فتح المحاضرة.');
    state.sessionId = row.session_id;
    toast('تم فتح جلسة الحضور. اعرض رمز QR على الطلاب.', 'ok');
    show('session');
  } catch (err) {
    if (authFail(err)) return;
    toast(err.message, 'err');
    btn.disabled = false; btn.textContent = 'فتح محاضرة اليوم';
  }
}

/* ---------------- جلسة الحضور ---------------- */
async function renderSession(sessionId) {
  if (!sessionId) return show('sessions');
  const info = await rpc('staff_session', { p_token: state.token, p_session_id: Number(sessionId) });
  if (!info || !info.length) throw new Error('المحاضرة غير موجودة أو ليست من مقرراتك.');
  const s = info[0];
  const roster = await rpc('staff_session_roster', { p_token: state.token, p_session_id: Number(sessionId) });

  const qr = await liveQr(s.session_id);

  content.innerHTML = `
    <div style="display:flex;align-items:center;gap:10px;margin-bottom:16px">
      <button class="btn ghost sm" id="backSection">→ ${escapeHtml(s.course_name)}</button>
      ${s.status === 'open' ? '<span class="badge teal">جلسة مفتوحة — الحضور يُسجَّل الآن</span>' : '<span class="badge muted">جلسة مغلقة</span>'}
    </div>

    <div class="session-layout">
      <section class="card">
        <div class="card-head"><h2>رمز الحضور الثابت</h2></div>
        <div class="qr-card">
          <div class="qr-box" id="qrBox">${qr.img ? `<img src="${qr.img}" alt="QR">` : '<div class="small muted" style="width:190px;text-align:center">تعذّر توليد الرمز</div>'}</div>
          <div style="text-align:center;width:100%">
            <div class="small muted" id="qrHint">${qr.hint}</div>
            <div class="qr-token" id="qrUrl">${escapeHtml(qr.url)}</div>
          </div>
          <div style="width:100%;height:6px;background:var(--line-2);border-radius:99px;overflow:hidden">
            <div id="qrBar" style="height:100%;width:100%;background:var(--teal);transition:width .9s linear"></div>
          </div>
          <div style="display:grid;grid-template-columns:1fr 1fr;gap:10px;width:100%;margin-top:4px">
            <div style="text-align:center;background:var(--ok-soft);border-radius:12px;padding:10px">
              <div style="font-size:22px;font-weight:800;color:#158a58">${fmtInt(s.present_count)}</div>
              <div class="tiny muted">حاضر</div>
            </div>
            <div style="text-align:center;background:var(--bad-soft);border-radius:12px;padding:10px">
              <div style="font-size:22px;font-weight:800;color:#b93a3a">${fmtInt(s.absent_count)}</div>
              <div class="tiny muted">غائب</div>
            </div>
          </div>
          ${s.status === 'open'
            ? `<button class="btn dark block" id="closeBtn" style="margin-top:4px">إغلاق المحاضرة وتسجيل الغياب</button>`
            : `<div class="small muted" style="text-align:center">أُغلقت ${s.closed_at ? fmtDateShort(s.closed_at) + ' ' + fmtTime(s.closed_at) : ''}</div>`}
        </div>
      </section>

      <section class="card">
        <div class="card-head">
          <div>
            <h2>${escapeHtml(s.course_name)} — شعبة ${fmtInt(s.section_no)}</h2>
            <div class="small muted">${fmtDate(s.session_date)} · ${escapeHtml(s.room || '')} · ${fmtInt(s.total_count)} طالباً</div>
          </div>
          <span class="spacer"></span>
          ${s.status === 'open' ? `<button class="btn ghost sm" id="markAllBtn">تسجيل الجميع حاضرين</button>` : ''}
        </div>
        <div class="table-wrap"><table>
          <thead><tr><th>الطالب</th><th class="hide-sm">الغياب</th><th>الحالة</th><th class="hide-sm">التوقيت</th><th>تسجيل</th></tr></thead>
          <tbody id="sessionRows">${roster.map(sessionRow).join('')}</tbody>
        </table></div>
      </section>
    </div>
  `;

  $('#backSection').addEventListener('click', () => { stopQrLoop(); state.sectionId = s.section_id; show('section'); });
  bindMarkButtons(roster, Number(sessionId));
  if (s.status === 'open') {
    startQrLoop(Number(sessionId));
    $('#closeBtn').addEventListener('click', () => { stopQrLoop(); closeSession(Number(sessionId)); });
    $('#markAllBtn').addEventListener('click', () => markStudents(roster.filter((r) => r.status !== 'present').map((r) => r.student_id), 'present', Number(sessionId)));
    state.timer = setInterval(() => refreshSessionRows(Number(sessionId)), 12000);
  }
}

function sessionRow(r) {
  const badge = r.status === 'present' ? '<span class="badge ok">حاضر</span>'
    : r.status === 'late' ? '<span class="badge warn">متأخر</span>'
    : r.status === 'absent' ? '<span class="badge bad">غائب</span>'
    : r.status === 'excused' ? '<span class="badge blue">بعذر</span>'
    : '<span class="badge muted">لم يسجّل</span>';
  return `<tr data-student="${r.student_id}">
    <td><div class="t-name">${escapeHtml(r.full_name)}</div><div class="t-sub">${fmtId(r.student_id)} · غياب ${fmtInt(r.absences)}/${fmtInt(r.sessions_held)} (${fmtPct(r.absence_percent)})</div></td>
    <td class="hide-sm">${percentCell({ absence_percent: r.absence_percent, state: Number(r.absence_percent) >= 25 ? 'blocked' : Number(r.absence_percent) >= 10 ? 'warning' : 'ok' })}</td>
    <td>${badge}</td>
    <td class="num small hide-sm">${r.checked_in_at ? fmtTime(r.checked_in_at) : '—'}</td>
    <td><div class="mark-btns">
      <button class="btn sm" data-mark="present" data-id="${r.student_id}">حاضر</button>
      <button class="btn ghost sm" data-mark="absent" data-id="${r.student_id}">غائب</button>
    </div></td>
  </tr>`;
}

function bindMarkButtons(roster, sessionId) {
  $$('[data-mark]').forEach((btn) => btn.addEventListener('click', () => {
    markStudents([Number(btn.dataset.id)], btn.dataset.mark, sessionId);
  }));
}

async function markStudents(ids, status, sessionId) {
  if (!ids.length) return;
  try {
    await rpc('staff_mark', { p_token: state.token, p_session_id: sessionId, p_student_ids: ids, p_status: status });
    toast(status === 'present' ? 'تم تسجيل الحضور' : 'تم تسجيل الغياب', 'ok');
    await refreshSessionRows(sessionId);
  } catch (err) {
    if (authFail(err)) return;
    toast(err.message, 'err');
  }
}

async function refreshSessionRows(sessionId) {
  if (state.view !== 'session') return;
  try {
    const roster = await rpc('staff_session_roster', { p_token: state.token, p_session_id: sessionId });
    const tbody = $('#sessionRows');
    if (tbody) { tbody.innerHTML = roster.map(sessionRow).join(''); bindMarkButtons(roster, sessionId); }
  } catch (e) { /* تجاهل */ }
}

async function closeSession(sessionId) {
  const btn = $('#closeBtn');
  btn.disabled = true; btn.textContent = 'جاري الإغلاق...';
  try {
    await rpc('staff_close_session', { p_token: state.token, p_session_id: sessionId });
    toast('أُغلقت المحاضرة وسُجّل الغائبون.', 'ok');
    if (state.timer) clearInterval(state.timer);
    await renderSession(sessionId);
  } catch (err) {
    if (authFail(err)) return;
    toast(err.message, 'err');
    btn.disabled = false; btn.textContent = 'إغلاق المحاضرة وتسجيل الغياب';
  }
}

/* رابط الحضور ثابت: نفس الرمز يُطبع مرة واحدة ويُستخدم لكل المحاضرات */
function checkinUrl(token) {
  const base = (typeof PUBLIC_SITE_URL === 'string' && PUBLIC_SITE_URL) ? PUBLIC_SITE_URL : (location.origin + '/');
  return `${base.replace(/\/?$/, '/')}checkin.html?t=${encodeURIComponent(token || '')}`;
}

/* رمز الحضور الحيّ: يُصدر من قاعدة البيانات ويُحدَّث كل نصف دقيقة */
async function liveQr(sessionId) {
  try {
    const rows = await rpc('staff_session_token', { p_token: state.token, p_session_id: Number(sessionId) });
    const r = rows && rows[0];
    if (!r) return { img: '', hint: 'الرمز غير متاح', url: '' };
    const url = checkinUrl(r.token);
    return { img: qrDataUrl(url), url, hint: 'رمز حيّ — يتغيّر تلقائياً كل نصف دقيقة', seconds: Number(r.seconds_left) || 30 };
  } catch (e) {
    return { img: '', hint: e.message, url: '' };
  }
}

function startQrLoop(sessionId) {
  stopQrLoop();
  const tick = async () => {
    if (!document.getElementById('qrBox')) return stopQrLoop();
    const q = await liveQr(sessionId);
    const box = document.getElementById('qrBox');
    if (!box) return stopQrLoop();
    if (q.img) box.innerHTML = `<img src="${q.img}" alt="QR">`;
    const hint = document.getElementById('qrHint');
    const urlEl = document.getElementById('qrUrl');
    if (hint) hint.textContent = q.hint;
    if (urlEl && q.url) urlEl.textContent = q.url;
    const bar = document.getElementById('qrBar');
    if (bar && q.seconds) {
      bar.style.transition = 'none';
      bar.style.width = '100%';
      requestAnimationFrame(() => {
        bar.style.transition = `width ${Math.max(5, q.seconds)}s linear`;
        bar.style.width = '0%';
      });
    }
    state.qrTimer = setTimeout(tick, 3000);
  };
  tick();
}

function stopQrLoop() {
  if (state.qrTimer) { clearTimeout(state.qrTimer); state.qrTimer = null; }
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

/* ---------------- كل المحاضرات ---------------- */
async function renderAllSessions() {
  const sections = await rpc('staff_sections', { p_token: state.token });
  state.sections = sections;
  const lists = await Promise.all(sections.map((s) =>
    rpc('staff_sessions', { p_token: state.token, p_section_id: s.section_id })
      .then((rows) => ({ s, rows })).catch(() => ({ s, rows: [] }))
  ));
  const all = [];
  lists.forEach(({ s, rows }) => rows.forEach((r) => all.push({ ...r, section: s })));
  all.sort((a, b) => String(b.session_date).localeCompare(String(a.session_date)) || Number(b.session_id) - Number(a.session_id));

  content.innerHTML = `<section class="card">
    <div class="card-head"><h2>كل المحاضرات</h2><span class="spacer"></span>
      <span class="small muted">${fmtInt(all.length)} محاضرة</span></div>
    ${all.length ? `<div class="table-wrap"><table>
      <thead><tr><th>التاريخ</th><th>المقرر</th><th>الموضوع</th><th>حاضر</th><th>غائب</th><th>الحالة</th><th></th></tr></thead>
      <tbody>${all.map((x) => `<tr>
        <td class="num">${fmtDateShort(x.session_date)}</td>
        <td><div class="t-name">${escapeHtml(x.section.course_name)}</div><div class="t-sub">${escapeHtml(x.section.course_code)} · شعبة ${fmtInt(x.section.section_no)}</div></td>
        <td>${escapeHtml(x.topic || 'محاضرة')}</td>
        <td class="num">${fmtInt(x.present_count)}</td>
        <td class="num">${fmtInt(x.absent_count)}</td>
        <td>${SESSION_BADGE[x.status] || ''}</td>
        <td><button class="btn ghost sm" data-open-session="${x.session_id}">${x.status === 'open' ? 'متابعة' : 'عرض'}</button></td>
      </tr>`).join('')}</tbody></table></div>`
    : emptyBlock('لا محاضرات بعد', 'افتح محاضرة من صفحة الشعبة.', '🗓️')}
  </section>`;

  $$('[data-open-session]').forEach((el) => el.addEventListener('click', () => {
    state.sessionId = el.dataset.openSession; show('session');
  }));
}

/* ---------------- التقارير ---------------- */
async function renderReports() {
  const sections = await rpc('staff_sections', { p_token: state.token });
  state.sections = sections;
  const data = await Promise.all(sections.map((s) =>
    rpc('staff_roster', { p_token: state.token, p_section_id: s.section_id })
      .then((rows) => ({ s, rows })).catch(() => ({ s, rows: [] }))
  ));

  const rows = [];
  data.forEach(({ s, rows: rs }) => rs.forEach((r) => rows.push({ ...r, section: s })));

  content.innerHTML = `
    <section class="card" style="margin-bottom:18px">
      <div class="card-head"><h2>ملخص الغياب لكل شعبة</h2><span class="spacer"></span>
        <button class="btn ghost sm" id="exportAllBtn">تصدير كل الطلاب CSV</button></div>
      <div class="table-wrap"><table>
        <thead><tr><th>المقرر</th><th>الشعبة</th><th>الطلاب</th><th>المحاضرات</th><th>فوق الإنذار</th><th>فوق الحرمان</th><th>متوسط الغياب</th></tr></thead>
        <tbody>${data.map(({ s, rows: rs }) => {
          const w = rs.filter((r) => r.state === 'warning').length;
          const b = rs.filter((r) => r.state === 'blocked').length;
          const avg = rs.length ? rs.reduce((a, r) => a + Number(r.absence_percent || 0), 0) / rs.length : 0;
          return `<tr>
            <td><div class="t-name">${escapeHtml(s.course_name)}</div><div class="t-sub">${escapeHtml(s.course_code)}</div></td>
            <td>${fmtInt(s.section_no)}</td>
            <td class="num">${fmtInt(rs.length)}</td>
            <td class="num">${fmtInt(s.sessions_held)}</td>
            <td>${w ? `<span class="badge warn">${fmtInt(w)}</span>` : '<span class="muted">—</span>'}</td>
            <td>${b ? `<span class="badge bad">${fmtInt(b)}</span>` : '<span class="muted">—</span>'}</td>
            <td>${percentCell({ absence_percent: avg, state: avg >= 25 ? 'blocked' : avg >= 10 ? 'warning' : 'ok' })}</td>
          </tr>`;
        }).join('') || `<tr><td colspan="7">${emptyBlock('لا بيانات', 'لم تُسند إليك شعب بعد.', '📊')}</td></tr>`}</tbody>
      </table></div>
    </section>

    <section class="card">
      <div class="card-head"><h2>الطلاب فوق حد الإنذار</h2><span class="spacer"></span>
        <span class="small muted">${fmtInt(rows.filter((r) => r.state !== 'ok' && r.state !== 'no_sessions').length)} طالباً</span></div>
      <div class="table-wrap"><table>
        <thead><tr><th>الطالب</th><th>الرقم</th><th>المقرر</th><th>الغياب</th><th>النسبة</th><th>الحالة</th></tr></thead>
        <tbody>${rows.filter((r) => r.state === 'warning' || r.state === 'blocked')
          .sort((a, b) => Number(b.absence_percent) - Number(a.absence_percent))
          .map((r) => `<tr>
            <td class="t-name">${escapeHtml(r.full_name)}</td>
            <td class="num">${fmtId(r.student_id)}</td>
            <td><div class="t-sub">${escapeHtml(r.section.course_code)} · شعبة ${fmtInt(r.section.section_no)}</div></td>
            <td class="num">${fmtInt(r.absences)}/${fmtInt(r.sessions_held)}</td>
            <td>${percentCell(r)}</td>
            <td>${STATE_BADGE[r.state]}</td>
          </tr>`).join('') || `<tr><td colspan="6">${emptyBlock('لا أحد فوق الحد', 'كل طلابك داخل الحد المسموح.', '✅')}</td></tr>`}</tbody>
      </table></div>
    </section>
  `;

  $('#exportAllBtn').addEventListener('click', () => exportAllCsv(rows));
}

/* ---------------- الإعدادات ---------------- */
function renderSettings() {
  const s = state.staff || {};
  content.innerHTML = `
    <div class="settings-layout">
      <section class="card">
        <div class="card-head"><h2>بيانات الحساب</h2></div>
        <div class="card-pad" style="display:flex;flex-direction:column;gap:14px">
          <div style="display:flex;align-items:center;gap:14px">
            <div class="avatar" style="width:52px;height:52px;font-size:18px">${escapeHtml(initials(s.full_name))}</div>
            <div><div style="font-weight:800;font-size:17px">${escapeHtml(s.full_name || '')}</div>
              <div class="small muted">${escapeHtml([s.academic_title, s.department_ar].filter(Boolean).join(' · '))}</div></div>
          </div>
          <div class="section-meta" style="flex-direction:column;gap:8px">
            <span>الرقم الوظيفي: <b class="num">${escapeHtml(s.staff_code || '')}</b></span>
            <span>الصلاحية: عرض مقرراتك المسندة فقط، وتسجيل الحضور فيها</span>
          </div>
          <button class="btn ghost" id="logoutBtn2">تسجيل الخروج</button>
        </div>
      </section>

      <section class="card">
        <div class="card-head"><h2>تغيير كلمة المرور</h2></div>
        <form class="card-pad" id="pwForm" style="display:flex;flex-direction:column;gap:13px">
          <div class="field"><label for="curPw">كلمة المرور الحالية</label><input type="password" id="curPw" autocomplete="current-password" required></div>
          <div class="field"><label for="newPw">كلمة المرور الجديدة</label><input type="password" id="newPw" autocomplete="new-password" required>
            <span class="hint">6 أحرف على الأقل.</span></div>
          <div class="field"><label for="newPw2">تأكيد كلمة المرور</label><input type="password" id="newPw2" autocomplete="new-password" required></div>
          <div id="pwMsg" class="hidden"></div>
          <button class="btn" type="submit">حفظ كلمة المرور</button>
        </form>
      </section>
    </div>
  `;
  $('#logoutBtn2').addEventListener('click', logout);
  $('#pwForm').addEventListener('submit', async (e) => {
    e.preventDefault();
    const msg = $('#pwMsg');
    const cur = $('#curPw').value, nw = $('#newPw').value, nw2 = $('#newPw2').value;
    msg.className = 'hidden';
    if (nw.length < 6) { msg.className = 'form-error'; msg.textContent = 'كلمة المرور الجديدة قصيرة (6 أحرف على الأقل).'; return; }
    if (nw !== nw2) { msg.className = 'form-error'; msg.textContent = 'الكلمتان غير متطابقتين.'; return; }
    try {
      await rpc('staff_change_password', { p_token: state.token, p_current: cur, p_new: nw });
      msg.className = 'form-ok'; msg.textContent = 'تم تغيير كلمة المرور.';
      state.staff.must_change_password = false;
      localStorage.setItem(STAFF_KEY, JSON.stringify(state.staff));
      $('#pwForm').reset();
    } catch (err) {
      if (authFail(err)) return;
      msg.className = 'form-error'; msg.textContent = err.message;
    }
  });
}

/* ---------------- تصدير CSV ---------------- */
function csvCell(v) {
  const s = String(v ?? '');
  return /[",\n]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
}
function downloadCsv(filename, header, rows) {
  const csv = [header, ...rows].map((r) => r.map(csvCell).join(',')).join('\r\n');
  const blob = new Blob(['\ufeff' + csv], { type: 'text/csv;charset=utf-8;' });
  const a = document.createElement('a');
  a.href = URL.createObjectURL(blob);
  a.download = filename;
  document.body.appendChild(a); a.click();
  setTimeout(() => { URL.revokeObjectURL(a.href); a.remove(); }, 500);
  toast('تم تنزيل الملف', 'ok');
}
function exportSectionCsv(s, roster, sessions) {
  downloadCsv(`كشف-${s.course_code}-شعبة-${s.section_no}.csv`,
    ['الرقم الجامعي', 'اسم الطالب', 'الهاتف', 'عدد الغياب', 'عدد المحاضرات', 'نسبة الغياب %', 'الحالة', 'آخر حضور'],
    roster.map((r) => [r.student_id, r.full_name, r.phone || '', r.absences, r.sessions_held,
      Number(r.absence_percent).toFixed(1),
      r.state === 'blocked' ? 'تجاوز حد الحرمان' : r.state === 'warning' ? 'تجاوز حد الإنذار' : r.state === 'no_sessions' ? 'لا محاضرات' : 'منتظم',
      r.last_seen ? String(r.last_seen).slice(0, 10) : '']));
}
function exportAllCsv(rows) {
  downloadCsv('تقرير-الغياب-كل-الشعب.csv',
    ['الرقم الجامعي', 'اسم الطالب', 'المقرر', 'كود المقرر', 'الشعبة', 'عدد الغياب', 'عدد المحاضرات', 'نسبة الغياب %', 'الحالة'],
    rows.map((r) => [r.student_id, r.full_name, r.section.course_name, r.section.course_code, r.section.section_no,
      r.absences, r.sessions_held, Number(r.absence_percent).toFixed(1),
      r.state === 'blocked' ? 'تجاوز حد الحرمان' : r.state === 'warning' ? 'تجاوز حد الإنذار' : r.state === 'no_sessions' ? 'لا محاضرات' : 'منتظم']));
}


/* ---------- تسجيلات جديدة: تأكيد الاطلاع أو إزالة تسجيل ---------- */
document.addEventListener('click', async (ev) => {
  const btn = ev.target.closest('[data-newact]');
  if (!btn) return;
  const sid = Number(btn.dataset.sid);
  const action = btn.dataset.newact;
  if (action === 'remove' && !confirm('إزالة هذا التسجيل من الشعبة؟ لن يُحذف سجل حضوره.')) return;
  btn.disabled = true;
  try {
    const msg = await rpc('staff_new_action', { p_token: state.token, p_student_id: sid, p_action: action });
    toast(msg || 'تم');
    show('section', state.sectionId);
  } catch (e) {
    btn.disabled = false;
    toast(e.message, 'err');
  }
});
