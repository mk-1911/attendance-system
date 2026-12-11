/* ============================================================
   التحليلات — أرقام من نفس جداول الحضور، بلا بيانات وهمية
   ============================================================ */
const stateN = { token: '', me: null, data: null, termId: '', tab: 'sections' };

const TABS = [
  ['sections', 'الشعب'],
  ['instructors', 'هيئة التدريس'],
  ['departments', 'الأقسام'],
  ['courses', 'المقررات'],
  ['at_risk', 'يحتاجون مكالمة'],
  ['terms', 'مقارنة الفصول']
];

/* ---------- الدخول ---------- */
$('#loginForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const err = $('#loginError'), btn = $('#loginBtn');
  err.classList.add('hidden');
  btn.disabled = true; btn.textContent = 'جاري التحقق...';
  try {
    const rows = await rpc('staff_login', { p_code: $('#staffCode').value.trim(), p_password: $('#password').value });
    if (!rows || !rows.length) throw new Error('تعذّر تسجيل الدخول.');
    const r = rows[0];
    saveSession(r.token, { staff_id: r.staff_id, full_name: r.full_name, staff_code: r.staff_code });
    if (r.must_change_password) { location.replace('./password.html'); return; }
    stateN.token = r.token;
    const me = await rpc('staff_me', { p_token: r.token });
    stateN.me = me[0];
    await rpc('analytics_dashboard', { p_token: r.token, p_term_id: null });
    enterApp();
  } catch (e2) {
    err.textContent = e2.message;
    err.classList.remove('hidden');
  } finally {
    btn.disabled = false; btn.textContent = 'دخول';
  }
});

async function enterApp() {
  const meRows = await rpc('staff_me', { p_token: stateN.token }).catch(() => null);
  const me = meRows && meRows[0];
  if (!me || !NAV.canSee(me, 'analytics')) return denied(me);
  stateN.me = me;
  const nav = $('#navRoot');
  if (nav) nav.innerHTML = NAV.render(me, 'analytics');
  $('#loginState').classList.add('hidden');
  $('#appState').classList.remove('hidden');
  $('#userName').textContent = me.full_name || '—';
  $('#userInitials').textContent = initials(me.full_name);
  await load();
}

function denied(me) {
  $('#loginState').classList.add('hidden');
  $('#appState').classList.add('hidden');
  document.body.insertAdjacentHTML('beforeend', NAV.deniedHtml(me, 'analytics'));
}

$('#logoutBtn').addEventListener('click', async () => {
  try { await rpc('staff_logout', { p_token: stateN.token }); } catch (e) {}
  clearSession(); location.reload();
});
$('#menuBtn').addEventListener('click', () => {
  $('#sidebar').classList.add('open');
  const scrim = document.createElement('div');
  scrim.className = 'scrim'; scrim.id = 'scrim';
  scrim.addEventListener('click', () => { $('#sidebar').classList.remove('open'); scrim.remove(); });
  document.body.appendChild(scrim);
});
$('#termPick').addEventListener('change', (e) => { stateN.termId = e.target.value; load(); });
$('#exportBtn').addEventListener('click', exportCsv);

/* ---------- الجلب ---------- */
async function load() {
  const content = $('#content');
  if (!stateN.data) content.innerHTML = `<div class="card card-pad muted">جاري التحميل…</div>`;
  try {
    stateN.data = await rpc('analytics_dashboard', {
      p_token: stateN.token,
      p_term_id: stateN.termId ? Number(stateN.termId) : null
    });
  } catch (e) {
    content.innerHTML = `<div class="card card-pad u3582a1">${escapeHtml(e.message)}</div>`;
    return;
  }
  fillTerms();
  render();
}

function fillTerms() {
  const d = stateN.data || {};
  const cur = stateN.termId;
  $('#termPick').innerHTML = `<option value="">كل الفصول</option>` +
    (d.terms || []).map((t) => `<option value="${t.term_id}" ${String(cur) === String(t.term_id) ? 'selected' : ''}>${escapeHtml(t.term_name)}</option>`).join('');
}

/* ---------- العرض ---------- */
function rateCell(v) {
  // شعبة بلا محاضرات مغلقة: لا نسبة لها، فتُعرض شرطة وليس ٠٪ حمراء
  if (v === null || v === undefined) {
    return `<div class="rate"><div class="bar"></div><span class="muted small" title="لا محاضرات بعد">لا محاضرات بعد</span></div>`;
  }
  const n = Number(v);
  const cls = n >= 90 ? '' : n >= 80 ? 'warn' : 'bad';
  return `<div class="rate ${cls}"><div class="bar"><i style="width:${Math.max(2, Math.min(100, n))}%"></i></div><b class="num">${fmtPct(n)}</b></div>`;
}
function trendCell(t) {
  if (t === null || t === undefined) return '<span class="muted">—</span>';
  const n = Number(t);
  if (n >= 5) return `<span class="down">تراجع ${fmtPct(n)}</span>`;
  if (n <= -5) return `<span class="up">تحسّن ${fmtPct(Math.abs(n))}</span>`;
  return '<span class="muted">مستقر</span>';
}

function kpis() {
  const s = (stateN.data || {}).summary || {};
  const card = (label, value, ico, cls) => `<div class="card kpi">
    <div class="kpi-top"><div class="kpi-label">${label}</div><div class="kpi-ico ${cls}">${ico}</div></div>
    <div class="kpi-value">${value}</div></div>`;
  return `<div class="grid kpis k6">
    ${card('نسبة الحضور', fmtPct(s.rate), '✓', 'ok')}
    ${card('الطلاب', fmtInt(s.students), '👥', 'teal')}
    ${card('المحاضرات', fmtInt(s.held), '🗓️', 'blue')}
    ${card('فوق حد الإنذار', fmtInt(s.warnings), '!', 'warn')}
    ${card('فوق حد الحرمان', fmtInt(s.blocked), '⛔', 'warn')}
    ${card('شعب تتراجع', fmtInt(s.degrading), '↓', 'warn')}
  </div>`;
}

function table(headers, rows, empty) {
  if (!rows.length) return `<div class="card card-pad muted">${empty || 'لا توجد بيانات.'}</div>`;
  return `<div class="card"><div class="table-wrap"><table>
    <thead><tr>${headers.map((h) => `<th>${h}</th>`).join('')}</tr></thead>
    <tbody>${rows.join('')}</tbody></table></div></div>`;
}

function render() {
  const d = stateN.data || {};
  const content = $('#content');
  const tabBar = `<div class="tabs">${TABS.map(([k, label]) => `<button class="tab ${stateN.tab === k ? 'active' : ''}" data-tab="${k}">${label}</button>`).join('')}</div>`;
  let body = '';

  if (stateN.tab === 'sections') {
    body = table(['الشعبة', 'المقرر', 'الأستاذ', 'طلاب', 'محاضرات', 'الحضور', 'الاتجاه', 'إنذار', 'حرمان'],
      (d.sections || []).map((s) => `<tr>
        <td><b dir="ltr">${escapeHtml(s.code)}</b><div class="t-sub">${escapeHtml(s.room || '')}</div></td>
        <td>${escapeHtml(s.course_name)}</td>
        <td>${escapeHtml(s.staff_names || '—')}</td>
        <td class="num">${fmtInt(s.students)}</td>
        <td class="num">${fmtInt(s.held)}</td>
        <td>${rateCell(s.rate)}</td>
        <td>${trendCell(s.trend)}</td>
        <td class="num">${fmtInt(s.warnings)}</td>
        <td class="num">${fmtInt(s.blocked)}</td></tr>`));
  } else if (stateN.tab === 'instructors') {
    body = table(['الأستاذ', 'شعب', 'طلاب', 'الحضور', 'أضعف شعبة', 'طلاب فوق حد الإنذار'],
      (d.instructors || []).map((i) => `<tr>
        <td><b>${escapeHtml(i.full_name)}</b><div class="t-sub" dir="ltr">${escapeHtml(i.staff_code)}</div></td>
        <td class="num">${fmtInt(i.sections)}</td>
        <td class="num">${fmtInt(i.students)}</td>
        <td>${rateCell(i.rate)}</td>
        <td>${i.worst_section ? `<b dir="ltr">${escapeHtml(i.worst_section)}</b> · ${fmtPct(i.worst_rate)}` : '<span class="muted">—</span>'}</td>
        <td class="num">${fmtInt(i.at_risk)}</td></tr>`));
  } else if (stateN.tab === 'departments') {
    body = table(['القسم', 'شعب', 'طلاب', 'الحضور', 'إنذار', 'حرمان', 'شعب تتراجع'],
      (d.departments || []).map((x) => `<tr>
        <td><b>${escapeHtml(x.department_ar || '—')}</b></td>
        <td class="num">${fmtInt(x.sections)}</td>
        <td class="num">${fmtInt(x.students)}</td>
        <td>${rateCell(x.rate)}</td>
        <td class="num">${fmtInt(x.warnings)}</td>
        <td class="num">${fmtInt(x.blocked)}</td>
        <td class="num">${fmtInt(x.degrading)}</td></tr>`));
  } else if (stateN.tab === 'courses') {
    body = table(['المقرر', 'شعب', 'طلاب', 'الحضور', 'إنذار', 'حرمان'],
      (d.courses || []).map((c) => `<tr>
        <td><b dir="ltr">${escapeHtml(c.course_code)}</b><div class="t-sub">${escapeHtml(c.course_name)}</div></td>
        <td class="num">${fmtInt(c.sections)}</td>
        <td class="num">${fmtInt(c.students)}</td>
        <td>${rateCell(c.rate)}</td>
        <td class="num">${fmtInt(c.warnings)}</td>
        <td class="num">${fmtInt(c.blocked)}</td></tr>`));
  } else if (stateN.tab === 'at_risk') {
    body = table(['الطالب', 'الشعبة', 'المقرر', 'غياب', 'النسبة', 'الحالة'],
      (d.at_risk || []).map((r) => `<tr>
        <td><b>${escapeHtml(r.full_name)}</b><div class="t-sub" dir="ltr">${escapeHtml(r.phone || '')}</div></td>
        <td><b dir="ltr">${escapeHtml(r.section_code)}</b></td>
        <td>${escapeHtml(r.course_name)}<div class="t-sub">${escapeHtml(r.staff_names || '')}</div></td>
        <td class="num">${fmtInt(r.absent)} / ${fmtInt(r.held)}</td>
        <td class="num">${fmtPct(r.absence)}</td>
        <td>${r.state === 'blocked' ? '<span class="badge bad">بلغ حد الحرمان</span>' : '<span class="badge warn">يقترب من الحد</span>'}</td></tr>`),
      'لا أحد يقترب من حد الغياب.');
  } else {
    body = table(['الفصل', 'شعب', 'طلاب', 'محاضرات', 'نسبة الحضور', 'الغياب'],
      (d.terms || []).map((t) => `<tr>
        <td><b>${escapeHtml(t.term_name)}</b>${t.is_active ? ' <span class="badge teal">الحالي</span>' : ''}</td>
        <td class="num">${fmtInt(t.sections)}</td>
        <td class="num">${fmtInt(t.students)}</td>
        <td class="num">${fmtInt(t.held)}</td>
        <td>${rateCell(t.rate)}</td>
        <td class="num">${fmtPct(t.absence)}</td></tr>`));
  }

  content.innerHTML = kpis() + tabBar + body;
  $$('.tab').forEach((b) => b.addEventListener('click', () => { stateN.tab = b.dataset.tab; render(); }));
  I18N.apply();
}

/* ---------- تصدير ---------- */
function exportCsv() {
  const d = stateN.data || {};
  let rows = [];
  if (stateN.tab === 'sections') rows = [['الشعبة', 'المقرر', 'الأستاذ', 'طلاب', 'محاضرات', 'نسبة الحضور', 'الاتجاه', 'إنذار', 'حرمان'],
    ...(d.sections || []).map((s) => [s.code, s.course_name, s.staff_names || '', s.students, s.held, s.rate, s.trend ?? '', s.warnings, s.blocked])];
  else if (stateN.tab === 'instructors') rows = [['الأستاذ', 'الرقم', 'شعب', 'طلاب', 'الحضور', 'أضعف شعبة', 'فوق حد الإنذار'],
    ...(d.instructors || []).map((i) => [i.full_name, i.staff_code, i.sections, i.students, i.rate, i.worst_section || '', i.at_risk])];
  else if (stateN.tab === 'departments') rows = [['القسم', 'شعب', 'طلاب', 'الحضور', 'إنذار', 'حرمان'],
    ...(d.departments || []).map((x) => [x.department_ar, x.sections, x.students, x.rate, x.warnings, x.blocked])];
  else if (stateN.tab === 'courses') rows = [['المقرر', 'الاسم', 'شعب', 'طلاب', 'الحضور'],
    ...(d.courses || []).map((c) => [c.course_code, c.course_name, c.sections, c.students, c.rate])];
  else if (stateN.tab === 'at_risk') rows = [['الطالب', 'الهاتف', 'الشعبة', 'المقرر', 'غياب', 'محاضرات', 'النسبة', 'الحالة'],
    ...(d.at_risk || []).map((r) => [r.full_name, r.phone || '', r.section_code, r.course_name, r.absent, r.held, r.absence, r.state])];
  else rows = [['الفصل', 'شعب', 'طلاب', 'محاضرات', 'الحضور', 'الغياب'],
    ...(d.terms || []).map((t) => [t.term_name, t.sections, t.students, t.held, t.rate, t.absence])];

  const csv = rows.map((r) => r.map((x) => `"${String(x ?? '').replace(/"/g, '""')}"`).join(',')).join('\n');
  const blob = new Blob(['\ufeff' + csv], { type: 'text/csv;charset=utf-8' });
  const a = document.createElement('a');
  a.href = URL.createObjectURL(blob);
  a.download = `analytics-${stateN.tab}-${new Date().toISOString().slice(0, 10)}.csv`;
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 3000);
}

/* ---------- استئناف جلسة ---------- */
(async function resume() {
  const t = getToken();
  if (!t) return;
  try {
    const me = await rpc('staff_me', { p_token: t });
    stateN.token = t; stateN.me = me[0];
    enterApp();
  } catch (e) { clearSession(); }
})();
