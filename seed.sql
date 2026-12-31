-- ============================================================
--  بيانات تجريبية فقط (seed.sql) — للنظام المثبَّت بالفعل
--  الصقه في SQL Editor بعد install.sql، أو أي وقت لتستعيد البيانات
--  التجريبية. آمن للتشغيل أكثر من مرة: لا يكرّر أي صف.
--  يحتاج مخطط login وجداوله ودواله (install.sql) موجودة.
-- ============================================================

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
                                   starts_at, ends_at, latitude, longitude,
                                   radius_meters, absence_limit_percent, max_absence_percent, is_active)
select c.course_id, t.term_id, v.section_no, v.room, v.day_of_week,
       v.starts_at::time, v.ends_at::time, v.latitude, v.longitude, 40, 10, 25, true
from (values
  ('CS201',   1, 'قاعة 204', 1, '09:00', '10:30', 31.03410, 30.46820),
  ('CS201',   2, 'قاعة 205', 2, '11:00', '12:30', 31.03435, 30.46860),
  ('CS305',   1, 'قاعة 112', 3, '13:00', '14:30', 31.03390, 30.46795),
  ('MATH101', 1, 'مدرج 2',   4, '10:00', '11:30', 31.03460, 30.46890),
  ('CS305',   2, 'قاعة 113', 0, '08:30', '10:00', 31.03400, 30.46810)
) as v(course_code, section_no, room, day_of_week, starts_at, ends_at, latitude, longitude)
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
