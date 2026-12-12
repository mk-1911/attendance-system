/* ============================================================
   لوحة شؤون الطلاب — متابعة الغياب والإنذارات
   ============================================================ */
const TOKEN_KEY_A = TOKEN_KEY;
const stateA = { token: '', staff: null, min: 10, sectionId: '', search: '', rows: [], sections: [], page: 1, total: 0 };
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
  // هيكل الشاشة يظهر فوراً، ثم تُملأ بالبيانات من نداء واحد
  contentA.innerHTML = skeletonA();
  try {
    // صفحة واحدة من الخادم: ٥٠ صفاً، ومعه العدد الكلي
    const d = await rpc('affairs_dashboard', { p_token: stateA.token,
      p_min_percent: stateA.min, p_section_id: stateA.sectionId || null,
      p_search: stateA.search || null,
      p_limit: 50, p_offset: (Math.max(1, stateA.page || 1) - 1) * 50 });
    stateA.sections = d.sections || [];
    stateA.rows = d.students || [];
    stateA.total = Number(d.students_total || 0);
    if (!stateA.rows.length && stateA.page > 1) { stateA.page = 1; return load(); }
    render(d.overview || {});
  } catch (err) {
    if (err.code === '28000') { clearSession(); location.reload(); return; }
    contentA.innerHTML = `<div class="card card-pad"><div class="form-error">${escapeHtml(err.message)}</div></div>`;
  }
}

function skeletonA() {
  const sk = (h) => `<div style="height:${h}px;border-radius:10px;background:linear-gradient(90deg,#eef2f5,#f7fafb,#eef2f5);background-size:200% 100%;animation:sk 1.2s linear infinite"></div>`;
  return `<style>@keyframes sk{0%{background-position:0 0}100%{background-position:-200% 0}}</style>
    <div class="kpis grid" style="margin-bottom:18px">${Array.from({length:4}).map(() => `<div class="card kpi">${sk(12)}<div style="height:14px"></div>${sk(26)}</div>`).join('')}</div>
    <div class="card card-pad">${sk(14)}<div style="height:10px"></div>${sk(14)}<div style="height:10px"></div>${sk(14)}<div style="height:10px"></div>${sk(14)}</div>`;
}

function render(o) {
  const PAGE_SIZE = 50;
  const total = Number(stateA.total || stateA.rows.length);
  const pages = Math.max(1, Math.ceil(total / PAGE_SIZE));
  const page = Math.min(Math.max(1, stateA.page || 1), pages);
  const pageRows = stateA.rows;
  contentA.innerHTML = `
    <section class="card search-hero">
      <form id="findForm" class="search-form" novalidate>
        <label class="search-label" for="fSearch">ابحث عن طالب</label>
        <div class="search-row">
          <input type="search" id="fSearch" placeholder="اسم الطالب أو رقمه الجامعي" value="${escapeHtml(stateA.search)}">
          <button class="btn" type="submit">ابحث</button>
        </div>
        <div class="search-sub">
          <select id="fSection">
            <option value="">كل الشعب</option>
            ${stateA.sections.map((s) => `<option value="${s.section_id}" ${String(stateA.sectionId) === String(s.section_id) ? 'selected' : ''}>${escapeHtml(s.course_code)} · ${escapeHtml(s.course_name)} · شعبة ${fmtInt(s.section_no)}</option>`).join('')}
          </select>
          <span class="small muted">${arStudents(total)} في ${arSections(o.sections)}</span>
        </div>
      </form>
    </section>

    <div class="quiet-line">
      <span><b class="num">${fmtInt(o.warnings)}</b> ${arPlural(o.warnings, 'طالب', 'طلاب', 'طالباً', 'طالبان')} فوق حد الإنذار</span>
      <span class="quiet-dot">·</span>
      <span><b class="num">${fmtInt(o.blocked)}</b> ${arPlural(o.blocked, 'طالب', 'طلاب', 'طالباً', 'طالبان')} فوق حد الحرمان</span>
      <span class="quiet-dot">·</span>
      <span>${Number(o.sessions_held) === 0 ? 'لا محاضرات مغلقة بعد' : 'متوسط الغياب ' + fmtPct(o.avg_absence)}</span>
      <span class="spacer"></span>
      <button class="quiet-link" type="button" data-min="10">الإنذارات ←</button>
    </div>

    <section class="card" style="margin-bottom:18px">
      <div class="card-head"><h2>${stateA.min === 0 ? 'كل الطلاب' : stateA.min === 25 ? 'المعرضون للحرمان' : 'الطلاب فوق حد الإنذار'}</h2>
        <span class="spacer"></span><span class="small muted">${arStudents(total)} · <span class="u-nowrap">صفحة ${fmtInt(page)} من ${fmtInt(pages)}</span></span></div>
      <div class="table-wrap"><table>
        <thead><tr><th>الطالب</th><th class="hide-sm">المقرر</th><th>الغياب</th><th>النسبة</th><th>الحالة</th><th class="hide-sm">آخر حضور</th></tr></thead>
        <tbody>${pageRows.map((r) => `<tr>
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
      ${pages > 1 ? `<div class="card-pad" style="display:flex;gap:8px;align-items:center;justify-content:center;border-top:1px solid var(--line)">
        <button class="btn ghost sm" id="prevPage" ${page <= 1 ? 'disabled' : ''}>السابق</button>
        <span class="small muted">${fmtInt(page)} / ${fmtInt(pages)}</span>
        <button class="btn ghost sm" id="nextPage" ${page >= pages ? 'disabled' : ''}>التالي</button>
      </div>` : ''}
    </section>

    <section class="card">
      <div class="card-head"><h2>ملخص الشعب</h2></div>
      <div class="table-wrap"><table>
        <thead><tr><th>المقرر</th><th>الشعبة</th><th>تسجيلات</th><th>المحاضرات</th><th>إنذار</th><th>حرمان</th><th>متوسط الغياب</th></tr></thead>
        <tbody>${stateA.sections.map((s) => `<tr>
          <td><div class="t-name">${escapeHtml(s.course_name)}</div><div class="t-sub">${escapeHtml(s.course_code)}</div></td>
          <td>${fmtInt(s.section_no)}</td>
          <td class="num">${fmtInt(s.students)}</td>
          <td class="num">${fmtInt(s.sessions_held)}</td>
          <td>${s.warnings ? `<span class="badge warn">${fmtInt(s.warnings)}</span>` : '<span class="muted">—</span>'}</td>
          <td>${s.blocked ? `<span class="badge bad">${fmtInt(s.blocked)}</span>` : '<span class="muted">—</span>'}</td>
          <td>${bar({ absence_percent: s.avg_absence, state: Number(s.avg_absence) >= 25 ? 'blocked' : Number(s.avg_absence) >= 10 ? 'warning' : 'ok' }, s.sessions_held)}</td>
        </tr>`).join('')}</tbody>
      </table></div>
      <div class="card-pad small muted" style="display:none"></div>
      <div class="hint" data-note>عمود «تسجيلات» يحسب تسجيل الطالب في الشعبة، فقد يظهر الطالب في أكثر من شعبة؛ عدد الطلاب الأفراد في الأعلى.</div>
    </section>
  `;

  if ($('#prevPage')) $('#prevPage').addEventListener('click', () => { stateA.page = page - 1; load(); });
  if ($('#nextPage')) $('#nextPage').addEventListener('click', () => { stateA.page = page + 1; load(); });

  const findForm = $('#findForm');
  if (findForm) findForm.addEventListener('submit', (e) => {
    e.preventDefault();
    stateA.sectionId = $('#fSection').value;
    stateA.search = $('#fSearch').value.trim();
    stateA.page = 1;
    load();
  });
  if ($('#fSection')) $('#fSection').addEventListener('change', () => { stateA.sectionId = $('#fSection').value; stateA.page = 1; load(); });
  $$('[data-min]').forEach((b) => b.addEventListener('click', () => {
    stateA.min = Number(b.dataset.min);
    $$('.nav-item').forEach((x) => x.classList.toggle('active', Number(x.dataset.min) === stateA.min));
    $('#pageTitle').textContent = stateA.min === 0 ? 'كل الطلاب' : stateA.min === 25 ? 'المعرضون للحرمان (25%)' : 'الإنذارات (10%)';
    $('#pageSub').textContent = stateA.min === 0 ? 'كل الطلاب المسجلين في الشعب' : 'الطلاب الذين تجاوزوا حد الغياب المسموح';
    load();
  }));
}

function bar(r, sessions) {
  // بلا محاضرات مغلقة: لا نسبة، فشرطة وشريط فارغ بدل صفر ملوّن
  const held = sessions === undefined ? (r.sessions_held === undefined ? null : Number(r.sessions_held)) : Number(sessions);
  if (held === 0) {
    return `<div class="uaf4d19"><div class="bar"></div>
      <span class="muted small" title="لا محاضرات بعد">لا محاضرات بعد</span></div>`;
  }
  const pct = Number(r.absence_percent || 0);
  const tone = r.state === 'blocked' ? 'bad' : r.state === 'warning' ? 'warn' : '';
  return `<div class="uaf4d19">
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

async function exportRows() {
  if (!stateA.total && !stateA.rows.length) { toast('لا توجد بيانات للتصدير', 'err'); return; }
  // التصدير يمر على الصفحات كلها، لا الصفحة المعروضة فقط
  let all = [], off = 0, total = Infinity;
  try {
    while (all.length < total) {
      const d = await rpc('affairs_dashboard', { p_token: stateA.token, p_min_percent: stateA.min,
        p_section_id: stateA.sectionId || null, p_search: stateA.search || null,
        p_limit: 500, p_offset: off });
      const page = d.students || [];
      total = Number(d.students_total || 0);
      all = all.concat(page);
      off += page.length;
      if (!page.length) break;
    }
  } catch (e) { toast(e.message, 'err'); return; }
  if (!all.length) { toast('لا توجد بيانات للتصدير', 'err'); return; }
  const header = ['الرقم الجامعي', 'اسم الطالب', 'الهاتف', 'المدينة', 'كود المقرر', 'المقرر', 'الشعبة', 'عدد الغياب', 'عدد المحاضرات', 'نسبة الغياب %', 'الحالة'];
  const rows = all.map((r) => [r.student_id, r.full_name, r.phone || '', r.city || '', r.course_code, r.course_name,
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
