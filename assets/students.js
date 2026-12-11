/* إدارة الطلاب: إنشاء بنفس شكل التسجيل، تعديل، واستيراد Excel بمراجعة صف بصف */
const app = $('#app');
const sheetRoot = $('#sheetRoot');
let ME = null, STRUCT = null, ROWS = [], FILTER = { q: '', status: '' };

I18N.extend({
  'الطلاب': 'Students', 'إنشاء، تعديل، واستيراد من Excel': 'Create, edit and import from Excel',
  'طالب جديد': 'New student', 'استيراد من Excel': 'Import from Excel',
  'الاسم الكامل': 'Full name', 'رقم الموبايل': 'Mobile number', 'العمر': 'Age',
  'البريد الإلكتروني (اختياري)': 'Email (optional)', 'المحافظة': 'Governorate',
  'الرقم السري الأولي (6 أرقام)': 'Initial PIN (6 digits)', 'المقررات': 'Courses',
  'بحث بالاسم أو الرقم': 'Search by name or number', 'الكل': 'All',
  'معتمد': 'Approved', 'موقوف': 'Inactive',
  'تحميل الملف': 'Choose file', 'مراجعة الاستيراد': 'Review import', 'تنفيذ الاستيراد': 'Run import',
  'إلغاء': 'Cancel', 'حفظ': 'Save', 'تعديل': 'Edit',
  'ليس لديك صلاحية إدارة الطلاب.': 'You do not have permission to manage students.',
  'لا يوجد طلاب': 'No students', 'تم': 'Done', 'جديد': 'New'
});

async function init() {
  if (!getToken()) { location.replace('./index.html'); return; }
  try { const rows = await rpc('staff_me', { p_token: getToken() }); ME = rows && rows[0]; }
  catch (e) { clearSession(); location.replace('./index.html'); return; }
  if (!ME || !NAV.canSee(ME, 'students')) {
    document.body.innerHTML = NAV.deniedHtml(ME, 'students');
    return;
  }
  await load();
}

async function load() {
  try {
    STRUCT = await rpc('admin_structure', { p_token: getToken() });
    const rows = await rpc('staff_students', { p_token: getToken(), p_search: FILTER.q || null, p_status: FILTER.status || null, p_section_id: null });
    ROWS = rows || [];
    draw();
  } catch (e) {
    app.innerHTML = `<div class="form-error">${escapeHtml(e.message)}</div>`;
  }
}

function draw() {
  const govs = (STRUCT.settings && STRUCT.settings.governorates) || [];
  app.innerHTML = `
    <div class="toolbar">
      <input id="q" placeholder="بحث بالاسم أو الرقم" value="${escapeHtml(FILTER.q)}" style="min-width:220px">
      <select id="st"><option value="">الكل</option>
        <option value="approved">معتمد</option><option value="pending">قيد المراجعة</option><option value="rejected">مرفوض</option></select>
      <button class="btn ghost sm" id="searchBtn" type="button">بحث</button>
      <div style="flex:1"></div>
      <button class="btn sm" id="newBtn" type="button">طالب جديد</button>
      <button class="btn ghost sm" id="importBtn" type="button">استيراد من Excel</button>
    </div>
    <div class="card table-wrap">
      ${ROWS.length ? `<table><thead><tr>
        <th>الرقم</th><th>الاسم</th><th>الموبايل</th><th>المحافظة</th><th>المقررات</th>
        <th>الغياب</th><th>الحالة</th><th></th></tr></thead><tbody>
        ${ROWS.map((r) => `<tr>
          <td><b>${r.student_id}</b> ${r.status === 'pending' ? '<span class="badge warn">جديد</span>' : ''}</td>
          <td>${escapeHtml(r.full_name)}</td>
          <td data-no-i18n>${escapeHtml(r.phone || '—')}</td>
          <td>${escapeHtml(r.city || '—')}</td>
          <td>${r.sections}</td>
          <td>${fmtPct(r.absence_percent)}</td>
          <td>${r.is_active ? '<span class="badge ok">معتمد</span>' : '<span class="badge muted">موقوف</span>'}</td>
          <td><button class="btn ghost sm" data-edit="${r.student_id}" type="button">تعديل</button></td>
        </tr>`).join('')}</tbody></table>` : '<div class="empty">لا يوجد طلاب</div>'}
    </div>`;
  I18N.apply();
  $('#st').value = FILTER.status;
  $('#searchBtn').addEventListener('click', () => { FILTER.q = $('#q').value.trim(); FILTER.status = $('#st').value; load(); });
  $('#newBtn').addEventListener('click', () => newStudent());
  $('#importBtn').addEventListener('click', () => importSheet());
  $$('[data-edit]').forEach((b) => b.addEventListener('click', () => editStudent(Number(b.dataset.edit))));
}

function sectionsCheckboxes() {
  const groups = {};
  (STRUCT.sections || []).filter((s) => s.is_active).forEach((s) => {
    (groups[s.course_code] = groups[s.course_code] || { name: s.course_name, items: [] }).items.push(s);
  });
  return Object.keys(groups).sort().map((code) => `
    <div style="margin-bottom:8px">
      <div style="font-weight:700;font-size:13px;margin:4px 0">${escapeHtml(code)} — ${escapeHtml(groups[code].name)}</div>
      ${groups[code].items.map((s) => `<label class="sec-opt"><input type="checkbox" name="sec" value="${s.id}" data-no-i18n>
        <span>شعبة ${s.section_no}${s.room ? ' — ' + escapeHtml(s.room) : ''}</span></label>`).join('')}
    </div>`).join('');
}

function govSelect() {
  const govs = ['القاهرة','الجيزة','الإسكندرية','الدقهلية','البحر الأحمر','البحيرة','الفيوم','الغربية','الإسماعيلية','المنوفية','المنيا','القليوبية','الوادي الجديد','السويس','أسوان','أسيوط','بني سويف','بورسعيد','دمياط','الشرقية','جنوب سيناء','كفر الشيخ','مطروح','الأقصر','قنا','شمال سيناء','سوهاج'];
  return `<select id="f_gov"><option value="">— اختر المحافظة —</option>${govs.map((g) => `<option>${g}</option>`).join('')}</select>`;
}

function newStudent() {
  sheetRoot.innerHTML = `<div class="sheet"><div class="sheet-box">
    <h3 style="margin:0 0 14px">طالب جديد</h3>
    <form id="sf">
      <div class="grid cols-2">
        <div class="field"><label>الاسم الكامل</label><input id="f_name" maxlength="80"></div>
        <div class="field"><label>رقم الموبايل</label><input id="f_phone" inputmode="tel" maxlength="11" data-no-i18n placeholder="01xxxxxxxxx"></div>
        <div class="field"><label>العمر</label><input id="f_age" inputmode="numeric" maxlength="2" data-no-i18n></div>
        <div class="field"><label>البريد الإلكتروني (اختياري)</label><input id="f_email" type="email"></div>
        <div class="field"><label>المحافظة</label>${govSelect()}</div>
        <div class="field"><label>الرقم السري الأولي (6 أرقام)</label><input id="f_pin" inputmode="numeric" maxlength="6" data-no-i18n placeholder="123456"></div>
      </div>
      <div style="font-weight:700;font-size:13.5px;margin:12px 0 6px">المقررات</div>
      <div style="max-height:230px;overflow:auto;border:1px solid #eef2f5;border-radius:12px;padding:8px 12px">${sectionsCheckboxes()}</div>
      <div id="f_err" class="form-error" style="display:none"></div>
      <div style="display:flex;gap:8px;margin-top:14px">
        <button class="btn" type="submit">حفظ</button>
        <button class="btn ghost" type="button" id="cx">إلغاء</button>
      </div>
    </form></div></div>`;
  I18N.apply();
  $('#cx').addEventListener('click', () => { sheetRoot.innerHTML = ''; });
  $('#sf').addEventListener('submit', async (ev) => {
    ev.preventDefault();
    const err = $('#f_err'); err.style.display = 'none';
    const ids = $$('input[name=sec]:checked').map((c) => Number(c.value));
    try {
      const res = await rpc('staff_create_student', {
        p_token: getToken(), p_full_name: $('#f_name').value.trim(), p_phone: $('#f_phone').value.trim(),
        p_age: Number($('#f_age').value || 0), p_email: $('#f_email').value.trim() || null,
        p_governorate: $('#f_gov').value, p_pin: $('#f_pin').value.trim(), p_section_ids: ids
      });
      const r = Array.isArray(res) ? res[0] : res;
      sheetRoot.innerHTML = '';
      toast(`تم إنشاء الطالب — الرقم الجامعي ${r.student_no}`);
      load();
    } catch (e) { err.textContent = e.message; err.style.display = 'block'; }
  });
}

async function editStudent(id) {
  const r = ROWS.find((x) => x.student_id === id);
  if (!r) return;
  const [first, ...rest] = String(r.full_name || '').split(' ');
  sheetRoot.innerHTML = `<div class="sheet"><div class="sheet-box">
    <h3 style="margin:0 0 14px">تعديل طالب — ${id}</h3>
    <form id="ef">
      <div class="grid cols-2">
        <div class="field"><label>الاسم الأول</label><input id="e_first" value="${escapeHtml(first || '')}"></div>
        <div class="field"><label>اسم العائلة</label><input id="e_last" value="${escapeHtml(rest.join(' '))}"></div>
        <div class="field"><label>رقم الموبايل</label><input id="e_phone" value="${escapeHtml(r.phone || '')}" data-no-i18n></div>
        <div class="field"><label>البريد الإلكتروني</label><input id="e_email" value="${escapeHtml(r.email || '')}"></div>
      </div>
      <div id="e_err" class="form-error" style="display:none"></div>
      <div style="display:flex;gap:8px;margin-top:14px">
        <button class="btn" type="submit">حفظ</button>
        <button class="btn ghost" type="button" id="cx2">إلغاء</button>
      </div>
    </form></div></div>`;
  I18N.apply();
  $('#cx2').addEventListener('click', () => { sheetRoot.innerHTML = ''; });
  $('#ef').addEventListener('submit', async (ev) => {
    ev.preventDefault();
    const err = $('#e_err'); err.style.display = 'none';
    try {
      await rpc('staff_save_student', {
        p_token: getToken(), p_student_id: id, p_number: null,
        p_first: $('#e_first').value.trim(), p_last: $('#e_last').value.trim(),
        p_phone: $('#e_phone').value.trim() || null, p_email: $('#e_email').value.trim() || null,
        p_city: r.city || null, p_level: r.level ?? null, p_department_id: null, p_section_id: null
      });
      sheetRoot.innerHTML = ''; toast('تم الحفظ'); load();
    } catch (e) { err.textContent = e.message; err.style.display = 'block'; }
  });
}

/* ---------- الاستيراد ---------- */
function importSheet() {
  sheetRoot.innerHTML = `<div class="sheet"><div class="sheet-box">
    <h3 style="margin:0 0 6px">استيراد من Excel</h3>
    <div class="muted" style="font-size:12.5px;margin-bottom:12px">
      الأعمدة: <b>name</b> (أو first/last) · <b>number</b> (اختياري) · <b>section_code</b> · <b>phone</b> · <b>email</b> · <b>level</b>
    </div>
    <input type="file" id="file" accept=".xlsx,.xls,.csv" data-no-i18n>
    <div id="preview" style="margin-top:14px"></div>
    <div style="display:flex;gap:8px;margin-top:14px">
      <button class="btn ghost" type="button" id="cx3">إلغاء</button>
    </div>
  </div></div>`;
  I18N.apply();
  $('#cx3').addEventListener('click', () => { sheetRoot.innerHTML = ''; });
  $('#file').addEventListener('change', async (ev) => {
    const f = ev.target.files[0]; if (!f) return;
    try {
      const buf = await f.arrayBuffer();
      const wb = XLSX.read(buf, { type: 'array' });
      const ws = wb.Sheets[wb.SheetNames[0]];
      const json = XLSX.utils.sheet_to_json(ws, { defval: '' });
      ROWS_IMPORT(json);
    } catch (e) { $('#preview').innerHTML = `<div class="form-error">تعذّر قراءة الملف: ${escapeHtml(e.message)}</div>`; }
  });
}

function ROWS_IMPORT(json) {
  const rows = json.map((r) => ({
    name: String(r.name || r['الاسم'] || '').trim(),
    first: String(r.first || '').trim(),
    last: String(r.last || '').trim(),
    number: String(r.number || r['الرقم'] || '').trim(),
    section_code: String(r.section_code || r['الشعبة'] || '').trim(),
    phone: String(r.phone || r['الموبايل'] || '').trim(),
    email: String(r.email || r['البريد'] || '').trim(),
    level: String(r.level || '').trim()
  }));
  const check = rows.map((r, i) => {
    const nm = r.first && r.last ? `${r.first} ${r.last}` : r.name;
    const parts = nm.split(/\s+/).filter(Boolean);
    if (parts.length < 2) return { ...r, row: i + 1, ok: false, why: 'الاسم غير مكتمل' };
    if (r.number && !/^[0-9]{1,10}$/.test(r.number)) return { ...r, row: i + 1, ok: false, why: 'الرقم الجامعي غير رقمي' };
    if (r.phone && !/^01[0125][0-9]{8}$/.test(r.phone)) return { ...r, row: i + 1, ok: false, why: 'رقم الموبايل غير صحيح' };
    if (r.email && !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(r.email)) return { ...r, row: i + 1, ok: false, why: 'البريد غير صحيح' };
    if (!r.section_code) return { ...r, row: i + 1, ok: false, why: 'كود الشعبة مطلوب' };
    return { ...r, row: i + 1, ok: true, why: '' };
  });
  const okCount = check.filter((r) => r.ok).length;
  $('#preview').innerHTML = `
    <div style="font-weight:700;font-size:13.5px;margin-bottom:8px">مراجعة ${check.length} صف — ${okCount} جاهز، ${check.length - okCount} به خطأ</div>
    <div class="table-wrap" style="max-height:260px;overflow:auto"><table>
      <thead><tr><th>#</th><th>الاسم</th><th>الرقم</th><th>الشعبة</th><th>الحالة</th></tr></thead>
      <tbody>${check.map((r) => `<tr>
        <td>${r.row}</td><td>${escapeHtml(r.first && r.last ? r.first + ' ' + r.last : r.name)}</td>
        <td data-no-i18n>${escapeHtml(r.number || 'تلقائي')}</td><td>${escapeHtml(r.section_code)}</td>
        <td>${r.ok ? '<span class="badge ok">جاهز</span>' : `<span class="badge bad">${escapeHtml(r.why)}</span>`}</td>
      </tr>`).join('')}</tbody></table></div>
    <button class="btn" id="runImport" style="margin-top:12px" ${okCount ? '' : 'disabled'}>تنفيذ الاستيراد (${okCount})</button>`;
  I18N.apply();
  const btn = $('#runImport');
  if (btn) btn.addEventListener('click', () => runImport(check.filter((r) => r.ok)));
}

async function runImport(rows) {
  const payload = rows.map((r) => ({
    name: r.first && r.last ? `${r.first} ${r.last}` : r.name,
    number: r.number || '', section_code: r.section_code,
    phone: r.phone || '', email: r.email || '', level: r.level || ''
  }));
  const btn = $('#runImport');
  btn.disabled = true; btn.textContent = 'جارٍ الاستيراد…';
  try {
    const res = await rpc('staff_import_students', { p_token: getToken(), p_rows: payload });
    const results = res || [];
    const okN = results.filter((x) => x.ok).length;
    $('#preview').innerHTML = `
      <div style="font-weight:700;font-size:13.5px;margin:10px 0 8px">النتيجة: ${okN} ناجح، ${results.length - okN} مرفوض</div>
      <div class="table-wrap" style="max-height:260px;overflow:auto"><table>
        <thead><tr><th>#</th><th>النتيجة</th><th>التفصيل</th></tr></thead>
        <tbody>${results.map((x) => `<tr><td>${x.row_no}</td>
          <td>${x.ok ? '<span class="badge ok">تم</span>' : '<span class="badge bad">مرفوض</span>'}</td>
          <td>${escapeHtml(x.message || '')}${x.ok && x.new_id ? ' — رقم ' + x.new_id : ''}</td></tr>`).join('')}</tbody></table></div>
      <button class="btn ghost" id="closeImp" style="margin-top:12px">إغلاق</button>`;
    I18N.apply();
    $('#closeImp').addEventListener('click', () => { sheetRoot.innerHTML = ''; load(); });
  } catch (e) {
    btn.disabled = false; btn.textContent = 'تنفيذ الاستيراد';
    toast(e.message, 'err');
  }
}

init();
