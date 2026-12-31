-- ============================================================
--  نظام الحضور الجامعي — تثبيت كامل (install.sql)
--  الصق هذا الملف كاملاً في Supabase → SQL Editor → Run، مرة واحدة.
--
--  ⚠️ تحذير مقصود: السطر التالي يحذف مخطط login بالكامل بكل ما فيه،
--  ثم يعيد بناءه من الصفر مع بيانات تجريبية. نفّذه فقط إذا كان كل ما
--  داخل مخطط login هو هذا النظام. إذا كان لديك جداول أخرى هناك،
--  خذ نسخة احتياطية أولاً أو اسأل قبل التنفيذ.
-- ============================================================

drop schema if exists login cascade;

create schema login;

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

alter table login.staff add column if not exists is_system_admin boolean not null default false;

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
  opened_at       timestamptz,
  closed_at       timestamptz,
  created_by_staff_id bigint references login.staff(staff_id),
  created_at      timestamptz not null default now(),
  unique (section_id, session_date, starts_at)
);

-- رموز الحضور قصيرة العمر: تُصدرها دالة، وتُتحقق في الخادم وحده
create table if not exists login.session_tokens (
  token      uuid primary key default gen_random_uuid(),
  session_id bigint not null references login.class_sessions(session_id) on delete cascade,
  issued_at  timestamptz not null default now(),
  expires_at timestamptz not null
);
create index if not exists session_tokens_session_idx on login.session_tokens(session_id, expires_at desc);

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

-- أعمدة سجل التدقيق (المرحلة 6): تُضاف هنا لتعمل دوال الدخول قبل ملف التدقيق
alter table login.audit_log add column if not exists actor_label text;
alter table login.audit_log add column if not exists actor_role  text;
alter table login.audit_log add column if not exists before_data jsonb;
alter table login.audit_log add column if not exists after_data  jsonb;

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

-- يعيد staff_id لصاحب التوكن الصالح، وإلا يرفع خطأ (بلا فحص تغيير كلمة المرور)
create or replace function login.app_staff_from_token(p_token text)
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

  -- من نفّذ العملية: يقرأه مشغّل سجل التدقيق
  perform set_config('login.actor_kind', 'staff', true);
  perform set_config('login.actor_id', v_staff::text, true);

  return v_staff;
end $$;

-- كل الاستخدام العادي: يمنع أي عمل قبل تغيير كلمة المرور المؤقتة
create or replace function login.app_require_staff(p_token text)
returns bigint language plpgsql security definer set search_path = login, public as $$
declare v_staff bigint;
begin
  v_staff := app_staff_from_token(p_token);
  if exists (select 1 from staff s where s.staff_id = v_staff and s.must_change_password) then
    raise exception 'يجب تغيير كلمة المرور قبل استخدام النظام.' using errcode = '28000';
  end if;
  return v_staff;
end $$;

-- هل هذا الحساب مدير نظام؟
create or replace function login.app_is_system_admin(p_staff_id bigint)
returns boolean language sql stable security definer set search_path = login, public as $$
  select coalesce((select s.is_system_admin and s.is_active from staff s where s.staff_id = p_staff_id), false);
$$;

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

  perform set_config('login.actor_kind', 'staff', true);
  perform set_config('login.actor_id', v.staff_id::text, true);

  insert into audit_log(actor_type, actor_id, actor_label, actor_role, action, entity, entity_id, detail)
  values (case when v.is_system_admin then 'system_admin' else 'staff' end, v.staff_id,
          v.full_name || ' (' || v.staff_code || ')',
          case when v.is_system_admin then 'system_admin' else 'staff' end,
          'login', 'staff', v.staff_id::text,
          jsonb_build_object('code', v.staff_code));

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
  v_staff := app_staff_from_token(p_token);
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
         (select count(*) from class_sessions s where s.section_id = cs.section_id and s.status = 'closed'),
         (select s.session_id from class_sessions s where s.section_id = cs.section_id and s.status = 'open'
            order by s.session_date desc limit 1),
         coalesce(st.role, 'teacher')
  from course_sections cs
  left join section_staff st on st.section_id = cs.section_id and st.staff_id = v_staff
  join courses c on c.course_id = cs.course_id
  join terms t on t.term_id = cs.term_id
  where cs.is_active
    and (st.staff_id is not null or app_is_system_admin(v_staff))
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
           app_held(m.section_id, e.student_id) as held,
           (select count(*) from attendance_records a join class_sessions s2 on s2.session_id = a.session_id
             where s2.section_id = m.section_id and a.student_id = e.student_id and a.status = 'absent' and s2.status = 'closed') as absent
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

  if not app_teaches(v_staff, p_section_id) then
    raise exception 'هذه الشعبة ليست من مقرراتك' using errcode = '42501';
  end if;

  select absence_limit_percent, max_absence_percent into v_limit, v_max
  from course_sections where section_id = p_section_id;

  return query
  with held as (
    select count(*) as n from class_sessions
    where section_id = p_section_id and status = 'closed'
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
  if not app_teaches(v_staff, p_section_id) then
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

create or replace function login.staff_close_session(p_token text, p_session_id bigint)
returns table (success boolean, closed_at timestamptz)
language plpgsql security definer set search_path = login, public as $$
declare v_staff bigint; v_section bigint; v_time timestamptz;
begin
  v_staff := app_require_staff(p_token);

  select s.section_id into v_section from class_sessions s where s.session_id = p_session_id;
  if v_section is null then raise exception 'المحاضرة غير موجودة'; end if;
  if not app_teaches(v_staff, v_section) then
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

  return query select true, v_time;
end $$;

create or replace function login.staff_session(p_token text, p_session_id bigint)
returns table (session_id bigint, section_id bigint, course_code text, course_name text,
               section_no smallint, room text, session_date date, topic text, status text,
               opened_at timestamptz, closed_at timestamptz,
               present_count bigint, absent_count bigint, total_count bigint)
language plpgsql security definer set search_path = login, public as $$
declare v_staff bigint;
begin
  v_staff := app_require_staff(p_token);

  return query
  select s.session_id, s.section_id, c.course_code, c.name_ar, cs.section_no, cs.room,
         s.session_date, s.topic, s.status, s.opened_at, s.closed_at,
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
               source text,
               absences bigint, sessions_held bigint, absence_percent numeric)
language plpgsql security definer set search_path = login, public as $$
declare v_staff bigint; v_section bigint;
begin
  v_staff := app_require_staff(p_token);

  select s.section_id into v_section from class_sessions s where s.session_id = p_session_id;
  if v_section is null then raise exception 'المحاضرة غير موجودة'; end if;
  if not app_teaches(v_staff, v_section) then
    raise exception 'هذه المحاضرة ليست من مقرراتك' using errcode = '42501';
  end if;

  return query
  with held as (
    select count(*) as n from class_sessions cs
    where cs.section_id = v_section and cs.status = 'closed'
  )
  select e.student_id, s.first_name || ' ' || s.last_name,
         coalesce(a.status, 'none'), a.checked_in_at, a.source,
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
  if not app_teaches(v_staff, v_section) then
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

  return query select v_n;
end $$;

-- ============================================================
--  بوابة الطالب: تسجيل الحضور بالموقع الجغرافي (المرحلة 2)
-- ============================================================

-- تسجيل الحضور: الرمز المعروض على شاشة الأستاذ هو المدخل، وهو يحدّد المحاضرة والشعبة.
-- يُرفض الرمز المنتهي، ورموز محاضرة أخرى، ومن ليس مسجّلاً في الشعبة.
-- (نسخة قديمة من student_checkin أُزيلت من هنا: النسخة الوحيدة الصحيحة هي الأخيرة في الملف.)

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
                           'class_sessions','attendance_records','audit_log','settings',
                           'session_tokens']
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
  login.staff_close_session(text, bigint),
  login.staff_session(text, bigint),
  login.staff_session_roster(text, bigint),
  login.staff_mark(text, bigint, bigint[], text)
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
  if not exists (select 1 from staff s where s.staff_id = v and (s.can_view_all_sections or s.is_system_admin)) then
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
    left join class_sessions s on s.section_id = cs.section_id and s.status = 'closed'
    group by cs.section_id
  ), per as (
    select e.student_id, e.section_id, cs.absence_limit_percent, cs.max_absence_percent,
      app_held(e.section_id, e.student_id) as n,
      (select count(*) from attendance_records a join class_sessions s2 on s2.session_id = a.session_id
        where s2.section_id = e.section_id and a.student_id = e.student_id and a.status = 'absent' and s2.status = 'closed') as absent
    from enrollments e
    join course_sections cs on cs.section_id = e.section_id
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
    (select count(*) from class_sessions s where s.section_id = cs.section_id and s.status = 'closed'),
    count(*) filter (where h.n > 0 and h.absent * 100.0 / h.n >= cs.absence_limit_percent),
    count(*) filter (where h.n > 0 and h.absent * 100.0 / h.n >= cs.max_absence_percent),
    round(coalesce(avg(case when h.n > 0 then h.absent * 100.0 / h.n end), 0), 1)
  from course_sections cs
  join courses c on c.course_id = cs.course_id
  left join enrollments e on e.section_id = cs.section_id and e.withdrawn_at is null
  left join lateral (
    select app_held(cs.section_id, e.student_id) as n,
           (select count(*) from attendance_records a join class_sessions s2 on s2.session_id = a.session_id
             where s2.section_id = cs.section_id and a.student_id = e.student_id and a.status = 'absent' and s2.status = 'closed') as absent
  ) h on true
  where cs.is_active
  group by cs.section_id, c.course_code, c.name_ar, cs.section_no, cs.absence_limit_percent, cs.max_absence_percent
  order by c.course_code, cs.section_no;
end $$;

-- (نسخة قديمة من affairs_students أُزيلت من هنا: النسخة الوحيدة الصحيحة هي الأخيرة في الملف.)

grant execute on function
  login.affairs_overview(text), login.affairs_sections(text)
to anon, authenticated;

-- عدد المحاضرات المنعقدة لطالب: المحاضرة تُحتسب إذا كانت مغلقة ولها سجل حضور
-- لهذا الطالب. إغلاق المحاضرة يكتب سجلاً لكل طالب مسجّل، فالسجل هو الدليل
-- الصادق على أن المحاضرة وقعت له: من التحق متأخراً لا سجلات له عن محاضرات
-- ما قبل التحاقه، والمحاضرة المفتوحة لا تُحتسب حتى تُغلق. بدون طالب: عدد
-- المحاضرات المغلقة في الشعبة.
create or replace function login.app_held(p_section_id bigint, p_student_id bigint default null)
returns bigint language sql stable security definer set search_path = login, public as $$
  select count(*)::bigint
  from class_sessions s
  where s.section_id = p_section_id
    and s.status = 'closed'
    and (p_student_id is null or exists (
          select 1 from attendance_records a
           where a.session_id = s.session_id and a.student_id = p_student_id))
$$;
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
  insert into audit_log(actor_type, actor_id, actor_label, actor_role, action, entity, entity_id, detail)
  values (p_actor_type, p_actor_id,
          case when p_actor_type = 'staff' then
                 (select s.full_name || ' (' || s.staff_code || ')' from staff s where s.staff_id = p_actor_id)
               when p_actor_type = 'student' then
                 (select st.first_name || ' ' || st.last_name from students st where st.student_id = p_actor_id)
               else p_actor_type end,
          p_actor_type, p_action, p_entity, p_entity_id, p_detail);
$$;

-- من أنا: صلاحيات الحساب الحالي (تستخدمها الواجهة لإظهار الأقسام)
create or replace function login.staff_me(p_token text)
returns table (staff_id bigint, staff_code text, full_name text, academic_title text,
               department_ar text, can_view_all_sections boolean, can_manage_settings boolean,
               must_change_password boolean, is_system_admin boolean)
language plpgsql security definer set search_path = login, public as $$
declare v bigint;
begin
  v := app_staff_from_token(p_token);
  return query
  select s.staff_id, s.staff_code, s.full_name, s.academic_title, d.name_ar,
         s.can_view_all_sections, s.can_manage_settings, s.must_change_password,
         s.is_system_admin
  from staff s left join departments d on d.department_id = s.department_id
  where s.staff_id = v;
end $$;

create or replace function login.app_require_settings(p_token text)
returns bigint language plpgsql security definer set search_path = login, public as $$
declare v bigint;
begin
  v := app_require_staff(p_token);
  if not exists (select 1 from staff s where s.staff_id = v and (s.can_manage_settings or s.can_view_all_sections or s.is_system_admin)) then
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
        'staff', (select count(*) from staff s where s.department_id = d.department_id and not s.is_system_admin))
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
  return v_id;
exception when unique_violation then
  raise exception 'كود المقرر مستخدم بالفعل.';
end $$;

create or replace function login.admin_save_section(p_token text, p_id bigint, p_course_id bigint,
        p_term_id bigint, p_section_no smallint, p_room text default null,
        p_day_of_week smallint default null, p_starts_at time default null, p_ends_at time default null,
        p_session_minutes int default 90,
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
  if coalesce(p_absence_limit,10) < 0 or coalesce(p_max_absence,25) < 0 then raise exception 'حدود الغياب لا تكون سالبة.'; end if;
  if coalesce(p_max_absence,25) <= coalesce(p_absence_limit,10) then
    raise exception 'حد الحرمان يجب أن يكون أكبر من حد الإنذار.';
  end if;
  if p_id is null then
    insert into course_sections(course_id, term_id, section_no, room, day_of_week, starts_at, ends_at,
      session_minutes, absence_limit_percent, max_absence_percent, is_active)
    values (p_course_id, p_term_id, coalesce(p_section_no,1), nullif(trim(coalesce(p_room,'')),''),
      p_day_of_week, p_starts_at, p_ends_at, coalesce(p_session_minutes,90),
      coalesce(p_absence_limit,10), coalesce(p_max_absence,25), coalesce(p_is_active,true))
    returning section_id into v_id;
  else
    update course_sections set course_id = p_course_id, term_id = p_term_id, section_no = coalesce(p_section_no,1),
      room = nullif(trim(coalesce(p_room,'')),''), day_of_week = p_day_of_week,
      starts_at = p_starts_at, ends_at = p_ends_at, session_minutes = coalesce(p_session_minutes,90),
      absence_limit_percent = coalesce(p_absence_limit,10), max_absence_percent = coalesce(p_max_absence,25),
      is_active = coalesce(p_is_active,true)
    where section_id = p_id returning section_id into v_id;
    if v_id is null then raise exception 'الشعبة غير موجودة.'; end if;
  end if;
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
  elsif e = 'staff' then
    if not app_is_system_admin(v) then
      raise exception 'تعديل حسابات مديري النظام من صلاحيات مدير النظام فقط.' using errcode = '42501';
    end if;
    if not exists (select 1 from staff where staff_id = p_id) then raise exception 'الحساب غير موجود.'; end if;
    if not p_active and exists (select 1 from staff where staff_id = p_id and is_system_admin and is_active) then
      if (select count(*) from staff where is_system_admin and is_active) <= 1 then
        raise exception 'لا يمكن تعطيل آخر حساب مدير نظام فعّال، وإلا يُقفل النظام بلا مدير.';
      end if;
    end if;
    update staff set is_active = p_active, updated_at = now() where staff_id = p_id;
  else
    raise exception 'نوع غير معروف للأرشفة: %', p_entity;
  end if;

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
  select app_is_system_admin(p_staff_id)
      or exists (select 1 from section_staff where staff_id = p_staff_id and section_id = p_section_id);
$$;

-- ---------- إدارة الطلاب ----------
-- إصدار رمز الحضور للمحاضرة: يُعاد استخدام رمز صالح، ويُصدر غيره عند الانتهاء
create or replace function login.staff_session_token(p_token text, p_session_id bigint)
returns table (token uuid, expires_at timestamptz, seconds_left int)
language plpgsql security definer set search_path = login, public as $$
declare v_staff bigint; v_section bigint; v_row session_tokens; v_ttl int := 30;
begin
  v_staff := app_require_staff(p_token);
  select s.section_id into v_section from class_sessions s where s.session_id = p_session_id;
  if v_section is null then raise exception 'المحاضرة غير موجودة.'; end if;
  if not app_teaches(v_staff, v_section) then
    raise exception 'هذه المحاضرة ليست من مقرراتك' using errcode = '42501';
  end if;
  if not exists (select 1 from class_sessions s where s.session_id = p_session_id and s.status = 'open') then
    raise exception 'المحاضرة مغلقة. افتحها ليظهر رمز الحضور.';
  end if;

  select * into v_row from session_tokens t
  where t.session_id = p_session_id and t.expires_at > now() + interval '6 seconds'
  order by t.expires_at desc limit 1;

  if not found then
    delete from session_tokens t2
    where t2.session_id = p_session_id and t2.expires_at < now() - interval '10 minutes';
    insert into session_tokens(session_id, issued_at, expires_at)
    values (p_session_id, now(), now() + make_interval(secs => v_ttl))
    returning * into v_row;
  end if;

  return query select v_row.token, v_row.expires_at,
    greatest(0, ceil(extract(epoch from (v_row.expires_at - now()))))::int;
end $$;

-- ما يقوله الرمز للطالب: المادة والشعبة وحالة المحاضرة (بلا بيانات طلاب)
create or replace function login.session_token_info(p_token uuid)
returns table (section_id bigint, course_code text, course_name text, section_no smallint,
               term_name text, room text, session_date date, session_open boolean, expired boolean)
language sql stable security definer set search_path = login, public as $$
  select cs.section_id, c.course_code, c.name_ar, cs.section_no, t.name_ar, cs.room,
         s.session_date, (s.status = 'open'),
         (tk.expires_at + interval '5 seconds' < now())
  from session_tokens tk
  join class_sessions s on s.session_id = tk.session_id
  join course_sections cs on cs.section_id = s.section_id
  join courses c on c.course_id = cs.course_id
  join terms t on t.term_id = cs.term_id
  where tk.token = p_token;
$$;

-- (نسخة قديمة من staff_students أُزيلت من هنا: النسخة الوحيدة الصحيحة هي الأخيرة في الملف.)

create or replace function login.staff_save_student(p_token text, p_student_id bigint, p_number text,
        p_first text, p_last text, p_phone text default null, p_email text default null,
        p_city text default null, p_level smallint default null, p_department_id bigint default null,
        p_section_id bigint default null)
returns bigint language plpgsql security definer set search_path = login, public as $$
declare v bigint; v_id bigint; v_all boolean; num text; fn text; ln text;
begin
  v := app_require_staff(p_token);
  select (s.can_view_all_sections or s.is_system_admin) into v_all from staff s where s.staff_id = v;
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
  select (s.can_view_all_sections or s.is_system_admin) into v_all from staff s where s.staff_id = v;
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
  select (s.can_view_all_sections or s.is_system_admin) into v_all from staff s where s.staff_id = v;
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
  perform set_config('login.actor_kind', 'public', true);
  perform set_config('login.actor_id', '', true);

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
         (select count(*) from class_sessions s where s.section_id = p_section_id and s.status = 'closed'),
         (select count(*) from attendance_records a join class_sessions s2 on s2.session_id = a.session_id
           where s2.section_id = p_section_id and a.student_id = st.student_id and a.status = 'absent' and s2.status = 'closed')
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
  select (s.can_view_all_sections or s.is_system_admin) into v_all from staff s where s.staff_id = v;

  select e.section_id into v_sec
  from enrollments e join section_staff ss on ss.section_id = e.section_id
  where e.student_id = p_student_id and e.withdrawn_at is null and ss.staff_id = v
  order by e.enrollment_id limit 1;

  if v_sec is null and not v_all then
    raise exception 'هذا الطالب ليس في شعبك.' using errcode = '42501';
  end if;

  if p_action = 'ack' then
    update students set is_new = false, updated_at = now() where student_id = p_student_id;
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
  perform set_config('login.actor_kind', 'student', true);
  perform set_config('login.actor_id', v::text, true);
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
               app_held(cs.section_id, v) as held,
               (select count(*) from attendance_records a join class_sessions s3 on s3.session_id = a.session_id
                 where s3.section_id = cs.section_id and a.student_id = v and a.status in ('present','late')) as attended,
               (select count(*) from attendance_records a join class_sessions s3 on s3.session_id = a.session_id
                 where s3.section_id = cs.section_id and a.student_id = v and a.status = 'absent' and s3.status = 'closed') as absent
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
-- (نسخة قديمة من staff_report أُزيلت من هنا: النسخة الوحيدة الصحيحة هي الأخيرة في الملف.)

-- ---------- الصلاحيات ----------
grant execute on function
  login.staff_me(text),
  login.app_require_settings(text),
  login.admin_structure(text),
  login.admin_save_faculty(text, bigint, text, text, text, boolean),
  login.admin_save_department(text, bigint, bigint, text, text, text, boolean),
  login.admin_save_term(text, bigint, text, text, date, date, boolean),
  login.admin_save_course(text, bigint, text, text, bigint, text, smallint, smallint, boolean),
  login.admin_save_section(text, bigint, bigint, bigint, smallint, text, smallint, time, time, int, numeric, numeric, boolean),
  login.admin_archive(text, text, bigint, boolean),
  login.admin_section_staff(text, bigint, text[]),
  login.staff_save_student(text, bigint, text, text, text, text, text, text, smallint, bigint, bigint),
  login.staff_enroll(text, bigint, bigint[], text),
  login.staff_import_students(text, jsonb),
  login.staff_new_students(text, bigint),
  login.staff_new_action(text, bigint, text),
  login.public_registration_options(),
  login.public_register(text, bigint[], text, int, text, text, text),
  login.staff_session_token(text, bigint),
  login.session_token_info(uuid),
  login.student_login(text, text),
  login.student_logout(text),
  login.student_record(text),
  login.app_require_student(text)
to anon, authenticated;


-- إصلاح: إعادة فتح محاضرة قائمة كانت تفشل بسبب التباس اسم session_id
create or replace function login.staff_open_session(p_token text, p_section_id bigint,
                                              p_topic text default null, p_date date default null)
returns table (session_id bigint, session_date date)
language plpgsql security definer set search_path = login, public as $$
declare v_staff bigint; v_id bigint; v_date date;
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
    returning class_sessions.session_id into v_id;
  else
    update class_sessions set status = 'open', opened_at = coalesce(opened_at, now()),
           topic = coalesce(p_topic, topic)
    where class_sessions.session_id = v_id;
  end if;
  return query select v_id, v_date;
end $$;

grant execute on function login.staff_open_session(text, bigint, text, date) to anon, authenticated;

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
  return 'تم تغيير الرقم السري';
end $$;

grant execute on function
  login.staff_create_student(text, text, text, int, text, text, text, bigint[]),
  login.student_change_pin(text, text, text)
to anon, authenticated;
-- ============================================================
--  بيانات تجريبية — كل شيء داخل مخطط login ومؤهَّل بالكامل
--  آمن للتشغيل أكثر من مرة: كل إدراج له هدف تعارض مسمّى
-- ============================================================

-- 1) الكليات --------------------------------------------------------
insert into login.faculties (code, name_ar, name_en) values
  ('EDU', 'كلية التربية', 'Faculty of Education'),
  ('SCI', 'كلية العلوم', 'Faculty of Science')
on conflict (code) do nothing;

-- 2) الأقسام --------------------------------------------------------
insert into login.departments (faculty_id, code, name_ar, name_en)
select f.faculty_id, v.code, v.name_ar, v.name_en
from (values
  ('EDU', 'CS',   'قسم علوم الحاسب',        'Computer Science'),
  ('EDU', 'PSY',  'قسم علم النفس التربوي',  'Educational Psychology'),
  ('SCI', 'MATH', 'قسم الرياضيات',          'Mathematics'),
  ('SCI', 'CHEM', 'قسم الكيمياء',           'Chemistry')
) as v(faculty_code, code, name_ar, name_en)
join login.faculties f on f.code = v.faculty_code
on conflict (code) do nothing;

-- 3) الفصل الدراسي --------------------------------------------------
insert into login.terms (code, name_ar, starts_on, ends_on, is_active) values
  ('2026-FALL', 'الفصل الدراسي الأول 2026/2027', '2026-09-20', '2027-01-15', true)
on conflict (code) do nothing;

-- 4) هيئة التدريس وشؤون الطلاب --------------------------------------
insert into login.staff (staff_code, full_name, email, phone, department_id,
                         academic_title, is_active, can_view_all_sections)
select v.staff_code, v.full_name, v.email, v.phone, d.department_id, v.title, true, v.all_sections
from (values
  ('S-1001', 'د. أحمد محمود السيد',  'ahmed.mahmoud@damanhur.edu.eg',   '01000000201', 'CS',   'أستاذ مساعد',     false),
  ('S-1002', 'د. منى عبد الحكيم',    'mona.abdelhakim@damanhur.edu.eg', '01000000202', 'MATH', 'مدرس',            false),
  ('A-2001', 'أ. هدى عبد العظيم',    'hoda.abdelazim@damanhur.edu.eg',  '01000000203', 'CS',   'أخصائي شؤون طلاب', true)
) as v(staff_code, full_name, email, phone, dept_code, title, all_sections)
join login.departments d on d.code = v.dept_code
on conflict (staff_code) do nothing;

-- 5) المقررات -------------------------------------------------------
insert into login.courses (course_code, name_ar, name_en, department_id, credit_hours, level, description)
select v.course_code, v.name_ar, v.name_en, d.department_id, v.credit_hours, v.level, v.description
from (values
  ('CS201',   'هياكل البيانات',          'Data Structures',  'CS',   3, 2, 'القوائم والأشجار وتحليل التعقيد'),
  ('CS305',   'قواعد البيانات',          'Database Systems', 'CS',   3, 3, 'تصميم قواعد البيانات ولغة SQL'),
  ('MATH101', 'حساب التفاضل والتكامل',   'Calculus I',       'MATH', 3, 1, 'النهايات والاشتقاق والتكامل')
) as v(course_code, name_ar, name_en, dept_code, credit_hours, level, description)
join login.departments d on d.code = v.dept_code
on conflict (course_code) do nothing;

-- 6) الشعب (مع إحداثيات دمنهور ونصف قطر 40 متراً) --------------------
insert into login.course_sections (course_id, term_id, section_no, room, day_of_week,
                                   starts_at, ends_at,
                                   absence_limit_percent, max_absence_percent, is_active)
select c.course_id, t.term_id, v.section_no, v.room, v.day_of_week,
       v.starts_at::time, v.ends_at::time, 10, 25, true
from (values
  ('CS201',   1, 'قاعة 204', 1, '09:00', '10:30', 31.03410, 30.46820),
  ('CS201',   2, 'قاعة 205', 2, '11:00', '12:30', 31.03435, 30.46860),
  ('CS305',   1, 'قاعة 112', 3, '13:00', '14:30', 31.03390, 30.46795),
  ('MATH101', 1, 'مدرج 2',   4, '10:00', '11:30', 31.03460, 30.46890),
  ('CS305',   2, 'قاعة 113', 0, '08:30', '10:00', 31.03400, 30.46810)
) as v(course_code, section_no, room, day_of_week, starts_at, ends_at)
join login.courses c on c.course_code = v.course_code
join login.terms t on t.code = '2026-FALL'
on conflict (course_id, term_id, section_no) do nothing;

-- 7) إسناد الشعب لأعضاء هيئة التدريس --------------------------------
insert into login.section_staff (section_id, staff_id, role)
select cs.section_id, s.staff_id, v.role
from (values
  ('S-1001', 'CS201',   1, 'teacher'),
  ('S-1001', 'CS305',   1, 'teacher'),
  ('S-1001', 'CS305',   2, 'teacher'),
  ('S-1002', 'CS201',   2, 'teacher'),
  ('S-1002', 'MATH101', 1, 'teacher')
) as v(staff_code, course_code, section_no, role)
join login.staff s on s.staff_code = v.staff_code
join login.courses c on c.course_code = v.course_code
join login.terms t on t.code = '2026-FALL'
join login.course_sections cs
  on cs.course_id = c.course_id and cs.term_id = t.term_id and cs.section_no = v.section_no
on conflict (section_id, staff_id) do nothing;

-- 8) الطلاب (15 طالباً) ---------------------------------------------
insert into login.students (first_name, last_name, phone, email, city, region, department_id, academic_level)
select v.first_name, v.last_name, v.phone, v.email, v.city, v.region, d.department_id, v.level
from (values
  ('محمد',    'خالد إبراهيم',  '01000000101', 'std01@damanhur.edu.eg', 'دمنهور',    'البحيرة', 'CS',   2),
  ('سارة',    'عبد الرحمن',    '01000000102', 'std02@damanhur.edu.eg', 'دمنهور',    'البحيرة', 'CS',   2),
  ('يوسف',    'علي حسن',       '01000000103', 'std03@damanhur.edu.eg', 'كفر الدوار','البحيرة', 'CS',   2),
  ('مريم',    'مصطفى كامل',    '01000000104', 'std04@damanhur.edu.eg', 'دمنهور',    'البحيرة', 'CS',   3),
  ('أحمد',    'سامي فؤاد',     '01000000105', 'std05@damanhur.edu.eg', 'إيتاي البارود','البحيرة','CS', 2),
  ('نورهان',  'مجدي',          '01000000106', 'std06@damanhur.edu.eg', 'دمنهور',    'البحيرة', 'MATH', 1),
  ('كريم',    'وليد',          '01000000107', 'std07@damanhur.edu.eg', 'دمنهور',    'البحيرة', 'MATH', 1),
  ('هبة الله','صابر',          '01000000108', 'std08@damanhur.edu.eg', 'أبو حمص',   'البحيرة', 'MATH', 1),
  ('عمر',     'شريف',          '01000000109', 'std09@damanhur.edu.eg', 'دمنهور',    'البحيرة', 'CS',   3),
  ('دينا',    'أشرف',          '01000000110', 'std10@damanhur.edu.eg', 'دمنهور',    'البحيرة', 'CS',   3),
  ('مصطفى',   'حمدي',          '01000000111', 'std11@damanhur.edu.eg', 'كفر الدوار','البحيرة', 'MATH', 1),
  ('إيمان',   'رضا',           '01000000112', 'std12@damanhur.edu.eg', 'دمنهور',    'البحيرة', 'CS',   2),
  ('طارق',    'عبد الله',      '01000000113', 'std13@damanhur.edu.eg', 'دمنهور',    'البحيرة', 'MATH', 1),
  ('سلمى',    'ناصر',          '01000000114', 'std14@damanhur.edu.eg', 'رشيد',      'البحيرة', 'CS',   2),
  ('زياد',    'فتحي',          '01000000115', 'std15@damanhur.edu.eg', 'دمنهور',    'البحيرة', 'CS',   2)
) as v(first_name, last_name, phone, email, city, region, dept_code, level)
join login.departments d on d.code = v.dept_code
order by v.email          -- حتى تأخذ الأرقام الجامعية ترتيباً ثابتاً: std01 = 1
on conflict (phone) do nothing;

-- 9) التسجيل في الشعب ------------------------------------------------
insert into login.enrollments (section_id, student_id)
select cs.section_id, st.student_id
from (values
  ('CS201',   1, 1, 8),
  ('CS201',   2, 9, 15),
  ('CS305',   1, 1, 5),
  ('MATH101', 1, 6, 15),
  ('CS305',   2, 1, 4)
) as v(course_code, section_no, from_n, to_n)
join login.courses c on c.course_code = v.course_code
join login.terms t on t.code = '2026-FALL'
join login.course_sections cs
  on cs.course_id = c.course_id and cs.term_id = t.term_id and cs.section_no = v.section_no
cross join generate_series(v.from_n, v.to_n) as n
join login.students st on st.email = 'std' || lpad(n::text, 2, '0') || '@damanhur.edu.eg'
on conflict (section_id, student_id) do nothing;

-- 10) الأرقام السرية للطلاب (الرقم السري التجريبي لكل الطلاب: 123456)
update login.students st
set pin_salt = 'seed-' || st.student_id::text,
    pin_hash = login.app_hash_secret('123456', 'seed-' || st.student_id::text)
where st.email like 'std%@damanhur.edu.eg';

-- 11) كلمات مرور الحسابات -------------------------------------------
-- كلمات المرور غير منشورة: كل تثبيت يولّد كلمة مرور عشوائية لهذه الحسابات.
-- عيِّن كلمة مرور تعرفها بنفسك من SQL Editor:
--   select login.app_set_staff_password('S-1001', 'كلمة-مرور-قوية');
--   select login.app_set_staff_password('S-1002', 'كلمة-مرور-قوية-أخرى');
--   select login.app_set_staff_password('A-2001', 'كلمة-مرور-قوية-ثالثة');
select login.app_set_staff_password('S-1001', gen_random_uuid()::text);
select login.app_set_staff_password('S-1002', gen_random_uuid()::text);
select login.app_set_staff_password('A-2001', gen_random_uuid()::text);

-- حسابات تجريبية: لا نطلب تغيير كلمة المرور في أول دخول
update login.staff set must_change_password = false
where staff_code in ('S-1001', 'S-1002', 'A-2001');

-- 12) المحاضرات: 8 محاضرات مغلقة لكل شعبة ---------------------------
insert into login.class_sessions (section_id, session_date, starts_at, ends_at, topic,
                                  status, opened_at, closed_at, created_by_staff_id)
select cs.section_id, d.session_date::date,
       (d.session_date::date + cs.starts_at) at time zone 'Africa/Cairo',
       (d.session_date::date + cs.ends_at)   at time zone 'Africa/Cairo',
       'محاضرة ' || to_char(d.session_date::date, 'DD/MM'),
       'closed',
       (d.session_date::date + cs.starts_at) at time zone 'Africa/Cairo',
       (d.session_date::date + cs.ends_at)   at time zone 'Africa/Cairo',
       (select ss.staff_id from login.section_staff ss
         where ss.section_id = cs.section_id order by ss.staff_id limit 1)
from login.course_sections cs
cross join (values ('2026-10-05'), ('2026-10-12'), ('2026-10-19'), ('2026-10-26'),
                   ('2026-11-02'), ('2026-11-09'), ('2026-11-16'), ('2026-11-23')
           ) as d(session_date)
on conflict (section_id, session_date, starts_at) do nothing;

-- 13) سجلات الحضور: الجميع حاضرون أولاً ------------------------------
insert into login.attendance_records (session_id, student_id, status, source, marked_by_staff_id, checked_in_at)
select s.session_id, e.student_id, 'present', 'staff',
       (select ss.staff_id from login.section_staff ss
         where ss.section_id = s.section_id order by ss.staff_id limit 1),
       s.starts_at + interval '5 minutes'
from login.class_sessions s
join login.enrollments e on e.section_id = s.section_id
on conflict (session_id, student_id) do nothing;

-- 14) ثم غياب بعض الطلاب في بعض المحاضرات ----------------------------
with targets as (
  select a.record_id
  from login.attendance_records a
  join login.class_sessions s on s.session_id = a.session_id
  join login.course_sections cs on cs.section_id = s.section_id
  join login.courses c on c.course_id = cs.course_id
  join login.students st on st.student_id = a.student_id
  join (values
    ('std01@damanhur.edu.eg', 'CS201',   1, array['2026-10-05','2026-10-12']),
    ('std02@damanhur.edu.eg', 'CS201',   1, array['2026-10-05']),
    ('std03@damanhur.edu.eg', 'CS201',   1, array['2026-10-12']),
    ('std05@damanhur.edu.eg', 'CS201',   1, array['2026-10-05','2026-10-19','2026-10-26']),
    ('std04@damanhur.edu.eg', 'CS305',   1, array['2026-10-19']),
    ('std09@damanhur.edu.eg', 'MATH101', 1, array['2026-11-02']),
    ('std12@damanhur.edu.eg', 'MATH101', 1, array['2026-11-09','2026-11-16'])
  ) as x(email, course_code, section_no, dates)
    on x.email = st.email and x.course_code = c.course_code and x.section_no = cs.section_no
  where s.session_date::text = any(x.dates)
)
update login.attendance_records a
set status = 'absent', checked_in_at = null, updated_at = now()
from targets t
where t.record_id = a.record_id;
-- ============================================================
--  المرحلة 6 (1/3): سجل التدقيق — إلحاقي فقط
--  كل تعديل على البيانات الحسّاسة يُسجَّل تلقائياً من مشغّلات الجداول،
--  ويُرفض أي تعديل أو حذف على صفوف السجل نفسه.
-- ============================================================

alter table login.audit_log add column if not exists actor_label text;
alter table login.audit_log add column if not exists actor_role  text;
alter table login.audit_log add column if not exists before_data jsonb;
alter table login.audit_log add column if not exists after_data  jsonb;

create index if not exists audit_log_at_idx     on login.audit_log(created_at desc);
create index if not exists audit_log_entity_idx on login.audit_log(entity, entity_id);
create index if not exists audit_log_actor_idx  on login.audit_log(actor_id);
create index if not exists audit_log_action_idx on login.audit_log(action);

-- ---------- منع التعديل والحذف (يُختبر مباشرة) ----------
create or replace function login.app_audit_immutable()
returns trigger language plpgsql as $$
begin
  raise exception 'سجل التدقيق للقراءة فقط: لا يمكن تعديل صف أو حذفه أو تفريغ الجدول.'
    using errcode = '42501';
end $$;

drop trigger if exists audit_log_immutable on login.audit_log;
create trigger audit_log_immutable
  before update or delete on login.audit_log
  for each row execute function login.app_audit_immutable();

drop trigger if exists audit_log_no_truncate on login.audit_log;
create trigger audit_log_no_truncate
  before truncate on login.audit_log
  for each statement execute function login.app_audit_immutable();

revoke update, delete, truncate on login.audit_log from public, anon, authenticated;
revoke insert on login.audit_log from public, anon, authenticated;

-- ---------- من الذي نفّذ العملية ----------
create or replace function login.app_actor_kind()
returns text language sql stable as $$
  select coalesce(nullif(current_setting('login.actor_kind', true), ''), 'system');
$$;

create or replace function login.app_actor_id()
returns bigint language sql stable as $$
  select nullif(current_setting('login.actor_id', true), '')::bigint;
$$;

-- إخفاء الحقول السرية من الصور المحفوظة
create or replace function login.app_scrub(p jsonb)
returns jsonb language sql immutable as $$
  select case when p is null then null else
    p - 'password_hash' - 'password_salt' - 'pin_hash' - 'pin_salt' - 'token_hash'
  end;
$$;

-- ---------- مشغّل التدقيق العام ----------
create or replace function login.app_audit_row()
returns trigger language plpgsql security definer set search_path = login, public as $$
declare
  v_kind   text := coalesce(nullif(current_setting('login.actor_kind', true), ''), 'system');
  v_id     bigint := nullif(current_setting('login.actor_id', true), '')::bigint;
  v_type   text := v_kind;
  v_role   text;
  v_label  text;
  v_before jsonb;
  v_after  jsonb;
  v_eid    text;
  v_act    text;
  v_o      jsonb;
  v_n      jsonb;
  v_pk     text := coalesce(TG_ARGV[0], 'id');
  v_staff  staff;
  v_stud   students;
begin
  if v_kind = 'staff' and v_id is not null then
    select * into v_staff from staff where staff.staff_id = v_id;
    if found then
      v_label := v_staff.full_name || ' (' || v_staff.staff_code || ')';
      if v_staff.is_system_admin then
        v_role := 'system_admin'; v_type := 'system_admin';
      elsif v_staff.can_manage_settings then v_role := 'settings';
      elsif v_staff.can_view_all_sections then v_role := 'affairs';
      else v_role := 'teacher';
      end if;
    end if;
  elsif v_kind = 'student' and v_id is not null then
    select * into v_stud from students where student_id = v_id;
    if found then
      v_label := v_stud.first_name || ' ' || v_stud.last_name || ' (' || v_stud.student_id || ')';
      v_role := 'student';
    end if;
  elsif v_kind = 'public' then
    v_label := 'تسجيل ذاتي من البوابة'; v_role := 'public'; v_type := 'public';
  else
    v_label := 'النظام (تثبيت أو بيانات أولية)'; v_role := 'system'; v_type := 'system';
  end if;

  -- تحديثات الدخول وحدها لا تُسجَّل
  if TG_TABLE_NAME = 'staff' and TG_OP = 'UPDATE'
     and (to_jsonb(OLD) - 'last_login_at' - 'failed_attempts' - 'locked_until' - 'updated_at')
       = (to_jsonb(NEW) - 'last_login_at' - 'failed_attempts' - 'locked_until' - 'updated_at') then
    return null;
  end if;

  v_o      := case when TG_OP in ('UPDATE','DELETE') then to_jsonb(OLD) end;
  v_n      := case when TG_OP in ('INSERT','UPDATE') then to_jsonb(NEW) end;

  v_before := app_scrub(v_o);
  v_after  := app_scrub(v_n);
  v_eid    := coalesce(v_n, v_o) ->> v_pk;

  v_act := TG_TABLE_NAME || '.' || lower(TG_OP);

  if TG_TABLE_NAME = 'staff' and TG_OP = 'UPDATE' and v_o->>'password_hash' is distinct from v_n->>'password_hash' then
    v_act := 'staff.password_change';
  elsif TG_TABLE_NAME = 'staff' and TG_OP = 'UPDATE' and v_o->>'is_system_admin' is distinct from v_n->>'is_system_admin' then
    v_act := 'system_admin.set';
  elsif TG_TABLE_NAME = 'staff' and TG_OP = 'UPDATE' and v_o->>'is_active' is distinct from v_n->>'is_active' then
    v_act := case when (v_n->>'is_active')::boolean then 'staff.restore' else 'staff.deactivate' end;
  elsif TG_TABLE_NAME = 'attendance_records' and TG_OP = 'UPDATE' and v_o->>'status' is distinct from v_n->>'status' then
    v_act := 'attendance.correct';
  elsif TG_TABLE_NAME = 'enrollments' and TG_OP = 'UPDATE'
        and v_o->>'withdrawn_at' is null and v_n->>'withdrawn_at' is not null then
    v_act := 'enrollment.withdraw';
  elsif TG_TABLE_NAME = 'enrollments' and TG_OP = 'UPDATE'
        and v_o->>'withdrawn_at' is not null and v_n->>'withdrawn_at' is null then
    v_act := 'enrollment.restore';
  elsif TG_TABLE_NAME = 'students' and TG_OP = 'UPDATE' and v_o->>'pin_hash' is distinct from v_n->>'pin_hash' then
    v_act := 'student.pin_change';
  elsif TG_TABLE_NAME = 'students' and TG_OP = 'UPDATE' and v_o->>'status' is distinct from v_n->>'status' then
    v_act := 'student.status_change';
  elsif TG_TABLE_NAME = 'class_sessions' and TG_OP = 'UPDATE' and v_o->>'status' is distinct from v_n->>'status' then
    v_act := 'session.' || (v_n->>'status');
  elsif TG_TABLE_NAME = 'settings' and TG_OP = 'UPDATE' then
    v_act := 'settings.change';
  end if;

  insert into audit_log(actor_type, actor_id, actor_label, actor_role, action,
                        entity, entity_id, before_data, after_data, detail)
  values (v_type, v_id, v_label, v_role, v_act, TG_TABLE_NAME, v_eid, v_before, v_after,
          jsonb_build_object('op', lower(TG_OP)));

  return null;
end $$;

-- ---------- تركيب المشغّلات على الجداول التي تهم ----------
do $$
declare t text; pk text;
begin
  for t, pk in
    select * from (values
      ('faculties','faculty_id'), ('departments','department_id'), ('terms','term_id'),
      ('courses','course_id'), ('course_sections','section_id'), ('section_staff','section_id'),
      ('staff','staff_id'), ('students','student_id'), ('enrollments','enrollment_id'),
      ('class_sessions','session_id'), ('attendance_records','record_id'), ('settings','setting_key')
    ) as v(t, pk)
  loop
    execute format('drop trigger if exists audit_row on login.%I', t);
    execute format('create trigger audit_row after insert or update or delete on login.%I
                    for each row execute function login.app_audit_row(%L)', t, pk);
  end loop;
end $$;

-- ---------- قراءة السجل: شؤون الطلاب والإعدادات ومدير النظام ----------
create or replace function login.app_require_audit(p_token text)
returns bigint language plpgsql security definer set search_path = login, public as $$
declare v bigint;
begin
  v := app_require_staff(p_token);
  if not exists (select 1 from staff s where s.staff_id = v
                 and (s.can_view_all_sections or s.can_manage_settings or s.is_system_admin)) then
    raise exception 'هذا الحساب ليس لديه صلاحية الاطلاع على سجل التدقيق.' using errcode = '42501';
  end if;
  return v;
end $$;

create or replace function login.audit_list(p_token text, p_actor text default null,
        p_entity text default null, p_action text default null,
        p_from date default null, p_to date default null,
        p_limit int default 200, p_offset int default 0)
returns table (log_id bigint, at timestamptz, actor_type text, actor_role text, actor_label text,
               action text, entity text, entity_id text,
               before_data jsonb, after_data jsonb, detail jsonb, total bigint)
language plpgsql security definer set search_path = login, public as $$
declare v bigint;
begin
  v := app_require_audit(p_token);
  return query
  select a.log_id, a.created_at, a.actor_type, a.actor_role,
         coalesce(a.actor_label, a.actor_type),
         a.action, a.entity, a.entity_id, a.before_data, a.after_data, a.detail,
         count(*) over ()
  from audit_log a
  where (p_actor is null or p_actor = '' or
         a.actor_label ilike '%' || p_actor || '%' or
         a.actor_id::text = trim(p_actor))
    and (p_entity is null or p_entity = '' or a.entity = p_entity)
    and (p_action is null or p_action = '' or a.action = p_action)
    and (p_from is null or (a.created_at at time zone 'Africa/Cairo')::date >= p_from)
    and (p_to   is null or (a.created_at at time zone 'Africa/Cairo')::date <= p_to)
  order by a.log_id desc
  limit greatest(1, least(coalesce(p_limit, 200), 5000))
  offset greatest(0, coalesce(p_offset, 0));
end $$;

create or replace function login.audit_facets(p_token text)
returns jsonb language plpgsql security definer set search_path = login, public as $$
declare v bigint;
begin
  v := app_require_audit(p_token);
  return jsonb_build_object(
    'actions', coalesce((select jsonb_agg(x.action order by x.action)
      from (select distinct action from audit_log) x), '[]'::jsonb),
    'entities', coalesce((select jsonb_agg(x.entity order by x.entity)
      from (select distinct entity from audit_log where entity is not null) x), '[]'::jsonb),
    'actors', coalesce((select jsonb_agg(x.actor_label order by x.actor_label)
      from (select distinct actor_label from audit_log where actor_label is not null limit 300) x), '[]'::jsonb)
  );
end $$;

grant execute on function
  login.audit_list(text, text, text, text, date, date, int, int),
  login.audit_facets(text)
to anon, authenticated;
revoke execute on function login.app_audit_immutable() from public, anon, authenticated;
revoke execute on function login.app_audit_row() from public, anon, authenticated;
-- ============================================================
--  المرحلة 6 (2/3): حسابا مدير النظام (system admin)
--  حسابان فقط، مخفيان عن كل الحسابات الأخرى، ولا يظهران في أي قائمة.
-- ============================================================

alter table login.staff add column if not exists is_system_admin boolean not null default false;
create index if not exists staff_system_admin_idx on login.staff(is_system_admin) where is_system_admin;

-- ---------- الحسابان (كلمات المرور تُغيَّر من لوحة مدير النظام) ----------
-- ⚠️ كلمات المرور لا تُكتب في هذا الملف ولا تُرفع معه.
-- يُنشَأ الحسابان في الكتلة التالية بعنصر نائب غير صالح ('REPLACE_BEFORE_INSTALL') لا يطابق أي كلمة مرور،
-- فلا يستطيع أي من الحسابين الدخول قبل تعيين كلمة مروره.
-- عيِّن كلمة المرور بعد التثبيت من Supabase ← SQL Editor:
--   select login.app_set_staff_password('X-9001', '<كلمة مرور قوية>');
--   select login.app_set_staff_password('X-9002', '<كلمة مرور قوية أخرى>');
-- أو عيِّنها قبل التثبيت: استبدل 'REPLACE_BEFORE_INSTALL' في السطرين أدناه بالتعبير
--   login.app_hash_secret('<كلمة المرور>', v_salt)
-- في نسخة محلية فقط لا تُرفع إلى المستودع.
do $$
declare v_salt text; v_hash text;
begin
  if not exists (select 1 from login.staff where staff_code = 'X-9001') then
    v_salt := replace(gen_random_uuid()::text, '-', '');
    insert into login.staff(staff_code, full_name, academic_title, is_active, is_system_admin,
                            can_view_all_sections, can_manage_settings,
                            password_salt, password_hash, must_change_password)
    values ('X-9001', 'مدير النظام — الحساب الأول', 'مدير النظام', true, true, true, true,
            v_salt, 'REPLACE_BEFORE_INSTALL', true);
  end if;
  if not exists (select 1 from login.staff where staff_code = 'X-9002') then
    v_salt := replace(gen_random_uuid()::text, '-', '');
    insert into login.staff(staff_code, full_name, academic_title, is_active, is_system_admin,
                            can_view_all_sections, can_manage_settings,
                            password_salt, password_hash, must_change_password)
    values ('X-9002', 'مدير النظام — الحساب الثاني', 'مدير النظام', true, true, true, true,
            v_salt, 'REPLACE_BEFORE_INSTALL', true);
  end if;
end $$;

-- ---------- قائمة مديري النظام: لمدير النظام وحده ----------
create or replace function login.app_require_system_admin(p_token text)
returns bigint language plpgsql security definer set search_path = login, public as $$
declare v bigint;
begin
  v := app_require_staff(p_token);
  if not exists (select 1 from staff s where s.staff_id = v and s.is_system_admin and s.is_active) then
    raise exception 'هذا الحساب ليس مدير نظام.' using errcode = '42501';
  end if;
  return v;
end $$;

create or replace function login.system_admins(p_token text)
returns table (staff_id bigint, staff_code text, full_name text, is_active boolean,
               last_login_at timestamptz, must_change_password boolean,
               active_admins bigint)
language plpgsql security definer set search_path = login, public as $$
declare v bigint;
begin
  v := app_require_system_admin(p_token);
  return query
  select s.staff_id, s.staff_code, s.full_name, s.is_active, s.last_login_at,
         s.must_change_password,
         (select count(*) from staff x where x.is_system_admin and x.is_active)
  from staff s
  where s.is_system_admin
  order by s.staff_code;
end $$;

-- ---------- تدوير كلمة المرور (لأي حساب، ولمدير النظام فقط) ----------
create or replace function login.system_admin_rotate(p_token text, p_staff_id bigint, p_new_password text)
returns table (success boolean, staff_code text)
language plpgsql security definer set search_path = login, public as $$
declare v bigint; v_salt text; v_target staff;
begin
  v := app_require_system_admin(p_token);
  select * into v_target from staff where staff_id = p_staff_id;
  if not found then raise exception 'الحساب غير موجود.'; end if;
  if length(coalesce(p_new_password, '')) < 10 then
    raise exception 'كلمة المرور الجديدة قصيرة: 10 أحرف على الأقل.';
  end if;

  v_salt := coalesce(v_target.password_salt, replace(gen_random_uuid()::text, '-', ''));
  update staff set password_salt = v_salt,
                   password_hash = app_hash_secret(p_new_password, v_salt),
                   must_change_password = false,
                   failed_attempts = 0, locked_until = null,
                   updated_at = now()
  where staff.staff_id = p_staff_id;

  -- كل جلساته القديمة تُلغى
  update staff_sessions set revoked_at = now()
  where staff_sessions.staff_id = p_staff_id and revoked_at is null;

  return query select true, v_target.staff_code;
end $$;

-- ---------- تعيين أو سحب صفة مدير النظام ----------
create or replace function login.system_admin_set(p_token text, p_staff_id bigint, p_enabled boolean)
returns table (success boolean, staff_code text)
language plpgsql security definer set search_path = login, public as $$
declare v bigint; v_target staff;
begin
  v := app_require_system_admin(p_token);
  select * into v_target from staff where staff_id = p_staff_id;
  if not found then raise exception 'الحساب غير موجود.'; end if;

  if not p_enabled and v_target.is_system_admin and v_target.is_active then
    if (select count(*) from staff where is_system_admin and is_active) <= 1 then
      raise exception 'لا يمكن سحب صفة مدير النظام من آخر حساب فعّال، وإلا يُقفل النظام بلا مدير.';
    end if;
  end if;

  update staff set is_system_admin = p_enabled, updated_at = now()
  where staff.staff_id = p_staff_id;

  return query select true, v_target.staff_code;
end $$;

-- ---------- دليل الموظفين: مديرو النظام لا يظهرون لغيرهم ----------
create or replace function login.admin_staff_directory(p_token text, p_search text default null)
returns table (staff_id bigint, staff_code text, full_name text, academic_title text,
               department_ar text, is_active boolean, is_system_admin boolean,
               can_view_all_sections boolean, can_manage_settings boolean,
               sections bigint, last_login_at timestamptz)
language plpgsql security definer set search_path = login, public as $$
declare v bigint;
begin
  v := app_require_settings(p_token);
  return query
  select s.staff_id, s.staff_code, s.full_name, s.academic_title, d.name_ar, s.is_active,
         s.is_system_admin, s.can_view_all_sections, s.can_manage_settings,
         (select count(*) from section_staff ss where ss.staff_id = s.staff_id),
         s.last_login_at
  from staff s
  left join departments d on d.department_id = s.department_id
  where (app_is_system_admin(v) or not s.is_system_admin)
    and (p_search is null or p_search = ''
         or s.full_name ilike '%' || p_search || '%'
         or s.staff_code ilike '%' || p_search || '%')
  order by s.is_system_admin desc, s.staff_code;
end $$;

grant execute on function
  login.system_admins(text),
  login.system_admin_rotate(text, bigint, text),
  login.system_admin_set(text, bigint, boolean),
  login.admin_staff_directory(text, text),
  login.staff_me(text)
to anon, authenticated;

revoke execute on function login.app_require_system_admin(text) from public, anon, authenticated;
-- ============================================================
--  المرحلة 6 (3/3): التحليلات — أرقام حقيقية من نفس الجداول
--  لكل قسم/أستاذ/مقرر/شعبة/فصل: نسبة الحضور، توزيع الغياب،
--  الطلاب المقتربون من الحد، ومقارنة الفصول.
-- ============================================================

-- الأساس: مقاييس كل شعبة (بلا تحقق من التوكن، للاستخدام الداخلي فقط)
-- (نسخة قديمة من analytics_sections_base أُزيلت من هنا: النسخة الوحيدة الصحيحة هي الأخيرة في الملف.)


-- هل الحساب يرى كل الشعب؟
create or replace function login.app_analytics_scope(p_token text)
returns table (staff_id bigint, see_all boolean)
language plpgsql security definer set search_path = login, public as $$
declare v bigint; a boolean;
begin
  v := app_require_staff(p_token);
  select (s.can_view_all_sections or s.can_manage_settings or s.is_system_admin) into a
  from staff s where s.staff_id = v;
  return query select v, coalesce(a, false);
end $$;

-- ---------- الشعب ----------
create or replace function login.analytics_sections(p_token text, p_term_id bigint default null)
returns table (section_id bigint, code text, course_code text, course_name text, section_no smallint,
               term_id bigint, term_name text, room text, department_id bigint, department_ar text,
               staff_names text, students bigint, held bigint, absent_total bigint,
               rate numeric, absence numeric, recent_absence numeric, earlier_absence numeric,
               trend numeric, warnings bigint, blocked bigint, degrading boolean)
language plpgsql security definer set search_path = login, public as $$
declare v bigint; a boolean;
begin
  select sc.staff_id, sc.see_all into v, a from app_analytics_scope(p_token) sc;
  return query
  select b.section_id, b.code, b.course_code, b.course_name, b.section_no, b.term_id, b.term_name,
         b.room, b.department_id, b.department_ar, b.staff_names, b.students, b.held, b.absent_total,
         b.rate, b.absence, b.recent_absence, b.earlier_absence, b.trend, b.warnings, b.blocked, b.degrading
  from analytics_sections_base(v, a, p_term_id) b;
end $$;

-- ---------- الأقسام ----------
create or replace function login.analytics_departments(p_token text, p_term_id bigint default null)
returns table (department_id bigint, department_ar text, sections bigint, students bigint,
               held bigint, absent_total bigint, rate numeric, absence numeric,
               warnings bigint, blocked bigint, degrading bigint)
language plpgsql security definer set search_path = login, public as $$
declare v bigint; a boolean;
begin
  select sc.staff_id, sc.see_all into v, a from app_analytics_scope(p_token) sc;
  return query
  select b.department_id, b.department_ar,
         count(*)::bigint,
         sum(b.students)::bigint, sum(b.held)::bigint, sum(b.absent_total)::bigint,
         case when sum(b.held * b.students) = 0 then 0
              else round(100 - sum(b.absent_total) * 100.0 / (sum(b.held * b.students)), 1) end,
         case when sum(b.held * b.students) = 0 then 0
              else round(sum(b.absent_total) * 100.0 / (sum(b.held * b.students)), 1) end,
         sum(b.warnings)::bigint, sum(b.blocked)::bigint,
         count(*) filter (where b.degrading)::bigint
  from analytics_sections_base(v, a, p_term_id) b
  where b.department_id is not null
  group by b.department_id, b.department_ar
  order by 7, b.department_ar;
end $$;

-- ---------- أعضاء هيئة التدريس ----------
create or replace function login.analytics_instructors(p_token text, p_term_id bigint default null)
returns table (staff_id bigint, staff_code text, full_name text, sections bigint, students bigint,
               held bigint, rate numeric, absence numeric, worst_section text, worst_rate numeric,
               at_risk bigint, degrading bigint)
language plpgsql security definer set search_path = login, public as $$
declare v bigint; a boolean;
begin
  select sc.staff_id, sc.see_all into v, a from app_analytics_scope(p_token) sc;
  return query
  with base as (select * from analytics_sections_base(v, a, p_term_id)),
  joined as (
    select st.staff_id, st.staff_code, st.full_name, b.*
    from base b
    join section_staff ss on ss.section_id = b.section_id
    join staff st on st.staff_id = ss.staff_id
    where not st.is_system_admin
  )
  select j.staff_id, j.staff_code, j.full_name,
         count(distinct j.section_id)::bigint,
         sum(j.students)::bigint, sum(j.held)::bigint,
         case when sum(j.held * j.students) = 0 then 0
              else round(100 - sum(j.absent_total) * 100.0 / (sum(j.held * j.students)), 1) end,
         case when sum(j.held * j.students) = 0 then 0
              else round(sum(j.absent_total) * 100.0 / (sum(j.held * j.students)), 1) end,
         (array_agg(j.code order by j.rate, j.code) filter (where j.held > 0))[1],
         min(j.rate) filter (where j.held > 0),
         sum(j.warnings + j.blocked)::bigint,
         count(*) filter (where j.degrading)::bigint
  from joined j
  group by j.staff_id, j.staff_code, j.full_name
  order by 7, j.full_name;
end $$;

-- ---------- المقررات ----------
create or replace function login.analytics_courses(p_token text, p_term_id bigint default null)
returns table (course_id bigint, course_code text, course_name text, sections bigint,
               students bigint, held bigint, rate numeric, absence numeric,
               warnings bigint, blocked bigint, degrading bigint)
language plpgsql security definer set search_path = login, public as $$
declare v bigint; a boolean;
begin
  select sc.staff_id, sc.see_all into v, a from app_analytics_scope(p_token) sc;
  return query
  select b.course_id, b.course_code, b.course_name, count(*)::bigint,
         sum(b.students)::bigint, sum(b.held)::bigint,
         case when sum(b.held * b.students) = 0 then 0
              else round(100 - sum(b.absent_total) * 100.0 / (sum(b.held * b.students)), 1) end,
         case when sum(b.held * b.students) = 0 then 0
              else round(sum(b.absent_total) * 100.0 / (sum(b.held * b.students)), 1) end,
         sum(b.warnings)::bigint, sum(b.blocked)::bigint,
         count(*) filter (where b.degrading)::bigint
  from analytics_sections_base(v, a, p_term_id) b
  group by b.course_id, b.course_code, b.course_name
  order by 7, b.course_code;
end $$;

-- ---------- الفصول: مقارنة فصل بفصل ----------
create or replace function login.analytics_terms(p_token text)
returns table (term_id bigint, term_code text, term_name text, is_active boolean,
               sections bigint, students bigint, held bigint, rate numeric, absence numeric)
language plpgsql security definer set search_path = login, public as $$
declare v bigint; a boolean;
begin
  select sc.staff_id, sc.see_all into v, a from app_analytics_scope(p_token) sc;
  return query
  select t.term_id, t.code, t.name_ar, t.is_active,
         coalesce(count(b.section_id), 0)::bigint,
         coalesce(sum(b.students), 0)::bigint,
         coalesce(sum(b.held), 0)::bigint,
         case when coalesce(sum(b.held * b.students), 0) = 0 then 0
              else round(100 - sum(b.absent_total) * 100.0 / (sum(b.held * b.students)), 1) end,
         case when coalesce(sum(b.held * b.students), 0) = 0 then 0
              else round(sum(b.absent_total) * 100.0 / (sum(b.held * b.students)), 1) end
  from terms t
  left join analytics_sections_base(v, a, null) b on b.term_id = t.term_id
  group by t.term_id, t.code, t.name_ar, t.is_active
  order by t.code desc;
end $$;

-- ---------- الطلاب المقتربون من الحد ----------
create or replace function login.analytics_at_risk(p_token text, p_term_id bigint default null,
        p_limit int default 100)
returns table (student_id bigint, full_name text, phone text, section_code text, course_code text,
               course_name text, term_name text, staff_names text, held bigint, absent bigint,
               absence numeric, warning_percent numeric, block_percent numeric, state text)
language plpgsql security definer set search_path = login, public as $$
declare v bigint; a boolean;
begin
  select sc.staff_id, sc.see_all into v, a from app_analytics_scope(p_token) sc;
  return query
  with base as (select * from analytics_sections_base(v, a, p_term_id)),
  per as (
    select e.section_id, e.student_id, b.held,
      (select count(*) from attendance_records ar join class_sessions s on s.session_id = ar.session_id
        where s.section_id = e.section_id and ar.student_id = e.student_id and ar.status = 'absent')::numeric as ab
    from enrollments e
    join base b on b.section_id = e.section_id
    where e.withdrawn_at is null and b.held > 0
  )
  select p.student_id, st.first_name || ' ' || st.last_name, st.phone,
         b.code, b.course_code, b.course_name, b.term_name, b.staff_names,
         p.held, p.ab::bigint, round(p.ab * 100.0 / p.held, 1),
         cs.absence_limit_percent, cs.max_absence_percent,
         case when p.ab * 100.0 / p.held >= cs.max_absence_percent then 'blocked' else 'approaching' end
  from per p
  join students st on st.student_id = p.student_id
  join base b on b.section_id = p.section_id
  join course_sections cs on cs.section_id = p.section_id
  where p.ab * 100.0 / p.held >= cs.absence_limit_percent
  order by p.ab * 100.0 / p.held desc, st.first_name
  limit greatest(1, least(coalesce(p_limit, 100), 500));
end $$;

-- ---------- لوحة واحدة تجمع كل شيء ----------
create or replace function login.analytics_dashboard(p_token text, p_term_id bigint default null)
returns jsonb language plpgsql security definer set search_path = login, public as $$
declare v bigint; a boolean; v_sum jsonb;
begin
  select sc.staff_id, sc.see_all into v, a from app_analytics_scope(p_token) sc;

  with base as (select * from analytics_sections_base(v, a, p_term_id))
  select jsonb_build_object(
    'sections', count(*)::bigint,
    'students', coalesce(sum(students), 0)::bigint,
    'held', coalesce(sum(held), 0)::bigint,
    'rate', case when coalesce(sum(held * students), 0) = 0 then 0
                 else round(100 - sum(absent_total) * 100.0 / (sum(held * students)), 1) end,
    'absence', case when coalesce(sum(held * students), 0) = 0 then 0
                    else round(sum(absent_total) * 100.0 / (sum(held * students)), 1) end,
    'warnings', coalesce(sum(warnings), 0)::bigint,
    'blocked', coalesce(sum(blocked), 0)::bigint,
    'degrading', count(*) filter (where degrading)::bigint
  ) into v_sum from base;

  return jsonb_build_object(
    'see_all', a,
    'summary', v_sum,
    'terms', coalesce((select jsonb_agg(to_jsonb(t) order by t.term_code desc)
                       from analytics_terms(p_token) t), '[]'::jsonb),
    'departments', coalesce((select jsonb_agg(to_jsonb(d) order by d.rate, d.department_ar)
                             from analytics_departments(p_token, p_term_id) d), '[]'::jsonb),
    'instructors', coalesce((select jsonb_agg(to_jsonb(i) order by i.rate, i.full_name)
                             from analytics_instructors(p_token, p_term_id) i), '[]'::jsonb),
    'courses', coalesce((select jsonb_agg(to_jsonb(c) order by c.rate, c.course_code)
                         from analytics_courses(p_token, p_term_id) c), '[]'::jsonb),
    'sections', coalesce((select jsonb_agg(to_jsonb(s) order by s.rate, s.code)
                          from analytics_sections(p_token, p_term_id) s), '[]'::jsonb),
    'at_risk', coalesce((select jsonb_agg(to_jsonb(r) order by r.absence desc, r.full_name)
                         from analytics_at_risk(p_token, p_term_id, 100) r), '[]'::jsonb)
  );
end $$;

grant execute on function
  login.analytics_sections(text, bigint),
  login.analytics_departments(text, bigint),
  login.analytics_instructors(text, bigint),
  login.analytics_courses(text, bigint),
  login.analytics_terms(text),
  login.analytics_at_risk(text, bigint, int),
  login.analytics_dashboard(text, bigint)
to anon, authenticated;
revoke execute on function login.app_analytics_scope(text) from public, anon, authenticated;
-- ============================================================
--  حزم النداءات: شاشة واحدة = نداء واحد
--  كل دالة هنا تجمع ما تحتاجه الشاشة، فلا تدفع ثمن رحلة شبكة لكل جزء.
-- ============================================================

-- لوحة الأستاذ: الإحصاء + الشعب + أكثر الطلاب غياباً
create or replace function login.staff_home(p_token text)
returns jsonb language plpgsql security definer set search_path = login, public as $$
declare v bigint;
begin
  v := app_require_staff(p_token);
  return jsonb_build_object(
    'overview', coalesce((select to_jsonb(o) from staff_overview(p_token) o limit 1), '{}'::jsonb),
    'sections', coalesce((select jsonb_agg(to_jsonb(s) order by s.course_code, s.section_no)
                          from staff_sections(p_token) s), '[]'::jsonb),
    'at_risk', coalesce((
      select jsonb_agg(to_jsonb(r) order by r.absence_percent desc)
      from (
        select sr.*, sec.course_code || '-' || sec.section_no as section_code
        from staff_sections(p_token) sec
        cross join lateral staff_roster(p_token, sec.section_id) sr
        where sr.state in ('warning', 'blocked')
        order by sr.absence_percent desc
        limit 12
      ) r), '[]'::jsonb)
  );
end $$;

-- شاشة الشعبة: الشعبة + المحاضرات + الكشف + الطلاب الجدد
create or replace function login.staff_section(p_token text, p_section_id bigint)
returns jsonb language plpgsql security definer set search_path = login, public as $$
declare v bigint; v_all boolean;
begin
  v := app_require_staff(p_token);
  if not app_teaches(v, p_section_id) then
    raise exception 'هذه الشعبة ليست من مقرراتك' using errcode = '42501';
  end if;
  select (s.can_view_all_sections or s.is_system_admin) into v_all from staff s where s.staff_id = v;
  return jsonb_build_object(
    'sections', coalesce((select jsonb_agg(to_jsonb(s) order by s.course_code, s.section_no)
                          from staff_sections(p_token) s), '[]'::jsonb),
    'sessions', coalesce((select jsonb_agg(to_jsonb(x) order by x.session_date desc)
                          from staff_sessions(p_token, p_section_id) x), '[]'::jsonb),
    'roster', coalesce((select jsonb_agg(to_jsonb(r) order by r.full_name)
                        from staff_roster(p_token, p_section_id) r), '[]'::jsonb),
    'new_students', case when coalesce(v_all, false)
      then coalesce((select jsonb_agg(to_jsonb(n) order by n.created_at desc)
                     from staff_new_students(p_token, p_section_id) n), '[]'::jsonb)
      else '[]'::jsonb end
  );
end $$;

-- لوحة شؤون الطلاب: الإحصاء + الشعب + الطلاب في نداء واحد
-- (نسخة قديمة من affairs_dashboard أُزيلت من هنا: النسخة الوحيدة الصحيحة هي الأخيرة في الملف.)

grant execute on function
  login.staff_home(text),
  login.staff_section(text, bigint)
to anon, authenticated;

-- ============================================================
--  ترقيم صفحات على الخادم: شؤون الطلاب لا تنزل كل الصفوف في نداء واحد
-- ============================================================
-- ترقيم صفحات على الخادم: لوحة شؤون الطلاب لا تُنزل آلاف الصفوف في نداء واحد.
-- كل صفحة ٥٠ صفاً، وكل صف يحمل العدد الكلي في total_rows حتى تقول الشاشة
-- «صفحة ١ من ٤٠» بصدق. التصدير يمر على الصفحات كلها.
drop function if exists login.affairs_dashboard(text, numeric, bigint, text);
drop function if exists login.affairs_students(text, bigint, numeric, text);

create or replace function login.affairs_students(p_token text, p_section_id bigint default null,
                                            p_min_percent numeric default 0, p_search text default null,
                                            p_limit integer default 50, p_offset integer default 0)
returns table (student_id bigint, full_name text, phone text, city text,
               section_id bigint, course_code text, course_name text, section_no smallint,
               absences bigint, sessions_held bigint, absence_percent numeric,
               warning_percent numeric, max_percent numeric, state text, last_seen date,
               total_rows bigint)
language plpgsql security definer set search_path = login, public as $$
declare v bigint;
begin
  v := app_require_affairs(p_token);
  return query
  with per as (
    select e.student_id, e.section_id, cs.absence_limit_percent, cs.max_absence_percent,
      app_held(e.section_id, e.student_id) as n,
      (select count(*) from attendance_records a join class_sessions s2 on s2.session_id = a.session_id
        where s2.section_id = e.section_id and a.student_id = e.student_id and a.status = 'absent' and s2.status = 'closed') as absent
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
      where s3.section_id = p.section_id and a.student_id = st.student_id and a.status = 'present'),
    count(*) over ()::bigint
  from per p
  join students st on st.student_id = p.student_id
  join course_sections cs on cs.section_id = p.section_id
  join courses c on c.course_id = cs.course_id
  where ((p.n = 0 and 0 >= p_min_percent) or (p.n > 0 and p.absent * 100.0 / p.n >= p_min_percent))
    and (p_search is null or p_search = '' or
         (st.first_name || ' ' || st.last_name) ilike '%' || p_search || '%' or
         st.student_id::text like '%' || p_search || '%')
  order by (case when p.n = 0 then 0 else p.absent * 100.0 / p.n end) desc, st.first_name
  limit greatest(coalesce(p_limit, 50), 0) offset greatest(coalesce(p_offset, 0), 0);
end $$;

grant execute on function login.affairs_students(text, bigint, numeric, text, integer, integer) to anon, authenticated;


grant execute on function
  login.affairs_students(text, bigint, numeric, text, integer, integer)
to anon, authenticated;

create or replace function login.affairs_dashboard(p_token text, p_min_percent numeric default 0,
        p_section_id bigint default null, p_search text default null,
        p_limit integer default 50, p_offset integer default 0)
returns jsonb language plpgsql security definer set search_path = login, public as $$
declare v bigint;
begin
  v := app_require_affairs(p_token);
  return (
    with pg as (
      select * from affairs_students(p_token, p_section_id, p_min_percent, p_search, p_limit, p_offset)
    )
    select jsonb_build_object(
      'overview', coalesce((select to_jsonb(o) from affairs_overview(p_token) o limit 1), '{}'::jsonb),
      'sections', coalesce((select jsonb_agg(to_jsonb(s) order by s.course_code, s.section_no)
                            from affairs_sections(p_token) s), '[]'::jsonb),
      'students', coalesce((select jsonb_agg(to_jsonb(x) order by x.absence_percent desc, x.full_name)
                            from pg x), '[]'::jsonb),
      'students_total', coalesce((select max(x.total_rows) from pg x), 0)
    )
  );
end $$;

grant execute on function login.affairs_dashboard(text, numeric, bigint, text, integer, integer) to anon, authenticated;

grant execute on function
  login.affairs_dashboard(text, numeric, bigint, text, integer, integer)
to anon, authenticated;


-- ============================================================
--  تقارير الأستاذ: ترقيم على الخادم مع العدّ الكلي وقوائم الإنذار
-- ============================================================
-- تقارير الأستاذ: صفحة واحدة من الطلاب في كل نداء، ومعه العدّ الكلي
-- وقوائم الإنذار والحرمان كاملة (حتى ١٠٠ اسم لكل قائمة) مع عددها.
-- الصفوف التي تعرضها الشاشة تأتي من الخادم صفحة بصفحة، والتصدير يمر على الصفحات.
drop function if exists login.staff_report(text, bigint);

create or replace function login.staff_report(p_token text, p_term_id bigint default null,
        p_limit integer default 50, p_offset integer default 0)
returns jsonb language plpgsql security definer set search_path = login, public as $$
declare v bigint; v_all boolean; j jsonb;
begin
  v := app_require_staff(p_token);
  select (s.can_view_all_sections or s.is_system_admin) into v_all from staff s where s.staff_id = v;

  with y as (
    select st.student_id, st.first_name || ' ' || st.last_name as name,
           c.course_code || '-' || cs.section_no as section_code, c.course_code,
           cs.absence_limit_percent as warn, cs.max_absence_percent as mx,
           app_held(cs.section_id, st.student_id) as n,
           (select count(*) from attendance_records a join class_sessions s2 on s2.session_id = a.session_id
             where s2.section_id = cs.section_id and a.student_id = st.student_id
               and a.status = 'absent' and s2.status = 'closed') as ab
    from enrollments e
    join students st on st.student_id = e.student_id
    join course_sections cs on cs.section_id = e.section_id
    join courses c on c.course_id = cs.course_id
    where e.withdrawn_at is null and cs.is_active
      and (p_term_id is null or cs.term_id = p_term_id)
      and (v_all or exists (select 1 from section_staff ss where ss.section_id = cs.section_id and ss.staff_id = v))
  ), z as (
    select y.*, case when y.n = 0 then 0 else round(y.ab * 100.0 / y.n, 1) end as pct
    from y
  ), pg as (
    select z.*, count(*) over () as total from z
    order by z.ab desc, z.name
    limit greatest(coalesce(p_limit, 50), 0) offset greatest(coalesce(p_offset, 0), 0)
  )
  select jsonb_build_object(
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
               (select count(*) from class_sessions s where s.section_id = cs.section_id and s.status = 'closed') as held,
               (select count(*) from attendance_records a join class_sessions s2 on s2.session_id = a.session_id
                 where s2.section_id = cs.section_id and a.status = 'absent' and s2.status = 'closed') as absent_total,
               (select count(*) from (
                  select e.student_id, cs.absence_limit_percent as w,
                    (select count(*) from attendance_records a join class_sessions s4 on s4.session_id = a.session_id
                      where s4.section_id = cs.section_id and a.student_id = e.student_id and a.status = 'absent' and s4.status = 'closed') as ab,
                    app_held(cs.section_id, e.student_id) as n
                  from enrollments e where e.section_id = cs.section_id and e.withdrawn_at is null) q
                 where q.n > 0 and q.ab * 100.0 / q.n >= q.w) as warnings,
               (select count(*) from (
                  select e.student_id, cs.max_absence_percent as w,
                    (select count(*) from attendance_records a join class_sessions s4 on s4.session_id = a.session_id
                      where s4.section_id = cs.section_id and a.student_id = e.student_id and a.status = 'absent' and s4.status = 'closed') as ab,
                    app_held(cs.section_id, e.student_id) as n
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
        'student_id', pg.student_id, 'name', pg.name, 'section_code', pg.section_code,
        'course_code', pg.course_code, 'held', pg.n, 'absent', pg.ab,
        'percent', pg.pct, 'warning', pg.warn, 'block', pg.mx,
        'state', case when pg.n = 0 then 'no_sessions'
                      when pg.ab * 100.0 / pg.n >= pg.mx then 'blocked'
                      when pg.ab * 100.0 / pg.n >= pg.warn then 'warning'
                      else 'ok' end) order by pg.ab desc, pg.name)
      from pg), '[]'::jsonb),
    'students_total', coalesce((select max(pg.total) from pg), 0),
    'warnings', coalesce((select count(*) from z where z.n > 0 and z.pct >= z.warn), 0),
    'blocked', coalesce((select count(*) from z where z.n > 0 and z.pct >= z.mx), 0),
    'warn_list', coalesce((select jsonb_agg(jsonb_build_object('name', q.name, 'section_code', q.section_code, 'percent', q.pct)
                             order by q.pct desc, q.name)
                           from (select z.* from z where z.n > 0 and z.pct >= z.warn
                                 order by z.pct desc, z.name limit 100) q), '[]'::jsonb),
    'block_list', coalesce((select jsonb_agg(jsonb_build_object('name', q.name, 'section_code', q.section_code, 'percent', q.pct)
                             order by q.pct desc, q.name)
                           from (select z.* from z where z.n > 0 and z.pct >= z.mx
                                 order by z.pct desc, z.name limit 100) q), '[]'::jsonb)
  ) into j;
  return j;
end $$;

grant execute on function login.staff_report(text, bigint, integer, integer) to anon, authenticated;

grant execute on function login.staff_report(text, bigint, integer, integer) to anon, authenticated;


-- ============================================================
--  حارس حد المحاولات في تسجيل الحضور
-- ============================================================
-- حارس حد المحاولات في تسجيل حضور الطالب: قبل مقارنة الرقم السري.
-- النسخة السابقة كانت تفحص الحد داخل فرع الرقم الخاطئ فقط، فرقم صحيح بعد
-- خمس محاولات خاطئة كان يمر ويكتب حضوراً.
create or replace function login.student_checkin(p_code bigint, p_pin text, p_token uuid)
returns table (success boolean, message text, status text, course_name text, checked_in_at timestamptz)
language plpgsql security definer set search_path = login, public as $$
declare
  v_student students; v_session class_sessions; v_section course_sections;
  v_course text; v_salt text; v_tok session_tokens;
begin
  select * into v_student from students s where s.student_id = p_code;
  if not found then
    return query select false, 'الرقم الجامعي غير صحيح. تأكد منه وحاول مرة أخرى.', null::text, null::text, null::timestamptz;
    return;
  end if;
  if not v_student.is_active then
    return query select false, 'سجلك غير مفعّل. راجع شؤون الطلاب.', null::text, null::text, null::timestamptz;
    return;
  end if;
  -- لا قفل للحساب من بوابة الحضور: القفل في student_login فقط.
  -- التقييد هنا لكل رمز محاضرة (5 محاولات لكل رمز) حتى لا يُقفل طالب
  -- بسبب زميل يكتب رقمه بالخطأ أمام القاعة.

  select * into v_tok from session_tokens t where t.token = p_token;
  if not found then
    return query select false, 'الرمز غير صالح. امسح الرمز المعروض الآن على شاشة المحاضرة.', null::text, null::text, null::timestamptz;
    return;
  end if;
  if v_tok.expires_at + interval '5 seconds' < now() then
    return query select false, 'انتهت صلاحية الرمز. الرمز يتغيّر كل نصف دقيقة — امسح الرمز المعروض الآن.', null::text, null::text, null::timestamptz;
    return;
  end if;

  select * into v_session from class_sessions s where s.session_id = v_tok.session_id;
  if not found then
    return query select false, 'المحاضرة غير موجودة.', null::text, null::text, null::timestamptz;
    return;
  end if;
  select * into v_section from course_sections cs where cs.section_id = v_session.section_id;
  select c.name_ar into v_course from courses c where c.course_id = v_section.course_id;

  if v_session.status <> 'open' then
    return query select false, 'تسجيل الحضور لهذه المحاضرة مغلق.', null::text, v_course, null::timestamptz;
    return;
  end if;

  -- التحقق من التسجيل قبل أي كتابة: هذه الخطوة تسبق تثبيت الرقم السري
  if not exists (select 1 from enrollments e
                 where e.section_id = v_session.section_id and e.student_id = p_code and e.withdrawn_at is null) then
    return query select false, 'أنت غير مسجّل في هذه المادة.', null::text, v_course, null::timestamptz;
    return;
  end if;

  -- حد المحاولات: الرمز يموت بعد خمس محاولات خاطئة، أيًّا كان الرقم القادم.
  -- الفحص قبل مقارنة الرقم السري، وإلا مرّ رقم صحيح بعد خمس محاولات خاطئة.
  if coalesce((select t.attempts from session_tokens t where t.token = p_token), 0) >= 5 then
    return query select false, 'محاولات كثيرة خاطئة على هذا الرمز. امسح الرمز المعروض الآن من جديد.',
      null::text, v_course, null::timestamptz;
    return;
  end if;

  -- الرقم السري: أول استخدام يُثبّته الطالب (بعد التحقق من التسجيل فقط)
  if v_student.pin_hash is null then
    if length(coalesce(p_pin,'')) < 6 then
      return query select false, 'اختر رقمًا سريًا من 6 أرقام على الأقل لأول تسجيل.', null::text, v_course, null::timestamptz;
      return;
    end if;
    v_salt := coalesce(v_student.pin_salt, replace(gen_random_uuid()::text,'-',''));
    update students set pin_salt = v_salt,
                        pin_hash = app_hash_secret(p_pin, v_salt),
                        failed_attempts = 0, locked_until = null, updated_at = now()
    where students.student_id = p_code;
  elsif app_hash_secret(p_pin, v_student.pin_salt) <> v_student.pin_hash then
    update session_tokens set attempts = coalesce(attempts,0) + 1 where token = p_token;
    if coalesce((select t.attempts from session_tokens t where t.token = p_token),0) >= 5 then
      return query select false, 'محاولات كثيرة خاطئة على هذا الرمز. امسح الرمز المعروض الآن من جديد.',
        null::text, v_course, null::timestamptz;
      return;
    end if;
    return query select false, 'الرقم السري غير صحيح. تأكد منه وحاول مرة أخرى.',
      null::text, v_course, null::timestamptz;
    return;
  end if;

  -- سجل واحد لكل محاضرة
  if exists (select 1 from attendance_records a
             where a.session_id = v_session.session_id and a.student_id = p_code) then
    return query select false, 'سجّلت حضورك في هذه المحاضرة بالفعل.', 'present'::text, v_course,
      (select a.checked_in_at from attendance_records a
        where a.session_id = v_session.session_id and a.student_id = p_code);
    return;
  end if;

  perform set_config('login.actor_kind', 'student', true);
  perform set_config('login.actor_id', p_code::text, true);

  insert into attendance_records(session_id, student_id, status, source, checked_in_at)
  values (v_session.session_id, p_code, 'present', 'qr', now());

  update session_tokens set attempts = 0 where token = p_token;

  return query select true, 'تم تسجيل حضورك بنجاح.', 'present'::text, v_course, now();
end $$;

grant execute on function login.student_checkin(bigint, text, uuid) to anon, authenticated;

-- ============================================================
--  قائمة الطلاب: ترقيم على الخادم
-- ============================================================
-- قائمة الطلاب: ترقيم على الخادم مثل شؤون الطلاب.
-- كل صفحة ٥٠ صفاً، وكل صف يحمل العدد الكلي في total_rows.
drop function if exists login.staff_students(text, text, text, bigint);

create or replace function login.staff_students(p_token text, p_search text default null,
        p_status text default null, p_section_id bigint default null,
        p_limit integer default 50, p_offset integer default 0)
returns table (student_id bigint, full_name text, phone text, email text, city text,
               level smallint, status text, is_active boolean,
               sections bigint, absence_percent numeric, state text, created_at timestamptz,
               total_rows bigint)
language plpgsql security definer set search_path = login, public as $$
declare v bigint; v_all boolean;
begin
  v := app_require_staff(p_token);
  select (s.can_view_all_sections or s.is_system_admin) into v_all from staff s where s.staff_id = v;

  return query
  select st.student_id, st.first_name || ' ' || st.last_name, st.phone, st.email, st.city,
         st.academic_level, st.status, st.is_active,
         (select count(*) from enrollments e where e.student_id = st.student_id and e.withdrawn_at is null),
         coalesce(agg.pct, 0),
         case when coalesce(agg.held,0) = 0 then 'no_sessions'
              when agg.pct >= agg.mx then 'blocked'
              when agg.pct >= agg.warn then 'warning'
              else 'ok' end,
         st.created_at,
         count(*) over ()::bigint
  from students st
  left join lateral (
    select sum(h.n) as held, sum(h.absent) as absent,
           case when sum(h.n) > 0 then round(sum(h.absent) * 100.0 / sum(h.n), 1) else 0 end as pct,
           max(cs.absence_limit_percent) as warn, max(cs.max_absence_percent) as mx
    from enrollments e
    join course_sections cs on cs.section_id = e.section_id
    join lateral (
      select app_held(cs.section_id, st.student_id) as n,
             (select count(*) from attendance_records a join class_sessions s3 on s3.session_id = a.session_id
               where s3.section_id = cs.section_id and a.student_id = st.student_id and a.status = 'absent' and s3.status = 'closed') as absent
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
  order by st.student_id
  limit greatest(coalesce(p_limit, 50), 0) offset greatest(coalesce(p_offset, 0), 0);
end $$;

grant execute on function login.staff_students(text, text, text, bigint, integer, integer) to anon, authenticated;

grant execute on function login.staff_students(text, text, text, bigint, integer, integer)
to anon, authenticated;

-- ============================================================
--  نسبة الشعبة بلا محاضرات: null لا صفر
-- ============================================================
-- نسبة الشعبة: null عندما لا توجد محاضرات مغلقة (لا ٠٪ حمراء)
create or replace function login.analytics_sections_base(p_staff bigint, p_all boolean, p_term_id bigint)
returns table (section_id bigint, code text, course_id bigint, course_code text, course_name text,
               section_no smallint, term_id bigint, term_name text, room text,
               department_id bigint, department_ar text, staff_names text,
               students bigint, held bigint, absent_total bigint,
               rate numeric, absence numeric, recent_absence numeric, earlier_absence numeric,
               trend numeric, warnings bigint, blocked bigint, degrading boolean)
language sql stable security definer set search_path = login, public as $$
with scope as (
  select cs.section_id, cs.course_id, cs.term_id, cs.section_no, cs.room,
         cs.absence_limit_percent, cs.max_absence_percent,
         c.course_code, c.name_ar as course_name, c.department_id, t.name_ar as term_name
  from course_sections cs
  join courses c on c.course_id = cs.course_id
  join terms t on t.term_id = cs.term_id
  where cs.is_active
    and (p_term_id is null or cs.term_id = p_term_id)
    and (p_all or exists (select 1 from section_staff ss
                          where ss.section_id = cs.section_id and ss.staff_id = p_staff))
),
held as (
  select s.section_id, count(*)::bigint as n
  from class_sessions s join scope on scope.section_id = s.section_id
  where s.status = 'closed' group by s.section_id
),
stu as (
  select e.section_id, count(*)::bigint as n
  from enrollments e join scope on scope.section_id = e.section_id
  where e.withdrawn_at is null group by e.section_id
),
absent as (
  select s.section_id, count(*)::bigint as n
  from attendance_records a
  join class_sessions s on s.session_id = a.session_id
  join scope on scope.section_id = s.section_id
  where a.status = 'absent' and s.status = 'closed' group by s.section_id
),
ranked as (
  select s.section_id, s.session_id,
         row_number() over (partition by s.section_id
                            order by s.session_date desc, s.session_id desc) as rn
  from class_sessions s join scope on scope.section_id = s.section_id
  where s.status = 'closed'
),
sess as (
  select r.section_id, r.rn,
    (select count(*) from attendance_records a where a.session_id = r.session_id and a.status = 'absent')::numeric as ab,
    (select count(*) from enrollments e where e.section_id = r.section_id and e.withdrawn_at is null)::numeric as st
  from ranked r
),
trend as (
  select section_id,
    round(avg(case when rn <= 4 then ab * 100.0 / nullif(st, 0) end), 1) as recent,
    round(avg(case when rn between 5 and 8 then ab * 100.0 / nullif(st, 0) end), 1) as earlier
  from sess group by section_id
),
per_student as (
  select e.section_id, e.student_id, h.n as held,
    (select count(*) from attendance_records a join class_sessions s2 on s2.session_id = a.session_id
      where s2.section_id = e.section_id and a.student_id = e.student_id and a.status = 'absent' and s2.status = 'closed')::numeric as ab
  from enrollments e
  join scope on scope.section_id = e.section_id
  join held h on h.section_id = e.section_id
  where e.withdrawn_at is null
),
agg as (
  select ps.section_id, sum(ps.held) as held, sum(ps.ab) as ab
  from per_student ps group by ps.section_id
),
flags as (
  select ps.section_id,
    count(*) filter (where ps.held > 0 and ps.ab * 100.0 / ps.held >= sc.absence_limit_percent) as warnings,
    count(*) filter (where ps.held > 0 and ps.ab * 100.0 / ps.held >= sc.max_absence_percent) as blocked
  from per_student ps join scope sc on sc.section_id = ps.section_id
  group by ps.section_id
)
select sc.section_id,
       sc.course_code || '-' || sc.section_no,
       sc.course_id, sc.course_code, sc.course_name, sc.section_no, sc.term_id, sc.term_name, sc.room,
       sc.department_id,
       (select d.name_ar from departments d where d.department_id = sc.department_id),
       (select string_agg(st.full_name, '، ' order by st.full_name)
          from section_staff ss join staff st on st.staff_id = ss.staff_id
         where ss.section_id = sc.section_id),
       coalesce(su.n, 0), coalesce(hd.n, 0), coalesce(ab.n, 0),
       -- شعبة بلا محاضرات مغلقة ليس لها نسبة: null لا صفر، حتى لا تظهر ٠٪ حمراء
       case when coalesce(ag.held,0) = 0 then null
            else round(100 - ag.ab * 100.0 / ag.held, 1) end,
       case when coalesce(ag.held,0) = 0 then null
            else round(ag.ab * 100.0 / ag.held, 1) end,
       tr.recent, tr.earlier,
       case when tr.recent is null or tr.earlier is null then null
            else round(tr.recent - tr.earlier, 1) end,
       coalesce(f.warnings, 0), coalesce(f.blocked, 0),
       coalesce(tr.recent is not null and tr.earlier is not null and (tr.recent - tr.earlier) >= 5, false)
from scope sc
left join held hd on hd.section_id = sc.section_id
left join stu su on su.section_id = sc.section_id
left join absent ab on ab.section_id = sc.section_id
left join agg ag on ag.section_id = sc.section_id
left join trend tr on tr.section_id = sc.section_id
left join flags f on f.section_id = sc.section_id
order by sc.course_code, sc.section_no;
$$;

revoke execute on function login.analytics_sections_base(bigint, boolean, bigint) from public, anon, authenticated;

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
  'تم التثبيت ✓ — الجداول: %s، الدوال: %s، الكليات: %s، الأقسام: %s، الفصول: %s، هيئة التدريس: %s، المقررات: %s، الشعب: %s، الطلاب: %s، التسجيلات: %s، المحاضرات: %s، سجلات الحضور: %s، مديرو النظام: %s، صفوف التدقيق: %s',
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
  (select count(*) from login.attendance_records),
  (select count(*) from login.staff where is_system_admin),
  (select count(*) from login.audit_log)
) as "نتيجة التثبيت";

-- تأكيد أن سجل التدقيق محصّن: هذه المحاولة يجب أن تفشل
do $$
declare v_id bigint;
begin
  select log_id into v_id from login.audit_log order by log_id limit 1;
  if v_id is null then
    raise notice 'سجل التدقيق فارغ — لا شيء لاختباره';
    return;
  end if;
  begin
    update login.audit_log set action = action where log_id = v_id;
    raise exception 'تحذير: سجل التدقيق يقبل التعديل!';
  exception when sqlstate '42501' then
    raise notice 'سجل التدقيق محصّن ✓';
  end;
end $$;
