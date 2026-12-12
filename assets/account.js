/* ============================================================
   حسابي — بطاقة الحساب وتغيير كلمة المرور لحسابات شؤون الطلاب
   نفس النموذج والتحقق والرسائل المستخدمة في بوابة التدريس.
   ============================================================ */
(function () {
  const esc = (v) => escapeHtml(v == null ? '' : String(v));

  function roleLine(me) {
    if (!me) return '—';
    if (me.is_system_admin) return 'مدير النظام';
    if (me.can_view_all_sections) return 'شؤون الطلاب';
    if (me.can_manage_settings) return 'الهيكل الأكاديمي';
    return 'عضو هيئة تدريس';
  }

  function host() {
    return document.querySelector('main.content') || document.querySelector('.main');
  }

  function setActive(on) {
    document.querySelectorAll('.nav-item').forEach((b) => {
      if (b.hasAttribute('data-account')) b.classList.toggle('active', on);
    });
  }

  function close() {
    restoreTop();
    const view = document.getElementById('accountView');
    const h = host();
    if (view) view.remove();
    if (h) h.classList.remove('hidden');
    setActive(false);
  }

  let savedTop = null;
  function setTop(title, sub) {
    const t = document.querySelector('.topbar-title');
    const b = document.querySelector('.topbar-sub');
    if (t) { if (savedTop === null) savedTop = { t: t.textContent, b: b ? b.textContent : '' }; t.textContent = title; }
    if (b) b.textContent = sub;
  }
  function restoreTop() {
    const t = document.querySelector('.topbar-title');
    const b = document.querySelector('.topbar-sub');
    if (t && savedTop) t.textContent = savedTop.t;
    if (b && savedTop) b.textContent = savedTop.b;
    savedTop = null;
  }

  function show(me) {
    const h = host();
    if (!h || document.getElementById('accountView')) return;
    const s = me || getStaff() || {};
    setTop('حسابي', 'بياناتك وكلمة المرور');
    h.classList.add('hidden');
    const view = document.createElement('main');
    view.className = 'content';
    view.id = 'accountView';
    h.parentNode.insertBefore(view, h.nextSibling);
    view.innerHTML = `
      <div class="u9a0b21">
        <button class="btn ghost sm" id="acctBack" type="button">→ رجوع</button>
        <span class="badge teal">${esc(s.staff_code || '')}</span>
      </div>
      <div class="settings-grid">
        <section class="card">
          <div class="card-head"><h2>بيانات الحساب</h2></div>
          <div class="card-pad uf21b93">
            <div class="u6008a8">
              <div class="avatar u6369a0">${esc(initials(s.full_name))}</div>
              <div>
                <div class="ude6ca4">${esc(s.full_name || '')}</div>
                <div class="small muted">${esc([s.academic_title, s.department_ar].filter(Boolean).join(' · ') || '—')}</div>
              </div>
            </div>
            <div class="section-meta u3ab15b">
              <span>الرقم الوظيفي: <b class="num">${esc(s.staff_code || '')}</b></span>
              <span>الصلاحية: <b id="acctRole">${esc(roleLine(s))}</b></span>
            </div>
            <button class="btn ghost" id="acctLogout" type="button">تسجيل الخروج</button>
          </div>
        </section>

        <section class="card">
          <div class="card-head"><h2>تغيير كلمة المرور</h2></div>
          <form class="card-pad uc2cae2" id="acctPwForm">
            <div class="field"><label for="acctCur">كلمة المرور الحالية</label>
              <input type="password" id="acctCur" autocomplete="current-password" required></div>
            <div class="field"><label for="acctNew">كلمة المرور الجديدة</label>
              <input type="password" id="acctNew" autocomplete="new-password" required>
              <span class="hint">6 أحرف على الأقل.</span></div>
            <div class="field"><label for="acctNew2">تأكيد كلمة المرور</label>
              <input type="password" id="acctNew2" autocomplete="new-password" required></div>
            <div id="acctMsg" class="hidden"></div>
            <button class="btn" type="submit">حفظ كلمة المرور</button>
          </form>
        </section>
      </div>`;

    document.getElementById('acctBack').addEventListener('click', close);

    /* الدور والصفة من الجلسة نفسها لا من نسخة التخزين المحلي */
    rpc('staff_me', { p_token: getToken() }).then((rows) => {
      const me2 = rows && rows[0];
      if (!me2) return;
      const rEl = document.getElementById('acctRole');
      if (rEl) rEl.textContent = roleLine(me2);
      const sub = document.querySelector('#accountView .ude6ca4');
      const dep = document.querySelector('#accountView .small.muted');
      if (dep) dep.textContent = [me2.academic_title, me2.department_ar].filter(Boolean).join(' · ') || roleLine(me2);
      if (sub && me2.full_name) sub.textContent = me2.full_name;
    }).catch(() => {});
    document.getElementById('acctLogout').addEventListener('click', async () => {
      try { await rpc('staff_logout', { p_token: getToken() }); } catch (e) {}
      clearSession();
      location.replace('./index.html');
    });
    document.getElementById('acctPwForm').addEventListener('submit', async (ev) => {
      ev.preventDefault();
      const msg = document.getElementById('acctMsg');
      const cur = document.getElementById('acctCur').value;
      const nw = document.getElementById('acctNew').value;
      const nw2 = document.getElementById('acctNew2').value;
      msg.className = 'hidden';
      if (nw.length < 6) { msg.className = 'form-error'; msg.textContent = 'كلمة المرور الجديدة قصيرة (6 أحرف على الأقل).'; return; }
      if (nw !== nw2) { msg.className = 'form-error'; msg.textContent = 'الكلمتان غير متطابقتين.'; return; }
      const btn = ev.target.querySelector('button[type=submit]');
      btn.disabled = true; btn.textContent = 'جاري الحفظ...';
      try {
        await rpc('staff_change_password', { p_token: getToken(), p_current: cur, p_new: nw });
        msg.className = 'form-ok'; msg.textContent = 'تم تغيير كلمة المرور.';
        ev.target.reset();
        const st = getStaff();
        if (st) { st.must_change_password = false; saveSession(getToken(), st); }
      } catch (err) {
        msg.className = 'form-error'; msg.textContent = err.message;
      } finally {
        btn.disabled = false; btn.textContent = 'حفظ كلمة المرور';
      }
    });
    setActive(true);
  }

  window.ACCOUNT = { show, close };
})();
