-- ============================================================
--  Hudoori — ملف الإدارة والحضور v2 (يستبدل hudoori-admin-ui.sql)
--  آمن للتشغيل فوق v1 أو فوق upgrade.sql أو على تثبيت جديد.
--  لا يحذف صفاً. يغيّر دوال ويضيف عمودين.
--
--  ترتيب التثبيت مرة واحدة:  install.sql  ثم  upgrade.sql  ثم  هذا الملف
--  ولا تُعِد تشغيل upgrade.sql بعد هذا الملف.
-- ============================================================
begin;

-- ---------- 0) أعمدة جديدة ----------
alter table login.students add column if not exists failed_attempts int not null default 0;
alter table login.students add column if not exists locked_until timestamptz;
alter table login.session_tokens add column if not exists attempts int not null default 0;

-- ---------- 0ب) حذف صريح حيث تغيّرت بصمة الإرجاع ----------
drop function if exists login.staff_students(text, text, text, bigint);
drop function if exists login.staff_create_student(text, text, text, int, text, text, text, bigint[]);
drop function if exists login.staff_save_student(text, bigint, text, text, text, text, text, text, smallint, bigint, bigint);
drop function if exists login.staff_import_students(text, jsonb);

-- ---------- 1) عدد المحاضرات المنعقدة ----------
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

-- ---------- 2) دوال الحضور: المنعقد = مغلق ----------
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
    (select count(*) from class_sessions s where s.section_id = cs.section_id and s.status = 'closed'),
    count(*) filter (where h.n > 0 and h.absent * 100.0 / h.n >= cs.absence_limit_percent),
    count(*) filter (where h.n > 0 and h.absent * 100.0 / h.n >= cs.max_absence_percent),
    round(coalesce(avg(case when h.n > 0 then h.absent * 100.0 / h.n end), 0), 1)
  from course_sections cs
  join courses c on c.course_id = cs.course_id
  left join enrollments e on e.section_id = cs.section_id and e.withdrawn_at is null
  left join lateral (
    select (select count(*) from class_sessions s where s.section_id = cs.section_id and s.status = 'closed') as n,
           (select count(*) from attendance_records a join class_sessions s2 on s2.session_id = a.session_id
             where s2.section_id = cs.section_id and a.student_id = e.student_id and a.status = 'absent') as absent
  ) h on true
  where cs.is_active
  group by cs.section_id, c.course_code, c.name_ar, cs.section_no, cs.absence_limit_percent, cs.max_absence_percent
  order by c.course_code, cs.section_no;
end $$;
-- (نسخة قديمة من affairs_students أُزيلت من هنا: النسخة الوحيدة الصحيحة هي الأخيرة في الملف.)
-- (نسخة قديمة من staff_students أُزيلت من هنا: النسخة الوحيدة الصحيحة هي الأخيرة في الملف.)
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
           where s2.section_id = p_section_id and a.student_id = st.student_id and a.status = 'absent')
  from students st
  join enrollments e on e.student_id = st.student_id and e.section_id = p_section_id and e.withdrawn_at is null
  where st.is_new
  order by st.created_at desc;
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
-- (نسخة قديمة من staff_report أُزيلت من هنا: النسخة الوحيدة الصحيحة هي الأخيرة في الملف.)
-- (نسخة قديمة من analytics_sections_base أُزيلت من هنا: النسخة الوحيدة الصحيحة هي الأخيرة في الملف.)

-- ---------- 3) إدارة الطلاب من شؤون الطلاب ----------
create or replace function login.staff_create_student(p_token text, p_full_name text, p_phone text,
        p_age int, p_email text, p_governorate text, p_pin text, p_section_ids bigint[],
        p_department_id bigint default null, p_level smallint default null)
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

  -- القسم: اختياري، ويجب أن يكون قسماً قائماً
  if p_department_id is not null then
    if not exists (select 1 from departments d where d.department_id = p_department_id) then
      raise exception 'القسم المختار غير موجود.';
    end if;
  end if;
  -- المستوى الدراسي: اختياري، من 1 إلى 7
  if p_level is not null and (p_level < 1 or p_level > 7) then
    raise exception 'المستوى الدراسي بين 1 و7.';
  end if;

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
                       department_id, academic_level,
                       status, is_new, registered_self, pin_salt, pin_hash, created_by_staff_id)
  overriding system value
  values (v_no, v_first, v_last, trim(p_phone), v_email, v_gov, p_age,
          p_department_id, p_level,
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
create or replace function login.staff_save_student(p_token text, p_student_id bigint, p_number text,
        p_first text, p_last text, p_phone text default null, p_email text default null,
        p_city text default null, p_level smallint default null, p_department_id bigint default null,
        p_section_id bigint default null, p_is_active boolean default null)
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
  if p_level is not null and (p_level < 1 or p_level > 7) then raise exception 'المستوى الدراسي بين 1 و7.'; end if;
  if p_department_id is not null and not exists (select 1 from departments d where d.department_id = p_department_id) then
    raise exception 'القسم المختار غير موجود.';
  end if;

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
      city = nullif(trim(coalesce(p_city,'')),''),
      academic_level = coalesce(p_level, academic_level),
      -- القسم: null يعني "اتركه كما هو"، ولا يُمحى أبداً من هذه الشاشة
      department_id = coalesce(p_department_id, department_id),
      -- الحالة: null يعني "اتركها كما هي"
      is_active = coalesce(p_is_active, is_active),
      deactivated_at = case when p_is_active is null then deactivated_at
                            when p_is_active then null
                            else now() end,
      updated_at = now()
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
create or replace function login.staff_reset_student_pin(p_token text, p_student_id bigint, p_pin text)
returns text language plpgsql security definer set search_path = login, public as $$
declare v bigint; v_salt text; v_n int;
begin
  v := app_require_affairs(p_token);
  if coalesce(p_pin,'') !~ '^[0-9]{6}$' then raise exception 'الرقم السري يجب أن يكون 6 أرقام.'; end if;
  if not exists (select 1 from students s where s.student_id = p_student_id) then
    raise exception 'الطالب غير موجود.';
  end if;
  v_salt := replace(gen_random_uuid()::text, '-', '');
  update students set pin_salt = v_salt, pin_hash = app_hash_secret(p_pin, v_salt),
                      failed_attempts = 0, locked_until = null, updated_at = now()
  where student_id = p_student_id;
  get diagnostics v_n = row_count;
  return 'تم تعيين رقم سري جديد للطالب ' || p_student_id::text;
end $$;
create or replace function login.staff_set_student_active(p_token text, p_student_id bigint, p_active boolean)
returns boolean language plpgsql security definer set search_path = login, public as $$
declare v bigint; v_n int;
begin
  v := app_require_affairs(p_token);
  if p_active is null then raise exception 'حدّد الحالة المطلوبة.'; end if;
  update students set is_active = p_active,
                      deactivated_at = case when p_active then null else now() end,
                      updated_at = now()
  where student_id = p_student_id;
  get diagnostics v_n = row_count;
  if v_n = 0 then raise exception 'الطالب غير موجود.'; end if;
  return p_active;
end $$;

-- ---------- 4) الاستيراد والدخول والحضور ----------
create or replace function login.staff_import_students(p_token text, p_rows jsonb,
        p_default_pin text default null)
returns table (row_no int, ok boolean, message text, new_id bigint)
language plpgsql security definer set search_path = login, public as $$
declare
  v bigint; v_all boolean; r jsonb; i int := 0;
  num text; fn text; ln text; sec_code text; v_sec bigint; v_id bigint; ph text; em text; lvl smallint;
  v_pin text; v_salt text; v_msg text;
begin
  v := app_require_staff(p_token);
  select (s.can_view_all_sections or s.is_system_admin) into v_all from staff s where s.staff_id = v;
  if not v_all then raise exception 'استيراد الطلاب متاح لشؤون الطلاب فقط.' using errcode = '42501'; end if;
  if jsonb_typeof(coalesce(p_rows,'null'::jsonb)) <> 'array' then raise exception 'لا توجد صفوف للاستيراد.'; end if;
  if jsonb_array_length(p_rows) > 1000 then raise exception 'الحد الأقصى 1000 صف في المرة.'; end if;
  if p_default_pin is not null and p_default_pin !~ '^[0-9]{6}$' then
    raise exception 'الرقم السري الافتراضي يجب أن يكون 6 أرقام.';
  end if;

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

      -- رقم سري لكل صف: الممرَّر، أو ستة أرقام عشوائية تُعاد في الرسالة
      v_pin := coalesce(nullif(trim(coalesce(p_default_pin,'')),''),
                        lpad((floor(random() * 900000) + 100000)::int::text, 6, '0'));
      v_salt := replace(gen_random_uuid()::text, '-', '');

      insert into students(student_id, first_name, last_name, phone, email, academic_level,
                           status, created_by_staff_id, pin_salt, pin_hash)
      overriding system value
      values (coalesce(nullif(num,'')::bigint, nextval('login.student_no_seq')::bigint), fn, ln, ph, em, lvl,
              'approved', v, v_salt, app_hash_secret(v_pin, v_salt))
      on conflict (student_id) do update
        set first_name = excluded.first_name, last_name = excluded.last_name,
            phone = coalesce(excluded.phone, students.phone),
            email = coalesce(excluded.email, students.email),
            academic_level = coalesce(excluded.academic_level, students.academic_level),
            -- لا نلمس رقماً سرياً موجوداً؛ نضع واحداً فقط إن كان فارغاً
            pin_salt = coalesce(students.pin_salt, excluded.pin_salt),
            pin_hash = coalesce(students.pin_hash, excluded.pin_hash),
            updated_at = now()
      returning students.student_id into v_id;

      perform setval(pg_get_serial_sequence('login.students','student_id'),
                     greatest((select max(student_id) from students), 1));

      if v_sec is not null then
        insert into enrollments(section_id, student_id) values (v_sec, v_id)
        on conflict (section_id, student_id) do update set withdrawn_at = null;
      end if;

      v_msg := 'تم — الرقم السري ' || v_pin;
      row_no := i; ok := true; message := v_msg; new_id := v_id;
      return next;
    exception
      when others then
        row_no := i; ok := false; message := sqlerrm; new_id := null;
        return next;
    end;
  end loop;
end $$;
create or replace function login.student_login(p_number text, p_pin text)
returns table (token text, student_id bigint, full_name text, status text)
language plpgsql security definer set search_path = login, public as $$
declare v students; v_token text; v_hash text; v_left int;
begin
  -- ملاحظة مهمة: أي raise exception داخل هذه الدالة يلغي تحديث عدّاد
  -- المحاولات معه، فيعود العدّاد صفراً ولا يُقفل الحساب أبداً.
  -- لذلك تُعاد رسالة الفشل كصف (token = null, status = الرسالة)
  -- بدل رفع استثناء، والصفحة تعرض status عندما يكون token فارغاً.
  if trim(coalesce(p_number,'')) !~ '^[0-9]{1,10}$' then
    return query select null::text, null::bigint, null::text, 'الرقم الجامعي أو الرقم السري غير صحيح.'::text;
    return;
  end if;

  select * into v from students s where s.student_id = trim(p_number)::bigint;
  if not found then
    return query select null::text, null::bigint, null::text, 'الرقم الجامعي أو الرقم السري غير صحيح.'::text;
    return;
  end if;
  if not v.is_active then
    return query select null::text, v.student_id, null::text, 'سجلك موقوف. راجع شؤون الطلاب.'::text;
    return;
  end if;
  if v.locked_until is not null and v.locked_until > now() then
    v_left := ceil(extract(epoch from (v.locked_until - now())) / 60)::int;
    return query select null::text, v.student_id, null::text,
      ('الحساب مقفل مؤقتاً بعد محاولات خاطئة. حاول بعد ' || v_left::text || ' دقيقة.')::text;
    return;
  end if;
  if v.pin_hash is null then
    return query select null::text, v.student_id, null::text,
      'لم تُعيَّن لك كلمة سر بعد. سجّل حضورك أولاً من رمز المحاضرة.'::text;
    return;
  end if;

  if app_hash_secret(p_pin, v.pin_salt) <> v.pin_hash then
    update students set failed_attempts = coalesce(students.failed_attempts,0) + 1,
                        locked_until = case when coalesce(students.failed_attempts,0) + 1 >= 5
                                            then now() + interval '15 minutes' else students.locked_until end,
                        updated_at = now()
    where students.student_id = v.student_id;
    if coalesce(v.failed_attempts,0) + 1 >= 5 then
      return query select null::text, v.student_id, null::text,
        'الرقم السري غير صحيح. أُقفل الحساب 15 دقيقة بعد خمس محاولات.'::text;
    else
      return query select null::text, v.student_id, null::text,
        ('الرقم الجامعي أو الرقم السري غير صحيح. بقيت ' || (5 - (coalesce(v.failed_attempts,0) + 1))::text || ' محاولات.')::text;
    end if;
    return;
  end if;

  update students set failed_attempts = 0, locked_until = null, updated_at = now()
  where students.student_id = v.student_id;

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
-- (نسخة قديمة من student_checkin أُزيلت من هنا: النسخة الوحيدة الصحيحة هي الأخيرة في الملف.)

-- ---------- 5) الصلاحيات ----------
do $$
declare f text; sig text;
begin
  foreach f in array array['app_audit','app_audit_row','app_actor_id','app_actor_kind',
                           'app_is_system_admin','app_teaches','app_scrub','app_hash_secret',
                           'app_staff_from_token','app_section_by_code','app_governorates',
                           'app_require_staff','app_require_affairs','app_require_settings',
                           'app_require_student','app_require_system_admin','app_held']
  loop
    for sig in select pg_get_function_identity_arguments(p.oid)
               from pg_proc p join pg_namespace n on n.oid = p.pronamespace
               where n.nspname = 'login' and p.proname = f
    loop
      execute format('revoke execute on function login.%I(%s) from public, anon, authenticated', f, sig);
    end loop;
  end loop;
end $$;

grant execute on function
  login.staff_create_student(text, text, text, int, text, text, text, bigint[], bigint, smallint),
  login.staff_save_student(text, bigint, text, text, text, text, text, text, smallint, bigint, bigint, boolean),
  login.staff_import_students(text, jsonb, text),
  login.staff_set_student_active(text, bigint, boolean),
  login.staff_reset_student_pin(text, bigint, text),
  login.student_login(text, text)
to anon, authenticated;

commit;

-- ============================================================
-- التحقق
-- ============================================================
select p.proname as "الدالة", p.pronargs as "عدد الوسائط"
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname='login' and p.proname in ('app_held','staff_students','staff_create_student','staff_save_student',
  'staff_import_students','staff_set_student_active','staff_reset_student_pin','student_checkin','student_login',
  'student_record','staff_report','affairs_students','staff_overview','staff_roster','staff_session_roster',
  'affairs_overview','affairs_sections','staff_sections','staff_close_session','staff_new_students','analytics_sections_base')
order by 1;

select has_function_privilege('anon', p.oid, 'execute') as "anon ينفّذ app_actor_id"
from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='login' and p.proname='app_actor_id';

-- ============================================================
--  ترقيم صفحات على الخادم (يمسح النسخة القديمة بلا صفحات)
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

notify pgrst, 'reload schema';

-- ============================================================
--  تقارير الأستاذ: ترقيم على الخادم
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

notify pgrst, 'reload schema';

-- ============================================================
--  حارس حد المحاولات في تسجيل الحضور (قبل مقارنة الرقم السري)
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

notify pgrst, 'reload schema';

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

notify pgrst, 'reload schema';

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

notify pgrst, 'reload schema';
