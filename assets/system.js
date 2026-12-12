/* ============================================================
   حسابات النظام — لمدير النظام وحده
   ============================================================ */
const stateS = { token: '', me: null, admins: [], settings: null,
  sections: [], qrSection: null, qrDate: '', qrSession: null, qrTimer: null, rosterTimer: null };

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
    stateS.token = r.token;
    const me = await rpc('staff_me', { p_token: r.token });
    stateS.me = me[0];
    if (!stateS.me.is_system_admin) throw new Error('هذا الحساب ليس مدير نظام.');
    enterApp();
  } catch (e2) {
    err.textContent = /مدير نظام/.test(e2.message) ? 'هذا الحساب ليس مدير نظام.' : e2.message;
    err.classList.remove('hidden');
    if (/مدير نظام/.test(e2.message)) clearSession();
  } finally {
    btn.disabled = false; btn.textContent = 'دخول';
  }
});

function denied(me) {
  $('#loginState').classList.add('hidden');
  $('#appState').classList.add('hidden');
  document.body.insertAdjacentHTML('beforeend', NAV.deniedHtml(me, 'system'));
}

async function enterApp() {
  NAV.mountShell(stateS.me, 'system');
  $('#loginState').classList.add('hidden');
  $('#appState').classList.remove('hidden');
  const me = stateS.me || {};
  $('#userName').textContent = me.full_name || '—';
  $('#userInitials').textContent = initials(me.full_name);
  await load();
}

$('#logoutBtn').addEventListener('click', async () => {
  try { await rpc('staff_logout', { p_token: stateS.token }); } catch (e) {}
  clearSession(); location.reload();
});
$('#menuBtn').addEventListener('click', () => {
  $('#sidebar').classList.add('open');
  const scrim = document.createElement('div');
  scrim.className = 'scrim'; scrim.id = 'scrim';
  scrim.addEventListener('click', () => { $('#sidebar').classList.remove('open'); scrim.remove(); });
  document.body.appendChild(scrim);
});

async function load() {
  const content = $('#content');
  try {
    stateS.admins = await rpc('system_admins', { p_token: stateS.token });
    const st = await rpc('system_settings_get', { p_token: stateS.token });
    stateS.settings = (st && st[0]) || { institution_name_ar: '', institution_name_en: '' };
    try { stateS.sections = await rpc('staff_sections', { p_token: stateS.token }); }
    catch (e) { stateS.sections = []; }
  } catch (e) {
    content.innerHTML = `<div class="card card-pad u3582a1">${escapeHtml(e.message)}</div>`;
    return;
  }
  render();
}

function fieldRow(id, label, value, opts) {
  const o = opts || {};
  return `<div class="field"><label for="${id}">${label}</label>
    <input id="${id}" value="${escapeHtml(value == null ? '' : value)}" ${o.type ? `type="${o.type}"` : ''}
      ${o.dir ? `dir="${o.dir}"` : ''} ${o.ph ? `placeholder="${escapeHtml(o.ph)}"` : ''}></div>`;
}

function render() {
  const active = stateS.admins.filter((a) => a.is_active).length;
  const me = stateS.me || {};
  const st = stateS.settings || {};
  const rows = stateS.admins.map((a) => `
    <div class="admin-row">
      <span class="admin-code" dir="ltr">${escapeHtml(a.staff_code)}</span>
      <div class="u810bec">
        <div class="admin-name">${escapeHtml(a.full_name)}</div>
        <div class="t-sub">${a.last_login_at ? 'آخر دخول ' + fmtDate(a.last_login_at) + ' · ' + fmtTime(a.last_login_at) : 'لم يسجّل الدخول بعد'}</div>
      </div>
      ${a.is_active ? '<span class="badge ok">مفعّل</span>' : '<span class="badge muted">موقوف</span>'}
      <button class="btn ghost sm" data-edit="${a.staff_id}">تعديل البيانات</button>
      <button class="btn ghost sm" data-rotate="${a.staff_id}">تغيير كلمة المرور</button>
      ${a.is_active
        ? `<button class="btn ghost sm" data-off="${a.staff_id}" ${active <= 1 ? 'disabled title="آخر حساب فعّال لا يمكن إيقافه"' : ''}>إيقاف</button>`
        : `<button class="btn ghost sm" data-on="${a.staff_id}">تفعيل</button>`}
    </div>`).join('');

  $('#content').innerHTML = `
    <div class="card card-pad ube2540">
      <div class="ue4f0ba"><h2>حسابي</h2><span class="badge teal">${escapeHtml(me.staff_code || '')}</span></div>
      <p class="small muted">بياناتك كما تظهر في شاشات النظام وسجل التدقيق. الرقم الوظيفي هو ما تدخل به.</p>
      <div class="settings-grid">
        ${fieldRow('me_name', 'الاسم الكامل', me.full_name)}
        ${fieldRow('me_code', 'الرقم الوظيفي', me.staff_code, { dir: 'ltr' })}
        ${fieldRow('me_title', 'الصفة العلمية', me.academic_title, { ph: 'أستاذ / مدرس / معيد' })}
        ${fieldRow('me_email', 'البريد الإلكتروني', me.email, { type: 'email', dir: 'ltr', ph: 'name@example.com' })}
        ${fieldRow('me_phone', 'الهاتف (اختياري)', me.phone, { dir: 'ltr', ph: '01xxxxxxxxx' })}
      </div>
      <div id="meErr" class="form-error hidden"></div>
      <div class="u1d7326"><button class="btn" id="saveMe" type="button">حفظ بياناتي</button></div>
    </div>

    <div class="card card-pad ube2540">
      <div class="ue4f0ba"><h2>هوية النظام</h2></div>
      <p class="small muted">اسم الجامعة يظهر تحت Hudoori في شريط الدخول والقائمة الجانبية. Hudoori يبقى اسم المنتج.</p>
      <div class="settings-grid">
        ${fieldRow('inst_ar', 'اسم الجامعة بالعربية', st.institution_name_ar)}
        ${fieldRow('inst_en', 'اسم الجامعة بالإنجليزية', st.institution_name_en, { dir: 'ltr' })}
      </div>
      <div id="instErr" class="form-error hidden"></div>
      <div class="u1d7326"><button class="btn" id="saveInst" type="button">حفظ هوية النظام</button></div>
    </div>

    <div class="card card-pad u617963">
      <div class="ue4f0ba">
        <h2>حسابات مديري النظام</h2>
        <span class="badge teal">${fmtInt(stateS.admins.length)} حساب</span>
        <span class="badge ${active > 1 ? 'ok' : 'warn'}">${fmtInt(active)} فعّال</span>
      </div>
      <p class="small muted">هذان الحسابان لا يظهران في دليل الموظفين لأي حساب آخر، ولا يستطيع حساب شؤون الطلاب رؤيتهما أو تعديلهما أو تغيير كلمة مرورهما. لا يمكن إيقاف آخر حساب فعّال حتى لا يُقفل النظام.</p>
      <div class="u5371db">${rows}</div>
    </div>
    ${qrCard()}

    <div class="card card-pad">
      <h3 class="u2937bf">ماذا يُسجَّل؟</h3>
      <p class="small muted">كل إجراء من هذه الحسابات يظهر في سجل التدقيق موسوماً «مدير نظام»، بما في ذلك تغيير كلمة مرور أو تعطيل حساب.
        <a href="./audit.html" class="u83e448">افتح سجل التدقيق ←</a></p>
    </div>`;

  
$('#saveMe').addEventListener('click', saveMe);
  $('#saveInst').addEventListener('click', saveInst);
  mountQr();
  $$('[data-edit]').forEach((b) => b.addEventListener('click', () => editSheet(Number(b.dataset.edit))));
  $$('[data-rotate]').forEach((b) => b.addEventListener('click', () => rotateSheet(Number(b.dataset.rotate))));
  $$('[data-off]').forEach((b) => b.addEventListener('click', () => setFlag(Number(b.dataset.off), false)));
  $$('[data-on]').forEach((b) => b.addEventListener('click', () => setFlag(Number(b.dataset.on), true)));
  I18N.apply();
}

function showErr(id, msg) {
  const el = $(id);
  el.textContent = msg;
  el.classList.remove('hidden');
}

async function saveMe() {
  const btn = $('#saveMe');
  $('#meErr').classList.add('hidden');
  btn.disabled = true; btn.textContent = 'جاري الحفظ...';
  try {
    const rows = await rpc('staff_self_update', {
      p_token: stateS.token,
      p_full_name: $('#me_name').value.trim(),
      p_staff_code: $('#me_code').value.trim(),
      p_academic_title: $('#me_title').value.trim(),
      p_email: $('#me_email').value.trim(),
      p_phone: $('#me_phone').value.trim()
    });
    const r = (rows && rows[0]) || {};
    stateS.me = Object.assign({}, stateS.me, r);
    if (getStaff()) saveSession(stateS.token, Object.assign({}, getStaff(), { full_name: r.full_name, staff_code: r.staff_code }));
    NAV.mountShell(stateS.me, 'system');
    toast('تم حفظ بياناتك.', 'ok');
    load();
  } catch (e) {
    showErr('#meErr', e.message);
  } finally {
    btn.disabled = false; btn.textContent = 'حفظ بياناتي';
  }
}

async function saveInst() {
  const btn = $('#saveInst');
  $('#instErr').classList.add('hidden');
  btn.disabled = true; btn.textContent = 'جاري الحفظ...';
  try {
    const rows = await rpc('system_settings_save', {
      p_token: stateS.token,
      p_name_ar: $('#inst_ar').value.trim(),
      p_name_en: $('#inst_en').value.trim()
    });
    stateS.settings = (rows && rows[0]) || stateS.settings;
    try { localStorage.setItem('inst_name', stateS.settings.institution_name_ar || ''); } catch (e) {}
    const bi = document.querySelector('.brand-inst');
    if (bi) bi.textContent = stateS.settings.institution_name_ar || '';
    toast('تم حفظ هوية النظام.', 'ok');
    load();
  } catch (e) {
    showErr('#instErr', e.message);
  } finally {
    btn.disabled = false; btn.textContent = 'حفظ هوية النظام';
  }
}

function editSheet(staffId) {
  const a = stateS.admins.find((x) => x.staff_id === staffId) || {};
  const root = $('#modalRoot');
  root.innerHTML = `<div class="modal-bg"><div class="sheet-box">
    <h3>تعديل بيانات ${escapeHtml(a.full_name || '')}</h3>
    <p class="small muted ua7409f">الاسم والرقم الوظيفي والبريد يخضعون لنفس التحقق المطبَّق على حسابك.</p>
    <form id="edForm">
      <div class="field"><label>الاسم الكامل</label><input id="ed_name" value="${escapeHtml(a.full_name || '')}"></div>
      <div class="field"><label>الرقم الوظيفي</label><input id="ed_code" dir="ltr" value="${escapeHtml(a.staff_code || '')}"></div>
      <div class="field"><label>الصفة العلمية</label><input id="ed_title" value="${escapeHtml(a.academic_title || '')}" placeholder="مدير النظام"></div>
      <div class="field"><label>البريد الإلكتروني</label><input id="ed_email" dir="ltr" value="${escapeHtml(a.email || '')}" placeholder="name@example.com"></div>
      <div class="field"><label>الهاتف (اختياري)</label><input id="ed_phone" dir="ltr" value="${escapeHtml(a.phone || '')}"></div>
      <div id="edErr" class="form-error hidden"></div>
      <div class="u1d7326">
        <button class="btn" type="submit">حفظ</button>
        <button class="btn ghost" type="button" id="edCancel">إلغاء</button>
      </div>
    </form></div></div>`;
  $('#edCancel').addEventListener('click', () => { root.innerHTML = ''; });
  $('#edForm').addEventListener('submit', async (e) => {
    e.preventDefault();
    const btn = e.target.querySelector('button[type="submit"]');
    $('#edErr').classList.add('hidden');
    btn.disabled = true;
    try {
      await rpc('staff_update_account', {
        p_token: stateS.token, p_staff_id: staffId,
        p_full_name: $('#ed_name').value.trim(),
        p_staff_code: $('#ed_code').value.trim(),
        p_academic_title: $('#ed_title').value.trim(),
        p_email: $('#ed_email').value.trim(),
        p_phone: $('#ed_phone').value.trim()
      });
      root.innerHTML = '';
      toast('تم حفظ بيانات الحساب.', 'ok');
      if (staffId === (stateS.me || {}).staff_id) {
        const me = await rpc('staff_me', { p_token: stateS.token });
        stateS.me = me[0];
        NAV.mountShell(stateS.me, 'system');
      }
      load();
    } catch (e2) {
      showErr('#edErr', e2.message);
    } finally {
      btn.disabled = false;
    }
  });
}

function rotateSheet(staffId) {
  const a = stateS.admins.find((x) => x.staff_id === staffId) || {};
  const root = $('#modalRoot');
  root.innerHTML = `<div class="modal-bg"><div class="sheet-box">
    <h3>تغيير كلمة مرور ${escapeHtml(a.full_name || '')}</h3>
    <p class="small muted ua7409f">10 أحرف على الأقل. كل جلسات هذا الحساب ستُغلق فوراً.</p>
    <form id="rotForm">
      <div class="field"><label>كلمة المرور الجديدة</label><input type="password" id="np" autocomplete="new-password" required></div>
      <div class="field"><label>تأكيدها</label><input type="password" id="np2" autocomplete="new-password" required></div>
      <div id="rotErr" class="form-error hidden"></div>
      <div class="u1d7326">
        <button class="btn" type="submit">حفظ</button>
        <button class="btn ghost" type="button" id="rotCancel">إلغاء</button>
      </div>
    </form></div></div>`;
  $('#rotCancel').addEventListener('click', () => { root.innerHTML = ''; });
  $('#rotForm').addEventListener('submit', async (e) => {
    e.preventDefault();
    const p1 = $('#np').value, p2 = $('#np2').value;
    const err = $('#rotErr');
    if (p1.length < 10) { err.textContent = 'كلمة المرور قصيرة: 10 أحرف على الأقل.'; err.classList.remove('hidden'); return; }
    if (p1 !== p2) { err.textContent = 'الكلمتان غير متطابقتين.'; err.classList.remove('hidden'); return; }
    try {
      await rpc('system_admin_rotate', { p_token: stateS.token, p_staff_id: staffId, p_new_password: p1 });
      root.innerHTML = '';
      toast('تم تغيير كلمة المرور وإغلاق جلسات الحساب.', 'ok');
      if (staffId === (stateS.me || {}).staff_id) {
        setTimeout(() => { clearSession(); location.reload(); }, 1200);
      } else {
        load();
      }
    } catch (e2) {
      err.textContent = e2.message; err.classList.remove('hidden');
    }
  });
}

async function setFlag(staffId, enabled) {
  try {
    await rpc('system_admin_set', { p_token: stateS.token, p_staff_id: staffId, p_enabled: enabled });
    toast(enabled ? 'تم تفعيل الصفة.' : 'تم إيقاف الصفة.', 'ok');
    load();
  } catch (e) {
    toast(e.message, 'bad');
  }
}

(async function resume() {
  const t = getToken();
  if (!t) return;
  try {
    const me = await rpc('staff_me', { p_token: t });
    stateS.token = t; stateS.me = me[0];
    if (!NAV.canSee(me[0], 'system')) return denied(me[0]);
    enterApp();
  } catch (e) { clearSession(); }
})();

/* ---------------- محاضرة ورمز الحضور (مدير النظام) ---------------- */
function qrToday() {
  const d = new Date();
  const p = (n) => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}`;
}

function emptyNote(title, sub, icon) {
  return `<div class="empty"><div class="empty-ico ub5ef88">${icon || '📋'}</div>
    <div class="u6c7b2a">${escapeHtml(title)}</div>
    <div class="small">${escapeHtml(sub || '')}</div></div>`;
}

function qrCard() {
  const secs = stateS.sections || [];
  const chosen = stateS.qrSection != null ? String(stateS.qrSection) : '';
  const opts = secs.map((s) => {
    const lbl = `${s.course_code} — شعبة ${fmtInt(s.section_no)} · ${s.course_name}`;
    return `<option value="${s.section_id}" ${String(s.section_id) === chosen ? 'selected' : ''}>${escapeHtml(lbl)}</option>`;
  }).join('');
  return `
    <div class="card card-pad ube2540">
      <div class="ue4f0ba">
        <h2>محاضرة ورمز الحضور</h2>
        ${stateS.qrSession ? '<span class="badge teal">جلسة مفتوحة</span>' : ''}
      </div>
      <p class="small muted">اختر الشعبة وتاريخ المحاضرة ثم افتحها. الرمز حيّ ويتغيّر كل نصف دقيقة، ويظهر بجانبه من سجّل حضوره. يُغلق الرمز مع المحاضرة.</p>
      ${secs.length ? `
      <div class="settings-grid">
        <div class="field"><label for="qrSection">الشعبة</label>
          <select id="qrSection">${opts}</select></div>
        <div class="field"><label for="qrDate">تاريخ المحاضرة</label>
          <input type="date" id="qrDate" dir="ltr" value="${escapeHtml(stateS.qrDate || qrToday())}"></div>
      </div>
      <div id="qrErr" class="form-error hidden"></div>
      <div class="u1d7326"><button class="btn" id="qrOpen" type="button">فتح المحاضرة وعرض الرمز</button></div>
      ` : emptyNote('لا توجد شعب فعّالة بعد', 'أضف الكليات والأقسام والمقررات والشعب من صفحة الهيكل الأكاديمي، ثم ارجع إلى هنا.', '🗓️')}
      <div id="qrLive"></div>
    </div>`;
}

async function mountQr() {
  if (stateS.rosterTimer) { clearInterval(stateS.rosterTimer); stateS.rosterTimer = null; }
  const live = $('#qrLive');
  if (!live) return;
  if (!stateS.qrSession) { live.innerHTML = ''; stopQrLoop(); return; }

  /* لا نستخدم staff_session هنا: تشترط إسناد الشعبة للعضو، ومدير النظام ليس مسنداً إليها.
     بيانات الشعبة تأتي من staff_sections، والحالة من جلسة الشعبة المفتوحة. */
  const sec = (stateS.sections || []).find((x) => String(x.section_id) === String(stateS.qrSection)) || null;
  const isOpen = !!(sec && String(sec.open_session_id || '') === String(stateS.qrSession));
  let roster = [];
  try {
    roster = await rpc('staff_session_roster', { p_token: stateS.token, p_session_id: Number(stateS.qrSession) });
  } catch (e) {
    live.innerHTML = `<div class="form-error u617963">${escapeHtml(e.message)}</div>`;
    return;
  }
  const qr = isOpen ? await liveQr(stateS.token, stateS.qrSession) : { img: '', url: '', hint: '' };
  const present = roster.filter((r) => r.status === 'present' || r.status === 'late').length;
  const absent = roster.filter((r) => r.status === 'absent').length;
  const title = sec ? `${sec.course_code} — شعبة ${fmtInt(sec.section_no)}` : 'المحاضرة';

  live.innerHTML = `
    <div class="qr-layout">
      <section class="qr-panel">
        ${isOpen ? `
          <div class="qr-box" id="qrBox">${qr.img ? `<img src="${qr.img}" alt="QR">` : '<div class="small muted u64f1f1">تعذّر توليد الرمز</div>'}</div>
          <div class="small muted" id="qrHint">${escapeHtml(qr.hint)}</div>
          <div class="qr-token-row">
            <span class="qr-token" id="qrUrl" title="${escapeHtml(qr.url)}">${escapeHtml(qr.url)}</span>
            <button class="btn ghost sm qr-copy" id="qrCopy" type="button" data-url="${escapeHtml(qr.url)}">نسخ الرابط</button>
          </div>
          <div class="qr-bar-wrap"><div id="qrBar" class="qr-bar"></div></div>` : `
          <div class="qr-off">
            <div class="qr-off-ico">${iconShield()}</div>
            <div class="u6c7b2a">أُغلقت المحاضرة</div>
            <div class="small">الرمز يتوقف عند الإغلاق. لفتح محاضرة جديدة اختر الشعبة والتاريخ أعلاه.</div>
          </div>`}
        <div class="qr-counts">
          <div><div class="qr-num">${fmtInt(present)}</div><div class="tiny muted">حاضر</div></div>
          <div><div class="qr-num qr-num-bad">${fmtInt(absent)}</div><div class="tiny muted">غائب</div></div>
          <div><div class="qr-num">${fmtInt(roster.length)}</div><div class="tiny muted">في الشعبة</div></div>
        </div>
        ${isOpen ? `<button class="btn dark block ua18ac8" id="qrClose" type="button">إغلاق المحاضرة وتسجيل الغياب</button>` : ''}
      </section>
      <section class="roster-panel">
        <div class="card-head">
          <div><h3>${escapeHtml(title)}</h3>
            <div class="small muted">${escapeHtml(sec ? sec.course_name : '')} · ${escapeHtml(sec && sec.room ? sec.room : 'بدون قاعة')} · ${escapeHtml(stateS.qrDate || '')}</div></div>
        </div>
        ${roster.length ? `<div class="table-wrap"><table>
          <thead><tr><th>الطالب</th><th>الحالة</th><th class="hide-sm">التوقيت</th></tr></thead>
          <tbody>${roster.map(qrRow).join('')}</tbody>
        </table></div>` : emptyNote('لا طلاب مسجّلين في هذه الشعبة', 'سجّل الطلاب في الشعبة من صفحة الطلاب، ثم افتح المحاضرة مرة أخرى.', '👥')}
      </section>
    </div>`;

  if (isOpen) {
    startQrLoop(stateS.token, Number(stateS.qrSession));
    const cb = $('#qrClose');
    if (cb) cb.addEventListener('click', closeQrSession);
    stateS.rosterTimer = setInterval(refreshQrRoster, 12000);
  }
}

function iconShield() {
  return '<svg width="26" height="26" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M12 2l8 4v6c0 5-3.5 8-8 10-4.5-2-8-5-8-10V6z"/><path d="m9 12 2 2 4-4"/></svg>';
}

function qrRow(r) {
  const badge = r.status === 'present' ? '<span class="badge ok">حاضر</span>'
    : r.status === 'late' ? '<span class="badge warn">متأخر</span>'
    : r.status === 'absent' ? '<span class="badge bad">غائب</span>'
    : r.status === 'excused' ? '<span class="badge blue">بعذر</span>'
    : '<span class="badge muted">لم يسجّل</span>';
  return `<tr>
    <td><div class="t-name">${escapeHtml(r.full_name)}</div>
      <div class="t-sub">${fmtId(r.student_id)} · غياب ${fmtInt(r.absences)}/${fmtInt(r.sessions_held)}</div></td>
    <td>${badge}</td>
    <td class="num small hide-sm">${r.checked_in_at ? fmtTime(r.checked_in_at) : '—'}</td>
  </tr>`;
}

async function refreshQrRoster() {
  if (!stateS.qrSession) return;
  try {
    const roster = await rpc('staff_session_roster', { p_token: stateS.token, p_session_id: Number(stateS.qrSession) });
    const body = document.querySelector('.roster-panel tbody');
    if (body) body.innerHTML = roster.map(qrRow).join('');
    const counts = document.querySelectorAll('.qr-counts .qr-num');
    if (counts.length === 3) {
      counts[0].textContent = fmtInt(roster.filter((r) => r.status === 'present').length);
      counts[1].textContent = fmtInt(roster.filter((r) => r.status === 'absent').length);
      counts[2].textContent = fmtInt(roster.length);
    }
  } catch (e) { /* تجاهل */ }
}

async function openQrSession() {
  const btn = $('#qrOpen');
  const sel = $('#qrSection');
  const dateEl = $('#qrDate');
  const err = $('#qrErr');
  if (!sel) return;
  err.classList.add('hidden');
  btn.disabled = true; btn.textContent = 'جاري الفتح...';
  try {
    const rows = await rpc('staff_open_session', {
      p_token: stateS.token,
      p_section_id: Number(sel.value),
      p_topic: null,
      p_date: dateEl && dateEl.value ? dateEl.value : null
    });
    const row = rows && rows[0];
    if (!row) throw new Error('تعذّر فتح المحاضرة.');
    stateS.qrSession = row.session_id;
    stateS.qrSection = Number(sel.value);
    stateS.qrDate = dateEl ? dateEl.value : qrToday();
    toast('فُتحت المحاضرة. اعرض الرمز على الطلاب.', 'ok');
    await load();
  } catch (e) {
    err.className = 'form-error'; err.textContent = e.message;
    btn.disabled = false; btn.textContent = 'فتح المحاضرة وعرض الرمز';
  }
}

async function closeQrSession() {
  const btn = $('#qrClose');
  if (btn) { btn.disabled = true; btn.textContent = 'جاري الإغلاق...'; }
  try {
    await rpc('staff_close_session', { p_token: stateS.token, p_session_id: Number(stateS.qrSession) });
    toast('أُغلقت المحاضرة وسُجّل الغائبون.', 'ok');
    stopQrLoop();
    if (stateS.rosterTimer) { clearInterval(stateS.rosterTimer); stateS.rosterTimer = null; }
    await load();
  } catch (e) {
    if (btn) { btn.disabled = false; btn.textContent = 'إغلاق المحاضرة وتسجيل الغياب'; }
    toast(e.message, 'bad');
  }
}

document.addEventListener('click', async (ev) => {
  if (ev.target.closest('#qrOpen')) { openQrSession(); return; }
  const cp = ev.target.closest('#qrCopy');
  if (cp) {
    const url = cp.getAttribute('data-url') || '';
    try {
      if (navigator.clipboard && navigator.clipboard.writeText) await navigator.clipboard.writeText(url);
      else {
        const ta = document.createElement('textarea');
        ta.value = url; ta.setAttribute('readonly', '');
        ta.style.position = 'fixed'; ta.style.opacity = '0';
        document.body.appendChild(ta); ta.select(); document.execCommand('copy'); ta.remove();
      }
      toast('نُسخ رابط الحضور.', 'ok');
    } catch (e) { toast('تعذّر النسخ. الرابط في العنوان الظاهر.', 'bad'); }
  }
});
