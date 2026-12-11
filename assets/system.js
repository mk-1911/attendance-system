/* ============================================================
   حسابات النظام — لمدير النظام وحده
   ============================================================ */
const stateS = { token: '', me: null, admins: [] };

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
  const nav = $('#navRoot');
  if (nav) nav.innerHTML = NAV.render(stateS.me, 'system');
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
  } catch (e) {
    content.innerHTML = `<div class="card card-pad" style="color:#b93a3a">${escapeHtml(e.message)}</div>`;
    return;
  }
  render();
}

function render() {
  const active = stateS.admins.filter((a) => a.is_active).length;
  const rows = stateS.admins.map((a) => `
    <div class="admin-row">
      <span class="admin-code" dir="ltr">${escapeHtml(a.staff_code)}</span>
      <div style="flex:1;min-width:180px">
        <div class="admin-name">${escapeHtml(a.full_name)}</div>
        <div class="t-sub">${a.last_login_at ? 'آخر دخول ' + fmtDate(a.last_login_at) + ' · ' + fmtTime(a.last_login_at) : 'لم يسجّل الدخول بعد'}</div>
      </div>
      ${a.is_active ? '<span class="badge ok">مفعّل</span>' : '<span class="badge muted">موقوف</span>'}
      <button class="btn ghost sm" data-rotate="${a.staff_id}">تغيير كلمة المرور</button>
      ${a.is_active
        ? `<button class="btn ghost sm" data-off="${a.staff_id}" ${active <= 1 ? 'disabled title="آخر حساب فعّال لا يمكن إيقافه"' : ''}>إيقاف</button>`
        : `<button class="btn ghost sm" data-on="${a.staff_id}">تفعيل</button>`}
    </div>`).join('');

  $('#content').innerHTML = `
    <div class="card card-pad" style="margin-bottom:14px">
      <div style="display:flex;gap:10px;align-items:center;flex-wrap:wrap;margin-bottom:6px">
        <h2>حسابات مديري النظام</h2>
        <span class="badge teal">${fmtInt(stateS.admins.length)} حساب</span>
        <span class="badge ${active > 1 ? 'ok' : 'warn'}">${fmtInt(active)} فعّال</span>
      </div>
      <p class="small muted">هذان الحسابان لا يظهران في دليل الموظفين لأي حساب آخر، ولا يستطيع حساب شؤون الطلاب رؤيتهما أو تعديلهما أو تغيير كلمة مرورهما. لا يمكن إيقاف آخر حساب فعّال حتى لا يُقفل النظام.</p>
      <div style="margin-top:10px">${rows}</div>
    </div>
    <div class="card card-pad">
      <h3 style="margin-bottom:6px">ماذا يُسجَّل؟</h3>
      <p class="small muted">كل إجراء من هذه الحسابات يظهر في سجل التدقيق موسوماً «مدير نظام»، بما في ذلك تغيير كلمة مرور أو تعطيل حساب.
        <a href="./audit.html" style="font-weight:700">افتح سجل التدقيق ←</a></p>
    </div>`;

  $$('[data-rotate]').forEach((b) => b.addEventListener('click', () => rotateSheet(Number(b.dataset.rotate))));
  $$('[data-off]').forEach((b) => b.addEventListener('click', () => setFlag(Number(b.dataset.off), false)));
  $$('[data-on]').forEach((b) => b.addEventListener('click', () => setFlag(Number(b.dataset.on), true)));
  I18N.apply();
}

function rotateSheet(staffId) {
  const a = stateS.admins.find((x) => x.staff_id === staffId) || {};
  const root = $('#modalRoot');
  root.innerHTML = `<div class="modal-bg"><div class="sheet-box">
    <h3>تغيير كلمة مرور ${escapeHtml(a.full_name || '')}</h3>
    <p class="small muted" style="margin-bottom:10px">10 أحرف على الأقل. كل جلسات هذا الحساب ستُغلق فوراً.</p>
    <form id="rotForm">
      <div class="field"><label>كلمة المرور الجديدة</label><input type="password" id="np" autocomplete="new-password" required></div>
      <div class="field"><label>تأكيدها</label><input type="password" id="np2" autocomplete="new-password" required></div>
      <div id="rotErr" class="form-error hidden"></div>
      <div style="display:flex;gap:8px;margin-top:12px">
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
