/* التسجيل الذاتي — عام، بلا تسجيل دخول */
const body = $('#regBody');
const GOV_FALLBACK = [];

I18N.extend({
  'التسجيل في المقررات': 'Course registration',
  'سجّل بياناتك واختر المقررات، وسيصدر لك رقم جامعي فوري.': 'Enter your details and pick your courses; your university number is issued instantly.',
  'الاسم الكامل': 'Full name',
  'رقم الموبايل': 'Mobile number',
  'العمر': 'Age',
  'البريد الإلكتروني (اختياري)': 'Email (optional)',
  'المحافظة': 'Governorate',
  'المقررات': 'Courses',
  'الرقم السري (6 أرقام)': 'PIN (6 digits)',
  'تأكيد الرقم السري': 'Confirm PIN',
  'إتمام التسجيل': 'Complete registration',
  'جارٍ التسجيل…': 'Registering…',
  'تم التسجيل بنجاح': 'Registration complete',
  'هذا رقمك الجامعي. احفظه، فهو رقم دخولك.': 'This is your university number. Save it, it is your login.',
  'نسخ الرقم': 'Copy number',
  'تم النسخ': 'Copied',
  'ادخل إلى سجلك': 'Open your record',
  'اختر مقرراً واحداً على الأقل.': 'Choose at least one course.',
  'الرقمان السريان غير متطابقين.': 'The two PINs do not match.',
  'لديك رقم جامعي بالفعل؟': 'Already have a university number?'
});

let OPTIONS = null;

function err(msg) {
  const el = $('#err');
  if (el) { el.textContent = msg; el.classList.remove('hidden'); el.scrollIntoView({ block: 'center', behavior: 'smooth' }); }
  toast(msg, 'err');
}
function hideErr() { const el = $('#err'); if (el) el.classList.add('hidden'); }

async function load() {
  try {
    OPTIONS = await rpc('public_registration_options');
  } catch (e) {
    body.innerHTML = `<div class="form-error">${escapeHtml(e.message)}</div>`;
    return;
  }
  if (!OPTIONS.open) {
    body.innerHTML = '<div class="empty"><div class="empty-ico">🔒</div><div>التسجيل متوقف حالياً. راجع شؤون الطلاب.</div></div>';
    return;
  }
  const groups = {};
  (OPTIONS.sections || []).forEach((s) => {
    (groups[s.course_code] = groups[s.course_code] || { name: s.course_name, items: [] }).items.push(s);
  });
  const coursesHtml = Object.keys(groups).sort().map((code) => `
    <div class="course-group">
      <h4>${escapeHtml(code)} — ${escapeHtml(groups[code].name)}</h4>
      ${groups[code].items.map((s) => `
        <label class="sec-opt">
          <input type="checkbox" name="sec" value="${s.section_id}" data-no-i18n>
          <span class="sec-name">شعبة ${s.section_no}</span>
          ${s.room ? `<span class="sec-room">${escapeHtml(s.room)}</span>` : ''}
        </label>`).join('')}
    </div>`).join('');

  body.innerHTML = `
    <form id="regForm" novalidate>
      <div class="sheet-group">
        <div class="sheet-group-title">بياناتك الشخصية</div>
        <div class="field"><label for="name">الاسم الكامل <span class="req">*</span></label>
          <input id="name" autocomplete="name" maxlength="80" placeholder="مثال: محمد أحمد علي">
          <div class="hint">الاسم الأول واسم العائلة كما في البطاقة</div></div>
        <div class="grid cols-2">
          <div class="field"><label for="phone">رقم الموبايل <span class="req">*</span></label>
            <input id="phone" inputmode="tel" maxlength="11" placeholder="01xxxxxxxxx" data-no-i18n>
            <div class="hint">11 رقماً، ويبدأ بـ ٠١٠ أو ٠١١ أو ٠١٢ أو ٠١٥</div></div>
          <div class="field"><label for="age">العمر <span class="req">*</span></label>
            <input id="age" inputmode="numeric" maxlength="2" placeholder="18" data-no-i18n>
            <div class="hint">بين ١٥ و٨٠ سنة</div></div>
        </div>
        <div class="grid cols-2">
          <div class="field"><label for="gov">المحافظة <span class="req">*</span></label>
            <select id="gov"><option value="">— اختر —</option>
              ${(OPTIONS.governorates || []).map((g) => `<option>${escapeHtml(g)}</option>`).join('')}
            </select></div>
          <div class="field"><label for="email">البريد الإلكتروني</label>
            <input id="email" type="email" maxlength="80" placeholder="اختياري" data-no-i18n></div>
        </div>
      </div>

      <div class="sheet-group">
        <div class="sheet-group-title">الرقم السري</div>
        <div class="grid cols-2">
          <div class="field"><label for="pin">الرقم السري (6 أرقام) <span class="req">*</span></label>
            <input id="pin" inputmode="numeric" maxlength="6" type="password" autocomplete="new-password" data-no-i18n></div>
          <div class="field"><label for="pin2">تأكيد الرقم السري <span class="req">*</span></label>
            <input id="pin2" inputmode="numeric" maxlength="6" type="password" autocomplete="new-password" data-no-i18n>
            <div class="hint">تستخدمه مع رقمك الجامعي لتسجيل الحضور</div></div>
        </div>
      </div>

      <div class="sheet-group">
        <div class="sheet-group-title">المقررات <span class="req">*</span>
          <span class="muted" style="font-weight:400"> — ${escapeHtml(OPTIONS.term || '')}</span></div>
        <div class="hint" style="margin-bottom:8px">اختر مقرراً واحداً على الأقل</div>
        ${coursesHtml || '<div class="empty"><div class="empty-ico">📚</div><div>لا توجد مقررات متاحة للتسجيل حالياً.</div></div>'}
      </div>

      <div id="err" class="form-error hidden"></div>
      <div class="reg-actions"><button class="btn block" id="submitBtn" type="submit">إتمام التسجيل</button></div>
      <div class="hint" style="text-align:center;margin-top:10px">
        بعد التسجيل استخدم رقمك الجامعي والرقم السري لتسجيل الحضور من رمز المحاضرة.
      </div>
    </form>`;
  I18N.apply();
  $('#regForm').addEventListener('submit', submit);
}

async function submit(ev) {
  ev.preventDefault();
  hideErr();
  const name = $('#name').value.trim().replace(/\s+/g, ' ');
  const phone = $('#phone').value.trim();
  const age = $('#age').value.trim();
  const email = $('#email').value.trim();
  const gov = $('#gov').value;
  const pin = $('#pin').value.trim();
  const pin2 = $('#pin2').value.trim();
  const ids = $$('input[name=sec]:checked').map((c) => Number(c.value));

  if (name.split(' ').length < 2 || name.length < 3) return err('اكتب الاسم الأول واسم العائلة.');
  if (!/^01[0125][0-9]{8}$/.test(phone)) return err('رقم الموبايل غير صحيح. اكتبه بالشكل 01xxxxxxxxx.');
  if (!/^[0-9]{1,2}$/.test(age) || Number(age) < 15 || Number(age) > 80) return err('العمر يجب أن يكون بين 15 و80.');
  if (email && !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return err('البريد الإلكتروني غير صحيح.');
  if (!gov) return err('اختر المحافظة من القائمة.');
  if (!/^[0-9]{6}$/.test(pin)) return err('الرقم السري يجب أن يكون 6 أرقام.');
  if (pin !== pin2) return err('الرقمان السريان غير متطابقين.');
  if (!ids.length) return err('اختر مقرراً واحداً على الأقل.');

  const btn = $('#submitBtn');
  btn.disabled = true; btn.textContent = 'جارٍ التسجيل…';
  try {
    const res = await rpc('public_register', {
      p_full_name: name, p_section_ids: ids, p_phone: phone, p_age: Number(age),
      p_email: email || null, p_governorate: gov, p_pin: pin
    });
    const r = Array.isArray(res) ? res[0] : res;
    done(r);
  } catch (e) {
    btn.disabled = false; btn.textContent = 'إتمام التسجيل';
    err(e.message);
  }
}

function done(r) {
  body.innerHTML = `
    <div class="done">
      <div class="tick">✓</div>
      <div style="font-weight:800;font-size:var(--fs-5)">تم التسجيل بنجاح</div>
      <div class="muted" style="margin-top:4px">${escapeHtml(r.full_name || '')}</div>
      <div class="big-no" id="myNo" data-no-i18n>${r.student_no}</div>
      <div class="muted">هذا رقمك الجامعي. احفظه، فهو رقم دخولك.</div>
      <div class="copy-row">
        <button class="btn sm" id="copyBtn" type="button">نسخ الرقم</button>
        <a class="btn ghost sm" href="./student.html">ادخل إلى سجلك</a>
      </div>
      <div class="card card-pad" style="margin-top:18px;text-align:right;box-shadow:none">
        <div style="font-weight:700;font-size:13.5px;margin-bottom:6px">المقررات المسجّلة (${r.courses_count})</div>
        <div class="muted" style="font-size:13px">${escapeHtml(r.course_list || '')}</div>
      </div>
    </div>`;
  I18N.apply();
  $('#copyBtn').addEventListener('click', async () => {
    try { await navigator.clipboard.writeText(String(r.student_no)); toast('تم النسخ'); }
    catch (e) { toast('انسخ الرقم يدوياً: ' + r.student_no); }
  });
}

load();
