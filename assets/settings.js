/* الهيكل الأكاديمي: إنشاء وتعديل وأرشفة */
const panel = $('#panel');
const sheetRoot = $('#sheetRoot');
let S = null, TAB = 'faculties', ME = null;

I18N.extend({
  'الهيكل الأكاديمي': 'Academic structure',
  'الكليات والأقسام والفصول والمقررات والشعب': 'Faculties, departments, terms, courses and sections',
  'الكليات': 'Faculties', 'الأقسام': 'Departments', 'الفصول الدراسية': 'Terms',
  'المقررات': 'Courses', 'الشعب': 'Sections',
  'إضافة كلية': 'Add faculty', 'إضافة قسم': 'Add department', 'إضافة فصل': 'Add term',
  'إضافة مقرر': 'Add course', 'إضافة شعبة': 'Add section',
  'اسم الكلية': 'Faculty name', 'اسم القسم': 'Department name', 'اسم الفصل': 'Term name',
  'اسم المقرر': 'Course name', 'رقم الشعبة': 'Section number',
  'الكود (لاتيني)': 'Code (Latin)', 'الاسم بالعربية': 'Name (Arabic)', 'الاسم بالإنجليزية': 'Name (English)',
  'الساعات المعتمدة': 'Credit hours', 'بداية الفصل': 'Term start', 'نهاية الفصل': 'Term end',
  'أعضاء هيئة التدريس (أرقام مفصولة بفاصلة)': 'Staff codes (comma separated)',
  'تعديل': 'Edit', 'أرشفة': 'Archive', 'استعادة': 'Restore', 'حفظ': 'Save', 'إلغاء': 'Cancel',
  'طلاب': 'students', 'شعبة': 'sections', 'محاضرة': 'sessions', 'مقرر': 'courses',
  'ليس لديك صلاحية تعديل الهيكل الأكاديمي.': 'You do not have permission to edit the academic structure.',
  'تم الحفظ': 'Saved', 'تمت الأرشفة': 'Archived', 'تمت الاستعادة': 'Restored'
});

async function init() {
  if (!getToken()) { location.replace('./index.html'); return; }
  try { ME = await rpc('staff_me', { p_token: getToken() }); }
  catch (e) { clearSession(); location.replace('./index.html'); return; }
  if (!ME || !(ME.can_manage_settings || ME.can_view_all_sections)) {
    panel.innerHTML = '<div class="form-error">ليس لديك صلاحية تعديل الهيكل الأكاديمي.</div>';
    return;
  }
  $('#tabs').innerHTML = [['faculties', 'الكليات'], ['departments', 'الأقسام'], ['terms', 'الفصول الدراسية'],
    ['courses', 'المقررات'], ['sections', 'الشعب']]
    .map(([k, l]) => `<button class="tab" data-tab="${k}">${l}</button>`).join('');
  $$('.tab').forEach((b) => b.addEventListener('click', () => { TAB = b.dataset.tab; draw(); }));
  await reload();
}

async function reload() {
  try { S = await rpc('admin_structure', { p_token: getToken() }); draw(); }
  catch (e) { panel.innerHTML = `<div class="form-error">${escapeHtml(e.message)}</div>`; }
}

function draw() {
  $$('.tab').forEach((b) => b.classList.toggle('on', b.dataset.tab === TAB));
  const addLabel = { faculties: 'إضافة كلية', departments: 'إضافة قسم', terms: 'إضافة فصل', courses: 'إضافة مقرر', sections: 'إضافة شعبة' }[TAB];
  let html = `<div class="head" style="margin-bottom:10px"><div class="muted" style="font-size:13px"></div>
    <button class="btn sm" id="addBtn" type="button">${addLabel}</button></div><div class="table-wrap card">`;
  if (TAB === 'faculties') html += table(['الكود', 'اسم الكلية', 'الأقسام', 'الحالة', ''], S.faculties.map((f) => [
    `<b>${escapeHtml(f.code)}</b>`, escapeHtml(f.name_ar), f.departments, stateBadge(f.is_active),
    actions('faculty', f.id, f.is_active)]));
  if (TAB === 'departments') html += table(['الكود', 'اسم القسم', 'الكلية', 'المقررات', 'الحالة', ''], S.departments.map((d) => [
    `<b>${escapeHtml(d.code)}</b>`, escapeHtml(d.name_ar),
    escapeHtml((S.faculties.find((f) => f.id === d.faculty_id) || {}).name_ar || '—'),
    d.courses, stateBadge(d.is_active), actions('department', d.id, d.is_active)]));
  if (TAB === 'terms') html += table(['الكود', 'الفصل', 'البداية', 'النهاية', 'الشعب', 'الحالة', ''], S.terms.map((t) => [
    `<b>${escapeHtml(t.code)}</b>`, escapeHtml(t.name_ar), fmtDateShort(t.starts_on), fmtDateShort(t.ends_on),
    t.sections, stateBadge(t.is_active), actions('term', t.id, t.is_active)]));
  if (TAB === 'courses') html += table(['الكود', 'المقرر', 'القسم', 'الساعات', 'الشعب', 'الحالة', ''], S.courses.map((c) => [
    `<b>${escapeHtml(c.code)}</b>`, escapeHtml(c.name_ar),
    escapeHtml(((S.departments.find((d) => d.id === c.department_id) || {}).name_ar) || '—'),
    c.credit_hours, c.sections, stateBadge(c.is_active), actions('course', c.id, c.is_active)]));
  if (TAB === 'sections') html += table(['الكود', 'المقرر', 'الفصل', 'القاعة', 'اليوم', 'الطلاب', 'المحاضرات', 'الموقع', 'الحالة', ''], S.sections.map((s) => [
    `<b>${escapeHtml(s.code)}</b>`, escapeHtml(s.course_name), escapeHtml(s.term_name || ''),
    escapeHtml(s.room || '—'), dayName(s.day_of_week),
    s.students, s.sessions,
    s.latitude ? `<span dir="ltr" data-no-i18n>${Number(s.latitude).toFixed(4)}, ${Number(s.longitude).toFixed(4)}</span> · ${s.radius_meters}م` : '<span class="muted">بدون</span>',
    stateBadge(s.is_active) + (s.open_sessions ? ' <span class="badge teal">مفتوحة</span>' : ''),
    actions('section', s.id, s.is_active)]));
  html += '</div>';
  panel.innerHTML = html;
  I18N.apply();
  $('#addBtn').addEventListener('click', () => openForm(TAB, null));
  $$('[data-edit]').forEach((b) => b.addEventListener('click', () => openForm(b.dataset.edit, Number(b.dataset.id))));
  $$('[data-arch]').forEach((b) => b.addEventListener('click', () => archive(b.dataset.arch, Number(b.dataset.id), b.dataset.act === '1')));
}

function stateBadge(a) { return a ? '<span class="badge ok">نشط</span>' : '<span class="badge muted">مؤرشف</span>'; }
function actions(entity, id, active) {
  return `<div class="row-actions">
    <button class="btn ghost sm" data-edit="${entity}" data-id="${id}" type="button">تعديل</button>
    <button class="btn ghost sm" data-arch="${entity}" data-id="${id}" data-act="${active ? 1 : 0}" type="button">${active ? 'أرشفة' : 'استعادة'}</button>
  </div>`;
}
function table(head, rows) {
  if (!rows.length) return '<div class="empty">لا توجد بيانات</div>';
  return `<table><thead><tr>${head.map((h) => `<th>${h}</th>`).join('')}</tr></thead>
    <tbody>${rows.map((r) => `<tr class="${r[r.length - 1] && /muted/.test(r[r.length - 1]) ? 'off' : ''}">${r.map((c) => `<td>${c}</td>`).join('')}</tr>`).join('')}</tbody></table>`;
}

async function archive(entity, id, currentlyActive) {
  if (currentlyActive && !confirm('أرشفة هذا العنصر؟ لن تُحذف أي بيانات، ويمكنك استعادته لاحقاً.')) return;
  try { await rpc('admin_archive', { p_token: getToken(), p_entity: entity, p_id: id, p_active: !currentlyActive }); toast(currentlyActive ? 'تمت الأرشفة' : 'تمت الاستعادة'); reload(); }
  catch (e) { toast(e.message, 'err'); }
}

/* ---------- النماذج ---------- */
function field(id, label, value = '', type = 'text', extra = '') {
  return `<div class="field"><label>${label}</label><input id="${id}" type="${type}" value="${escapeHtml(value ?? '')}" ${extra}></div>`;
}
function select(id, label, opts, value) {
  return `<div class="field"><label>${label}</label><select id="${id}">
    ${opts.map((o) => `<option value="${o.id}" ${String(o.id) === String(value) ? 'selected' : ''}>${escapeHtml(o.label)}</option>`).join('')}
  </select></div>`;
}

const PLURAL = { faculty: 'faculties', department: 'departments', term: 'terms', course: 'courses', section: 'sections' };

function openForm(entityRaw, id) {
  const entity = PLURAL[entityRaw] || entityRaw;
  const isNew = id === null;
  let title = '', body = '';
  if (entity === 'faculties') {
    const r = isNew ? {} : S.faculties.find((x) => x.id === id) || {};
    title = isNew ? 'إضافة كلية' : 'تعديل كلية';
    body = field('f_code', 'الكود (لاتيني)', r.code) + field('f_name', 'اسم الكلية', r.name_ar) + field('f_en', 'الاسم بالإنجليزية', r.name_en);
  }
  if (entity === 'departments') {
    const r = isNew ? {} : S.departments.find((x) => x.id === id) || {};
    title = isNew ? 'إضافة قسم' : 'تعديل قسم';
    body = field('d_code', 'الكود (لاتيني)', r.code) + field('d_name', 'اسم القسم', r.name_ar) +
      select('d_fac', 'الكلية', S.faculties.map((f) => ({ id: f.id, label: f.name_ar })), r.faculty_id);
  }
  if (entity === 'terms') {
    const r = isNew ? {} : S.terms.find((x) => x.id === id) || {};
    title = isNew ? 'إضافة فصل' : 'تعديل فصل';
    body = field('t_code', 'الكود (لاتيني)', r.code, 'text', 'placeholder="2027-SPRING"') +
      field('t_name', 'اسم الفصل', r.name_ar) +
      field('t_start', 'بداية الفصل', (r.starts_on || '').slice(0, 10), 'date') +
      field('t_end', 'نهاية الفصل', (r.ends_on || '').slice(0, 10), 'date');
  }
  if (entity === 'courses') {
    const r = isNew ? {} : S.courses.find((x) => x.id === id) || {};
    title = isNew ? 'إضافة مقرر' : 'تعديل مقرر';
    body = field('c_code', 'الكود (لاتيني)', r.code) + field('c_name', 'اسم المقرر', r.name_ar) +
      select('c_dep', 'القسم', S.departments.map((d) => ({ id: d.id, label: d.name_ar })), r.department_id) +
      field('c_hours', 'الساعات المعتمدة', r.credit_hours || 3, 'number', 'min="1" max="12"');
  }
  if (entity === 'sections') {
    const r = isNew ? {} : S.sections.find((x) => x.id === id) || {};
    title = isNew ? 'إضافة شعبة' : 'تعديل شعبة';
    const staffCodes = (r.staff || []).length ? '' : '';
    body = select('s_course', 'المقرر', S.courses.map((c) => ({ id: c.id, label: c.code + ' — ' + c.name_ar })), r.course_id) +
      select('s_term', 'الفصل الدراسي', S.terms.map((t) => ({ id: t.id, label: t.name_ar })), r.term_id) +
      `<div class="grid cols-2">
        ${field('s_no', 'رقم الشعبة', r.section_no || 1, 'number', 'min="1" max="99"')}
        ${field('s_room', 'القاعة', r.room)}
        ${select('s_day', 'اليوم', ['الأحد','الاثنين','الثلاثاء','الأربعاء','الخميس','الجمعة','السبت'].map((d, i) => ({ id: i, label: d })), r.day_of_week)}
        ${field('s_minutes', 'مدة المحاضرة (دقيقة)', r.session_minutes || 90, 'number', 'min="15" max="300"')}
        ${field('s_start', 'من', (r.starts_at || '').slice(0, 5), 'time')}
        ${field('s_end', 'إلى', (r.ends_at || '').slice(0, 5), 'time')}
        ${field('s_lat', 'خط العرض', r.latitude, 'text', 'placeholder="31.0341"')}
        ${field('s_lng', 'خط الطول', r.longitude, 'text', 'placeholder="30.4682"')}
        ${field('s_radius', 'نطاق الحضور (م)', r.radius_meters || 150, 'number', 'min="20" max="5000"')}
        ${field('s_warn', 'حد الإنذار %', r.absence_limit_percent ?? 10, 'number', 'min="0" max="50" step="0.5"')}
        ${field('s_block', 'حد الحرمان %', r.max_absence_percent ?? 25, 'number', 'min="0" max="100" step="0.5"')}
      </div>
      <div class="field"><label>أعضاء هيئة التدريس (أرقام مفصولة بفاصلة)</label>
        <input id="s_staff" placeholder="S-1001, S-1002" value="${escapeHtml(staffCodes)}" data-no-i18n></div>`;
  }
  sheetRoot.innerHTML = `<div class="sheet"><div class="sheet-box">
    <h3>${title}</h3>
    <form id="sheetForm">${body}
      <div id="sheetErr" class="form-error" style="display:none"></div>
      <div style="display:flex;gap:8px;margin-top:14px">
        <button class="btn" type="submit">حفظ</button>
        <button class="btn ghost" type="button" id="cancelBtn">إلغاء</button>
      </div>
    </form></div></div>`;
  I18N.apply();
  $('#cancelBtn').addEventListener('click', () => { sheetRoot.innerHTML = ''; });
  $('#sheetForm').addEventListener('submit', (ev) => { ev.preventDefault(); save(entity, id); });
}

async function save(entityRaw, id) {
  const entity = PLURAL[entityRaw] || entityRaw;
  const errEl = $('#sheetErr');
  errEl.style.display = 'none';
  const v = (k) => { const el = $('#' + k); return el ? el.value.trim() : ''; };
  const n = (k) => { const x = v(k); return x === '' ? null : Number(x); };
  try {
    if (entity === 'faculties') {
      await rpc('admin_save_faculty', { p_token: getToken(), p_id: id, p_code: v('f_code'), p_name_ar: v('f_name'), p_name_en: v('f_en') || null, p_is_active: true });
    } else if (entity === 'departments') {
      await rpc('admin_save_department', { p_token: getToken(), p_id: id, p_faculty_id: n('d_fac'), p_code: v('d_code'), p_name_ar: v('d_name'), p_name_en: null, p_is_active: true });
    } else if (entity === 'terms') {
      await rpc('admin_save_term', { p_token: getToken(), p_id: id, p_code: v('t_code'), p_name_ar: v('t_name'), p_starts_on: v('t_start') || null, p_ends_on: v('t_end') || null, p_is_active: true });
    } else if (entity === 'courses') {
      await rpc('admin_save_course', { p_token: getToken(), p_id: id, p_code: v('c_code'), p_name_ar: v('c_name'), p_department_id: n('c_dep'), p_name_en: null, p_credit_hours: n('c_hours') || 3, p_level: null, p_is_active: true });
    } else if (entity === 'sections') {
      const secId = await rpc('admin_save_section', {
        p_token: getToken(), p_id: id, p_course_id: n('s_course'), p_term_id: n('s_term'),
        p_section_no: n('s_no') || 1, p_room: v('s_room') || null, p_day_of_week: n('s_day'),
        p_starts_at: v('s_start') || null, p_ends_at: v('s_end') || null,
        p_session_minutes: n('s_minutes') || 90, p_latitude: n('s_lat'), p_longitude: n('s_lng'),
        p_radius_meters: n('s_radius') || 150, p_absence_limit: n('s_warn') ?? 10,
        p_max_absence: n('s_block') ?? 25, p_is_active: true
      });
      const codes = v('s_staff').split(',').map((x) => x.trim()).filter(Boolean);
      if (codes.length) await rpc('admin_section_staff', { p_token: getToken(), p_section_id: secId, p_staff_codes: codes });
    }
    sheetRoot.innerHTML = '';
    toast('تم الحفظ');
    reload();
  } catch (e) {
    errEl.textContent = e.message; errEl.style.display = 'block';
  }
}

init();
