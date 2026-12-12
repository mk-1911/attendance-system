/* إدارة الطلاب: إنشاء بنفس شكل التسجيل، تعديل، واستيراد Excel بمراجعة صف بصف */
const app = $('#app');
const sheetRoot = $('#sheetRoot');
let ME = null, STRUCT = null, ROWS = [], FILTER = { q: '', status: '' }, PAGE = 1, TOTAL = 0;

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
  NAV.mountShell(ME, 'students');
  await load();
}

async function load() {
  try {
    STRUCT = await rpc('admin_structure', { p_token: getToken() });
    // صفحة واحدة من الخادم: ٥٠ صفاً، ومعه العدد الكلي
    const rows = await rpc('staff_students', { p_token: getToken(), p_search: FILTER.q || null,
      p_status: FILTER.status || null, p_section_id: null,
      p_limit: 50, p_offset: (Math.max(1, PAGE) - 1) * 50 });
    ROWS = rows || [];
    TOTAL = Number((ROWS[0] && ROWS[0].total_rows) || ROWS.length);
    if (!ROWS.length && PAGE > 1) { PAGE = 1; return load(); }
    draw();
  } catch (e) {
    app.innerHTML = `<div class="form-error">${escapeHtml(e.message)}</div>`;
  }
}

function draw() {
  const govs = (STRUCT.settings && STRUCT.settings.governorates) || [];
  const pages = Math.max(1, Math.ceil(TOTAL / 50));
  const pg = Math.min(Math.max(1, PAGE), pages);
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
    <div class="card ube2540">
      <div class="card-head"><h3>الطلاب</h3>
        <span class="small muted">${arStudents(TOTAL)} · <span class="u-nowrap">صفحة ${fmtInt(pg)} من ${fmtInt(pages)}</span></span></div>
    <div class="table-wrap">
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
    </div></div>
    ${pages > 1 ? `<div class="card-pad u6377d2" dir="ltr">
      <button class="btn ghost sm" id="prevPage" ${pg <= 1 ? 'disabled' : ''}>السابق</button>
      <span class="small muted">${fmtInt(pg)} / ${fmtInt(pages)}</span>
      <button class="btn ghost sm" id="nextPage" ${pg >= pages ? 'disabled' : ''}>التالي</button>
    </div>` : ''}`;
  I18N.apply();
  const pv = $('#prevPage'), nx = $('#nextPage');
  if (pv) pv.addEventListener('click', () => { PAGE = pg - 1; load(); });
  if (nx) nx.addEventListener('click', () => { PAGE = pg + 1; load(); });
  $('#st').value = FILTER.status;
  $('#searchBtn').addEventListener('click', () => { FILTER.q = $('#q').value.trim(); FILTER.status = $('#st').value; PAGE = 1; load(); });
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

function fieldHtml(id, label, opts) {
  const o = opts || {};
  return `<div class="field" id="w_${id}">
    <label for="${id}">${label}</label>
    ${o.select ? `<select id="${id}">${o.select}</select>` : `<input id="${id}" ${o.type ? `type="${o.type}"` : ''} ${o.inputmode ? `inputmode="${o.inputmode}"` : ''} ${o.maxlength ? `maxlength="${o.maxlength}"` : ''} ${o.value !== undefined ? `value="${escapeHtml(o.value)}"` : ''} ${o.placeholder ? `placeholder="${o.placeholder}"` : ''} ${o.readonly ? 'readonly' : ''} ${o.noI18n ? 'data-no-i18n' : ''}>`}
    ${o.hint ? `<div class="hint">${o.hint}</div>` : ''}
    <div class="err hidden" id="e_${id}"></div>
  </div>`;
}
function sheetShell(title, sub, bodyHtml, actionsHtml) {
  sheetRoot.innerHTML = `<div class="sheet" role="dialog" aria-modal="true" aria-label="${escapeHtml(title)}">
    <div class="modal-bg" data-close="1"></div>
    <div class="sheet-box">
      <div class="sheet-head"><h3>${escapeHtml(title)}</h3>${sub ? `<div class="muted">${escapeHtml(sub)}</div>` : ''}</div>
      <div class="sheet-body">${bodyHtml}</div>
      <div class="sheet-foot">${actionsHtml}</div>
    </div></div>`;
  I18N.apply();
  $$('[data-close]').forEach((el) => el.addEventListener('click', closeSheet));
  const first = sheetRoot.querySelector('input:not([readonly])');
  if (first) first.focus();
}
function closeSheet() { sheetRoot.innerHTML = ''; }
function sheetErr(msg) {
  const box = $('#sheetErr');
  if (!box) return;
  box.textContent = msg;
  box.classList.toggle('hidden', !msg);
}
function clearFieldErrors() {
  $$('.field.has-error').forEach((f) => f.classList.remove('has-error'));
  $$('.err').forEach((e) => { e.classList.add('hidden'); e.textContent = ''; });
}
function markError(id, msg) {
  const w = $('#w_' + id); if (!w) return;
  w.classList.add('has-error');
  const e = $('#e_' + id); if (e) { e.textContent = msg; e.classList.remove('hidden'); }
}

function newStudent() {
  const govs = ['القاهرة','الجيزة','الإسكندرية','الدقهلية','البحر الأحمر','البحيرة','الفيوم','الغربية','الإسماعيلية','المنوفية','المنيا','القليوبية','الوادي الجديد','السويس','أسوان','أسيوط','بني سويف','بورسعيد','دمياط','الشرقية','جنوب سيناء','كفر الشيخ','مطروح','الأقصر','قنا','شمال سيناء','سوهاج'];
  const body = `
    <form id="sf" novalidate>
      <div class="sheet-group">
        <div class="sheet-group-title">البيانات الشخصية</div>
        <div class="grid cols-2">
          ${fieldHtml('f_name', 'الاسم الكامل', { maxlength: 80, placeholder: 'مثال: محمد خالد إبراهيم', hint: 'الاسم الأول واسم العائلة على الأقل' })}
          ${fieldHtml('f_phone', 'رقم الموبايل', { inputmode: 'tel', maxlength: 11, placeholder: '01xxxxxxxxx', noI18n: true, hint: '11 رقماً، يبدأ بـ 010 أو 011 أو 012 أو 015' })}
          ${fieldHtml('f_age', 'العمر', { inputmode: 'numeric', maxlength: 2, placeholder: '20', noI18n: true, hint: 'بين 15 و80' })}
          ${fieldHtml('f_gov', 'المحافظة', { select: `<option value="">— اختر —</option>${govs.map((g) => `<option>${g}</option>`).join('')}` })}
          ${fieldHtml('f_email', 'البريد الإلكتروني', { type: 'email', placeholder: 'اختياري' })}
        </div>
      </div>
      <div class="sheet-group">
        <div class="sheet-group-title">البيانات الأكاديمية</div>
        <div class="grid cols-2">
          ${fieldHtml('f_dept', 'القسم', { select: `<option value="">— بدون قسم —</option>${(STRUCT.departments||[]).map((d)=>`<option value="${d.id}">${escapeHtml(d.code)} — ${escapeHtml(d.name_ar)}</option>`).join('')}` })}
          ${fieldHtml('f_level', 'المستوى الدراسي', { select: `<option value="">— بدون —</option>${[1,2,3,4,5,6,7].map((n)=>`<option value="${n}">المستوى ${n}</option>`).join('')}` })}
        </div>
      </div>
      <div class="sheet-group">
        <div class="sheet-group-title">بيانات الدخول</div>
        <div class="grid cols-2">
          ${fieldHtml('f_pin', 'الرقم السري الأولي', { inputmode: 'numeric', maxlength: 6, placeholder: '123456', noI18n: true, hint: '6 أرقام يستخدمها الطالب لتسجيل الحضور' })}
        </div>
      </div>
      <div class="sheet-group" style="padding-bottom:16px">
        <div class="sheet-group-title">المقررات</div>
        <div class="hint" style="margin-bottom:8px">اختر مقرراً واحداً على الأقل</div>
        <div id="secBox">${sectionsCheckboxes()}</div>
      </div>
      <div id="sheetErr" class="form-error hidden"></div>
    </form>`;
  const actions = `<button class="btn" type="button" id="saveNew">حفظ الطالب</button>
    <button class="btn ghost" type="button" id="cx">إلغاء</button>`;
  sheetShell('طالب جديد', 'يُصدر النظام الرقم الجامعي تلقائياً بعد الحفظ', body, actions);
  $('#cx').addEventListener('click', closeSheet);
  $('#saveNew').addEventListener('click', async () => {
    clearFieldErrors(); sheetErr('');
    const name = $('#f_name').value.trim(), phone = $('#f_phone').value.trim();
    const pin = $('#f_pin').value.trim(), email = $('#f_email').value.trim();
    let bad = false;
    if (name.split(/\s+/).filter(Boolean).length < 2) { markError('f_name', 'اكتب الاسم الأول واسم العائلة.'); bad = true; }
    if (!/^01[0125][0-9]{8}$/.test(phone)) { markError('f_phone', 'رقم موبايل مصري من 11 رقماً.'); bad = true; }
    const age = Number($('#f_age').value || 0);
    if (!(age >= 15 && age <= 80)) { markError('f_age', 'العمر بين 15 و80.'); bad = true; }
    if (!$('#f_gov').value) { markError('f_gov', 'اختر المحافظة.'); bad = true; }
    if (email && !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) { markError('f_email', 'البريد غير صحيح.'); bad = true; }
    if (!/^[0-9]{6}$/.test(pin)) { markError('f_pin', '6 أرقام.'); bad = true; }
    const ids = $$('input[name=sec]:checked').map((c) => Number(c.value));
    if (!ids.length) { sheetErr('اختر مقرراً واحداً على الأقل.'); bad = true; }
    if (bad) return;
    const btn = $('#saveNew'); btn.disabled = true; btn.textContent = 'جارٍ الحفظ…';
    try {
      const res = await rpc('staff_create_student', {
        p_token: getToken(), p_full_name: name, p_phone: phone,
        p_age: age,
        p_email: email || null, p_governorate: $('#f_gov').value,
        p_pin: pin, p_section_ids: ids,
        p_department_id: $('#f_dept').value ? Number($('#f_dept').value) : null,
        p_level: $('#f_level').value ? Number($('#f_level').value) : null
      });
      const r = Array.isArray(res) ? res[0] : res;
      closeSheet();
      toast(`تم إنشاء الطالب — الرقم الجامعي ${r.student_no}`);
      load();
    } catch (e) { sheetErr(e.message); btn.disabled = false; btn.textContent = 'حفظ الطالب'; }
  });
}

async function editStudent(id) {
  const r = ROWS.find((x) => x.student_id === id);
  if (!r) return;
  const [first, ...rest] = String(r.full_name || '').split(' ');
  const depts = (STRUCT.departments || []).map((d) => `<option value="${d.id}" ${Number(r.department_id) === Number(d.id) ? 'selected' : ''}>${escapeHtml(d.code)} — ${escapeHtml(d.name_ar)}</option>`).join('');
  const levels = [1,2,3,4,5,6,7].map((n) => `<option value="${n}" ${Number(r.level) === n ? 'selected' : ''}>المستوى ${n}</option>`).join('');
  const body = `
    <form id="ef" novalidate>
      <div class="sheet-group" style="padding-bottom:0">
        <div class="sheet-group-title">بيانات ثابتة</div>
        <div class="grid cols-2">
          ${fieldHtml('e_number', 'الرقم الجامعي', { value: String(id), readonly: true, noI18n: true, hint: 'لا يمكن تغييره من هنا' })}
          <div class="field"><label>الحالة</label>
            <div class="readout"><span class="badge ${r.is_active ? 'ok' : 'muted'}">${r.is_active ? 'معتمد' : 'موقوف'}</span></div>
            <div class="hint">تتغيّر من صفحة الطلاب بعد المراجعة</div></div>
        </div>
      </div>
      <div class="sheet-group">
        <div class="sheet-group-title">الاسم والتواصل</div>
        <div class="grid cols-2">
          ${fieldHtml('e_first', 'الاسم الأول', { value: first || '', maxlength: 40 })}
          ${fieldHtml('e_last', 'اسم العائلة', { value: rest.join(' '), maxlength: 40 })}
          ${fieldHtml('e_phone', 'رقم الموبايل', { value: r.phone || '', inputmode: 'tel', noI18n: true })}
          ${fieldHtml('e_email', 'البريد الإلكتروني', { value: r.email || '', type: 'email' })}
        </div>
      </div>
      <div class="sheet-group">
        <div class="sheet-group-title">البيانات الأكاديمية</div>
        <div class="grid cols-2">
          ${fieldHtml('e_city', 'المحافظة / المدينة', { value: r.city || '' })}
          ${fieldHtml('e_level', 'المستوى الدراسي', { select: `<option value="">— بدون —</option>${levels}` })}
        </div>
        <div class="field"><label for="e_dept">القسم</label>
          <select id="e_dept"><option value="">— بدون تغيير —</option>${depts}</select>
          <div class="hint">اتركه فارغاً للإبقاء على القسم الحالي</div></div>
      </div>
      <div id="sheetErr" class="form-error hidden"></div>
    </form>`;
  const actions = `<button class="btn" type="button" id="saveEdit">حفظ التعديلات</button>
    <button class="btn ghost" type="button" id="cx2">إلغاء</button>
    <div style="flex:1"></div>
    <button class="btn ghost" type="button" id="resetPin">إعادة تعيين الرقم السري</button>
    <button class="btn ${r.is_active ? 'danger' : ''}" type="button" id="toggleActive">${r.is_active ? 'إيقاف الحساب' : 'تفعيل الحساب'}</button>`;
  sheetShell('تعديل بيانات الطالب', escapeHtml(r.full_name || ''), body, actions);
  $('#cx2').addEventListener('click', closeSheet);

  $('#toggleActive').addEventListener('click', async () => {
    const btn = $('#toggleActive');
    const next = !r.is_active;
    btn.disabled = true; btn.textContent = 'جارٍ التنفيذ…';
    try {
      await rpc('staff_set_student_active', { p_token: getToken(), p_student_id: id, p_active: next });
      closeSheet(); toast(next ? 'تم تفعيل الحساب' : 'تم إيقاف الحساب'); load();
    } catch (e) { sheetErr(e.message); btn.disabled = false; btn.textContent = next ? 'تفعيل الحساب' : 'إيقاف الحساب'; }
  });

  $('#resetPin').addEventListener('click', () => {
    const box = document.createElement('div');
    box.className = 'sheet';
    box.innerHTML = `<div class="modal-bg" data-close="1"></div>
      <div class="sheet-box" style="max-width:440px" role="dialog" aria-modal="true" aria-label="إعادة تعيين الرقم السري">
        <div class="sheet-head"><h3>إعادة تعيين الرقم السري</h3>
          <div class="muted">للطالب ${escapeHtml(r.full_name || '')} — الرقم الجامعي ${escapeHtml(String(id))}</div></div>
        <div class="sheet-body">
          <div class="field"><label for="newPin">الرقم السري الجديد (6 أرقام)</label>
            <input id="newPin" inputmode="numeric" maxlength="6" placeholder="مثال: 123456" data-no-i18n>
            <div class="hint">سيُلغى أي قفل على الحساب ويستطيع الطالب الدخول به فوراً</div></div>
          <div class="form-error hidden" id="pinErr"></div>
        </div>
        <div class="sheet-foot"><button class="btn" type="button" id="pinOk">تعيين الرقم السري</button>
          <button class="btn ghost" type="button" id="pinCancel">إلغاء</button></div>
      </div>`;
    document.body.appendChild(box);
    const close = () => box.remove();
    box.querySelector('[data-close]').addEventListener('click', close);
    box.querySelector('#pinCancel').addEventListener('click', close);
    const pinInput = box.querySelector('#newPin');
    pinInput.focus();
    box.querySelector('#pinOk').addEventListener('click', async () => {
      const pin = pinInput.value.trim();
      const err = box.querySelector('#pinErr');
      err.classList.add('hidden');
      if (!/^[0-9]{6}$/.test(pin)) { err.textContent = 'الرقم السري 6 أرقام.'; err.classList.remove('hidden'); return; }
      const ok = box.querySelector('#pinOk');
      ok.disabled = true; ok.textContent = 'جارٍ التعيين…';
      try {
        await rpc('staff_reset_student_pin', { p_token: getToken(), p_student_id: id, p_pin: pin });
        close(); closeSheet(); toast('تم تعيين رقم سري جديد'); load();
      } catch (e) { err.textContent = e.message; err.classList.remove('hidden'); ok.disabled = false; ok.textContent = 'تعيين الرقم السري'; }
    });
  });
  $('#saveEdit').addEventListener('click', async () => {
    clearFieldErrors(); sheetErr('');
    const fn = $('#e_first').value.trim(), ln = $('#e_last').value.trim();
    const phone = $('#e_phone').value.trim(), email = $('#e_email').value.trim();
    let bad = false;
    if (fn.length < 2) { markError('e_first', 'الاسم الأول مطلوب.'); bad = true; }
    if (ln.length < 2) { markError('e_last', 'اسم العائلة مطلوب.'); bad = true; }
    if (phone && !/^[0-9+\s-]{7,20}$/.test(phone)) { markError('e_phone', 'رقم غير صحيح.'); bad = true; }
    if (email && !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) { markError('e_email', 'البريد غير صحيح.'); bad = true; }
    if (bad) return;
    const btn = $('#saveEdit'); btn.disabled = true; btn.textContent = 'جارٍ الحفظ…';
    try {
      await rpc('staff_save_student', {
        p_token: getToken(), p_student_id: id, p_number: null,
        p_first: fn, p_last: ln,
        p_phone: phone || null, p_email: email || null,
        p_city: $('#e_city').value.trim() || null,
        p_level: $('#e_level').value ? Number($('#e_level').value) : null,
        p_department_id: $('#e_dept').value ? Number($('#e_dept').value) : null,
        p_section_id: null
      });
      closeSheet(); toast('تم حفظ بيانات الطالب'); load();
    } catch (e) { sheetErr(e.message); btn.disabled = false; btn.textContent = 'حفظ التعديلات'; }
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
