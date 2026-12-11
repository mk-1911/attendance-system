/* ============================================================
   سجل التدقيق — عرض وفلترة وتصدير
   ============================================================ */
const stateA = { token: '', me: null, rows: [], offset: 0, limit: 200, total: 0, facets: null };

const ENTITY_AR = {
  staff: 'حسابات الموظفين', students: 'الطلاب', enrollments: 'التسجيلات',
  faculties: 'الكليات', departments: 'الأقسام', terms: 'الفصول',
  courses: 'المقررات', course_sections: 'الشعب', section_staff: 'إسناد المدرّسين',
  class_sessions: 'المحاضرات', attendance_records: 'سجلات الحضور', settings: 'الإعدادات'
};
const OP_AR = { insert: 'إضافة', update: 'تعديل', delete: 'حذف' };
const ACTION_AR = {
  'login': 'تسجيل دخول',
  'staff.password_change': 'تغيير كلمة مرور',
  'system_admin.set': 'تعديل صفة مدير النظام',
  'staff.deactivate': 'تعطيل حساب',
  'staff.restore': 'تفعيل حساب',
  'attendance.correct': 'تصحيح حضور',
  'student.pin_change': 'تغيير رقم سري',
  'student.status_change': 'تغيير حالة طالب',
  'enrollment.withdraw': 'انسحاب من شعبة',
  'enrollment.restore': 'إعادة تسجيل في شعبة',
  'settings.change': 'تعديل إعداد',
  'session.open': 'فتح محاضرة',
  'session.closed': 'إغلاق محاضرة'
};
const FIELD_AR = {
  status: 'الحالة', name_ar: 'الاسم', name_en: 'الاسم بالإنجليزية', code: 'الكود',
  is_active: 'مفعّل', absence_limit_percent: 'حد الإنذار %', max_absence_percent: 'حد الحرمان %',
  session_minutes: 'مدة المحاضرة', room: 'القاعة', day_of_week: 'اليوم',
  starts_at: 'وقت البداية', ends_at: 'وقت النهاية', section_no: 'رقم الشعبة',
  first_name: 'الاسم الأول', last_name: 'اسم العائلة', phone: 'الهاتف', email: 'البريد',
  city: 'المدينة', governorate: 'المحافظة', academic_level: 'المستوى',
  is_new: 'جديد', withdrawn_at: 'الانسحاب', checked_in_at: 'وقت الحضور', source: 'المصدر',
  pin_hash: 'الرقم السري', password_hash: 'كلمة المرور', is_system_admin: 'صفة مدير النظام',
  can_view_all_sections: 'صلاحية شؤون الطلاب', can_manage_settings: 'صلاحية الإعدادات',
  course_id: 'المقرر', term_id: 'الفصل', department_id: 'القسم', topic: 'الموضوع',
  must_change_password: 'إلزام تغيير كلمة المرور', is_active_staff: 'مفعّل'
};
const SKIP_FIELDS = new Set(['updated_at', 'created_at', 'log_id', 'at', 'session_id', 'record_id',
  'enrollment_id', 'staff_id', 'student_id', 'id', 'checked_in_at']);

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
    stateA.token = r.token;
    const me = await rpc('staff_me', { p_token: r.token });
    stateA.me = me[0];
    await rpc('audit_list', { p_token: r.token, p_limit: 1 });
    enterApp();
  } catch (e2) {
    if (/صلاحية/.test(e2.message)) {
      clearSession();
      err.textContent = 'هذا الحساب لا يملك صلاحية الاطلاع على سجل التدقيق.';
    } else err.textContent = e2.message;
    err.classList.remove('hidden');
  } finally {
    btn.disabled = false; btn.textContent = 'دخول';
  }
});

async function enterApp() {
  const meRows = await rpc('staff_me', { p_token: stateA.token }).catch(() => null);
  const me = meRows && meRows[0];
  if (!me || !NAV.canSee(me, 'audit')) return denied(me);
  stateA.me = me;
  const nav = $('#navRoot');
  if (nav) nav.innerHTML = NAV.render(me, 'audit');
  $('#loginState').classList.add('hidden');
  $('#appState').classList.remove('hidden');
  $('#userName').textContent = me.full_name || '—';
  $('#userInitials').textContent = initials(me.full_name);
  await loadFacets();
  await load(true);
}

function denied(me) {
  $('#loginState').classList.add('hidden');
  $('#appState').classList.add('hidden');
  document.body.insertAdjacentHTML('beforeend', NAV.deniedHtml(me, 'audit'));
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
$('#exportBtn').addEventListener('click', exportCsv);

/* ---------- الفلاتر ---------- */
async function loadFacets() {
  try { stateA.facets = await rpc('audit_facets', { p_token: stateA.token }); } catch (e) { stateA.facets = null; }
}

function filtersHtml() {
  const f = stateA.facets || { actions: [], entities: [], actors: [] };
  const opt = (v, label) => `<option value="${escapeHtml(v)}">${escapeHtml(label)}</option>`;
  return `<div class="card card-pad" style="margin-bottom:14px">
    <div class="filters">
      <div class="field"><label>الفاعل</label><input id="f_actor" list="actorsList" placeholder="اسم أو رقم">
        <datalist id="actorsList">${(f.actors || []).map((a) => opt(a, a)).join('')}</datalist></div>
      <div class="field"><label>الجدول</label><select id="f_entity"><option value="">الكل</option>
        ${(f.entities || []).map((x) => opt(x, ENTITY_AR[x] || x)).join('')}</select></div>
      <div class="field"><label>نوع العملية</label><select id="f_action"><option value="">الكل</option>
        ${(f.actions || []).map((x) => opt(x, ACTION_AR[x] || x)).join('')}</select></div>
      <div class="field"><label>من تاريخ</label><input type="date" id="f_from"></div>
      <div class="field"><label>إلى تاريخ</label><input type="date" id="f_to"></div>
      <button class="btn sm" id="applyBtn">تطبيق</button>
      <button class="btn ghost sm" id="clearBtn">مسح</button>
    </div>
  </div>`;
}

function filters() {
  return {
    p_actor: ($('#f_actor') || {}).value || null,
    p_entity: ($('#f_entity') || {}).value || null,
    p_action: ($('#f_action') || {}).value || null,
    p_from: ($('#f_from') || {}).value || null,
    p_to: ($('#f_to') || {}).value || null
  };
}

/* ---------- الجلب والعرض ---------- */
async function load(reset) {
  const content = $('#content');
  if (reset) {
    stateA.offset = 0;
    stateA.rows = [];
    content.innerHTML = filtersHtml() + `<div class="card card-pad muted">جاري التحميل…</div>`;
    $('#applyBtn').addEventListener('click', () => load(true));
    $('#clearBtn').addEventListener('click', () => { ['f_actor', 'f_entity', 'f_action', 'f_from', 'f_to'].forEach((k) => { const el = $('#' + k); if (el) el.value = ''; }); load(true); });
  }
  const body = $('#rowsCard') ? $('#rowsCard') : null;
  try {
    const rows = await rpc('audit_list', Object.assign({ p_token: stateA.token, p_limit: stateA.limit, p_offset: stateA.offset }, filters()));
    stateA.rows = reset ? rows : stateA.rows.concat(rows);
    stateA.total = rows.length ? Number(rows[0].total) : stateA.total;
    stateA.offset = stateA.rows.length;
  } catch (e) {
    content.innerHTML = filtersHtml() + `<div class="card card-pad" style="color:#b93a3a">${escapeHtml(e.message)}</div>`;
    bindFilterBtns();
    return;
  }
  render();
}

function bindFilterBtns() {
  if ($('#applyBtn')) $('#applyBtn').addEventListener('click', () => load(true));
  if ($('#clearBtn')) $('#clearBtn').addEventListener('click', () => { ['f_actor', 'f_entity', 'f_action', 'f_from', 'f_to'].forEach((k) => { const el = $('#' + k); if (el) el.value = ''; }); load(true); });
}

function actionLabel(r) {
  if (ACTION_AR[r.action]) return ACTION_AR[r.action];
  const parts = String(r.action).split('.');
  const ent = ENTITY_AR[r.entity] || r.entity || '';
  const op = OP_AR[parts[1]] || parts[1] || '';
  return `${op} — ${ent}`;
}

function summarize(r) {
  if (!r.before_data && !r.after_data) return '<span class="muted">—</span>';
  if (r.action === 'attendance.correct') {
    const b = r.before_data || {}, a = r.after_data || {};
    return `<span class="chg">الحالة: <span class="old">${escapeHtml(statusAr(b.status))}</span> ← <span class="new">${escapeHtml(statusAr(a.status))}</span></span>`;
  }
  const b = r.before_data, a = r.after_data;
  if (b && a) {
    const keys = Object.keys(a).filter((k) => !SKIP_FIELDS.has(k) && JSON.stringify(a[k]) !== JSON.stringify(b[k]));
    if (!keys.length) return '<span class="muted">—</span>';
    return keys.slice(0, 3).map((k) => `<div class="chg">${escapeHtml(FIELD_AR[k] || k)}: <span class="old">${fmtVal(b[k])}</span> ← <span class="new">${fmtVal(a[k])}</span></div>`).join('')
      + (keys.length > 3 ? `<div class="chg muted">+${keys.length - 3}</div>` : '');
  }
  if (a && !b) {
    const keys = Object.keys(a).filter((k) => !SKIP_FIELDS.has(k) && a[k] !== null && a[k] !== '').slice(0, 3);
    return keys.map((k) => `<div class="chg muted">${escapeHtml(FIELD_AR[k] || k)}: ${fmtVal(a[k])}</div>`).join('') || '<span class="muted">صف جديد</span>';
  }
  return '<span class="muted">صف محذوف</span>';
}

function statusAr(s) {
  return ({ present: 'حاضر', absent: 'غائب', late: 'متأخر', excused: 'بعذر' })[s] || (s || '—');
}
function fmtVal(v) {
  if (v === null || v === undefined || v === '') return '—';
  if (typeof v === 'boolean') return v ? 'نعم' : 'لا';
  if (typeof v === 'string' && /^[0-9a-f]{32,}$/i.test(v)) return '•••';
  const s = String(v);
  return escapeHtml(s.length > 42 ? s.slice(0, 42) + '…' : s);
}

function render() {
  const content = $('#content');
  const roleAr = { system_admin: 'مدير نظام', affairs: 'شؤون', settings: 'إعدادات', teacher: 'أستاذ', student: 'طالب', system: 'النظام', public: 'تسجيل ذاتي' };
  const rows = stateA.rows.map((r) => `
    <tr>
      <td class="num" style="white-space:nowrap">${fmtDateShort(r.at)}<div class="act-sub">${fmtTime(r.at)}</div></td>
      <td>${escapeHtml(r.actor_label || '—')}<div class="act-sub"><span class="role ${escapeHtml(r.actor_role || 'system')}">${escapeHtml(roleAr[r.actor_role] || r.actor_role || '—')}</span></div></td>
      <td><span class="act">${escapeHtml(actionLabel(r))}</span><div class="act-sub">${escapeHtml(ENTITY_AR[r.entity] || r.entity || '')}${r.entity_id ? ' · ' + escapeHtml(r.entity_id) : ''}</div></td>
      <td>${summarize(r)}</td>
    </tr>`).join('');

  content.innerHTML = filtersHtml() + `
    <div class="card" id="rowsCard">
      <div class="table-wrap">
        <table>
          <thead><tr><th>الوقت</th><th>الفاعل</th><th>العملية</th><th>ما تغيّر</th></tr></thead>
          <tbody>${rows || `<tr><td colspan="4" class="muted" style="padding:18px">لا توجد عمليات مطابقة.</td></tr>`}</tbody>
        </table>
      </div>
    </div>
    ${stateA.rows.length < stateA.total ? `<div style="text-align:center;margin-top:12px"><button class="btn ghost" id="moreBtn">تحميل المزيد (${fmtInt(stateA.rows.length)} / ${fmtInt(stateA.total)})</button></div>` : ''}`;
  $('#countPill').textContent = `${fmtInt(stateA.total)} عملية`;
  $('#pageSub').textContent = stateA.rows.length ? `أحدث ${fmtInt(stateA.rows.length)} عملية` : 'لا عمليات';
  bindFilterBtns();
  if ($('#moreBtn')) $('#moreBtn').addEventListener('click', () => load(false));
  I18N.apply();
}

/* ---------- تصدير ---------- */
function exportCsv() {
  const head = ['الوقت', 'الفاعل', 'الدور', 'العملية', 'الجدول', 'المعرّف', 'قبل', 'بعد'];
  const lines = [head.join(',')];
  stateA.rows.forEach((r) => {
    lines.push([
      new Date(r.at).toISOString(), r.actor_label || '', r.actor_role || '', actionLabel(r),
      ENTITY_AR[r.entity] || r.entity || '', r.entity_id || '',
      r.before_data ? JSON.stringify(r.before_data) : '', r.after_data ? JSON.stringify(r.after_data) : ''
    ].map((x) => `"${String(x).replace(/"/g, '""')}"`).join(','));
  });
  const blob = new Blob(['\ufeff' + lines.join('\n')], { type: 'text/csv;charset=utf-8' });
  const a = document.createElement('a');
  a.href = URL.createObjectURL(blob);
  a.download = `audit-${new Date().toISOString().slice(0, 10)}.csv`;
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 3000);
}

/* ---------- استئناف جلسة قائمة ---------- */
(async function resume() {
  const t = getToken();
  if (!t) return;
  try {
    const me = await rpc('staff_me', { p_token: t });
    stateA.token = t; stateA.me = me[0];
    enterApp();
  } catch (e) { clearSession(); }
})();
