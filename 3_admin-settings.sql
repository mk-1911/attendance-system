-- ============================================================
--  إعدادات النظام: هوية الجامعة، وبيانات حساب مدير النظام
--  يُنفَّذ بعد 1_install.sql و 2_hudoori-admin-ui-v2.sql
-- ============================================================

-- ---------- هوية النظام ----------
create table if not exists login.system_settings (
  settings_id          smallint primary key default 1 check (settings_id = 1),
  institution_name_ar  text not null default 'جامعة دمنهور',
  institution_name_en  text not null default 'Damanhour University',
  updated_at           timestamptz not null default now()
);

insert into login.system_settings (settings_id, institution_name_ar, institution_name_en)
values (1, 'جامعة دمنهور', 'Damanhour University')
on conflict (settings_id) do nothing;

alter table login.system_settings enable row level security;

-- قراءة الهوية: لأي عضو هيئة تدريس مسجّل، لأن شريط الدخول والشريط الجانبي يحتاجانها
create or replace function login.system_settings_get(p_token text)
returns table (institution_name_ar text, institution_name_en text, updated_at timestamptz)
language plpgsql security definer set search_path = login, public as $$
declare v bigint;
begin
  v := app_require_staff(p_token);
  return query
  select s.institution_name_ar, s.institution_name_en, s.updated_at
  from system_settings s where s.settings_id = 1;
end $$;

-- الحفظ: مدير النظام وحده، ويرفض الاسمين الفارغين
create or replace function login.system_settings_save(p_token text, p_name_ar text, p_name_en text)
returns table (institution_name_ar text, institution_name_en text, updated_at timestamptz)
language plpgsql security definer set search_path = login, public as $$
declare v bigint; ar text; en text;
begin
  v := app_require_system_admin(p_token);
  ar := btrim(coalesce(p_name_ar, ''));
  en := btrim(coalesce(p_name_en, ''));
  if ar = '' then
    raise exception 'اسم الجامعة بالعربية مطلوب.' using errcode = '22023';
  end if;
  if en = '' then
    raise exception 'اسم الجامعة بالإنجليزية مطلوب.' using errcode = '22023';
  end if;
  update system_settings set institution_name_ar = ar,
                            institution_name_en = en,
                            updated_at = now()
  where settings_id = 1;
  return query select s.institution_name_ar, s.institution_name_en, s.updated_at
               from system_settings s where s.settings_id = 1;
end $$;

-- ---------- بيانات الحساب ----------
-- تحقق مشترك: الاسم ليس فارغاً، الرقم الوظيفي مُطبَّع ولا يتكرر،
-- البريد مقبول الشكل ولا يتكرر، والهاتف اختياري. أي تعارض يرجع رسالة عربية.
create or replace function login.app_validate_staff_identity(p_staff_id bigint, p_full_name text,
        p_staff_code text, p_email text)
returns table (full_name text, staff_code text, email text)
language plpgsql security definer set search_path = login, public as $$
declare nm text; cd text; em text;
begin
  nm := btrim(coalesce(p_full_name, ''));
  if nm = '' then
    raise exception 'الاسم مطلوب.' using errcode = '22023';
  end if;
  if length(nm) > 120 then
    raise exception 'الاسم طويل جداً: ١٢٠ حرفاً كحد أقصى.' using errcode = '22023';
  end if;

  cd := app_normalize_code(p_staff_code);
  if cd = '' then
    raise exception 'الرقم الوظيفي مطلوب.' using errcode = '22023';
  end if;
  if exists (select 1 from staff s where upper(s.staff_code) = cd and s.staff_id <> coalesce(p_staff_id, -1)) then
    raise exception 'الرقم الوظيفي % مستخدم لحساب آخر. اختر رقماً غيره.', cd using errcode = '22023';
  end if;

  em := nullif(btrim(lower(coalesce(p_email, ''))), '');
  if em is not null then
    if em !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]{2,}$' then
      raise exception 'البريد الإلكتروني غير مقبول: اكتبه بالشكل name@example.com.' using errcode = '22023';
    end if;
    if exists (select 1 from staff s where lower(s.email) = em and s.staff_id <> coalesce(p_staff_id, -1)) then
      raise exception 'البريد % مستخدم لحساب آخر.', em using errcode = '22023';
    end if;
  end if;

  return query select nm, cd, em;
end $$;

revoke execute on function login.app_validate_staff_identity(bigint, text, text, text) from public, anon, authenticated;

-- تعديل صاحب الحساب لبياناته
create or replace function login.staff_self_update(p_token text, p_full_name text, p_staff_code text,
        p_academic_title text default null, p_email text default null, p_phone text default null)
returns table (staff_id bigint, staff_code text, full_name text, academic_title text, email text, phone text)
language plpgsql security definer set search_path = login, public as $$
declare v bigint; ok_name text; ok_code text; ok_email text; ph text;
begin
  v := app_require_staff(p_token);
  select x.full_name, x.staff_code, x.email into ok_name, ok_code, ok_email
  from app_validate_staff_identity(v, p_full_name, p_staff_code, p_email) x;

  ph := nullif(btrim(coalesce(p_phone, '')), '');
  if ph is not null and ph !~ '^[0-9+\-\s]{7,20}$' then
    raise exception 'رقم الهاتف غير مقبول.' using errcode = '22023';
  end if;

  begin
    update staff set full_name = ok_name,
                     staff_code = ok_code,
                     academic_title = nullif(btrim(coalesce(p_academic_title, '')), ''),
                     email = ok_email,
                     phone = ph,
                     updated_at = now()
    where staff.staff_id = v;
  exception when unique_violation then
    raise exception 'الرقم الوظيفي أو البريد مستخدم لحساب آخر.' using errcode = '22023';
  end;

  return query select s.staff_id, s.staff_code, s.full_name, s.academic_title, s.email, s.phone
               from staff s where s.staff_id = v;
end $$;

-- تعديل مدير النظام لحساب أي مدير نظام آخر أو لنفسه
create or replace function login.staff_update_account(p_token text, p_staff_id bigint, p_full_name text,
        p_staff_code text, p_academic_title text default null, p_email text default null, p_phone text default null)
returns table (staff_id bigint, staff_code text, full_name text, academic_title text, email text, phone text)
language plpgsql security definer set search_path = login, public as $$
declare v bigint; target bigint; ok_name text; ok_code text; ok_email text; ph text;
begin
  v := app_require_system_admin(p_token);
  target := coalesce(p_staff_id, v);
  if not exists (select 1 from staff s where s.staff_id = target and s.is_system_admin) then
    raise exception 'هذا الحساب ليس مدير نظام.' using errcode = '42501';
  end if;

  select x.full_name, x.staff_code, x.email into ok_name, ok_code, ok_email
  from app_validate_staff_identity(target, p_full_name, p_staff_code, p_email) x;

  ph := nullif(btrim(coalesce(p_phone, '')), '');
  if ph is not null and ph !~ '^[0-9+\-\s]{7,20}$' then
    raise exception 'رقم الهاتف غير مقبول.' using errcode = '22023';
  end if;

  begin
    update staff set full_name = ok_name,
                     staff_code = ok_code,
                     academic_title = nullif(btrim(coalesce(p_academic_title, '')), ''),
                     email = ok_email,
                     phone = ph,
                     updated_at = now()
    where staff.staff_id = target;
  exception when unique_violation then
    raise exception 'الرقم الوظيفي أو البريد مستخدم لحساب آخر.' using errcode = '22023';
  end;

  return query select s.staff_id, s.staff_code, s.full_name, s.academic_title, s.email, s.phone
               from staff s where s.staff_id = target;
end $$;

-- ---------- staff_me يعيد البريد والهاتف أيضاً ----------
-- تغيير نوع الإرجاع يحتاج حذف التوقيع القديم أولاً.
drop function if exists login.staff_me(text);

create or replace function login.staff_me(p_token text)
returns table (staff_id bigint, staff_code text, full_name text, academic_title text,
               department_ar text, can_view_all_sections boolean, can_manage_settings boolean,
               must_change_password boolean, is_system_admin boolean,
               email text, phone text)
language plpgsql security definer set search_path = login, public as $$
declare v bigint;
begin
  v := app_staff_from_token(p_token);
  return query
  select s.staff_id, s.staff_code, s.full_name, s.academic_title, d.name_ar,
         s.can_view_all_sections, s.can_manage_settings, s.must_change_password,
         s.is_system_admin, s.email, s.phone
  from staff s left join departments d on d.department_id = s.department_id
  where s.staff_id = v;
end $$;

grant execute on function
  login.system_settings_get(text),
  login.system_settings_save(text, text, text),
  login.staff_self_update(text, text, text, text, text, text),
  login.staff_update_account(text, bigint, text, text, text, text, text),
  login.staff_me(text)
to anon, authenticated;

-- قراءة عامة لاسم الجامعة: بطاقة الدخول تظهر قبل تسجيل الدخول
create or replace function login.system_settings_public()
returns table (institution_name_ar text, institution_name_en text)
language sql stable security definer set search_path = login, public as $$
  select s.institution_name_ar, s.institution_name_en from system_settings s where s.settings_id = 1;
$$;

grant execute on function login.system_settings_public() to anon, authenticated;

-- ---------- system_admins يعيد بيانات التعديل أيضاً ----------
drop function if exists login.system_admins(text);

create or replace function login.system_admins(p_token text)
returns table (staff_id bigint, staff_code text, full_name text, is_active boolean,
               last_login_at timestamptz, must_change_password boolean,
               active_admins bigint, academic_title text, email text, phone text)
language plpgsql security definer set search_path = login, public as $$
declare v bigint;
begin
  v := app_require_system_admin(p_token);
  return query
  select s.staff_id, s.staff_code, s.full_name, s.is_active, s.last_login_at,
         s.must_change_password,
         (select count(*) from staff x where x.is_system_admin and x.is_active),
         s.academic_title, s.email, s.phone
  from staff s
  where s.is_system_admin
  order by s.staff_id;
end $$;

grant execute on function login.system_admins(text) to anon, authenticated;

notify pgrst, 'reload schema';
