/* ============================================================
   تغيير كلمة المرور الإجبارية عند أول دخول
   ============================================================ */
const stateP = { token: '', me: null };

function homeFor(me) {
  if (!me) return './index.html';
  if (me.is_system_admin) return './system.html';
  if (me.can_view_all_sections) return './affairs.html';
  if (me.can_manage_settings) return './settings.html';
  return './staff.html';
}

function show(text) { const m = $('#msg'); m.textContent = text; m.classList.remove('hidden'); }

(async function boot() {
  stateP.token = getToken();
  if (!stateP.token) { location.replace('./index.html'); return; }
  try {
    const me = await rpc('staff_me', { p_token: stateP.token });
    stateP.me = me && me[0];
  } catch (e) {
    clearSession();
    location.replace('./index.html');
    return;
  }
  if (stateP.me && stateP.me.must_change_password === false) {
    location.replace(homeFor(stateP.me));
    return;
  }
  if (stateP.me && stateP.me.full_name) {
    $('#sub').textContent = `${stateP.me.full_name} — اختر كلمة مرور خاصة بك للمتابعة.`;
  }
  $('#cur').focus();
})();

$('#form').addEventListener('submit', async (e) => {
  e.preventDefault();
  const cur = $('#cur').value, np = $('#np').value, np2 = $('#np2').value;
  const btn = $('#btn');
  if (np.length < 10) return show('كلمة المرور الجديدة قصيرة: 10 أحرف على الأقل.');
  if (np !== np2) return show('الكلمتان غير متطابقتين.');
  if (np === cur) return show('اختر كلمة مرور مختلفة عن المؤقتة.');
  btn.disabled = true; btn.textContent = 'جاري الحفظ…';
  try {
    await rpc('staff_change_password', { p_token: stateP.token, p_current: cur, p_new: np });
    const me = await rpc('staff_me', { p_token: stateP.token }).catch(() => null);
    location.replace(homeFor(me && me[0]));
  } catch (err) {
    show(err.message);
    btn.disabled = false; btn.textContent = 'حفظ والمتابعة';
  }
});
