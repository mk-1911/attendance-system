/* ============================================================
   القائمة والصلاحيات: تُبنى من الجلسة، ولا تُكتب يدوياً في الصفحات
   ============================================================ */
(function () {
  const ICON = {
    home: '<rect x="3" y="3" width="7" height="9" rx="1.5"/><rect x="14" y="3" width="7" height="5" rx="1.5"/><rect x="14" y="12" width="7" height="9" rx="1.5"/><rect x="3" y="16" width="7" height="5" rx="1.5"/>',
    book: '<path d="M4 5.5A2.5 2.5 0 0 1 6.5 3H19a1 1 0 0 1 1 1v16a1 1 0 0 1-1 1H6.5A2.5 2.5 0 0 1 4 18.5Z"/><path d="M8 3v18"/>',
    cal: '<rect x="3" y="5" width="18" height="16" rx="2"/><path d="M8 3v4M16 3v4M3 10h18"/>',
    chart: '<path d="M4 19V5M4 19h16M8 15v-4M12 15V8M16 15v-6"/>',
    users: '<path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/>',
    shield: '<path d="M12 2l8 4v6c0 5-3.5 8-8 10-4.5-2-8-5-8-10V6z"/>',
    check: '<path d="M9 11l3 3L22 4"/><path d="M21 12v7a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h11"/>',
    gear: '<path d="M4 6h16M4 12h10M4 18h7"/><circle cx="18" cy="12" r="2"/><circle cx="15" cy="18" r="2"/>',
    trend: '<path d="M3 3v18h18"/><path d="M7 15l4-4 3 3 5-6"/>'
  };

  function caps(me) {
    return {
      staff: !!me,
      affairs: !!(me && (me.can_view_all_sections || me.is_system_admin)),
      settings: !!(me && (me.can_manage_settings || me.can_view_all_sections || me.is_system_admin)),
      system: !!(me && me.is_system_admin)
    };
  }

  /* كل صفحة: ما تحتاجه من صلاحية، وأين تظهر في القائمة */
  const PAGES = {
    staff:     { need: 'staff',   label: 'بوابة التدريس', href: './staff.html', icon: 'home' },
    reports:   { need: 'staff',   label: 'تقاريري', href: './reports.html', icon: 'chart' },
    affairs:   { need: 'affairs', label: 'شؤون الطلاب', href: './affairs.html', icon: 'users' },
    students:  { need: 'affairs', label: 'الطلاب', href: './students.html', icon: 'users' },
    analytics: { need: 'affairs', label: 'التحليلات', href: './analytics.html', icon: 'trend' },
    audit:     { need: 'affairs', label: 'سجل التدقيق', href: './audit.html', icon: 'check' },
    settings:  { need: 'settings', label: 'الهيكل الأكاديمي', href: './settings.html', icon: 'gear' },
    system:    { need: 'system',  label: 'حسابات النظام', href: './system.html', icon: 'shield' }
  };

  const NEED_LABEL = {
    staff: 'حساب عضو هيئة تدريس',
    affairs: 'صلاحية شؤون الطلاب',
    settings: 'صلاحية تعديل الهيكل الأكاديمي',
    system: 'حساب مدير نظام'
  };

  function roleOf(me) {
    if (!me) return 'guest';
    if (me.is_system_admin) return 'system_admin';
    if (me.can_view_all_sections) return 'affairs';
    if (me.can_manage_settings) return 'settings';
    return 'teacher';
  }
  const homeOf = homeFor;
  function canSee(me, page) {
    const p = PAGES[page];
    if (!p) return false;
    return caps(me)[p.need] === true;
  }

  /* عناصر داخل بوابة التدريس (تبويبات في الصفحة نفسها) */
  function staffViews(me) {
    const admin = !!(me && me.is_system_admin);
    return [
      { view: 'dashboard', label: 'لوحة التحكم', icon: 'home' },
      { view: 'sections', label: admin ? 'الحضور' : 'مقرراتي', icon: 'book' },
      { view: 'sessions', label: 'المحاضرات', icon: 'cal' },
      { view: 'reports', label: 'التقارير', icon: 'chart' },
      { view: 'settings', label: 'حسابي', icon: 'gear' }
    ];
  }

  function itemHtml(it, active) {
    const isActive = active === it.key || active === it.view;
    const svg = `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round">${ICON[it.icon] || ICON.home}</svg>`;
    if (it.view) {
      return `<button class="nav-item ${isActive ? 'active' : ''}" data-view="${it.view}">${svg}${it.label}</button>`;
    }
    return `<a class="nav-item ${isActive ? 'active' : ''}" href="${it.href}" style="text-decoration:none">${svg}${it.label}</a>`;
  }

  /* صفحات شؤون الطلاب: بطاقة حسابي فيها تغيير كلمة المرور، بنفس نموذج بوابة التدريس */
  const AFFAIRS_PAGES = ['affairs', 'students', 'analytics', 'audit'];
  function accountItem() {
    const svg = `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round">${ICON.gear}</svg>`;
    return `<button class="nav-item" type="button" data-account="1">${svg}حسابي</button>`;
  }

  /* القائمة حسب الصلاحيات. includeStaffViews لبوابة التدريس فقط */
  function render(me, active, opts) {
    const c = caps(me);
    const out = ['<div class="nav-label">القائمة</div>'];
    const order = ['staff', 'reports', 'affairs', 'students', 'settings', 'analytics', 'audit', 'system'];
    const allowed = order.filter((k) => c[PAGES[k].need]);
    let staffBlockDone = false;
    allowed.forEach((k) => {
      if ((k === 'staff' || k === 'reports') && !staffBlockDone && opts && opts.staffViews) {
        staffViews(me).forEach((v) => out.push(itemHtml(v, active)));
        staffBlockDone = true;
        return;
      }
      if (k === 'staff' || k === 'reports') {
        if (!staffBlockDone) { out.push(itemHtml(PAGES.staff, active)); staffBlockDone = true; }
        return;
      }
      out.push(itemHtml(Object.assign({ key: k }, PAGES[k]), active));
    });
    if (!staffBlockDone && c.staff) out.push(itemHtml(PAGES.staff, active));
    if (c.affairs && AFFAIRS_PAGES.indexOf(active) >= 0) out.push(accountItem());
    return out.join('');
  }

  /* لوحة رفض واضحة — لا نموذج دخول */
  function deniedHtml(me, page) {
    const p = PAGES[page] || {};
    const need = NEED_LABEL[p.need] || 'صلاحية';
    const who = me && me.full_name ? `أنت مسجّل الآن كـ ${me.full_name}` : '';
    return `<div class="auth-wrap" style="min-height:70vh">
      <div class="auth-card" style="max-width:480px">
        <div class="auth-logo" style="background:var(--warn-soft);color:#c2410c">
          <svg width="28" height="28" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="11" width="18" height="11" rx="2"/><path d="M7 11V7a5 5 0 0 1 10 0v4"/></svg>
        </div>
        <h1>هذه الصفحة ليست لحسابك</h1>
        <p class="sub">${escapeHtml(p.label || 'هذه الصفحة')} تحتاج ${escapeHtml(need)}.</p>
        <p class="small muted" style="margin-bottom:16px">${escapeHtml(who)}. للوصول إليها اطلب من مدير النظام منح حسابك هذه الصلاحية، أو ارجع إلى صفحتك.</p>
        <a class="btn block" href="${homeOf(me)}">العودة إلى صفحتي</a>
      </div></div>`;
  }

  /* ملاحظة هادئة تُعرض مرة واحدة في الصفحة التي يصل إليها الحساب */
  function renderNote() {
    let txt = '';
    try { txt = sessionStorage.getItem('hudoori_role_note') || ''; sessionStorage.removeItem('hudoori_role_note'); } catch (e) {}
    if (!txt) return;
    const d = document.createElement('div');
    d.className = 'role-note';
    d.textContent = txt;
    const bar = document.querySelector('.topbar');
    if (bar && bar.parentNode) { d.style.margin = '18px 26px 0'; bar.parentNode.insertBefore(d, bar.nextSibling); return; }
    const host = document.querySelector('.content') || document.querySelector('.main');
    if (!host) return;
    host.insertBefore(d, host.firstChild);
  }
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', renderNote);
  else renderNote();


  /* تركيب الهيكل: القائمة والمستخدم والدرج على الهاتف */
  function mountShell(me, active) {
    const root = document.getElementById('navRoot');
    if (root) root.innerHTML = render(me, active, {});
    const nm = document.getElementById('userName');
    if (nm) nm.textContent = (me && me.full_name) || '—';
    const ini = document.getElementById('userInitials');
    if (ini) ini.textContent = initials((me && me.full_name) || '');
    const brand = document.querySelector('.sidebar .brand');
    if (brand) {
      const txt = brand.querySelector('div:last-child');
      if (txt && !txt.querySelector('.brand-inst')) {
        const d = document.createElement('div');
        d.className = 'brand-inst';
        d.textContent = (function () { try { return localStorage.getItem('inst_name') || ''; } catch (e) { return ''; } })();
        txt.appendChild(d);
        if (typeof institutionName === 'function') {
          institutionName().then((nm) => { if (nm) d.textContent = nm; });
        }
      }
    }
    const role = document.getElementById('userRole');
    if (role) role.textContent = roleOf(me) === 'system_admin' ? 'مدير النظام'
      : roleOf(me) === 'affairs' ? 'شؤون الطلاب'
      : roleOf(me) === 'settings' ? 'الهيكل الأكاديمي' : 'عضو هيئة تدريس';
    const lo = document.getElementById('logoutBtn');
    if (lo) lo.addEventListener('click', async () => {
      try { await rpc('staff_logout', { p_token: getToken() }); } catch (e) {}
      clearSession(); location.replace('./index.html');
    });
    const mb = document.getElementById('menuBtn');
    const sb = document.getElementById('sidebar');
    if (mb && sb) mb.addEventListener('click', () => {
      sb.classList.add('open');
      const sc = document.createElement('div');
      sc.className = 'scrim';
      sc.addEventListener('click', () => { sb.classList.remove('open'); sc.remove(); });
      document.body.appendChild(sc);
    });
    if (sb) sb.querySelectorAll('a.nav-item').forEach((a) => a.addEventListener('click', () => {
      sb.classList.remove('open');
      const sc = document.querySelector('.scrim'); if (sc) sc.remove();
    }));
  }

  /* فتح بطاقة حسابي من القائمة: تُعرض مكان محتوى الصفحة ثم تعود بزر رجوع */
  document.addEventListener('click', (ev) => {
    const btn = ev.target.closest('[data-account]');
    if (!btn) return;
    ev.preventDefault();
    if (window.ACCOUNT) window.ACCOUNT.show(getStaff());
  });

  window.NAV = { caps, roleOf, homeOf, canSee, render, deniedHtml, mountShell, PAGES, NEED_LABEL };
})();
