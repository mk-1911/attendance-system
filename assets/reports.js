/* تقارير لكل فصل وكل شعبة: نسبة الحضور، غياب كل طالب، قوائم الإنذار والحرمان */
const app = $('#app');
let DATA = null, TERM = '';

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
  try {
    DATA = await rpc('staff_report', { p_token: getToken(), p_term_id: TERM ? Number(TERM) : null });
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

function badge(state) {
  return { ok: '<span class="badge ok">منتظم</span>', warning: '<span class="badge warn">تجاوز حد الإنذار</span>',
    blocked: '<span class="badge bad">تجاوز حد الحرمان</span>', no_sessions: '<span class="badge muted">لا محاضرات بعد</span>' }[state] || '';
}

function draw() {
  const secs = DATA.sections || [];
  const studs = DATA.students || [];
  const warnList = studs.filter((s) => s.state === 'warning' || s.state === 'blocked');
  const blockList = studs.filter((s) => s.state === 'blocked');
  const totStudents = secs.reduce((a, s) => a + Number(s.students || 0), 0);
  const totSessions = secs.reduce((a, s) => a + Number(s.sessions || 0), 0);
  const avgRate = secs.length ? (secs.reduce((a, s) => a + Number(s.attendance_rate || 0), 0) / secs.length) : 0;

  app.innerHTML = `
    <div class="kpis">
      <div class="kpi"><b>${secs.length}</b><span>الشعب</span></div>
      <div class="kpi"><b>${fmtInt(totStudents)}</b><span>الطلاب</span></div>
      <div class="kpi"><b>${fmtInt(totSessions)}</b><span>المحاضرات</span></div>
      <div class="kpi"><b>${fmtPct(avgRate)}</b><span>نسبة الحضور</span></div>
      <div class="kpi"><b>${warnList.length}</b><span>فوق حد الإنذار</span></div>
      <div class="kpi"><b>${blockList.length}</b><span>فوق حد الحرمان</span></div>
    </div>

    <div class="card table-wrap" style="margin-bottom:18px">
      <div class="card-head" style="padding:12px 14px 0"><b>الشعب</b></div>
      ${secs.length ? `<table><thead><tr>
        <th>الشعبة</th><th>المقرر</th><th>الفصل</th><th>الطلاب</th><th>المحاضرات</th>
        <th>نسبة الحضور</th><th>متوسط الغياب</th><th>إنذار</th><th>حرمان</th></tr></thead><tbody>
        ${secs.map((s) => `<tr>
          <td><b>${escapeHtml(s.code)}</b></td><td>${escapeHtml(s.course_name)}</td>
          <td class="muted">${escapeHtml(s.term_name || '')}</td>
          <td>${s.students}</td><td>${s.sessions}</td>
          <td>${fmtPct(s.attendance_rate)}</td><td>${fmtPct(s.avg_absence)}</td>
          <td>${s.warnings}</td><td>${s.blocked}</td></tr>`).join('')}</tbody></table>`
        : '<div class="empty">لا توجد بيانات</div>'}
    </div>

    <div class="card table-wrap" style="margin-bottom:18px">
      <div class="card-head" style="padding:12px 14px 0"><b>غياب كل طالب</b></div>
      ${studs.length ? `<table><thead><tr>
        <th>الطالب</th><th>الرقم</th><th>الشعبة</th><th>المحاضرات</th><th>الغياب</th><th>النسبة</th><th>الحالة</th></tr></thead><tbody>
        ${studs.slice(0, 400).map((s) => `<tr>
          <td>${escapeHtml(s.name)}</td><td data-no-i18n>${s.student_id}</td>
          <td>${escapeHtml(s.section_code)}</td><td>${s.held}</td><td>${s.absent}</td>
          <td>${fmtPct(s.percent)}</td><td>${badge(s.state)}</td></tr>`).join('')}</tbody></table>`
        : '<div class="empty">لا توجد بيانات</div>'}
    </div>

    <div class="grid cols-2">
      <div class="card table-wrap">
        <div class="card-head" style="padding:12px 14px 0"><b>طلاب فوق حد الإنذار</b> <span class="badge warn">${warnList.length}</span></div>
        ${warnList.length ? `<table><thead><tr><th>الطالب</th><th>الشعبة</th><th>النسبة</th></tr></thead><tbody>
          ${warnList.map((s) => `<tr><td>${escapeHtml(s.name)}</td><td>${escapeHtml(s.section_code)}</td><td>${fmtPct(s.percent)}</td></tr>`).join('')}
        </tbody></table>` : '<div class="empty">لا أحد</div>'}
      </div>
      <div class="card table-wrap">
        <div class="card-head" style="padding:12px 14px 0"><b>طلاب فوق حد الحرمان</b> <span class="badge bad">${blockList.length}</span></div>
        ${blockList.length ? `<table><thead><tr><th>الطالب</th><th>الشعبة</th><th>النسبة</th></tr></thead><tbody>
          ${blockList.map((s) => `<tr><td>${escapeHtml(s.name)}</td><td>${escapeHtml(s.section_code)}</td><td>${fmtPct(s.percent)}</td></tr>`).join('')}
        </tbody></table>` : '<div class="empty">لا أحد</div>'}
      </div>
    </div>`;
  I18N.apply();
}

function exportCsv() {
  const rows = [['student_id', 'name', 'section', 'held', 'absent', 'percent', 'state']];
  (DATA.students || []).forEach((s) => rows.push([s.student_id, s.name, s.section_code, s.held, s.absent, s.percent, s.state]));
  const csv = '\uFEFF' + rows.map((r) => r.map((c) => `"${String(c ?? '').replace(/"/g, '""')}"`).join(',')).join('\n');
  const a = document.createElement('a');
  a.href = URL.createObjectURL(new Blob([csv], { type: 'text/csv;charset=utf-8' }));
  a.download = `attendance-report-${new Date().toISOString().slice(0, 10)}.csv`;
  a.click();
  URL.revokeObjectURL(a.href);
}

init();
