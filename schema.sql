-- ============================================================
--  نظام الحضور الجامعي — مخطط قاعدة البيانات (المرحلة 1)
--  Supabase / PostgreSQL 14+
--  آمن لإعادة التنفيذ: كل شيء بـ IF NOT EXISTS أو CREATE OR REPLACE
--  لا يحذف أي جدول ولا أي صف.
--
--  طريقة الاستخدام:
--   1. الصق الملف كاملاً في Supabase → SQL Editor → Run.
--   2. أضف عضو هيئة التدريس الأول ثم عيّن كلمة مروره:
--        select app_set_staff_password('S-1001', 'ChangeMe123');
--      (هذه الدالة متاحة من SQL Editor فقط، وليست مكشوفة للموقع)
--   3. كل وصول الموقع للبيانات يمر من الدوال في نهاية الملف،
--      والجداول عليها RLS وصلاحيات anon مسحوبة.
-- ============================================================

create schema if not exists login;

-- 1) الجداول المرجعية ------------------------------------------------
create table if not exists login.faculties (
  faculty_id   bigint generated always as identity primary key,
  code         text not null unique,
  name_ar      text not null,
  name_en      text,
  created_at   timestamptz not null default now()
);

create table if not exists login.departments (
  department_id bigint generated always as identity primary key,
  faculty_id    bigint not null references login.faculties(faculty_id),
  code          text not null unique,
  name_ar       text not null,
  name_en       text,
  created_at    timestamptz not null default now()
);

create table if not exists login.terms (
  term_id    bigint generated always as identity primary key,
  code       text not null unique,           -- 2026-FALL
  name_ar    text not null,
  starts_on  date,
  ends_on    date,
  is_active  boolean not null default true,
  created_at timestamptz not null default now()
);

-- 2) هيئة التدريس ----------------------------------------------------
create table if not exists login.staff (
  staff_id         bigint generated always as identity primary key,
  staff_code       text not null unique,      -- الرقم الوظيفي
  full_name        text not null,
  email            text unique,
  phone            text,
  department_id    bigint references login.departments(department_id),
  academic_title   text,                      -- أستاذ / أستاذ مساعد / مدرس / معيد
  is_active        boolean not null default true,
  password_hash    text,
  password_salt    text,
  must_change_password boolean not null default true,
  failed_attempts  int not null default 0,
  locked_until     timestamptz,
  last_login_at    timestamptz,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now()
);

create table if not exists login.staff_sessions (
  session_id   uuid primary key default gen_random_uuid(),
  staff_id     bigint not null references login.staff(staff_id) on delete cascade,
  token_hash   text not null unique,
  created_at   timestamptz not null default now(),
  last_seen_at timestamptz,
  expires_at   timestamptz not null,
  revoked_at   timestamptz
);

-- 3) الطلاب ----------------------------------------------------------
create table if not exists login.students (
  student_id      bigint generated always as identity primary key,   -- الرقم الجامعي
  first_name      text not null,
  last_name       text not null,
  phone           text not null unique,
  email           text not null unique,
  city            text,
  region          text,
  department_id   bigint references login.departments(department_id),
  academic_level  smallint,
  is_active       boolean not null default true,
  pin_hash        text,
  pin_salt        text,
  created_by_staff_id bigint references login.staff(staff_id),
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  deactivated_at  timestamptz
);

-- 4) المقررات والشعب -------------------------------------------------
create table if not exists login.courses (
  course_id    bigint generated always as identity primary key,
  course_code  text not null unique,
  name_ar      text not null,
  name_en      text,
  department_id bigint references login.departments(department_id),
  credit_hours smallint not null default 3,
  level        smallint,
  description  text,
  is_active    boolean not null default true,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

create table if not exists login.course_sections (
  section_id        bigint generated always as identity primary key,
  course_id         bigint not null references login.courses(course_id),
  term_id           bigint not null references login.terms(term_id),
  section_no        smallint not null default 1,
  room              text,
  day_of_week       smallint check (day_of_week between 0 and 6),  -- 0 الأحد
  starts_at         time,
  ends_at           time,
  latitude          double precision,        -- موقع القاعة
  longitude         double precision,
  radius_meters     int not null default 150,
  absence_limit_percent  numeric(5,2) not null default 10,  -- حد الإنذار
  max_absence_percent    numeric(5,2) not null default 25,  -- حد الحرمان
  is_active         boolean not null default true,
  created_at        timestamptz not null default now(),
  unique (course_id, term_id, section_no)
);

create table if not exists login.section_staff (
  section_id bigint not null references login.course_sections(section_id) on delete cascade,
  staff_id   bigint not null references login.staff(staff_id) on delete cascade,
  role       text not null default 'teacher' check (role in ('teacher','assistant','coordinator')),
  primary key (section_id, staff_id)
);

create table if not exists login.enrollments (
  enrollment_id bigint generated always as identity primary key,
  section_id    bigint not null references login.course_sections(section_id) on delete cascade,
  student_id    bigint not null references login.students(student_id),
  enrolled_at   timestamptz not null default now(),
  withdrawn_at  timestamptz,
  unique (section_id, student_id)
);

-- 5) المحاضرات وسجلات الحضور ----------------------------------------
create table if not exists login.class_sessions (
  session_id      bigint generated always as identity primary key,
  section_id      bigint not null references login.course_sections(section_id) on delete cascade,
  session_date    date not null,
  starts_at       timestamptz,
  ends_at         timestamptz,
  topic           text,
  status          text not null default 'scheduled'
                  check (status in ('scheduled','open','closed','cancelled')),
  qr_token        uuid not null default gen_random_uuid(),
  opened_at       timestamptz,
  closed_at       timestamptz,
  created_by_staff_id bigint references login.staff(staff_id),
  created_at      timestamptz not null default now(),
  unique (section_id, session_date, starts_at)
);

create table if not exists login.attendance_records (
  record_id        bigint generated always as identity primary key,
  session_id       bigint not null references login.class_sessions(session_id) on delete cascade,
  student_id       bigint not null references login.students(student_id),
  status           text not null default 'present'
                   check (status in ('present','absent','late','excused')),
  source           text not null default 'staff'
                   check (source in ('gps','qr','staff','manual')),
  marked_by_staff_id bigint references login.staff(staff_id),
  checked_in_at    timestamptz,
  latitude         double precision,
  longitude        double precision,
  accuracy_m       double precision,
  distance_m       double precision,
  device_note      text,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  unique (session_id, student_id)
);

-- 6) سجل التغييرات والإعدادات ---------------------------------------
create table if not exists login.audit_log (
  log_id     bigint generated always as identity primary key,
  actor_type text not null default 'staff',
  actor_id   bigint,
  action     text not null,
  entity     text,
  entity_id  text,
  detail     jsonb,
  created_at timestamptz not null default now()
);

create table if not exists login.settings (
  setting_key text primary key,
  value       jsonb not null,
  updated_at  timestamptz not null default now()
);

insert into login.settings(setting_key, value) values
  ('absence_warning_percent', '10'::jsonb),
  ('absence_block_percent',   '25'::jsonb),
  ('registration_open',       'true'::jsonb),
  ('system_name',             '"جامعة دمنهور"'::jsonb),
  ('timezone',                '"Africa/Cairo"'::jsonb)
on conflict (setting_key) do nothing;

-- ============================================================
--  دوال المصادقة والبيانات (SECURITY DEFINER)
--  كل قراءة أو كتابة من الموقع تمر من هنا، ولا يوجد وصول مباشر للجداول.
-- ============================================================

create or replace function login.app_hash_secret(p_secret text, p_salt text)
returns text language sql immutable as $$
  select encode(sha256(convert_to(coalesce(p_salt,'') || ':' || coalesce(p_secret,''), 'UTF8')), 'hex');
$$;

-- يعيد staff_id لصاحب التوكن الصالح، وإلا يرفع خطأ
create or replace function login.app_require_staff(p_token text)
returns bigint language plpgsql security definer set search_path = login, public as $$
declare v_staff bigint;
begin
  if p_token is null or length(p_token) < 20 then
    raise exception 'الجلسة غير صالحة. سجّل الدخول من جديد.' using errcode = '28000';
  end if;

  select s.staff_id into v_staff
  from staff_sessions ss
  join staff s on s.staff_id = ss.staff_id
  where ss.token_hash = app_hash_secret(p_token, 'staff-session')
    and ss.revoked_at is null
    and ss.expires_at > now()
    and s.is_active;

  if v_staff is null then
    raise exception 'انتهت الجلسة. سجّل الدخول من جديد.' using errcode = '28000';
  end if;

  update staff_sessions set last_seen_at = now()
  where token_hash = app_hash_secret(p_token, 'staff-session');

  return v_staff;
end $$;

create or replace function login.staff_login(p_code text, p_password text)
returns table (token text, staff_id bigint, full_name text, staff_code text,
               academic_title text, department_ar text, must_change_password boolean)
language plpgsql security definer set search_path = login, public as $$
declare v staff; v_token text;
begin
  select * into v from staff s where lower(s.staff_code) = lower(trim(p_code));

  if not found then
    raise exception 'الرقم الوظيفي أو كلمة المرور غير صحيحة' using errcode = '28000';
  end if;
  if not v.is_active then
    raise exception 'هذا الحساب غير مفعّل. راجع شؤون أعضاء هيئة التدريس.' using errcode = '28000';
  end if;
  if v.locked_until is not null and v.locked_until > now() then
    raise exception 'تم إيقاف المحاولات مؤقتاً. حاول بعد 15 دقيقة.' using errcode = '28000';
  end if;
  if v.password_hash is null then
    raise exception 'لم يتم تعيين كلمة مرور لهذا الحساب بعد.' using errcode = '28000';
  end if;

  if app_hash_secret(p_password, v.password_salt) <> v.password_hash then
    update staff set failed_attempts = failed_attempts + 1,
      locked_until = case when failed_attempts + 1 >= 5 then now() + interval '15 minutes' else locked_until end
    where staff.staff_id = v.staff_id;
    raise exception 'الرقم الوظيفي أو كلمة المرور غير صحيحة' using errcode = '28000';
  end if;

  update staff set failed_attempts = 0, locked_until = null, last_login_at = now()
  where staff.staff_id = v.staff_id;

  v_token := replace(gen_random_uuid()::text,'-','') || replace(gen_random_uuid()::text,'-','');

  insert into staff_sessions(staff_id, token_hash, expires_at)
  values (v.staff_id, app_hash_secret(v_token, 'staff-session'), now() + interval '12 hours');

  insert into audit_log(actor_type, actor_id, action, entity, entity_id)
  values ('staff', v.staff_id, 'login', 'staff', v.staff_id::text);

  return query
    select v_token, v.staff_id, v.full_name, v.staff_code, v.academic_title,
           (select d.name_ar from departments d where d.department_id = v.department_id),
           v.must_change_password;
end $$;

create or replace function login.staff_logout(p_token text)
returns table (success boolean) language plpgsql security definer set search_path = login, public as $$
begin
  update staff_sessions set revoked_at = now()
  where token_hash = app_hash_secret(p_token, 'staff-session') and revoked_at is null;
  return query select true;
end $$;

create or replace function login.staff_change_password(p_token text, p_current text, p_new text)
returns table (success boolean) language plpgsql security definer set search_path = login, public as $$
declare v_staff bigint; v staff;
begin
  v_staff := app_require_staff(p_token);
  select * into v from staff where staff_id = v_staff;

  if app_hash_secret(p_current, v.password_salt) <> v.password_hash then
    raise exception 'كلمة المرور الحالية غير صحيحة' using errcode = '28000';
  end if;
  if length(coalesce(p_new,'')) < 6 then
    raise exception 'كلمة المرور الجديدة قصيرة (6 أحرف على الأقل)';
  end if;

  update staff set password_hash = app_hash_secret(p_new, v.password_salt),
                   must_change_password = false, updated_at = now()
  where staff_id = v_staff;

  update staff_sessions set revoked_at = now()
  where staff_id = v_staff and revoked_at is null
    and token_hash <> app_hash_secret(p_token, 'staff-session');

  insert into audit_log(actor_type, actor_id, action, entity, entity_id)
  values ('staff', v_staff, 'change_password', 'staff', v_staff::text);

  return query select true;
end $$;

-- الشعب التي يدرّسها عضو هيئة التدريس
create or replace function login.staff_sections(p_token text)
returns table (section_id bigint, course_code text, course_name text, section_no smallint,
               term_name text, room text, day_of_week smallint, starts_at time, ends_at time,
               students_count bigint, sessions_held bigint, open_session_id bigint,
               role text)
language plpgsql security definer set search_path = login, public as $$
declare v_staff bigint;
begin
  v_staff := app_require_staff(p_token);

  return query
  select cs.section_id, c.course_code, c.name_ar, cs.section_no, t.name_ar, cs.room,
         cs.day_of_week, cs.starts_at, cs.ends_at,
         (select count(*) from enrollments e where e.section_id = cs.section_id and e.withdrawn_at is null),
         (select count(*) from class_sessions s where s.section_id = cs.section_id and s.status in ('open','closed')),
         (select s.session_id from class_sessions s where s.section_id = cs.section_id and s.status = 'open'
            order by s.session_date desc limit 1),
         st.role
  from course_sections cs
  join section_staff st on st.section_id = cs.section_id and st.staff_id = v_staff
  join courses c on c.course_id = cs.course_id
  join terms t on t.term_id = cs.term_id
  where cs.is_active
  order by c.course_code, cs.section_no;
end $$;

-- كروت الإحصاء في اللوحة
create or replace function login.staff_overview(p_token text)
returns table (sections bigint, students bigint, today_sessions bigint, open_sessions bigint,
               warnings bigint, avg_absence numeric)
language plpgsql security definer set search_path = login, public as $$
declare v_staff bigint;
begin
  v_staff := app_require_staff(p_token);

  return query
  with mine as (
    select cs.section_id, cs.absence_limit_percent
    from course_sections cs
    join section_staff st on st.section_id = cs.section_id and st.staff_id = v_staff
    where cs.is_active
  ), per_student as (
    select m.section_id, e.student_id, m.absence_limit_percent,
           (select count(*) from class_sessions s where s.section_id = m.section_id and s.status in ('open','closed')) as held,
           (select count(*) from attendance_records a join class_sessions s2 on s2.session_id = a.session_id
             where s2.section_id = m.section_id and a.student_id = e.student_id and a.status = 'absent') as absent
    from mine m join enrollments e on e.section_id = m.section_id and e.withdrawn_at is null
  )
  select
    (select count(*) from mine),
    (select count(*) from per_student),
    (select count(*) from class_sessions s join mine m on m.section_id = s.section_id where s.session_date = current_date),
    (select count(*) from class_sessions s join mine m on m.section_id = s.section_id where s.status = 'open'),
    (select count(*) from per_student where held > 0 and absent * 100.0 / held >= absence_limit_percent),
    (select round(coalesce(avg(case when held > 0 then absent * 100.0 / held end), 0), 1) from per_student);
end $$;

-- كشف الطلاب مع عدد الغياب والنسبة
create or replace function login.staff_roster(p_token text, p_section_id bigint)
returns table (student_id bigint, full_name text, phone text, level smallint,
               sessions_held bigint, absences bigint, absence_percent numeric,
               warning_percent numeric, max_percent numeric, state text, last_seen date)
language plpgsql security definer set search_path = login, public as $$
declare v_staff bigint; v_limit numeric; v_max numeric;
begin
  v_staff := app_require_staff(p_token);

  if not exists (select 1 from section_staff where section_id = p_section_id and staff_id = v_staff) then
    raise exception 'هذه الشعبة ليست من مقرراتك' using errcode = '42501';
  end if;

  select absence_limit_percent, max_absence_percent into v_limit, v_max
  from course_sections where section_id = p_section_id;

  return query
  with held as (
    select count(*) as n from class_sessions
    where section_id = p_section_id and status in ('open','closed')
  )
  select e.student_id,
         s.first_name || ' ' || s.last_name,
         s.phone, s.academic_level,
         (select n from held),
         coalesce(ab.n, 0),
         case when (select n from held) = 0 then 0
              else round(coalesce(ab.n,0) * 100.0 / (select n from held), 1) end,
         v_limit, v_max,
         case when (select n from held) = 0 then 'no_sessions'
              when coalesce(ab.n,0) * 100.0 / (select n from held) >= v_max then 'blocked'
              when coalesce(ab.n,0) * 100.0 / (select n from held) >= v_limit then 'warning'
              else 'ok' end,
         (select max(a.checked_in_at)::date from attendance_records a
           join class_sessions cs2 on cs2.session_id = a.session_id
          where cs2.section_id = p_section_id and a.student_id = e.student_id and a.status = 'present')
  from enrollments e
  join students s on s.student_id = e.student_id
  left join (
    select a.student_id, count(*) as n
    from attendance_records a
    join class_sessions cs on cs.session_id = a.session_id
    where cs.section_id = p_section_id and a.status = 'absent'
    group by a.student_id
  ) ab on ab.student_id = e.student_id
  where e.section_id = p_section_id and e.withdrawn_at is null
  order by s.first_name, s.last_name;
end $$;

-- المحاضرات
create or replace function login.staff_sessions(p_token text, p_section_id bigint)
returns table (session_id bigint, session_date date, topic text, status text,
               present_count bigint, absent_count bigint, total_count bigint)
language plpgsql security definer set search_path = login, public as $$
declare v_staff bigint;
begin
  v_staff := app_require_staff(p_token);
  if not exists (select 1 from section_staff where section_id = p_section_id and staff_id = v_staff) then
    raise exception 'هذه الشعبة ليست من مقرراتك' using errcode = '42501';
  end if;

  return query
  select s.session_id, s.session_date, s.topic, s.status,
         (select count(*) from attendance_records a where a.session_id = s.session_id and a.status in ('present','late')),
         (select count(*) from attendance_records a where a.session_id = s.session_id and a.status = 'absent'),
         (select count(*) from enrollments e where e.section_id = p_section_id and e.withdrawn_at is null)
  from class_sessions s
  where s.section_id = p_section_id
  order by s.session_date desc, s.session_id desc;
end $$;

create or replace function login.staff_open_session(p_token text, p_section_id bigint,
                                              p_topic text default null, p_date date default null)
returns table (session_id bigint, qr_token uuid, session_date date)
language plpgsql security definer set search_path = login, public as $$
declare v_staff bigint; v_id bigint; v_qr uuid; v_date date;
begin
  v_staff := app_require_staff(p_token);
  if not exists (select 1 from section_staff where section_id = p_section_id and staff_id = v_staff) then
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
    where session_id = v_id
    returning class_sessions.qr_token into v_qr;
  end if;

  insert into audit_log(actor_type, actor_id, action, entity, entity_id)
  values ('staff', v_staff, 'open_session', 'class_session', v_id::text);

  return query select v_id, v_qr, v_date;
end $$;

create or replace function login.staff_close_session(p_token text, p_session_id bigint)
returns table (success boolean, closed_at timestamptz)
language plpgsql security definer set search_path = login, public as $$
declare v_staff bigint; v_section bigint; v_time timestamptz;
begin
  v_staff := app_require_staff(p_token);

  select s.section_id into v_section from class_sessions s where s.session_id = p_session_id;
  if v_section is null then raise exception 'المحاضرة غير موجودة'; end if;
  if not exists (select 1 from section_staff where section_id = v_section and staff_id = v_staff) then
    raise exception 'هذه المحاضرة ليست من مقرراتك' using errcode = '42501';
  end if;

  update class_sessions set status = 'closed', closed_at = now(), ends_at = coalesce(ends_at, now())
  where class_sessions.session_id = p_session_id
  returning class_sessions.closed_at into v_time;

  -- من لم يُسجّل حضوره حتى إغلاق المحاضرة يُسجّل غائباً
  insert into attendance_records(session_id, student_id, status, source, marked_by_staff_id)
  select p_session_id, e.student_id, 'absent', 'staff', v_staff
  from enrollments e
  where e.section_id = v_section and e.withdrawn_at is null
    and not exists (select 1 from attendance_records a
                    where a.session_id = p_session_id and a.student_id = e.student_id)
  on conflict (session_id, student_id) do nothing;

  insert into audit_log(actor_type, actor_id, action, entity, entity_id)
  values ('staff', v_staff, 'close_session', 'class_session', p_session_id::text);

  return query select true, v_time;
end $$;

create or replace function login.staff_session(p_token text, p_session_id bigint)
returns table (session_id bigint, section_id bigint, course_code text, course_name text,
               section_no smallint, room text, session_date date, topic text, status text,
               qr_token uuid, opened_at timestamptz, closed_at timestamptz,
               present_count bigint, absent_count bigint, total_count bigint)
language plpgsql security definer set search_path = login, public as $$
declare v_staff bigint;
begin
  v_staff := app_require_staff(p_token);

  return query
  select s.session_id, s.section_id, c.course_code, c.name_ar, cs.section_no, cs.room,
         s.session_date, s.topic, s.status, s.qr_token, s.opened_at, s.closed_at,
         (select count(*) from attendance_records a where a.session_id = s.session_id and a.status in ('present','late')),
         (select count(*) from attendance_records a where a.session_id = s.session_id and a.status = 'absent'),
         (select count(*) from enrollments e where e.section_id = s.section_id and e.withdrawn_at is null)
  from class_sessions s
  join course_sections cs on cs.section_id = s.section_id
  join courses c on c.course_id = cs.course_id
  join section_staff st on st.section_id = s.section_id and st.staff_id = v_staff
  where s.session_id = p_session_id;
end $$;

create or replace function login.staff_session_roster(p_token text, p_session_id bigint)
returns table (student_id bigint, full_name text, status text, checked_in_at timestamptz,
               source text, distance_m double precision, accuracy_m double precision,
               absences bigint, sessions_held bigint, absence_percent numeric)
language plpgsql security definer set search_path = login, public as $$
declare v_staff bigint; v_section bigint;
begin
  v_staff := app_require_staff(p_token);

  select s.section_id into v_section from class_sessions s where s.session_id = p_session_id;
  if v_section is null then raise exception 'المحاضرة غير موجودة'; end if;
  if not exists (select 1 from section_staff where section_id = v_section and staff_id = v_staff) then
    raise exception 'هذه المحاضرة ليست من مقرراتك' using errcode = '42501';
  end if;

  return query
  with held as (
    select count(*) as n from class_sessions cs
    where cs.section_id = v_section and cs.status in ('open','closed')
  )
  select e.student_id, s.first_name || ' ' || s.last_name,
         coalesce(a.status, 'none'), a.checked_in_at, a.source, a.distance_m, a.accuracy_m,
         (select count(*) from attendance_records ar join class_sessions cs on cs.session_id = ar.session_id
           where cs.section_id = v_section and ar.student_id = e.student_id and ar.status = 'absent'),
         (select n from held),
         case when (select n from held) = 0 then 0
              else round((select count(*) from attendance_records ar join class_sessions cs on cs.session_id = ar.session_id
                          where cs.section_id = v_section and ar.student_id = e.student_id and ar.status = 'absent') * 100.0
                          / (select n from held), 1) end
  from enrollments e
  join students s on s.student_id = e.student_id
  left join attendance_records a on a.session_id = p_session_id and a.student_id = e.student_id
  where e.section_id = v_section and e.withdrawn_at is null
  order by (a.status is null), s.first_name, s.last_name;
end $$;

create or replace function login.staff_mark(p_token text, p_session_id bigint,
                                      p_student_ids bigint[], p_status text)
returns table (updated int)
language plpgsql security definer set search_path = login, public as $$
declare v_staff bigint; v_section bigint; v_n int;
begin
  v_staff := app_require_staff(p_token);

  if p_status not in ('present','absent','late','excused') then
    raise exception 'حالة غير معروفة: %', p_status;
  end if;

  select s.section_id into v_section from class_sessions s where s.session_id = p_session_id;
  if v_section is null then raise exception 'المحاضرة غير موجودة'; end if;
  if not exists (select 1 from section_staff where section_id = v_section and staff_id = v_staff) then
    raise exception 'هذه المحاضرة ليست من مقرراتك' using errcode = '42501';
  end if;

  insert into attendance_records(session_id, student_id, status, source, marked_by_staff_id, checked_in_at)
  select p_session_id, x.student_id, p_status, 'staff', v_staff,
         case when p_status in ('present','late') then now() else null end
  from unnest(p_student_ids) as x(student_id)
  join enrollments e on e.section_id = v_section and e.student_id = x.student_id and e.withdrawn_at is null
  on conflict (session_id, student_id) do update
    set status = excluded.status,
        source = 'staff',
        marked_by_staff_id = v_staff,
        checked_in_at = case when excluded.status in ('present','late') then now() else null end,
        updated_at = now();

  get diagnostics v_n = row_count;

  insert into audit_log(actor_type, actor_id, action, entity, entity_id, detail)
  values ('staff', v_staff, 'mark_' || p_status, 'class_session', p_session_id::text,
          jsonb_build_object('students', p_student_ids, 'count', v_n));

  return query select v_n;
end $$;

-- ============================================================
--  بوابة الطالب: تسجيل الحضور بالموقع الجغرافي (المرحلة 2)
-- ============================================================

-- معلومات المحاضرة من رمز QR (بلا مصادقة، لا تكشف بيانات طلاب)
create or replace function login.student_session_info(p_qr_token uuid)
returns table (session_id bigint, course_code text, course_name text, section_no smallint,
               room text, session_date date, status text)
language plpgsql security definer set search_path = login, public as $$
begin
  return query
  select s.session_id, c.course_code, c.name_ar, cs.section_no, cs.room, s.session_date, s.status
  from class_sessions s
  join course_sections cs on cs.section_id = s.section_id
  join courses c on c.course_id = cs.course_id
  where s.qr_token = p_qr_token;
end $$;

create or replace function login.student_checkin(p_code bigint, p_pin text, p_qr_token uuid,
                                           p_latitude double precision, p_longitude double precision,
                                           p_accuracy double precision)
returns table (success boolean, message text, status text, course_name text, checked_in_at timestamptz)
language plpgsql security definer set search_path = login, public as $$
declare
  v_student students; v_session class_sessions; v_section course_sections;
  v_course text; v_distance double precision; v_lat double precision; v_lng double precision;
  v_max int; v_acc double precision; v_salt text;
begin
  select * into v_student from students where student_id = p_code;
  if not found then
    return query select false, 'الرقم الجامعي غير صحيح. تأكد منه وحاول مرة أخرى.', null::text, null::text, null::timestamptz;
    return;
  end if;
  if not v_student.is_active then
    return query select false, 'سجلك غير مفعّل. راجع شؤون الطلاب.', null::text, null::text, null::timestamptz;
    return;
  end if;

  select * into v_session from class_sessions where qr_token = p_qr_token;
  if not found then
    return query select false, 'رمز المحاضرة غير صحيح.', null::text, null::text, null::timestamptz;
    return;
  end if;
  if v_session.status <> 'open' then
    return query select false, 'تسجيل الحضور لهذه المحاضرة مغلق.', null::text, null::text, null::timestamptz;
    return;
  end if;

  select * into v_section from course_sections where section_id = v_session.section_id;
  select c.name_ar into v_course from courses c where c.course_id = v_section.course_id;

  if not exists (select 1 from enrollments e
                 where e.section_id = v_section.section_id and e.student_id = p_code and e.withdrawn_at is null) then
    return query select false, 'أنت غير مسجّل في هذه المادة.', null::text, v_course, null::timestamptz;
    return;
  end if;

  -- كلمة السر: أول استخدام يُثبّتها الطالب
  if v_student.pin_hash is null then
    if length(coalesce(p_pin,'')) < 6 then
      return query select false, 'اختر رقمًا سريًا من 6 أرقام على الأقل لأول تسجيل.', null::text, v_course, null::timestamptz;
      return;
    end if;
    v_salt := coalesce(v_student.pin_salt, replace(gen_random_uuid()::text,'-',''));
    update students set pin_salt = v_salt,
                        pin_hash = app_hash_secret(p_pin, v_salt),
                        updated_at = now()
    where students.student_id = p_code;
    select * into v_student from students where students.student_id = p_code;
  elsif app_hash_secret(p_pin, v_student.pin_salt) <> v_student.pin_hash then
    return query select false, 'الرقم السري غير صحيح.', null::text, v_course, null::timestamptz;
    return;
  end if;

  -- المسافة عن القاعة
  if v_section.latitude is not null and v_section.longitude is not null then
    if p_latitude is null or p_longitude is null then
      return query select false, 'لم نتمكن من قراءة موقعك. اسمح بالوصول للموقع وحاول مرة أخرى.', null::text, v_course, null::timestamptz;
      return;
    end if;
    v_lat := radians(v_section.latitude); v_lng := radians(v_section.longitude);
    v_distance := 2 * 6371000 * asin(sqrt(
        power(sin((radians(p_latitude) - v_lat)/2), 2) +
        cos(v_lat) * cos(radians(p_latitude)) * power(sin((radians(p_longitude) - v_lng)/2), 2)));
    v_max := coalesce(v_section.radius_meters, 150);
    v_acc := coalesce(p_accuracy, 0);
    if v_distance > v_max then
      return query select false,
        'أنت خارج نطاق القاعة (' || round(v_distance)::text || ' م، والمسموح ' || v_max::text || ' م).',
        null::text, v_course, null::timestamptz;
      return;
    end if;
    if v_acc > 100 then
      return query select false, 'دقة تحديد الموقع ضعيفة (' || round(v_acc)::text || ' م). أعد المحاولة في مكان مكشوف.',
        null::text, v_course, null::timestamptz;
      return;
    end if;
  end if;

  insert into attendance_records(session_id, student_id, status, source, checked_in_at,
                                 latitude, longitude, accuracy_m, distance_m)
  values (v_session.session_id, p_code, 'present', 'gps', now(),
          p_latitude, p_longitude, p_accuracy, v_distance)
  on conflict (session_id, student_id) do update
    set status = 'present', source = 'gps', checked_in_at = now(),
        latitude = excluded.latitude, longitude = excluded.longitude,
        accuracy_m = excluded.accuracy_m, distance_m = excluded.distance_m, updated_at = now();

  return query select true, 'تم تسجيل حضورك بنجاح.', 'present'::text, v_course, now();
end $$;

-- تعيين كلمة مرور أولية لعضو هيئة التدريس — من SQL Editor فقط
create or replace function login.app_set_staff_password(p_code text, p_password text)
returns table (staff_id bigint, staff_code text)
language plpgsql security definer set search_path = login, public as $$
declare v staff; v_salt text;
begin
  select * into v from staff s where lower(s.staff_code) = lower(trim(p_code));
  if not found then raise exception 'لا يوجد عضو هيئة تدريس بالرقم %', p_code; end if;
  v_salt := coalesce(v.password_salt, replace(gen_random_uuid()::text,'-',''));
  update staff set password_salt = v_salt,
                   password_hash = app_hash_secret(p_password, v_salt),
                   must_change_password = true,
                   failed_attempts = 0, locked_until = null, updated_at = now()
  where staff.staff_id = v.staff_id;
  return query select v.staff_id, v.staff_code;
end $$;

-- ============================================================
--  الصلاحيات: لا وصول مباشر للجداول، فقط عبر الدوال
-- ============================================================

do $$
declare t text;
begin
  foreach t in array array['faculties','departments','terms','staff','staff_sessions',
                           'students','courses','course_sections','section_staff','enrollments',
                           'class_sessions','attendance_records','audit_log','settings']
  loop
    execute format('alter table login.%I enable row level security', t);
    execute format('revoke all on table login.%I from anon, authenticated', t);
  end loop;
end $$;

grant usage on schema login to anon, authenticated;

grant execute on function
  login.staff_login(text, text),
  login.staff_logout(text),
  login.staff_change_password(text, text, text),
  login.staff_sections(text),
  login.staff_overview(text),
  login.staff_roster(text, bigint),
  login.staff_sessions(text, bigint),
  login.staff_open_session(text, bigint, text, date),
  login.staff_close_session(text, bigint),
  login.staff_session(text, bigint),
  login.staff_session_roster(text, bigint),
  login.staff_mark(text, bigint, bigint[], text),
  login.student_session_info(uuid),
  login.student_checkin(bigint, text, uuid, double precision, double precision, double precision)
to anon, authenticated;

revoke execute on function login.app_set_staff_password(text, text) from public, anon, authenticated;

-- ============================================================
--  بيانات تجريبية (اختيارية) — احذف هذا القسم إن لم ترغب فيه
-- ============================================================
-- insert into faculties(code, name_ar) values ('EDU','كلية التربية') on conflict do nothing;
-- insert into departments(faculty_id, code, name_ar)
--   select faculty_id, 'CS', 'قسم الحاسب الآلي' from faculties where code = 'EDU' on conflict do nothing;
-- insert into terms(code, name_ar, is_active) values ('2026-FALL','الفصل الدراسي الأول 2026', true) on conflict do nothing;
-- insert into staff(staff_code, full_name, academic_title, department_id, is_active)
--   select 'S-1001','د. أحمد محمود','أستاذ مساعد', department_id, true from departments where code='CS'
--   on conflict (staff_code) do nothing;
-- select app_set_staff_password('S-1001','ChangeMe123');

-- ============================================================
--  شؤون الطلاب: متابعة الغياب على مستوى الجامعة (المرحلة 3)
--  الحساب يحتاج can_view_all_sections = true
-- ============================================================

alter table login.staff add column if not exists can_view_all_sections boolean not null default false;

create or replace function login.app_require_affairs(p_token text)
returns bigint language plpgsql security definer set search_path = login, public as $$
declare v bigint;
begin
  v := app_require_staff(p_token);
  if not exists (select 1 from staff s where s.staff_id = v and s.can_view_all_sections) then
    raise exception 'هذا الحساب ليس لديه صلاحية شؤون الطلاب.' using errcode = '42501';
  end if;
  return v;
end $$;

create or replace function login.affairs_overview(p_token text)
returns table (students bigint, sections bigint, sessions_held bigint, warnings bigint,
               blocked bigint, avg_absence numeric)
language plpgsql security definer set search_path = login, public as $$
declare v bigint;
begin
  v := app_require_affairs(p_token);
  return query
  with held as (
    select cs.section_id, count(s.session_id) as n
    from course_sections cs
    left join class_sessions s on s.section_id = cs.section_id and s.status in ('open','closed')
    group by cs.section_id
  ), per as (
    select e.student_id, e.section_id, cs.absence_limit_percent, cs.max_absence_percent, h.n,
      (select count(*) from attendance_records a join class_sessions s2 on s2.session_id = a.session_id
        where s2.section_id = e.section_id and a.student_id = e.student_id and a.status = 'absent') as absent
    from enrollments e
    join course_sections cs on cs.section_id = e.section_id
    join held h on h.section_id = e.section_id
    where e.withdrawn_at is null
  )
  select (select count(*) from login.students)::bigint,
         (select count(*) from login.course_sections)::bigint,
         (select coalesce(sum(h.n), 0) from held h)::bigint,
         (select count(*) from per pp where pp.n > 0
            and pp.absent * 100.0 / pp.n >= pp.absence_limit_percent)::bigint,
         (select count(*) from per pp where pp.n > 0
            and pp.absent * 100.0 / pp.n >= pp.max_absence_percent)::bigint,
         (select round(coalesce(avg(case when pp.n > 0 then pp.absent * 100.0 / pp.n end), 0), 1) from per pp)::numeric;
end $$;

create or replace function login.affairs_sections(p_token text)
returns table (section_id bigint, course_code text, course_name text, section_no smallint,
               students bigint, sessions_held bigint, warnings bigint, blocked bigint, avg_absence numeric)
language plpgsql security definer set search_path = login, public as $$
declare v bigint;
begin
  v := app_require_affairs(p_token);
  return query
  select cs.section_id, c.course_code, c.name_ar, cs.section_no,
    count(e.student_id),
    (select count(*) from class_sessions s where s.section_id = cs.section_id and s.status in ('open','closed')),
    count(*) filter (where h.n > 0 and h.absent * 100.0 / h.n >= cs.absence_limit_percent),
    count(*) filter (where h.n > 0 and h.absent * 100.0 / h.n >= cs.max_absence_percent),
    round(coalesce(avg(case when h.n > 0 then h.absent * 100.0 / h.n end), 0), 1)
  from course_sections cs
  join courses c on c.course_id = cs.course_id
  left join enrollments e on e.section_id = cs.section_id and e.withdrawn_at is null
  left join lateral (
    select (select count(*) from class_sessions s where s.section_id = cs.section_id and s.status in ('open','closed')) as n,
           (select count(*) from attendance_records a join class_sessions s2 on s2.session_id = a.session_id
             where s2.section_id = cs.section_id and a.student_id = e.student_id and a.status = 'absent') as absent
  ) h on true
  where cs.is_active
  group by cs.section_id, c.course_code, c.name_ar, cs.section_no, cs.absence_limit_percent, cs.max_absence_percent
  order by c.course_code, cs.section_no;
end $$;

create or replace function login.affairs_students(p_token text, p_section_id bigint default null,
                                            p_min_percent numeric default 0, p_search text default null)
returns table (student_id bigint, full_name text, phone text, city text,
               section_id bigint, course_code text, course_name text, section_no smallint,
               absences bigint, sessions_held bigint, absence_percent numeric,
               warning_percent numeric, max_percent numeric, state text, last_seen date)
language plpgsql security definer set search_path = login, public as $$
declare v bigint;
begin
  v := app_require_affairs(p_token);
  return query
  with per as (
    select e.student_id, e.section_id, cs.absence_limit_percent, cs.max_absence_percent,
      (select count(*) from class_sessions s where s.section_id = e.section_id and s.status in ('open','closed')) as n,
      (select count(*) from attendance_records a join class_sessions s2 on s2.session_id = a.session_id
        where s2.section_id = e.section_id and a.student_id = e.student_id and a.status = 'absent') as absent
    from enrollments e
    join course_sections cs on cs.section_id = e.section_id
    where e.withdrawn_at is null
      and (p_section_id is null or e.section_id = p_section_id)
  )
  select st.student_id, st.first_name || ' ' || st.last_name, st.phone, st.city,
    p.section_id, c.course_code, c.name_ar, cs.section_no,
    p.absent, p.n,
    case when p.n = 0 then 0 else round(p.absent * 100.0 / p.n, 1) end,
    p.absence_limit_percent, p.max_absence_percent,
    case when p.n = 0 then 'no_sessions'
         when p.absent * 100.0 / p.n >= p.max_absence_percent then 'blocked'
         when p.absent * 100.0 / p.n >= p.absence_limit_percent then 'warning'
         else 'ok' end,
    (select max(a.checked_in_at)::date from attendance_records a
       join class_sessions s3 on s3.session_id = a.session_id
      where s3.section_id = p.section_id and a.student_id = st.student_id and a.status = 'present')
  from per p
  join students st on st.student_id = p.student_id
  join course_sections cs on cs.section_id = p.section_id
  join courses c on c.course_id = cs.course_id
  where (p.n = 0 and 0 >= p_min_percent) or (p.n > 0 and p.absent * 100.0 / p.n >= p_min_percent)
    and (p_search is null or p_search = '' or
         (st.first_name || ' ' || st.last_name) ilike '%' || p_search || '%' or
         st.student_id::text like '%' || p_search || '%')
  order by (case when p.n = 0 then 0 else p.absent * 100.0 / p.n end) desc, st.first_name;
end $$;

grant execute on function
  login.affairs_overview(text), login.affairs_sections(text), login.affairs_students(text, bigint, numeric, text)
to anon, authenticated;
