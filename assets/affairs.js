/* ============================================================
   لوحة شؤون الطلاب — متابعة الغياب والإنذارات
   ============================================================ */
const TOKEN_KEY_A = TOKEN_KEY;
const stateA = { token: '', staff: null, min: 10, sectionId: '', search: '', rows: [], sections: [] };
const contentA = $('#content');

const BADGE_A = {
  ok: '<span class="badge ok">منتظم</span>',
  warning: '<span class="badge warn">تجاوز حد الإنذار</span>',
  blocked: '<span class="badge bad">تجاوز حد الحرمان</span>',
  no_sessions: '<span class="badge muted">لا محاضرات</span>'
};

/* ---------- الدخول ---------- */
$('#loginForm').addEventListener('submit', async (e) => {
  e.preventDefault();
  const err = $('#loginError'), btn = $('#loginBtn');
  err.classList.add('hidden');
  btn.disabled = true; btn.textContent = 'جاري التحقق...';
  try {
    const rows = await rpc('staff_login', {
      p_code: $('#staffCode').value.trim(), p_password: $('#password').value
    });
    if (!rows || !rows.length) throw new Error('تعذّر تسجيل الدخول.');
    const r = rows[0];
    saveSession(r.token, { staff_id: r.staff_id, full_name: r.full_name, staff_code: r.staff_code,
      academic_title: r.academic_title, department_ar: r.department_ar });
    if (r.must_change_password) { location.replace('./password.html'); return; }
    stateA.token = r.token; stateA.staff = getStaff();
    enterApp();
  } catch (e2) {
    if (/صلاحية/.test(e2.message)) {
      clearSession();
      err.textContent = 'هذا الحساب لا يملك صلاحية شؤون الطلاب. راجع مدير النظام.';
    } else {
      err.textContent = e2.message;
    }
    err.classList.remove('hidden');
  } finally {
    btn.disabled = false; btn.textContent = 'دخول';
  }
});

async function enterApp() {
  const meRows = await rpc('staff_me', { p_token: stateA.token }).catch(() => null);
  const me = meRows && meRows[0];
  if (!me || !NAV.canSee(me, 'affairs')) return denied(me);
  const nav = $('#navRoot');
  if (nav) nav.innerHTML = NAV.render(me, 'affairs');
  $('#loginState').classList.add('hidden');
  $('#appState').classList.remove('hidden');
  const s = stateA.staff || {};
  $('#userName').textContent = s.full_name || '—';
  $('#userInitials').textContent = initials(s.full_name);
  $('#todayPill').textContent = fmtDate(new Date());
  await load();
}

function denied(me) {
  $('#loginState').classList.add('hidden');
  $('#appState').classList.add('hidden');
  document.body.insertAdjacentHTML('beforeend', NAV.deniedHtml(me, 'affairs'));
}

$('#logoutBtn').addEventListener('click', async () => {
  try { await rpc('staff_logout', { p_token: stateA.token }); } catch (e) {}
  clearSession(); location.reload();
});
$('#menuBtn').addEventListener('click', () => {
  $('#sidebar').classList.add('open');
  const scrim = document.createElement('div');
  scrim.className = 'scrim'; scrim.id = 'scrim';
  scrim.addEventListener('click', () => { $('#sidebar').classList.remove('open'); scrim.remove(); });
  document.body.appendChild(scrim);
});
$$('.nav-item').forEach((b) => b.addEventListener('click', () => {
  stateA.min = Number(b.dataset.min);
  $$('.nav-item').forEach((x) => x.classList.toggle('active', x === b));
  $('#sidebar').classList.remove('open');
  const sc = $('#scrim'); if (sc) sc.remove();
  $('#pageTitle').textContent = stateA.min === 0 ? 'كل الطلاب' : stateA.min === 25 ? 'المعرضون للحرمان (25%)' : 'الإنذارات (10%)';
  $('#pageSub').textContent = stateA.min === 0 ? 'كل الطلاب المسجلين في الشعب' : 'الطلاب الذين تجاوزوا حد الغياب المسموح';
  load();
}));
$('#exportBtn').addEventListener('click', exportRows);

/* ---------- استئناف جلسة قائمة ---------- */
(async function resumeA() {
  const t = getToken();
  if (!t) return;
  try {
    const me = await rpc('staff_me', { p_token: t });
    if (!me || !me[0]) return;
    stateA.token = t; stateA.staff = getStaff();
    enterApp();
  } catch (e) { clearSession(); }
})();

/* ---------- البيانات ---------- */
async function load() {
  contentA.innerHTML = `<div class="card card-pad" style="color:var(--muted)">جاري التحميل…</div>`;
  try {
    const [ov, sections, rows] = await Promise.all([
      rpc('affairs_overview', { p_token: stateA.token }),
      rpc('affairs_sections', { p_token: stateA.token }),
      rpc('affairs_students', { p_token: stateA.token, p_section_id: stateA.sectionId || null,
        p_min_percent: stateA.min, p_search: stateA.search || null })
    ]);
    stateA.sections = sections || [];
    stateA.rows = rows || [];
    render((ov && ov[0]) || {});
  } catch (err) {
    if (err.code === '28000') { clearSession(); location.reload(); return; }
    contentA.innerHTML = `<div class="card card-pad"><div class="form-error">${escapeHtml(err.message)}</div></div>`;
  }
}

function render(o) {
  contentA.innerHTML = `
    <div class="grid kpis" style="margin-bottom:18px">
      ${kpiCard('blue', 'إجمالي الطلاب', fmtInt(o.students), `${fmtInt(o.sections)} شعبة نشطة`, 'users')}
      ${kpiCard('warn', 'فوق حد الإنذار', fmtInt(o.warnings), '10% من محاضرات المادة', 'alert')}
      ${kpiCard('bad', 'فوق حد الحرمان', fmtInt(o.blocked), '25% من محاضرات المادة', 'ban')}
      ${kpiCard('teal', 'متوسط الغياب', fmtPct(o.avg_absence), `${fmtInt(o.sessions_held)} محاضرة مسجّلة`, 'chart')}
    </div>

    <section class="card" style="margin-bottom:18px">
      <div class="card-head"><h2>${stateA.min === 0 ? 'كل الطلاب' : stateA.min === 25 ? 'المعرضون للحرمان' : 'الطلاب فوق حد الإنذار'}</h2>
        <span class="spacer"></span><span class="small muted">${fmtInt(stateA.rows.length)} طالباً</span></div>
      <div class="card-pad" style="display:flex;flex-wrap:wrap;gap:10px;border-bottom:1px solid var(--line-2)">
        <select id="fSection" style="max-width:260px">
          <option value="">كل الشعب</option>
          ${stateA.sections.map((s) => `<option value="${s.section_id}" ${String(stateA.sectionId) === String(s.section_id) ? 'selected' : ''}>${escapeHtml(s.course_code)} · ${escapeHtml(s.course_name)} · شعبة ${fmtInt(s.section_no)}</option>`).join('')}
        </select>
        <input type="text" id="fSearch" placeholder="بحث بالاسم أو الرقم الجامعي" value="${escapeHtml(stateA.search)}" style="max-width:260px">
        <button class="btn ghost sm" id="fApply">تطبيق</button>
      </div>
      <div class="table-wrap"><table>
        <thead><tr><th>الطالب</th><th class="hide-sm">المقرر</th><th>الغياب</th><th>النسبة</th><th>الحالة</th><th class="hide-sm">آخر حضور</th></tr></thead>
        <tbody>${stateA.rows.map((r) => `<tr>
          <td><div class="t-name">${escapeHtml(r.full_name)}</div><div class="t-sub num">${fmtId(r.student_id)} · ${escapeHtml(r.phone || '')}</div>
            <div class="t-sub only-sm">${escapeHtml(r.course_code)} · شعبة ${fmtInt(r.section_no)}</div></td>
          <td class="hide-sm"><div class="t-sub">${escapeHtml(r.course_code)} · ${escapeHtml(r.course_name)} · شعبة ${fmtInt(r.section_no)}</div></td>
          <td class="num">${fmtInt(r.absences)} من ${fmtInt(r.sessions_held)}</td>
          <td>${bar(r)}</td>
          <td>${BADGE_A[r.state] || ''}</td>
          <td class="num small hide-sm">${r.last_seen ? fmtDateShort(r.last_seen) : '—'}</td>
        </tr>`).join('') || `<tr><td colspan="6"><div class="empty"><div class="empty-ico">✅</div>
          <div style="font-weight:700;color:var(--ink)">لا طلاب في هذا النطاق</div>
          <div class="small">لا أحد تجاوز الحد المحدد حالياً.</div></div></td></tr>`}</tbody>
      </table></div>
    </section>

    <section class="card">
      <div class="card-head"><h2>ملخص الشعب</h2></div>
      <div class="table-wrap"><table>
        <thead><tr><th>المقرر</th><th>الشعبة</th><th>الطلاب</th><th>المحاضرات</th><th>إنذار</th><th>حرمان</th><th>متوسط الغياب</th></tr></thead>
        <tbody>${stateA.sections.map((s) => `<tr>
          <td><div class="t-name">${escapeHtml(s.course_name)}</div><div class="t-sub">${escapeHtml(s.course_code)}</div></td>
          <td>${fmtInt(s.section_no)}</td>
          <td class="num">${fmtInt(s.students)}</td>
          <td class="num">${fmtInt(s.sessions_held)}</td>
          <td>${s.warnings ? `<span class="badge warn">${fmtInt(s.warnings)}</span>` : '<span class="muted">—</span>'}</td>
          <td>${s.blocked ? `<span class="badge bad">${fmtInt(s.blocked)}</span>` : '<span class="muted">—</span>'}</td>
          <td>${bar({ absence_percent: s.avg_absence, state: Number(s.avg_absence) >= 25 ? 'blocked' : Number(s.avg_absence) >= 10 ? 'warning' : 'ok' })}</td>
        </tr>`).join('')}</tbody>
      </table></div>
    </section>
  `;

  $('#fApply').addEventListener('click', () => {
    stateA.sectionId = $('#fSection').value;
    stateA.search = $('#fSearch').value.trim();
    load();
  });
  $('#fSection').addEventListener('change', () => { stateA.sectionId = $('#fSection').value; load(); });
  $('#fSearch').addEventListener('keydown', (e) => { if (e.key === 'Enter') { stateA.search = e.target.value.trim(); load(); } });
}

function bar(r) {
  const pct = Number(r.absence_percent || 0);
  const tone = r.state === 'blocked' ? 'bad' : r.state === 'warning' ? 'warn' : '';
  return `<div style="display:flex;align-items:center;gap:9px">
    <div class="bar ${tone}"><i style="width:${Math.min(100, pct)}%"></i></div>
    <span class="num small" style="min-width:44px">${fmtPct(pct)}</span></div>`;
}

function kpiCard(tone, label, value, foot, icon) {
  const p = {
    users: '<path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M22 21v-2a4 4 0 0 0-3-3.87"/>',
    alert: '<path d="M10.3 3.9 1.8 18a2 2 0 0 0 1.7 3h17a2 2 0 0 0 1.7-3L13.7 3.9a2 2 0 0 0-3.4 0Z"/><path d="M12 9v4M12 17h.01"/>',
    ban: '<circle cx="12" cy="12" r="9"/><path d="m5.6 5.6 12.8 12.8"/>',
    chart: '<path d="M4 20V9M10 20V4M16 20v-7M22 20H2"/>'
  }[icon];
  return `<div class="card kpi">
    <div class="kpi-top"><div class="kpi-ico ${tone}"><svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">${p}</svg></div>
      <div class="kpi-label">${escapeHtml(label)}</div></div>
    <div class="kpi-value">${value}</div><div class="kpi-foot">${escapeHtml(foot)}</div></div>`;
}

function exportRows() {
  if (!stateA.rows.length) { toast('لا توجد بيانات للتصدير', 'err'); return; }
  const header = ['الرقم الجامعي', 'اسم الطالب', 'الهاتف', 'المدينة', 'كود المقرر', 'المقرر', 'الشعبة', 'عدد الغياب', 'عدد المحاضرات', 'نسبة الغياب %', 'الحالة'];
  const rows = stateA.rows.map((r) => [r.student_id, r.full_name, r.phone || '', r.city || '', r.course_code, r.course_name,
    r.section_no, r.absences, r.sessions_held, Number(r.absence_percent).toFixed(1),
    r.state === 'blocked' ? 'تجاوز حد الحرمان' : r.state === 'warning' ? 'تجاوز حد الإنذار' : r.state === 'no_sessions' ? 'لا محاضرات' : 'منتظم']);
  const csv = [header, ...rows].map((r) => r.map((v) => {
    const s = String(v ?? ''); return /[",\n]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
  }).join(',')).join('\r\n');
  const blob = new Blob(['\ufeff' + csv], { type: 'text/csv;charset=utf-8;' });
  const a = document.createElement('a');
  a.href = URL.createObjectURL(blob);
  a.download = 'تقرير-شؤون-الطلاب.csv';
  document.body.appendChild(a); a.click();
  setTimeout(() => { URL.revokeObjectURL(a.href); a.remove(); }, 500);
  toast('تم تنزيل الملف', 'ok');
}

/* ---------- استئناف جلسة قائمة ---------- */
(function boot() {
  const t = getToken(), s = getStaff();
  if (t && s) { stateA.token = t; stateA.staff = s; enterApp(); }
})();
