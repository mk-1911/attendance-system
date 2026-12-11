-- ============================================================
--  ترقية المرحلة 4 (upgrade.sql)
--  آمن على قاعدة قائمة: يضيف الجداول والأعمدة والدوال الجديدة فقط.
--  لا يحذف أي صف، ولا يمسّ الطلاب أو المحاضرات أو سجلات الحضور.
--  نفّذه مرة واحدة في Supabase → SQL Editor → Run.
-- ============================================================

-- ============================================================
--  تحديث المرحلة 4 (1/2): الهيكل الأكاديمي والإعدادات
--  آمن على قاعدة قائمة: يضيف فقط، ولا يحذف أي صف.
-- ============================================================

alter table login.faculties   add column if not exists is_active boolean not null default true;
alter table login.departments add column if not exists is_active boolean not null default true;

alter table login.course_sections add column if not exists session_minutes int not null default 90;

alter table login.students add column if not exists status text not null default 'approved';
alter table login.students add column if not exists is_new boolean not null default false;
alter table login.students add column if not exists registered_self boolean not null default false;
alter table login.students add column if not exists governorate text;
alter table login.students add column if not exists age smallint;

do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'students_status_check') then
    alter table login.students add constraint students_status_check
      check (status in ('approved','pending','rejected'));
  end if;
end $$;

-- التسجيل الذاتي لا يعرف الهاتف والبريد، فيُسمح بغيابهما
alter table login.students alter column phone drop not null;
alter table login.students alter column email drop not null;

create index if not exists students_status_idx on login.students(status);

-- أرقام الطلاب الجديدة تبدأ من 1001، من تسلسل آمن تحت التزامن
create sequence if not exists login.student_no_seq start with 1001;
alter sequence login.student_no_seq owned by login.students.student_id;
select setval('login.student_no_seq',
              greatest(1000, coalesce((select max(student_id) from login.students), 0)), true);

-- جلسات بوابة الطالب
create table if not exists login.student_sessions (
  session_id   uuid primary key default gen_random_uuid(),
  student_id   bigint not null references login.students(student_id) on delete cascade,
  token_hash   text not null unique,
  created_at   timestamptz not null default now(),
  last_seen_at timestamptz,
  expires_at   timestamptz not null,
  revoked_at   timestamptz
);
alter table login.student_sessions enable row level security;
revoke all on table login.student_sessions from anon, authenticated;

alter table login.staff add column if not exists can_manage_settings boolean not null default false;

-- ---------- أدوات ----------
create or replace function login.app_audit(p_actor_type text, p_actor_id bigint,
                                           p_action text, p_entity text, p_entity_id text,
                                           p_detail jsonb default null)
returns void language sql security definer set search_path = login, public as $$
  insert into audit_log(actor_type, actor_id, action, entity, entity_id, detail)
  values (p_actor_type, p_actor_id, p_action, p_entity, p_entity_id, p_detail);
$$;

-- من أنا: صلاحيات الحساب الحالي (تستخدمها الواجهة لإظهار الأقسام)
create or replace function login.staff_me(p_token text)
returns table (staff_id bigint, staff_code text, full_name text, academic_title text,
               department_ar text, can_view_all_sections boolean, can_manage_settings boolean,
               must_change_password boolean)
language plpgsql security definer set search_path = login, public as $$
declare v bigint;
begin
  v := app_require_staff(p_token);
  return query
  select s.staff_id, s.staff_code, s.full_name, s.academic_title, d.name_ar,
         s.can_view_all_sections, s.can_manage_settings, s.must_change_password
  from staff s left join departments d on d.department_id = s.department_id
  where s.staff_id = v;
end $$;

create or replace function login.app_require_settings(p_token text)
returns bigint language plpgsql security definer set search_path = login, public as $$
declare v bigint;
begin
  v := app_require_staff(p_token);
  if not exists (select 1 from staff s where s.staff_id = v and (s.can_manage_settings or s.can_view_all_sections)) then
    raise exception 'هذا الحساب ليس لديه صلاحية تعديل الهيكل الأكاديمي.' using errcode = '42501';
  end if;
  return v;
end $$;

create or replace function login.app_normalize_code(p_code text)
returns text language sql immutable as $$
  select upper(regexp_replace(trim(coalesce(p_code,'')), '\s+', '', 'g'));
$$;

-- ---------- قراءة الهيكل كاملاً ----------
create or replace function login.admin_structure(p_token text)
returns jsonb language plpgsql security definer set search_path = login, public as $$
declare v bigint;
begin
  v := app_require_settings(p_token);
  return jsonb_build_object(
    'faculties', coalesce((select jsonb_agg(jsonb_build_object(
        'id', f.faculty_id, 'code', f.code, 'name_ar', f.name_ar, 'name_en', f.name_en,
        'is_active', f.is_active,
        'departments', (select count(*) from departments d where d.faculty_id = f.faculty_id))
      order by f.code) from faculties f), '[]'::jsonb),
    'departments', coalesce((select jsonb_agg(jsonb_build_object(
        'id', d.department_id, 'faculty_id', d.faculty_id, 'code', d.code,
        'name_ar', d.name_ar, 'name_en', d.name_en, 'is_active', d.is_active,
        'courses', (select count(*) from courses c where c.department_id = d.department_id),
        'staff', (select count(*) from staff s where s.department_id = d.department_id))
      order by d.code) from departments d), '[]'::jsonb),
    'terms', coalesce((select jsonb_agg(jsonb_build_object(
        'id', t.term_id, 'code', t.code, 'name_ar', t.name_ar,
        'starts_on', t.starts_on, 'ends_on', t.ends_on, 'is_active', t.is_active,
        'sections', (select count(*) from course_sections cs where cs.term_id = t.term_id))
      order by t.code desc) from terms t), '[]'::jsonb),
    'courses', coalesce((select jsonb_agg(jsonb_build_object(
        'id', c.course_id, 'code', c.course_code, 'name_ar', c.name_ar, 'name_en', c.name_en,
        'department_id', c.department_id, 'credit_hours', c.credit_hours, 'level', c.level,
        'is_active', c.is_active,
        'sections', (select count(*) from course_sections cs where cs.course_id = c.course_id))
      order by c.course_code) from courses c), '[]'::jsonb),
    'sections', coalesce((select jsonb_agg(jsonb_build_object(
        'id', cs.section_id, 'course_id', cs.course_id, 'course_code', c.course_code,
        'course_name', c.name_ar, 'term_id', cs.term_id, 'term_name', t.name_ar,
        'section_no', cs.section_no, 'code', c.course_code || '-' || cs.section_no,
        'room', cs.room, 'day_of_week', cs.day_of_week,
        'starts_at', cs.starts_at, 'ends_at', cs.ends_at, 'session_minutes', cs.session_minutes,
        'latitude', cs.latitude, 'longitude', cs.longitude, 'radius_meters', cs.radius_meters,
        'absence_limit_percent', cs.absence_limit_percent, 'max_absence_percent', cs.max_absence_percent,
        'is_active', cs.is_active,
        'students', (select count(*) from enrollments e where e.section_id = cs.section_id and e.withdrawn_at is null),
        'sessions', (select count(*) from class_sessions s where s.section_id = cs.section_id),
        'open_sessions', (select count(*) from class_sessions s where s.section_id = cs.section_id and s.status = 'open'),
        'staff', coalesce((select jsonb_agg(s2.full_name order by s2.full_name)
          from section_staff ss join staff s2 on s2.staff_id = ss.staff_id where ss.section_id = cs.section_id), '[]'::jsonb))
      order by c.course_code, cs.section_no) from course_sections cs
      join courses c on c.course_id = cs.course_id
      join terms t on t.term_id = cs.term_id), '[]'::jsonb),
    'settings', coalesce((select jsonb_object_agg(setting_key, value) from settings), '{}'::jsonb)
  );
end $$;
-- ---------- حفظ عناصر الهيكل ----------
create or replace function login.admin_save_faculty(p_token text, p_id bigint, p_code text,
        p_name_ar text, p_name_en text default null, p_is_active boolean default true)
returns bigint language plpgsql security definer set search_path = login, public as $$
declare v bigint; v_id bigint; c text; n text;
begin
  v := app_require_settings(p_token);
  c := app_normalize_code(p_code);
  n := trim(coalesce(p_name_ar,''));
  if c !~ '^[A-Z0-9-]{2,10}$' then raise exception 'كود الكلية يجب أن يكون 2 إلى 10 أحرف لاتينية أو أرقام.'; end if;
  if length(n) < 3 then raise exception 'اسم الكلية مطلوب (3 أحرف على الأقل).'; end if;
  if p_id is null then
    insert into faculties(code, name_ar, name_en, is_active)
    values (c, n, nullif(trim(coalesce(p_name_en,'')),''), coalesce(p_is_active,true))
    returning faculty_id into v_id;
  else
    update faculties set code = c, name_ar = n,
      name_en = nullif(trim(coalesce(p_name_en,'')),''), is_active = coalesce(p_is_active,true)
    where faculty_id = p_id returning faculty_id into v_id;
    if v_id is null then raise exception 'الكلية غير موجودة.'; end if;
  end if;
  perform app_audit('staff', v, case when p_id is null then 'faculty_create' else 'faculty_update' end,
                    'faculties', v_id::text, jsonb_build_object('code', c));
  return v_id;
exception when unique_violation then
  raise exception 'كود الكلية مستخدم بالفعل.';
end $$;

create or replace function login.admin_save_department(p_token text, p_id bigint, p_faculty_id bigint,
        p_code text, p_name_ar text, p_name_en text default null, p_is_active boolean default true)
returns bigint language plpgsql security definer set search_path = login, public as $$
declare v bigint; v_id bigint; c text; n text;
begin
  v := app_require_settings(p_token);
  c := app_normalize_code(p_code); n := trim(coalesce(p_name_ar,''));
  if not exists (select 1 from faculties where faculty_id = p_faculty_id) then raise exception 'اختر الكلية أولاً.'; end if;
  if c !~ '^[A-Z0-9-]{2,10}$' then raise exception 'كود القسم يجب أن يكون 2 إلى 10 أحرف لاتينية أو أرقام.'; end if;
  if length(n) < 3 then raise exception 'اسم القسم مطلوب (3 أحرف على الأقل).'; end if;
  if p_id is null then
    insert into departments(faculty_id, code, name_ar, name_en, is_active)
    values (p_faculty_id, c, n, nullif(trim(coalesce(p_name_en,'')),''), coalesce(p_is_active,true))
    returning department_id into v_id;
  else
    update departments set faculty_id = p_faculty_id, code = c, name_ar = n,
      name_en = nullif(trim(coalesce(p_name_en,'')),''), is_active = coalesce(p_is_active,true)
    where department_id = p_id returning department_id into v_id;
    if v_id is null then raise exception 'القسم غير موجود.'; end if;
  end if;
  perform app_audit('staff', v, 'department_save', 'departments', v_id::text, jsonb_build_object('code', c));
  return v_id;
exception when unique_violation then
  raise exception 'كود القسم مستخدم بالفعل.';
end $$;

create or replace function login.admin_save_term(p_token text, p_id bigint, p_code text, p_name_ar text,
        p_starts_on date default null, p_ends_on date default null, p_is_active boolean default true)
returns bigint language plpgsql security definer set search_path = login, public as $$
declare v bigint; v_id bigint; c text; n text;
begin
  v := app_require_settings(p_token);
  c := app_normalize_code(p_code); n := trim(coalesce(p_name_ar,''));
  if c !~ '^[A-Z0-9-]{3,20}$' then raise exception 'كود الفصل يجب أن يكون مثل 2026-FALL.'; end if;
  if length(n) < 3 then raise exception 'اسم الفصل مطلوب.'; end if;
  if p_starts_on is not null and p_ends_on is not null and p_ends_on < p_starts_on then
    raise exception 'تاريخ النهاية قبل تاريخ البداية.';
  end if;
  if p_id is null then
    insert into terms(code, name_ar, starts_on, ends_on, is_active)
    values (c, n, p_starts_on, p_ends_on, coalesce(p_is_active,true)) returning term_id into v_id;
  else
    update terms set code = c, name_ar = n, starts_on = p_starts_on, ends_on = p_ends_on,
      is_active = coalesce(p_is_active,true)
    where term_id = p_id returning term_id into v_id;
    if v_id is null then raise exception 'الفصل الدراسي غير موجود.'; end if;
  end if;
  perform app_audit('staff', v, 'term_save', 'terms', v_id::text, jsonb_build_object('code', c));
  return v_id;
exception when unique_violation then
  raise exception 'كود الفصل الدراسي مستخدم بالفعل.';
end $$;

create or replace function login.admin_save_course(p_token text, p_id bigint, p_code text, p_name_ar text,
        p_department_id bigint, p_name_en text default null, p_credit_hours smallint default 3,
        p_level smallint default null, p_is_active boolean default true)
returns bigint language plpgsql security definer set search_path = login, public as $$
declare v bigint; v_id bigint; c text; n text;
begin
  v := app_require_settings(p_token);
  c := app_normalize_code(p_code); n := trim(coalesce(p_name_ar,''));
  if c !~ '^[A-Z0-9-]{2,12}$' then raise exception 'كود المقرر يجب أن يكون مثل CS201.'; end if;
  if length(n) < 3 then raise exception 'اسم المقرر مطلوب.'; end if;
  if p_department_id is not null and not exists (select 1 from departments where department_id = p_department_id) then
    raise exception 'القسم غير موجود.';
  end if;
  if coalesce(p_credit_hours,3) not between 1 and 12 then raise exception 'عدد الساعات يجب أن يكون بين 1 و12.'; end if;
  if p_id is null then
    insert into courses(course_code, name_ar, name_en, department_id, credit_hours, level, is_active)
    values (c, n, nullif(trim(coalesce(p_name_en,'')),''), p_department_id, coalesce(p_credit_hours,3), p_level, coalesce(p_is_active,true))
    returning course_id into v_id;
  else
    update courses set course_code = c, name_ar = n, name_en = nullif(trim(coalesce(p_name_en,'')),''),
      department_id = p_department_id, credit_hours = coalesce(p_credit_hours,3), level = p_level,
      is_active = coalesce(p_is_active,true), updated_at = now()
    where course_id = p_id returning course_id into v_id;
    if v_id is null then raise exception 'المقرر غير موجود.'; end if;
  end if;
  perform app_audit('staff', v, 'course_save', 'courses', v_id::text, jsonb_build_object('code', c));
  return v_id;
exception when unique_violation then
  raise exception 'كود المقرر مستخدم بالفعل.';
end $$;

create or replace function login.admin_save_section(p_token text, p_id bigint, p_course_id bigint,
        p_term_id bigint, p_section_no smallint, p_room text default null,
        p_day_of_week smallint default null, p_starts_at time default null, p_ends_at time default null,
        p_session_minutes int default 90, p_latitude double precision default null,
        p_longitude double precision default null, p_radius_meters int default 150,
        p_absence_limit numeric default 10, p_max_absence numeric default 25,
        p_is_active boolean default true)
returns bigint language plpgsql security definer set search_path = login, public as $$
declare v bigint; v_id bigint;
begin
  v := app_require_settings(p_token);
  if not exists (select 1 from courses where course_id = p_course_id) then raise exception 'المقرر غير موجود.'; end if;
  if not exists (select 1 from terms where term_id = p_term_id) then raise exception 'الفصل الدراسي غير موجود.'; end if;
  if coalesce(p_section_no,1) not between 1 and 99 then raise exception 'رقم الشعبة يجب أن يكون بين 1 و99.'; end if;
  if p_day_of_week is not null and p_day_of_week not between 0 and 6 then raise exception 'يوم الأسبوع غير صحيح.'; end if;
  if coalesce(p_session_minutes,90) not between 15 and 300 then raise exception 'مدة المحاضرة يجب أن تكون بين 15 و300 دقيقة.'; end if;
  if coalesce(p_radius_meters,150) not between 20 and 5000 then raise exception 'نطاق الحضور يجب أن يكون بين 20 و5000 متر.'; end if;
  if p_latitude is not null and p_latitude not between -90 and 90 then raise exception 'خط العرض غير صحيح.'; end if;
  if p_longitude is not null and p_longitude not between -180 and 180 then raise exception 'خط الطول غير صحيح.'; end if;
  if p_latitude is null and p_longitude is not null or p_latitude is not null and p_longitude is null then
    raise exception 'أدخل الإحداثيات كاملة (خط العرض وخط الطول) أو اتركهما فارغين.';
  end if;
  if coalesce(p_absence_limit,10) < 0 or coalesce(p_max_absence,25) < 0 then raise exception 'حدود الغياب لا تكون سالبة.'; end if;
  if coalesce(p_max_absence,25) <= coalesce(p_absence_limit,10) then
    raise exception 'حد الحرمان يجب أن يكون أكبر من حد الإنذار.';
  end if;
  if p_id is null then
    insert into course_sections(course_id, term_id, section_no, room, day_of_week, starts_at, ends_at,
      session_minutes, latitude, longitude, radius_meters, absence_limit_percent, max_absence_percent, is_active)
    values (p_course_id, p_term_id, coalesce(p_section_no,1), nullif(trim(coalesce(p_room,'')),''),
      p_day_of_week, p_starts_at, p_ends_at, coalesce(p_session_minutes,90), p_latitude, p_longitude,
      coalesce(p_radius_meters,150), coalesce(p_absence_limit,10), coalesce(p_max_absence,25), coalesce(p_is_active,true))
    returning section_id into v_id;
  else
    update course_sections set course_id = p_course_id, term_id = p_term_id, section_no = coalesce(p_section_no,1),
      room = nullif(trim(coalesce(p_room,'')),''), day_of_week = p_day_of_week,
      starts_at = p_starts_at, ends_at = p_ends_at, session_minutes = coalesce(p_session_minutes,90),
      latitude = p_latitude, longitude = p_longitude, radius_meters = coalesce(p_radius_meters,150),
      absence_limit_percent = coalesce(p_absence_limit,10), max_absence_percent = coalesce(p_max_absence,25),
      is_active = coalesce(p_is_active,true)
    where section_id = p_id returning section_id into v_id;
    if v_id is null then raise exception 'الشعبة غير موجودة.'; end if;
  end if;
  perform app_audit('staff', v, 'section_save', 'course_sections', v_id::text,
                    jsonb_build_object('course_id', p_course_id, 'section_no', p_section_no));
  return v_id;
exception when unique_violation then
  raise exception 'توجد شعبة بنفس الرقم لنفس المقرر في هذا الفصل.';
end $$;

-- أرشفة/إعادة تفعيل — لا حذف، حتى لا تُفقد محاضرات أو سجلات حضور
create or replace function login.admin_archive(p_token text, p_entity text, p_id bigint, p_active boolean)
returns boolean language plpgsql security definer set search_path = login, public as $$
declare v bigint; e text := lower(trim(coalesce(p_entity,'')));
begin
  v := app_require_settings(p_token);

  if e = 'faculty' then
    if not exists (select 1 from faculties where faculty_id = p_id) then raise exception 'الكلية غير موجودة.'; end if;
    update faculties set is_active = p_active where faculty_id = p_id;
  elsif e = 'department' then
    if not exists (select 1 from departments where department_id = p_id) then raise exception 'القسم غير موجود.'; end if;
    update departments set is_active = p_active where department_id = p_id;
  elsif e = 'term' then
    if not exists (select 1 from terms where term_id = p_id) then raise exception 'الفصل الدراسي غير موجود.'; end if;
    update terms set is_active = p_active where term_id = p_id;
  elsif e = 'course' then
    if not exists (select 1 from courses where course_id = p_id) then raise exception 'المقرر غير موجود.'; end if;
    update courses set is_active = p_active, updated_at = now() where course_id = p_id;
  elsif e = 'section' then
    if not exists (select 1 from course_sections where section_id = p_id) then raise exception 'الشعبة غير موجودة.'; end if;
    if not p_active and exists (select 1 from class_sessions where section_id = p_id and status = 'open') then
      raise exception 'لا يمكن أرشفة شعبة فيها محاضرة مفتوحة. أغلق المحاضرة أولاً.';
    end if;
    update course_sections set is_active = p_active where section_id = p_id;
  else
    raise exception 'نوع غير معروف للأرشفة: %', p_entity;
  end if;

  perform app_audit('staff', v, case when p_active then 'restore' else 'archive' end, e || 's', p_id::text, null);
  return true;
end $$;

-- إسناد أعضاء هيئة التدريس للشعبة
create or replace function login.admin_section_staff(p_token text, p_section_id bigint, p_staff_codes text[])
returns int language plpgsql security definer set search_path = login, public as $$
declare v bigint; code text; sid bigint; n int := 0;
begin
  v := app_require_settings(p_token);
  if not exists (select 1 from course_sections where section_id = p_section_id) then raise exception 'الشعبة غير موجودة.'; end if;
  delete from section_staff where section_id = p_section_id;
  foreach code in array coalesce(p_staff_codes, array[]::text[]) loop
    select staff_id into sid from staff where lower(staff_code) = lower(trim(code));
    if sid is null then raise exception 'لا يوجد عضو هيئة تدريس بالرقم %', code; end if;
    insert into section_staff(section_id, staff_id, role) values (p_section_id, sid, 'teacher')
    on conflict (section_id, staff_id) do update set role = 'teacher';
    n := n + 1;
  end loop;
  perform app_audit('staff', v, 'section_staff_set', 'section_staff', p_section_id::text, jsonb_build_object('staff', p_staff_codes));
  return n;
end $$;
-- ============================================================
--  تحديث المرحلة 4 (2/3): الطلاب، الاستيراد، التسجيل الذاتي، بوابة الطالب
-- ============================================================

-- إيجاد الشعبة من كودها المكتوب (مثل CS201-1)
create or replace function login.app_section_by_code(p_code text)
returns bigint language sql stable security definer set search_path = login, public as $$
  with parsed as (
    select app_normalize_code(p_code) as c
  )
  select cs.section_id
  from course_sections cs
  join courses co on co.course_id = cs.course_id
  join terms t on t.term_id = cs.term_id
  , parsed p
  where cs.is_active
    and co.is_active
    and p.c = app_normalize_code(co.course_code) || '-' || cs.section_no::text
  order by t.is_active desc, t.code desc, cs.section_id
  limit 1;
$$;

-- هل هذا العضو يدرّس هذه الشعبة؟
create or replace function login.app_teaches(p_staff_id bigint, p_section_id bigint)
returns boolean language sql stable security definer set search_path = login, public as $$
  select exists (select 1 from section_staff where staff_id = p_staff_id and section_id = p_section_id);
$$;

-- ---------- إدارة الطلاب ----------
create or replace function login.staff_students(p_token text, p_search text default null,
        p_status text default null, p_section_id bigint default null)
returns table (student_id bigint, full_name text, phone text, email text, city text,
               level smallint, status text, is_active boolean,
               sections bigint, absence_percent numeric, state text, created_at timestamptz)
language plpgsql security definer set search_path = login, public as $$
declare v bigint; v_all boolean;
begin
  v := app_require_staff(p_token);
  select s.can_view_all_sections into v_all from staff s where s.staff_id = v;

  return query
  select st.student_id, st.first_name || ' ' || st.last_name, st.phone, st.email, st.city,
         st.academic_level, st.status, st.is_active,
         (select count(*) from enrollments e where e.student_id = st.student_id and e.withdrawn_at is null),
         coalesce(agg.pct, 0),
         case when coalesce(agg.held,0) = 0 then 'no_sessions'
              when agg.pct >= agg.mx then 'blocked'
              when agg.pct >= agg.warn then 'warning'
              else 'ok' end,
         st.created_at
  from students st
  left join lateral (
    select sum(h.n) as held, sum(h.absent) as absent,
           case when sum(h.n) > 0 then round(sum(h.absent) * 100.0 / sum(h.n), 1) else 0 end as pct,
           max(cs.absence_limit_percent) as warn, max(cs.max_absence_percent) as mx
    from enrollments e
    join course_sections cs on cs.section_id = e.section_id
    join lateral (
      select (select count(*) from class_sessions s2 where s2.section_id = cs.section_id and s2.status in ('open','closed')) as n,
             (select count(*) from attendance_records a join class_sessions s3 on s3.session_id = a.session_id
               where s3.section_id = cs.section_id and a.student_id = st.student_id and a.status = 'absent') as absent
    ) h on true
    where e.student_id = st.student_id and e.withdrawn_at is null
  ) agg on true
  where (v_all or exists (select 1 from enrollments e2 join section_staff ss on ss.section_id = e2.section_id
                          where e2.student_id = st.student_id and ss.staff_id = v)
)
    and (p_status is null or p_status = '' or st.status = p_status)
    and (p_section_id is null or exists (select 1 from enrollments e3
          where e3.student_id = st.student_id and e3.section_id = p_section_id and e3.withdrawn_at is null))
    and (p_search is null or p_search = '' or
         (st.first_name || ' ' || st.last_name) ilike '%' || p_search || '%' or
         st.student_id::text like '%' || p_search || '%' or
         coalesce(st.phone,'') like '%' || p_search || '%')
  order by st.student_id;
end $$;

create or replace function login.staff_save_student(p_token text, p_student_id bigint, p_number text,
        p_first text, p_last text, p_phone text default null, p_email text default null,
        p_city text default null, p_level smallint default null, p_department_id bigint default null,
        p_section_id bigint default null)
returns bigint language plpgsql security definer set search_path = login, public as $$
declare v bigint; v_id bigint; v_all boolean; num text; fn text; ln text;
begin
  v := app_require_staff(p_token);
  select s.can_view_all_sections into v_all from staff s where s.staff_id = v;
  if not v_all then raise exception 'إدارة سجلات الطلاب متاحة لشؤون الطلاب فقط.' using errcode = '42501'; end if;

  fn := trim(coalesce(p_first,'')); ln := trim(coalesce(p_last,''));
  if length(fn) < 2 or length(ln) < 2 then raise exception 'الاسم الأول واسم العائلة مطلوبان.'; end if;
  if length(fn) > 40 or length(ln) > 40 then raise exception 'الاسم طويل جداً.'; end if;
  if coalesce(p_email,'') <> '' and p_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'البريد الإلكتروني غير صحيح.'; end if;
  if coalesce(p_phone,'') <> '' and p_phone !~ '^[0-9+\s-]{7,20}$' then raise exception 'رقم الهاتف غير صحيح.'; end if;

  if p_student_id is null then
    num := trim(coalesce(p_number,''));
    if num = '' then
      insert into students(student_id, first_name, last_name, phone, email, city, academic_level,
                           department_id, status, created_by_staff_id)
      overriding system value
      values (nextval('login.student_no_seq')::bigint, fn, ln,
              nullif(trim(coalesce(p_phone,'')),''), nullif(lower(trim(coalesce(p_email,''))),''),
              nullif(trim(coalesce(p_city,'')),''), p_level, p_department_id, 'approved', v)
      returning student_id into v_id;
    else
      if num !~ '^[0-9]{1,10}$' then raise exception 'الرقم الجامعي يجب أن يكون أرقاماً فقط.'; end if;
      insert into students(student_id, first_name, last_name, phone, email, city, academic_level,
                           department_id, status, created_by_staff_id)
      overriding system value
      values (num::bigint, fn, ln, nullif(trim(coalesce(p_phone,'')),''), nullif(lower(trim(coalesce(p_email,''))),''),
              nullif(trim(coalesce(p_city,'')),''), p_level, p_department_id, 'approved', v)
      returning student_id into v_id;
      perform setval(pg_get_serial_sequence('login.students','student_id'),
                     greatest((select max(student_id) from students), 1));
    end if;
  else
    update students set first_name = fn, last_name = ln,
      phone = nullif(trim(coalesce(p_phone,'')),''), email = nullif(lower(trim(coalesce(p_email,''))),''),
      city = nullif(trim(coalesce(p_city,'')),''), academic_level = p_level,
      department_id = p_department_id, updated_at = now()
    where student_id = p_student_id returning student_id into v_id;
    if v_id is null then raise exception 'الطالب غير موجود.'; end if;
  end if;

  if p_section_id is not null then
    insert into enrollments(section_id, student_id) values (p_section_id, v_id)
    on conflict (section_id, student_id) do update set withdrawn_at = null;
  end if;

  perform app_audit('staff', v, case when p_student_id is null then 'student_create' else 'student_update' end,
                    'students', v_id::text, jsonb_build_object('section_id', p_section_id));
  return v_id;
exception
  when unique_violation then raise exception 'الرقم الجامعي أو الهاتف أو البريد مستخدم لطالب آخر.';
end $$;

create or replace function login.staff_enroll(p_token text, p_section_id bigint, p_student_ids bigint[],
        p_action text default 'enroll')
returns int language plpgsql security definer set search_path = login, public as $$
declare v bigint; v_all boolean; sid bigint; n int := 0;
begin
  v := app_require_staff(p_token);
  select s.can_view_all_sections into v_all from staff s where s.staff_id = v;
  if not (v_all or app_teaches(v, p_section_id)) then
    raise exception 'هذه الشعبة ليست من مقرراتك.' using errcode = '42501';
  end if;
  foreach sid in array coalesce(p_student_ids, array[]::bigint[]) loop
    if p_action = 'withdraw' then
      update enrollments set withdrawn_at = now()
      where section_id = p_section_id and student_id = sid and withdrawn_at is null;
    else
      if not exists (select 1 from students where student_id = sid and status = 'approved') then
        raise exception 'الطالب % غير معتمد أو غير موجود.', sid;
      end if;
      insert into enrollments(section_id, student_id) values (p_section_id, sid)
      on conflict (section_id, student_id) do update set withdrawn_at = null;
    end if;
    n := n + 1;
  end loop;
  perform app_audit('staff', v, 'enroll_' || coalesce(p_action,'enroll'), 'enrollments',
                    p_section_id::text, jsonb_build_object('students', p_student_ids));
  return n;
end $$;

-- ---------- استيراد من Excel (كل صف على حدة، والفاشل يُبلَّغ بسببه) ----------
create or replace function login.staff_import_students(p_token text, p_rows jsonb)
returns table (row_no int, ok boolean, message text, new_id bigint)
language plpgsql security definer set search_path = login, public as $$
declare
  v bigint; v_all boolean; r jsonb; i int := 0;
  num text; fn text; ln text; sec_code text; v_sec bigint; v_id bigint; ph text; em text; lvl smallint;
begin
  v := app_require_staff(p_token);
  select s.can_view_all_sections into v_all from staff s where s.staff_id = v;
  if not v_all then raise exception 'استيراد الطلاب متاح لشؤون الطلاب فقط.' using errcode = '42501'; end if;
  if jsonb_typeof(coalesce(p_rows,'null'::jsonb)) <> 'array' then raise exception 'لا توجد صفوف للاستيراد.'; end if;
  if jsonb_array_length(p_rows) > 1000 then raise exception 'الحد الأقصى 1000 صف في المرة.'; end if;

  for r in select * from jsonb_array_elements(p_rows) loop
    i := i + 1;
    begin
      num := trim(coalesce(r->>'number',''));
      fn  := trim(coalesce(r->>'first',''));
      ln  := trim(coalesce(r->>'last',''));
      if fn = '' and coalesce(r->>'name','') <> '' then
        fn := split_part(trim(r->>'name'), ' ', 1);
        ln := nullif(trim(substr(trim(r->>'name'), length(fn) + 2)), '');
      end if;
      sec_code := trim(coalesce(r->>'section_code',''));
      ph := nullif(trim(coalesce(r->>'phone','')), '');
      em := nullif(lower(trim(coalesce(r->>'email',''))), '');
      lvl := case when coalesce(r->>'level','') ~ '^[1-7]$' then (r->>'level')::smallint else null end;

      if length(coalesce(fn,'')) < 2 or length(coalesce(ln,'')) < 2 then
        raise exception 'الاسم غير مكتمل (الاسم الأول واسم العائلة).';
      end if;
      if num <> '' and num !~ '^[0-9]{1,10}$' then raise exception 'الرقم الجامعي غير رقمي.'; end if;
      if ph is not null and ph !~ '^[0-9+\s-]{7,20}$' then raise exception 'رقم الهاتف غير صحيح.'; end if;
      if em is not null and em !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'البريد الإلكتروني غير صحيح.'; end if;

      v_sec := null;
      if sec_code <> '' then
        v_sec := app_section_by_code(sec_code);
        if v_sec is null then raise exception 'كود الشعبة "%" غير موجود.', sec_code; end if;
      end if;

      insert into students(student_id, first_name, last_name, phone, email, academic_level,
                           status, created_by_staff_id)
      overriding system value
      values (coalesce(nullif(num,'')::bigint, nextval('login.student_no_seq')::bigint), fn, ln, ph, em, lvl, 'approved', v)
      on conflict (student_id) do update
        set first_name = excluded.first_name, last_name = excluded.last_name,
            phone = coalesce(excluded.phone, students.phone),
            email = coalesce(excluded.email, students.email),
            academic_level = coalesce(excluded.academic_level, students.academic_level),
            updated_at = now()
      returning students.student_id into v_id;

      perform setval(pg_get_serial_sequence('login.students','student_id'),
                     greatest((select max(student_id) from students), 1));

      if v_sec is not null then
        insert into enrollments(section_id, student_id) values (v_sec, v_id)
        on conflict (section_id, student_id) do update set withdrawn_at = null;
      end if;

      row_no := i; ok := true;
      message := case when v_sec is null then 'تم الحفظ' else 'تم الحفظ والتسجيل في ' || sec_code end;
      new_id := v_id;
      return next;
    exception when others then
      row_no := i; ok := false;
      message := sqlerrm;
      new_id := null;
      return next;
    end;
  end loop;
end $$;
-- ============================================================
--  تحديث المرحلة 4 (3/3): التسجيل الذاتي، بوابة الطالب، التقارير، الصلاحيات
-- ============================================================

create or replace function login.app_governorates()
returns text[] language sql immutable as $$
  select array['القاهرة','الجيزة','الإسكندرية','الدقهلية','البحر الأحمر','البحيرة','الفيوم',
               'الغربية','الإسماعيلية','المنوفية','المنيا','القليوبية','الوادي الجديد','السويس',
               'أسوان','أسيوط','بني سويف','بورسعيد','دمياط','الشرقية','جنوب سيناء','كفر الشيخ',
               'مطروح','الأقصر','قنا','شمال سيناء','سوهاج']::text[];
$$;

-- خيارات نموذج التسجيل العام: شعب الفصل النشط فقط، بلا أي بيانات طلاب
create or replace function login.public_registration_options()
returns jsonb language plpgsql security definer set search_path = login, public as $$
begin
  return jsonb_build_object(
    'governorates', to_jsonb(app_governorates()),
    'open', coalesce((select (value)::text::boolean from settings where setting_key = 'registration_open'), true),
    'term', (select t.name_ar from terms t where t.is_active order by t.code desc limit 1),
    'sections', coalesce((
      select jsonb_agg(jsonb_build_object(
        'section_id', cs.section_id, 'course_id', c.course_id,
        'course_code', c.course_code, 'course_name', c.name_ar,
        'section_no', cs.section_no, 'room', cs.room,
        'label', c.course_code || ' — ' || c.name_ar || ' — شعبة ' || cs.section_no)
        order by c.course_code, cs.section_no)
      from course_sections cs
      join courses c on c.course_id = cs.course_id
      join terms t on t.term_id = cs.term_id
      where cs.is_active and c.is_active and t.is_active
    ), '[]'::jsonb)
  );
end $$;

-- التسجيل الذاتي: مقررات متعددة، رقم من التسلسل، وبلا بوابة موافقة
create or replace function login.public_register(p_full_name text, p_section_ids bigint[],
        p_phone text, p_age int, p_email text, p_governorate text, p_pin text)
returns table (student_no bigint, full_name text, courses_count int, course_list text, message text)
language plpgsql security definer set search_path = login, public as $$
declare
  v_name text; v_first text; v_last text; v_phone text; v_email text; v_gov text;
  v_ids bigint[]; v_no bigint; v_salt text; v_open boolean; v_valid int; v_codes text; v_cnt int;
begin
  select (value)::text::boolean into v_open from settings where setting_key = 'registration_open';
  if coalesce(v_open, true) is not true then
    raise exception 'التسجيل متوقف حالياً. راجع شؤون الطلاب.';
  end if;

  v_name := regexp_replace(trim(coalesce(p_full_name,'')), '\s+', ' ', 'g');
  if length(v_name) < 3 then raise exception 'الاسم الكامل مطلوب.'; end if;
  if length(v_name) > 80 then raise exception 'الاسم طويل جداً (80 حرفاً كحد أقصى).'; end if;
  if v_name !~ '^[\u0600-\u06FFA-Za-z\s.''-]+$' then raise exception 'الاسم يحتوي على رموز غير مسموحة.'; end if;
  if array_length(string_to_array(v_name, ' '), 1) < 2 then raise exception 'اكتب الاسم الأول واسم العائلة.'; end if;
  v_first := split_part(v_name, ' ', 1);
  v_last  := trim(substr(v_name, length(v_first) + 2));

  v_phone := trim(coalesce(p_phone,''));
  if v_phone !~ '^01[0125][0-9]{8}$' then raise exception 'رقم الموبايل غير صحيح. اكتبه بالشكل 01xxxxxxxxx.'; end if;

  if p_age is null or p_age < 15 or p_age > 80 then raise exception 'العمر يجب أن يكون بين 15 و80.'; end if;

  v_gov := trim(coalesce(p_governorate,''));
  if not (v_gov = any(app_governorates())) then raise exception 'اختر المحافظة من القائمة.'; end if;

  v_email := nullif(lower(trim(coalesce(p_email,''))), '');
  if v_email is not null and v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
    raise exception 'البريد الإلكتروني غير صحيح.';
  end if;

  if coalesce(p_pin,'') !~ '^[0-9]{6}$' then raise exception 'الرقم السري يجب أن يكون 6 أرقام.'; end if;

  select array_agg(distinct x) into v_ids from unnest(coalesce(p_section_ids, array[]::bigint[])) x;
  if v_ids is null or array_length(v_ids, 1) is null then raise exception 'اختر مقرراً واحداً على الأقل.'; end if;
  if array_length(v_ids, 1) > 8 then raise exception 'الحد الأقصى 8 مقررات في التسجيل الواحد.'; end if;

  select count(*) into v_valid
  from course_sections cs join terms t on t.term_id = cs.term_id join courses c on c.course_id = cs.course_id
  where cs.section_id = any(v_ids) and cs.is_active and t.is_active and c.is_active;
  if v_valid <> array_length(v_ids, 1) then
    raise exception 'أحد المقررات المختارة لم يعد متاحاً. حدّث الصفحة واختر من جديد.';
  end if;

  select string_agg(c.course_code || '-' || cs.section_no, '، ' order by c.course_code, cs.section_no)
    into v_codes
  from course_sections cs join courses c on c.course_id = cs.course_id
  where cs.section_id = any(v_ids);

  v_no := nextval('login.student_no_seq')::bigint;
  v_salt := replace(gen_random_uuid()::text, '-', '');

  insert into students(student_id, first_name, last_name, phone, email, governorate, age,
                       status, is_new, registered_self, pin_salt, pin_hash)
  overriding system value
  values (v_no, v_first, v_last, v_phone, v_email, v_gov, p_age,
          'approved', true, true, v_salt, app_hash_secret(p_pin, v_salt));

  insert into enrollments(section_id, student_id)
  select x, v_no from unnest(v_ids) x
  on conflict (section_id, student_id) do update set withdrawn_at = null;
  get diagnostics v_cnt = row_count;

  perform app_audit('student', v_no, 'self_register', 'students', v_no::text,
                    jsonb_build_object('sections', v_ids));

  student_no := v_no;
  full_name := v_first || ' ' || v_last;
  courses_count := v_cnt;
  course_list := v_codes;
  message := 'تم تسجيلك. احفظ رقمك الجامعي فهو رقم دخولك.';
  return next;
exception
  when unique_violation then
    raise exception 'هذا الموبايل أو البريد مسجّل بالفعل. إن كان لديك رقم جامعي، سجّل الدخول به.';
end $$;

-- ---------- الطلاب الجدد في كشف الأستاذ ----------
create or replace function login.staff_new_students(p_token text, p_section_id bigint)
returns table (student_id bigint, full_name text, phone text, governorate text, age smallint,
               created_at timestamptz, sessions_held bigint, absences bigint)
language plpgsql security definer set search_path = login, public as $$
declare v bigint;
begin
  v := app_require_staff(p_token);
  if not app_teaches(v, p_section_id) then
    raise exception 'هذه الشعبة ليست من مقرراتك.' using errcode = '42501';
  end if;
  return query
  select st.student_id, st.first_name || ' ' || st.last_name, st.phone, st.governorate, st.age,
         st.created_at,
         (select count(*) from class_sessions s where s.section_id = p_section_id and s.status in ('open','closed')),
         (select count(*) from attendance_records a join class_sessions s2 on s2.session_id = a.session_id
           where s2.section_id = p_section_id and a.student_id = st.student_id and a.status = 'absent')
  from students st
  join enrollments e on e.student_id = st.student_id and e.section_id = p_section_id and e.withdrawn_at is null
  where st.is_new
  order by st.created_at desc;
end $$;

-- تأكيد الاطلاع أو إزالة تسجيل مخالف — بلا حذف لسجل الحضور
create or replace function login.staff_new_action(p_token text, p_student_id bigint, p_action text)
returns text language plpgsql security definer set search_path = login, public as $$
declare v bigint; v_all boolean; v_sec bigint;
begin
  v := app_require_staff(p_token);
  select s.can_view_all_sections into v_all from staff s where s.staff_id = v;

  select e.section_id into v_sec
  from enrollments e join section_staff ss on ss.section_id = e.section_id
  where e.student_id = p_student_id and e.withdrawn_at is null and ss.staff_id = v
  order by e.enrollment_id limit 1;

  if v_sec is null and not v_all then
    raise exception 'هذا الطالب ليس في شعبك.' using errcode = '42501';
  end if;

  if p_action = 'ack' then
    update students set is_new = false, updated_at = now() where student_id = p_student_id;
    perform app_audit('staff', v, 'new_student_ack', 'students', p_student_id::text, null);
    return 'تم تأكيد الاطلاع';
  elsif p_action = 'remove' then
    -- سحب التسجيل فقط: سجلات الحضور والغياب تبقى كما هي في قاعدة البيانات
    update enrollments set withdrawn_at = now()
    where student_id = p_student_id and withdrawn_at is null
      and (v_all or section_id in (select section_id from section_staff where staff_id = v));
    update students set is_new = false, updated_at = now() where student_id = p_student_id;
    if not exists (select 1 from enrollments e2 where e2.student_id = p_student_id and e2.withdrawn_at is null) then
      update students set is_active = false, deactivated_at = now() where student_id = p_student_id;
    end if;
    perform app_audit('staff', v, 'new_student_remove', 'students', p_student_id::text, null);
    return 'تم سحب التسجيل، وسجل الحضور محفوظ';
  else
    raise exception 'إجراء غير معروف.';
  end if;
end $$;

-- ---------- بوابة الطالب ----------
create or replace function login.student_login(p_number text, p_pin text)
returns table (token text, student_id bigint, full_name text, status text)
language plpgsql security definer set search_path = login, public as $$
declare v students; v_token text; v_hash text;
begin
  if trim(coalesce(p_number,'')) !~ '^[0-9]{1,10}$' then
    raise exception 'الرقم الجامعي أو الرقم السري غير صحيح.' using errcode = '28000';
  end if;

  select * into v from students where students.student_id = trim(p_number)::bigint;
  if not found then
    raise exception 'الرقم الجامعي أو الرقم السري غير صحيح.' using errcode = '28000';
  end if;
  if not v.is_active then
    raise exception 'سجلك موقوف. راجع شؤون الطلاب.' using errcode = '28000';
  end if;
  if v.pin_hash is null then
    raise exception 'لم تُعيَّن لك كلمة سر بعد. سجّل حضورك أولاً من رمز المحاضرة.' using errcode = '28000';
  end if;
  if app_hash_secret(p_pin, v.pin_salt) <> v.pin_hash then
    raise exception 'الرقم الجامعي أو الرقم السري غير صحيح.' using errcode = '28000';
  end if;

  v_token := replace(gen_random_uuid()::text,'-','') || replace(gen_random_uuid()::text,'-','');
  v_hash := app_hash_secret(v_token, 'student-session');

  insert into student_sessions(student_id, token_hash, expires_at)
  values (v.student_id, v_hash, now() + interval '30 days');

  token := v_token;
  student_id := v.student_id;
  full_name := v.first_name || ' ' || v.last_name;
  status := v.status;
  return next;
end $$;

create or replace function login.student_logout(p_token text)
returns boolean language plpgsql security definer set search_path = login, public as $$
begin
  update student_sessions set revoked_at = now()
  where token_hash = app_hash_secret(p_token, 'student-session') and revoked_at is null;
  return true;
end $$;

create or replace function login.app_require_student(p_token text)
returns bigint language plpgsql security definer set search_path = login, public as $$
declare v bigint;
begin
  select ss.student_id into v from student_sessions ss
  join students s on s.student_id = ss.student_id
  where ss.token_hash = app_hash_secret(p_token, 'student-session')
    and ss.revoked_at is null and ss.expires_at > now() and s.is_active;
  if v is null then raise exception 'انتهت الجلسة. سجّل الدخول من جديد.' using errcode = '28000'; end if;
  update student_sessions set last_seen_at = now()
  where token_hash = app_hash_secret(p_token, 'student-session');
  return v;
end $$;

create or replace function login.student_record(p_token text)
returns jsonb language plpgsql security definer set search_path = login, public as $$
declare v bigint; v_st students;
begin
  v := app_require_student(p_token);
  select * into v_st from students where student_id = v;

  return jsonb_build_object(
    'student', jsonb_build_object('id', v_st.student_id, 'name', v_st.first_name || ' ' || v_st.last_name,
      'phone', v_st.phone, 'email', v_st.email, 'city', v_st.city, 'governorate', v_st.governorate,
      'level', v_st.academic_level, 'status', v_st.status),
    'courses', coalesce((
      select jsonb_agg(jsonb_build_object(
        'section_id', x.section_id, 'course_code', x.course_code, 'course_name', x.course_name,
        'section_no', x.section_no, 'room', x.room, 'teacher', x.teacher,
        'sessions', x.held, 'attended', x.attended, 'absent', x.absent,
        'percent', case when x.held = 0 then 0 else round(x.absent * 100.0 / x.held, 1) end,
        'warning', x.warn, 'block', x.mx,
        'state', case when x.held = 0 then 'no_sessions'
                      when x.absent * 100.0 / x.held >= x.mx then 'blocked'
                      when x.absent * 100.0 / x.held >= x.warn then 'warning'
                      else 'ok' end)
        order by x.course_code)
      from (
        select cs.section_id, c.course_code, c.name_ar as course_name, cs.section_no, cs.room,
               cs.absence_limit_percent as warn, cs.max_absence_percent as mx,
               (select string_agg(s2.full_name, '، ') from section_staff ss join staff s2 on s2.staff_id = ss.staff_id
                 where ss.section_id = cs.section_id) as teacher,
               (select count(*) from class_sessions s where s.section_id = cs.section_id and s.status in ('open','closed')) as held,
               (select count(*) from attendance_records a join class_sessions s3 on s3.session_id = a.session_id
                 where s3.section_id = cs.section_id and a.student_id = v and a.status in ('present','late')) as attended,
               (select count(*) from attendance_records a join class_sessions s3 on s3.session_id = a.session_id
                 where s3.section_id = cs.section_id and a.student_id = v and a.status = 'absent') as absent
        from enrollments e
        join course_sections cs on cs.section_id = e.section_id
        join courses c on c.course_id = cs.course_id
        where e.student_id = v and e.withdrawn_at is null and cs.is_active
      ) x), '[]'::jsonb),
    'next_session', (
      select jsonb_build_object('course_code', c.course_code, 'course_name', c.name_ar,
        'section_no', cs.section_no, 'room', cs.room, 'day_of_week', cs.day_of_week,
        'date', (current_date + ((cs.day_of_week - extract(dow from current_date)::int + 7) % 7)),
        'starts_at', cs.starts_at)
      from enrollments e
      join course_sections cs on cs.section_id = e.section_id
      join courses c on c.course_id = cs.course_id
      where e.student_id = v and e.withdrawn_at is null and cs.is_active and cs.day_of_week is not null
      order by ((cs.day_of_week - extract(dow from current_date)::int + 7) % 7), cs.starts_at
      limit 1)
  );
end $$;

-- ---------- تقارير الفصل والشعبة ----------
create or replace function login.staff_report(p_token text, p_term_id bigint default null)
returns jsonb language plpgsql security definer set search_path = login, public as $$
declare v bigint; v_all boolean;
begin
  v := app_require_staff(p_token);
  select s.can_view_all_sections into v_all from staff s where s.staff_id = v;

  return jsonb_build_object(
    'terms', coalesce((select jsonb_agg(jsonb_build_object('id', t.term_id, 'code', t.code, 'name', t.name_ar,
                 'is_active', t.is_active) order by t.code desc) from terms t), '[]'::jsonb),
    'sections', coalesce((
      select jsonb_agg(jsonb_build_object(
        'section_id', r.section_id, 'code', r.course_code || '-' || r.section_no,
        'course_code', r.course_code, 'course_name', r.course_name, 'section_no', r.section_no,
        'term_id', r.term_id, 'term_name', r.term_name, 'room', r.room,
        'students', r.students, 'sessions', r.held, 'absent_total', r.absent_total,
        'attendance_rate', case when r.held * r.students = 0 then 0
          else round((1 - r.absent_total::numeric / (r.held * r.students)) * 100, 1) end,
        'avg_absence', case when r.held * r.students = 0 then 0
          else round(r.absent_total * 100.0 / (r.held * r.students), 1) end,
        'warnings', r.warnings, 'blocked', r.blocked) order by r.course_code, r.section_no)
      from (
        select cs.section_id, c.course_code, c.name_ar as course_name, cs.section_no, cs.term_id,
               t.name_ar as term_name, cs.room,
               (select count(*) from enrollments e where e.section_id = cs.section_id and e.withdrawn_at is null) as students,
               (select count(*) from class_sessions s where s.section_id = cs.section_id and s.status in ('open','closed')) as held,
               (select count(*) from attendance_records a join class_sessions s2 on s2.session_id = a.session_id
                 where s2.section_id = cs.section_id and a.status = 'absent') as absent_total,
               (select count(*) from (
                  select e.student_id, cs.absence_limit_percent as w,
                    (select count(*) from attendance_records a join class_sessions s4 on s4.session_id = a.session_id
                      where s4.section_id = cs.section_id and a.student_id = e.student_id and a.status = 'absent') as ab,
                    (select count(*) from class_sessions s5 where s5.section_id = cs.section_id and s5.status in ('open','closed')) as n
                  from enrollments e where e.section_id = cs.section_id and e.withdrawn_at is null) q
                 where q.n > 0 and q.ab * 100.0 / q.n >= q.w) as warnings,
               (select count(*) from (
                  select e.student_id, cs.max_absence_percent as w,
                    (select count(*) from attendance_records a join class_sessions s4 on s4.session_id = a.session_id
                      where s4.section_id = cs.section_id and a.student_id = e.student_id and a.status = 'absent') as ab,
                    (select count(*) from class_sessions s5 where s5.section_id = cs.section_id and s5.status in ('open','closed')) as n
                  from enrollments e where e.section_id = cs.section_id and e.withdrawn_at is null) q
                 where q.n > 0 and q.ab * 100.0 / q.n >= q.w) as blocked
        from course_sections cs
        join courses c on c.course_id = cs.course_id
        join terms t on t.term_id = cs.term_id
        where cs.is_active
          and (p_term_id is null or cs.term_id = p_term_id)
          and (v_all or exists (select 1 from section_staff ss where ss.section_id = cs.section_id and ss.staff_id = v))
      ) r), '[]'::jsonb),
    'students', coalesce((
      select jsonb_agg(jsonb_build_object(
        'student_id', y.student_id, 'name', y.name, 'section_code', y.section_code,
        'course_code', y.course_code, 'held', y.n, 'absent', y.ab,
        'percent', case when y.n = 0 then 0 else round(y.ab * 100.0 / y.n, 1) end,
        'warning', y.warn, 'block', y.mx,
        'state', case when y.n = 0 then 'no_sessions'
                      when y.ab * 100.0 / y.n >= y.mx then 'blocked'
                      when y.ab * 100.0 / y.n >= y.warn then 'warning'
                      else 'ok' end) order by y.ab desc, y.name)
      from (
        select st.student_id, st.first_name || ' ' || st.last_name as name,
               c.course_code || '-' || cs.section_no as section_code, c.course_code,
               cs.absence_limit_percent as warn, cs.max_absence_percent as mx,
               (select count(*) from class_sessions s where s.section_id = cs.section_id and s.status in ('open','closed')) as n,
               (select count(*) from attendance_records a join class_sessions s2 on s2.session_id = a.session_id
                 where s2.section_id = cs.section_id and a.student_id = st.student_id and a.status = 'absent') as ab
        from enrollments e
        join students st on st.student_id = e.student_id
        join course_sections cs on cs.section_id = e.section_id
        join courses c on c.course_id = cs.course_id
        where e.withdrawn_at is null and cs.is_active
          and (p_term_id is null or cs.term_id = p_term_id)
          and (v_all or exists (select 1 from section_staff ss where ss.section_id = cs.section_id and ss.staff_id = v))
      ) y), '[]'::jsonb)
  );
end $$;

-- ---------- الصلاحيات ----------
grant execute on function
  login.staff_me(text),
  login.app_require_settings(text),
  login.admin_structure(text),
  login.admin_save_faculty(text, bigint, text, text, text, boolean),
  login.admin_save_department(text, bigint, bigint, text, text, text, boolean),
  login.admin_save_term(text, bigint, text, text, date, date, boolean),
  login.admin_save_course(text, bigint, text, text, bigint, text, smallint, smallint, boolean),
  login.admin_save_section(text, bigint, bigint, bigint, smallint, text, smallint, time, time, int, double precision, double precision, int, numeric, numeric, boolean),
  login.admin_archive(text, text, bigint, boolean),
  login.admin_section_staff(text, bigint, text[]),
  login.staff_students(text, text, text, bigint),
  login.staff_save_student(text, bigint, text, text, text, text, text, text, smallint, bigint, bigint),
  login.staff_enroll(text, bigint, bigint[], text),
  login.staff_import_students(text, jsonb),
  login.staff_new_students(text, bigint),
  login.staff_new_action(text, bigint, text),
  login.staff_report(text, bigint),
  login.public_registration_options(),
  login.public_register(text, bigint[], text, int, text, text, text),
  login.student_login(text, text),
  login.student_logout(text),
  login.student_record(text),
  login.app_require_student(text)
to anon, authenticated;


-- إصلاح: إعادة فتح محاضرة قائمة كانت تفشل بسبب التباس اسم session_id
create or replace function login.staff_open_session(p_token text, p_section_id bigint,
                                              p_topic text default null, p_date date default null)
returns table (session_id bigint, qr_token uuid, session_date date)
language plpgsql security definer set search_path = login, public as $$
declare v_staff bigint; v_id bigint; v_qr uuid; v_date date;
begin
  v_staff := app_require_staff(p_token);
  if not app_teaches(v_staff, p_section_id) then
    raise exception 'هذه الشعبة ليست من مقرراتك' using errcode = '42501';
  end if;
  v_date := coalesce(p_date, current_date);
  select s.session_id into v_id from class_sessions s
  where s.section_id = p_section_id and s.session_date = v_date
  order by s.session_id desc limit 1;
  if v_id is null then
    insert into class_sessions(section_id, session_date, topic, status, opened_at, created_by_staff_id)
    values (p_section_id, v_date, p_topic, 'open', now(), v_staff)
    returning class_sessions.session_id, class_sessions.qr_token into v_id, v_qr;
  else
    update class_sessions set status = 'open', opened_at = coalesce(opened_at, now()),
           topic = coalesce(p_topic, topic)
    where class_sessions.session_id = v_id
    returning class_sessions.qr_token into v_qr;
  end if;
  perform app_audit('staff', v_staff, 'open_session', 'class_session', v_id::text, null);
  return query select v_id, v_qr, v_date;
end $$;

-- ---------- إنشاء طالب من شؤون الطلاب (نفس شكل التسجيل الذاتي) ----------
create or replace function login.staff_create_student(p_token text, p_full_name text, p_phone text,
        p_age int, p_email text, p_governorate text, p_pin text, p_section_ids bigint[])
returns table (student_no bigint, course_list text)
language plpgsql security definer set search_path = login, public as $$
declare
  v bigint; v_name text; v_first text; v_last text; v_email text; v_gov text;
  v_ids bigint[]; v_no bigint; v_salt text; v_valid int; v_codes text;
begin
  v := app_require_affairs(p_token);

  v_name := regexp_replace(trim(coalesce(p_full_name,'')), '\s+', ' ', 'g');
  if length(v_name) < 3 then raise exception 'الاسم الكامل مطلوب.'; end if;
  if length(v_name) > 80 then raise exception 'الاسم طويل جداً (80 حرفاً كحد أقصى).'; end if;
  if v_name !~ '^[\u0600-\u06FFA-Za-z\s.''-]+$' then raise exception 'الاسم يحتوي على رموز غير مسموحة.'; end if;
  if array_length(string_to_array(v_name, ' '), 1) < 2 then raise exception 'اكتب الاسم الأول واسم العائلة.'; end if;
  v_first := split_part(v_name, ' ', 1);
  v_last := trim(substr(v_name, length(v_first) + 2));

  if trim(coalesce(p_phone,'')) !~ '^01[0125][0-9]{8}$' then
    raise exception 'رقم الموبايل غير صحيح. اكتبه بالشكل 01xxxxxxxxx.';
  end if;
  if p_age is null or p_age < 15 or p_age > 80 then raise exception 'العمر يجب أن يكون بين 15 و80.'; end if;
  v_gov := trim(coalesce(p_governorate,''));
  if not (v_gov = any(app_governorates())) then raise exception 'اختر المحافظة من القائمة.'; end if;
  v_email := nullif(lower(trim(coalesce(p_email,''))), '');
  if v_email is not null and v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'البريد الإلكتروني غير صحيح.'; end if;
  if coalesce(p_pin,'') !~ '^[0-9]{6}$' then raise exception 'الرقم السري يجب أن يكون 6 أرقام.'; end if;

  select array_agg(distinct x) into v_ids from unnest(coalesce(p_section_ids, array[]::bigint[])) x;
  if v_ids is null or array_length(v_ids, 1) is null then raise exception 'اختر مقرراً واحداً على الأقل.'; end if;
  select count(*) into v_valid from course_sections cs
   where cs.section_id = any(v_ids) and cs.is_active;
  if v_valid <> array_length(v_ids, 1) then raise exception 'إحدى الشعب المختارة غير متاحة.'; end if;

  select string_agg(c.course_code || '-' || cs.section_no, '، ' order by c.course_code, cs.section_no)
    into v_codes
  from course_sections cs join courses c on c.course_id = cs.course_id
  where cs.section_id = any(v_ids);

  v_no := nextval('login.student_no_seq')::bigint;
  v_salt := replace(gen_random_uuid()::text, '-', '');

  insert into students(student_id, first_name, last_name, phone, email, governorate, age,
                       status, is_new, registered_self, pin_salt, pin_hash, created_by_staff_id)
  overriding system value
  values (v_no, v_first, v_last, trim(p_phone), v_email, v_gov, p_age,
          'approved', false, false, v_salt, app_hash_secret(p_pin, v_salt), v);

  insert into enrollments(section_id, student_id)
  select x, v_no from unnest(v_ids) x
  on conflict (section_id, student_id) do update set withdrawn_at = null;

  perform app_audit('staff', v, 'student_create', 'students', v_no::text, jsonb_build_object('sections', v_ids));

  student_no := v_no; course_list := v_codes;
  return next;
exception
  when unique_violation then
    raise exception 'هذا الموبايل أو البريد مسجّل بالفعل.';
end $$;

-- ---------- الطالب يغيّر رقمه السري بنفسه ----------
create or replace function login.student_change_pin(p_token text, p_current text, p_new text)
returns text language plpgsql security definer set search_path = login, public as $$
declare v bigint; v_st students; v_salt text;
begin
  v := app_require_student(p_token);
  select * into v_st from students where student_id = v;
  if v_st.pin_hash is null then raise exception 'لا يوجد رقم سري لهذا الحساب بعد.'; end if;
  if app_hash_secret(p_current, v_st.pin_salt) <> v_st.pin_hash then
    raise exception 'الرقم السري الحالي غير صحيح.';
  end if;
  if coalesce(p_new,'') !~ '^[0-9]{6}$' then raise exception 'الرقم السري الجديد يجب أن يكون 6 أرقام.'; end if;
  if p_new = p_current then raise exception 'اختر رقماً سرياً مختلفاً عن الحالي.'; end if;
  v_salt := replace(gen_random_uuid()::text, '-', '');
  update students set pin_salt = v_salt, pin_hash = app_hash_secret(p_new, v_salt), updated_at = now()
  where student_id = v;
  perform app_audit('student', v, 'change_pin', 'students', v::text, null);
  return 'تم تغيير الرقم السري';
end $$;

grant execute on function
  login.staff_create_student(text, text, text, int, text, text, text, bigint[]),
  login.student_change_pin(text, text, text)
to anon, authenticated;

-- إعادة تحميل ذاكرة PostgREST حتى ترى الدوال الجديدة فوراً
notify pgrst, 'reload schema';

-- ============================================================
--  التحقق النهائي: عدد الصفوف في كل جدول
-- ============================================================
select v.tbl as "الجدول", v.n as "الصفوف"
from (values
  ('faculties',          (select count(*) from login.faculties)),
  ('departments',        (select count(*) from login.departments)),
  ('terms',              (select count(*) from login.terms)),
  ('staff',              (select count(*) from login.staff)),
  ('staff_sessions',     (select count(*) from login.staff_sessions)),
  ('students',           (select count(*) from login.students)),
  ('courses',            (select count(*) from login.courses)),
  ('course_sections',    (select count(*) from login.course_sections)),
  ('section_staff',      (select count(*) from login.section_staff)),
  ('enrollments',        (select count(*) from login.enrollments)),
  ('class_sessions',     (select count(*) from login.class_sessions)),
  ('attendance_records', (select count(*) from login.attendance_records)),
  ('audit_log',          (select count(*) from login.audit_log)),
  ('settings',           (select count(*) from login.settings))
) as v(tbl, n);

-- سطر واحد يلخّص كل شيء
select format(
  'تم التثبيت ✓ — الجداول: %s، الدوال: %s، الكليات: %s، الأقسام: %s، الفصول: %s، هيئة التدريس: %s، المقررات: %s، الشعب: %s، الطلاب: %s، التسجيلات: %s، المحاضرات: %s، سجلات الحضور: %s',
  (select count(*) from pg_class c join pg_namespace n on n.oid = c.relnamespace
     where n.nspname = 'login' and c.relkind = 'r'),
  (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'login'),
  (select count(*) from login.faculties),
  (select count(*) from login.departments),
  (select count(*) from login.terms),
  (select count(*) from login.staff),
  (select count(*) from login.courses),
  (select count(*) from login.course_sections),
  (select count(*) from login.students),
  (select count(*) from login.enrollments),
  (select count(*) from login.class_sessions),
  (select count(*) from login.attendance_records)
) as "نتيجة التثبيت";
