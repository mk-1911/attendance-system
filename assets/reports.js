/* تقارير لكل فصل وكل شعبة: نسبة الحضور، غياب كل طالب، قوائم الإنذار والحرمان */
const app = $('#app');
let DATA = null, TERM = '', RPAGE = 1;

I18N.extend({
  'التقارير': 'Reports',
  'نسب الحضور والغياب لكل شعبة وكل طالب': 'Attendance and absence rates per section and per student',
  'نسبة الحضور': 'Attendance rate', 'متوسط الغياب': 'Average absence',
  'فوق حد الإنذار': 'Above warning limit', 'فوق حد الحرمان': 'Above block limit',
  'الشعب': 'Sections', 'الطلاب': 'Students', 'كل الفصول': 'All terms',
  'طلاب فوق حد الإنذار': 'Students above the warning limit',
  'طلاب فوق حد الحرمان': 'Students above the block limit',
  'لا توجد بيانات': 'No data', 'شعبة': 'Section', 'المقرر': 'Course', 'المحاضرات': 'Lectures',
  'الغياب': 'Absences', 'النسبة': 'Percent', 'الحالة': 'Status', 'الطالب': 'Student'
});

async function init() {
  if (!getToken()) { location.replace('./index.html'); return; }
  const meRows = await rpc('staff_me', { p_token: getToken() }).catch(() => null);
  const me = meRows && meRows[0];
  if (!me) { clearSession(); location.replace('./index.html'); return; }
  if (!NAV.canSee(me, 'reports')) { document.body.innerHTML = NAV.deniedHtml(me, 'reports'); return; }
  NAV.mountShell(me, 'reports');
  try {
    await fetchPage(1);
  } catch (e) {
    app.innerHTML = `<div class="form-error">${escapeHtml(e.message)}</div>`;
    if (e.code === '28000') { clearSession(); location.replace('./index.html'); }
    return;
  }
  const terms = DATA.terms || [];
  $('#term').innerHTML = '<option value="">كل الفصول</option>' + terms.map((t) => `<option value="${t.id}">${escapeHtml(t.name)}</option>`).join('');
  $('#term').value = TERM;
  $('#term').addEventListener('change', () => { TERM = $('#term').value; init(); });
  $('#csv').addEventListener('click', exportCsv);
  draw();
}

/* صفحة واحدة من الخادم: ٥٠ طالباً في الجدول، والعدّ الكلي وقوائم الإنذار
   والحرمان من نفس النداء، فالشاشة والتصدير يقولان الشيء نفسه. */
async function fetchPage(page) {
  RPAGE = Math.max(1, Number(page) || 1);
  const d = await rpc('staff_report', { p_token: getToken(), p_term_id: TERM ? Number(TERM) : null,
    p_limit: 50, p_offset: (RPAGE - 1) * 50 });
  DATA = d || {};
  DATA.students = DATA.students || [];
  DATA.students_total = Number(DATA.students_total || DATA.students.length);
  DATA.warnings = Number(DATA.warnings || 0);
  DATA.blocked = Number(DATA.blocked || 0);
  DATA.warn_list = DATA.warn_list || [];
  DATA.block_list = DATA.block_list || [];
  const pages = Math.max(1, Math.ceil(DATA.students_total / 50));
  if (!DATA.students.length && RPAGE > 1) return fetchPage(pages);
  draw();
}

function badge(state) {
  return { ok: '<span class="badge ok">منتظم</span>', warning: '<span class="badge warn">تجاوز حد الإنذار</span>',
    blocked: '<span class="badge bad">تجاوز حد الحرمان</span>', no_sessions: '<span class="badge muted">لا محاضرات بعد</span>' }[state] || '';
}

function rateOrDash(v, sessions) {
  // شعبة بلا محاضرات مغلقة: لا نسبة لها — شرطة بدل ٠٪
  if (Number(sessions) === 0) return '<span class="muted" title="لا محاضرات بعد">لا محاضرات بعد</span>';
  return fmtPct(v);
}

function draw() {
  const secs = DATA.sections || [];
  const studs = DATA.students || [];
  const RPS = 50;
  const total = Number(DATA.students_total || studs.length);
  const rpages = Math.max(1, Math.ceil(total / RPS));
  const rp = Math.min(Math.max(1, RPAGE), rpages);
  const pageRows = studs;
  const warnList = DATA.warn_list || [];
  const blockList = DATA.block_list || [];
  const totStudents = secs.reduce((a, s) => a + Number(s.students || 0), 0);
  const totSessions = secs.reduce((a, s) => a + Number(s.sessions || 0), 0);
  // المتوسط مرجّح بسعة كل شعبة (طلاب × محاضرات) حتى يطابق شاشة التحليلات
  const cap = secs.reduce((a, s) => a + Number(s.students || 0) * Number(s.sessions || 0), 0);
  const avgRate = cap ? secs.reduce((a, s) => a + Number(s.attendance_rate || 0) * Number(s.students || 0) * Number(s.sessions || 0), 0) / cap : 0;

  const ICO = {
    chart: '<path d="M4 20V9M10 20V4M16 20v-7M22 20H2"/>',
    users: '<path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M22 21v-2a4 4 0 0 0-3-3.87"/>',
    cal: '<rect x="3" y="4" width="18" height="18" rx="2"/><path d="M8 2v4M16 2v4M3 10h18"/>',
    check: '<path d="m20 6-11 11-5-5"/>',
    alert: '<path d="M10.3 3.9 1.8 18a2 2 0 0 0 1.7 3h17a2 2 0 0 0 1.7-3L13.7 3.9a2 2 0 0 0-3.4 0Z"/><path d="M12 9v4M12 17h.01"/>',
    ban: '<circle cx="12" cy="12" r="9"/><path d="m5.6 5.6 12.8 12.8"/>'
  };
  const kpiCard = (tone, label, value, icon) => `<div class="card kpi">
    <div class="kpi-top"><div class="kpi-label">${label}</div><div class="kpi-ico ${tone}"><svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">${ICO[icon]}</svg></div></div>
    <div class="kpi-value">${value}</div></div>`;

  app.innerHTML = `
    <div class="grid kpis k6">
      ${kpiCard('teal', 'الشعب', secs.length, 'chart')}
      ${kpiCard('blue', 'الطلاب', fmtInt(totStudents), 'users')}
      ${kpiCard('blue', 'المحاضرات', fmtInt(totSessions), 'cal')}
      ${kpiCard('ok', 'نسبة الحضور', fmtPct(avgRate), 'check')}
      ${kpiCard('warn', 'فوق حد الإنذار', fmtInt(DATA.warnings), 'alert')}
      ${kpiCard('warn', 'فوق حد الحرمان', fmtInt(DATA.blocked), 'ban')}
    </div>

    <div class="card table-wrap ube2540">
      <div class="card-head"><h3>الشعب</h3></div>
      ${secs.length ? `<table><thead><tr>
        <th>الشعبة</th><th>المقرر</th><th>الفصل</th><th>الطلاب</th><th>المحاضرات</th>
        <th>نسبة الحضور</th><th>متوسط الغياب</th><th>إنذار</th><th>حرمان</th></tr></thead><tbody>
        ${secs.map((s) => `<tr>
          <td><b>${escapeHtml(s.code)}</b></td><td>${escapeHtml(s.course_name)}</td>
          <td class="muted">${escapeHtml(s.term_name || '')}</td>
          <td>${s.students}</td><td>${s.sessions}</td>
          <td>${rateOrDash(s.attendance_rate, s.sessions)}</td><td>${rateOrDash(s.avg_absence, s.sessions)}</td>
          <td>${s.warnings}</td><td>${s.blocked}</td></tr>`).join('')}</tbody></table>`
        : '<div class="empty">لا توجد بيانات</div>'}
    </div>

    <div class="card table-wrap ube2540">
      <div class="card-head"><h3>غياب كل طالب</h3>
        <span class="small muted">${fmtInt(total)} صفاً · صفحة ${fmtInt(rp)} من ${fmtInt(rpages)} — التصدير يشمل الجميع</span></div>
      ${studs.length ? `<table><thead><tr>
        <th>الطالب</th><th>الرقم</th><th>الشعبة</th><th>المحاضرات</th><th>الغياب</th><th>النسبة</th><th>الحالة</th></tr></thead><tbody>
        ${pageRows.map((s) => `<tr>
          <td>${escapeHtml(s.name)}</td><td data-no-i18n>${s.student_id}</td>
          <td>${escapeHtml(s.section_code)}</td><td>${s.held}</td><td>${s.absent}</td>
          <td>${rateOrDash(s.percent, s.held)}</td><td>${badge(s.state)}</td></tr>`).join('')}</tbody></table>`
        : '<div class="empty">لا توجد بيانات</div>'}
    </div>

    ${rpages > 1 ? `<div class="card-pad ube2540 u6377d2" dir="ltr">
      <button class="btn ghost sm" id="repPrev" ${rp <= 1 ? 'disabled' : ''}>السابق</button>
      <span class="small muted">${fmtInt(rp)} / ${fmtInt(rpages)}</span>
      <button class="btn ghost sm" id="repNext" ${rp >= rpages ? 'disabled' : ''}>التالي</button>
    </div>` : ''}

    <div class="grid cols-2">
      <div class="card table-wrap">
        <div class="card-head"><h3>طلاب فوق حد الإنذار</h3> <span class="badge warn">${fmtInt(DATA.warnings)}</span></div>
        ${DATA.warnings > warnList.length ? `<div class="card-pad small muted">تعرض أول ${fmtInt(warnList.length)} من ${fmtInt(DATA.warnings)} — التصدير يشمل الجميع</div>` : ''}
        ${warnList.length ? `<table><thead><tr><th>الطالب</th><th>الشعبة</th><th>النسبة</th></tr></thead><tbody>
          ${warnList.map((s) => `<tr><td>${escapeHtml(s.name)}</td><td>${escapeHtml(s.section_code)}</td><td>${fmtPct(s.percent)}</td></tr>`).join('')}
        </tbody></table>` : '<div class="empty">لا أحد</div>'}
      </div>
      <div class="card table-wrap">
        <div class="card-head"><h3>طلاب فوق حد الحرمان</h3> <span class="badge bad">${fmtInt(DATA.blocked)}</span></div>
        ${DATA.blocked > blockList.length ? `<div class="card-pad small muted">تعرض أول ${fmtInt(blockList.length)} من ${fmtInt(DATA.blocked)} — التصدير يشمل الجميع</div>` : ''}
        ${blockList.length ? `<table><thead><tr><th>الطالب</th><th>الشعبة</th><th>النسبة</th></tr></thead><tbody>
          ${blockList.map((s) => `<tr><td>${escapeHtml(s.name)}</td><td>${escapeHtml(s.section_code)}</td><td>${fmtPct(s.percent)}</td></tr>`).join('')}
        </tbody></table>` : '<div class="empty">لا أحد</div>'}
      </div>
    </div>`;
  I18N.apply();
  const pv = $('#repPrev'), nx = $('#repNext');
  if (pv) pv.addEventListener('click', () => fetchPage(rp - 1));
  if (nx) nx.addEventListener('click', () => fetchPage(rp + 1));
}

async function exportCsv() {
  // التصدير يمر على الصفحات كلها، لا الصفحة المعروضة
  let all = [], off = 0, total = Infinity;
  try {
    while (all.length < total) {
      const d = await rpc('staff_report', { p_token: getToken(), p_term_id: TERM ? Number(TERM) : null,
        p_limit: 500, p_offset: off });
      const page = (d && d.students) || [];
      total = Number((d && d.students_total) || 0);
      all = all.concat(page);
      off += page.length;
      if (!page.length) break;
    }
  } catch (e) { app.innerHTML = `<div class="form-error">${escapeHtml(e.message)}</div>`; return; }
  if (!all.length) { return; }
  const rows = [['student_id', 'name', 'section', 'held', 'absent', 'percent', 'state']];
  all.forEach((s) => rows.push([s.student_id, s.name, s.section_code, s.held, s.absent, s.percent, s.state]));
  const csv = '\uFEFF' + rows.map((r) => r.map((c) => `"${String(c ?? '').replace(/"/g, '""')}"`).join(',')).join('\n');
  const a = document.createElement('a');
  a.href = URL.createObjectURL(new Blob([csv], { type: 'text/csv;charset=utf-8' }));
  a.download = `attendance-report-${new Date().toISOString().slice(0, 10)}.csv`;
  a.click();
  URL.revokeObjectURL(a.href);
}

init();
