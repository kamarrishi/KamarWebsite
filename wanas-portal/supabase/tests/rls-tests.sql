-- =====================================================================
-- وَنَس | اختبار الصلاحيات على مستوى قاعدة البيانات
-- =====================================================================
-- يُنفَّذ في محرّر SQL داخل Supabase بعد 0001…0006 و seed-demo.sql.
--
-- الفكرة: ننتحل هوية كل حساب تجريبي بضبط request.jwt.claims والدور
-- authenticated، ثم ننفّذ نفس الاستعلام الذي ينفّذه المتصفح. فما يظهر
-- هنا هو ما يراه المستخدم فعليًا، لا ما تعرضه الواجهة.
--
-- لا يغيّر الملف أي بيانات: كل محاولة كتابة تُنفَّذ داخل كتلة استثناء
-- (معاملة فرعية) يُتراجع عنها دائمًا، والملف كله ينتهي بـ rollback.
-- =====================================================================

-- ---------------------------------------------------------------------
-- أدوات الاختبار
-- ---------------------------------------------------------------------

create or replace function app.count_as(p_user uuid, p_sql text)
returns bigint language plpgsql as $$
declare n bigint;
begin
  perform set_config(
    'request.jwt.claims',
    json_build_object('sub', p_user::text, 'role', 'authenticated')::text,
    true
  );
  set local role authenticated;
  execute format('select count(*) from (%s) _t', p_sql) into n;
  reset role;
  return n;
exception when others then
  reset role;
  return -1;                       -- ‎-1 تعني: رُفض الاستعلام نفسه
end $$;
comment on function app.count_as is 'عدد الصفوف التي يراها هذا المستخدم فعليًا';

-- دور anon الحقيقي: بلا أي توكن. نتوقع رفض الاستعلام نفسه (‎-1) لأن الدور
-- لا يملك صلاحية على الجداول أصلًا، فضلًا عن غياب أي سياسة تمنحه قراءة.
create or replace function app.count_as_anon(p_sql text)
returns bigint language plpgsql as $$
declare n bigint;
begin
  perform set_config('request.jwt.claims', '', true);
  set local role anon;
  execute format('select count(*) from (%s) _t', p_sql) into n;
  reset role;
  return n;
exception when others then
  reset role;
  return -1;
end $$;

-- محاولة كتابة.
--
-- نقطتان دقيقتان:
--  1) لا يمكن استخدام ROLLBACK TO SAVEPOINT داخل plpgsql — التحكم بالمعاملات
--     ممنوع فيه. فنُحدث تراجعًا بطريقة مشروعة: كتلة BEGIN…EXCEPTION هي
--     معاملة فرعية، فنرفع استثناءً مُعلَّمًا بعد التنفيذ مباشرة، فيُتراجع عن
--     كل ما كتبته الجملة، ثم نلتقط العلامة ونعدّها نجاحًا.
--  2) سياسة RLS لا ترفع خطأً في UPDATE/DELETE — تُخفي الصفوف فحسب، فتنجح
--     الجملة وتمس صفرًا. لذلك نُرجع عدد الصفوف المتأثرة: «نجح (0 صف)» معناه
--     أن الصلاحية حجبت الصفوف فعلًا، وهو نجاح للحماية لا فشل.
create or replace function app.try_as(p_user uuid, p_sql text)
returns text language plpgsql as $$
declare
  n bigint := 0;
  v_result text;
begin
  perform set_config(
    'request.jwt.claims',
    json_build_object('sub', p_user::text, 'role', 'authenticated')::text,
    true
  );
  set local role authenticated;

  begin
    execute p_sql;
    get diagnostics n = row_count;
    raise exception using errcode = 'P0001', message = '__WANAS_ROLLBACK__';
  exception when others then
    if sqlerrm = '__WANAS_ROLLBACK__' then
      v_result := format('نجح (%s صف)', n);
    else
      v_result := format('رُفض (%s)', sqlstate);
    end if;
  end;

  reset role;
  return v_result;
exception when others then
  reset role;
  return 'خطأ في التنفيذ';
end $$;

-- ---------------------------------------------------------------------
-- تنفيذ الاختبارات
-- ---------------------------------------------------------------------

begin;

create temp table t_results (
  n          int generated always as identity,
  area       text,
  test       text,
  actor      text,
  expected   text,
  actual     text,
  verdict    text
) on commit drop;

do $$
declare
  u_founder     uuid := 'dddd0001-0000-4000-8000-000000000001';
  u_deputy      uuid := 'dddd0002-0000-4000-8000-000000000002';
  u_circles     uuid := 'dddd0003-0000-4000-8000-000000000003';
  u_specialists uuid := 'dddd0004-0000-4000-8000-000000000004';
  u_social      uuid := 'dddd0005-0000-4000-8000-000000000005';
  u_member      uuid := 'dddd0006-0000-4000-8000-000000000006';
  u_suspended   uuid := 'dddd0007-0000-4000-8000-000000000007';
  u_ghost       uuid := '00000000-0000-0000-0000-000000000000';

  d_circles uuid := (select id from departments where code = 'circles');
  d_social  uuid := (select id from departments where code = 'social');

  n_reports_total bigint := (select count(*) from reports);
  n_files_total   bigint := (select count(*) from files);

  r_submitted uuid := (select id from reports where status = 'submitted' limit 1);
  r_draft     uuid := (select id from reports where status = 'draft' limit 1);

  v bigint;
  s text;
  j text;

  -- يسجّل نتيجة قراءة
  procedure_marker text;
begin

  -- =================================================================
  -- 1. الوصول بلا تسجيل دخول
  -- =================================================================
  -- ‎-1 تعني أن PostgreSQL رفض الاستعلام نفسه، و0 تعني أنه مرّ وأرجع صفرًا.
  -- كلاهما مقبول: المطلوب ألا يصل صفٌّ واحد.

  foreach s in array array['reports','files','profiles','tasks','audit_log'] loop
    v := app.count_as_anon(format('select 1 from %I', s));
    insert into t_results(area,test,actor,expected,actual,verdict) values
      ('الوصول بلا تسجيل دخول', format('قراءة جدول %s', s), 'زائرة بلا حساب (anon)',
       'لا صفوف',
       case when v = -1 then 'رُفض الاستعلام' else v::text || ' صف' end,
       case when v <= 0 then '✅ نجح' else '❌ فشل' end);
  end loop;

  v := app.count_as(u_ghost, 'select 1 from reports');
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('الوصول بلا تسجيل دخول', 'توكن بمعرّف غير موجود', 'هوية مجهولة',
     '0', v::text, case when v <= 0 then '✅ نجح' else '❌ فشل' end);

  -- =================================================================
  -- 2. الحساب الموقوف
  -- =================================================================

  foreach s in array array['reports','files','departments','tasks','circles','settings'] loop
    v := app.count_as(u_suspended, format('select 1 from %I', s));
    insert into t_results(area,test,actor,expected,actual,verdict) values
      ('الحساب الموقوف', format('قراءة جدول %s', s), 'دانة (موقوفة)',
       '0', v::text, case when v = 0 then '✅ نجح' else '❌ فشل' end);
  end loop;

  -- مهامها هي: حتى ما يخصها شخصيًا يُحجب، لأن is_active في كل سياسة
  v := app.count_as(u_suspended,
    format('select 1 from tasks where assignee_id = %L', u_suspended));
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('الحساب الموقوف', 'قراءة مهامها هي', 'دانة (موقوفة)',
     '0', v::text, case when v = 0 then '✅ نجح' else '❌ فشل' end);

  s := app.try_as(u_suspended,
    format('update tasks set status = ''completed'' where assignee_id = %L', u_suspended));
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('الحساب الموقوف', 'تعديل حالة مهمتها', 'دانة (موقوفة)',
     'نجح (0 صف) — محجوبة', s,
     case when s = 'نجح (0 صف)' or s like 'رُفض%' then '✅ نجح' else '❌ فشل' end);

  -- =================================================================
  -- 3. المؤسسة ترى كل شيء
  -- =================================================================

  v := app.count_as(u_founder, 'select 1 from reports');
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('نطاق القراءة', 'كل التقارير', 'سارة (المؤسسة)',
     n_reports_total::text, v::text,
     case when v = n_reports_total then '✅ نجح' else '❌ فشل' end);

  v := app.count_as(u_founder, 'select 1 from files');
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('نطاق القراءة', 'كل الملفات', 'سارة (المؤسسة)',
     n_files_total::text, v::text,
     case when v = n_files_total then '✅ نجح' else '❌ فشل' end);

  v := app.count_as(u_founder, 'select 1 from audit_log');
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('سجل العمليات', 'قراءة السجل', 'سارة (المؤسسة)',
     'أكبر من صفر', v::text, case when v > 0 then '✅ نجح' else '❌ فشل' end);

  -- =================================================================
  -- 4. عزل الإدارات — البند الحرج
  -- =================================================================

  v := app.count_as(u_social,
    format('select 1 from reports where department_id = %L', d_circles));
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('عزل الإدارات', 'تقارير إدارة الدوائر', 'نور (السوشيال ميديا)',
     '0', v::text, case when v = 0 then '✅ نجح' else '❌ فشل' end);

  v := app.count_as(u_social,
    format('select 1 from files where department_id = %L', d_circles));
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('عزل الإدارات', 'ملفات إدارة الدوائر', 'نور (السوشيال ميديا)',
     '0', v::text, case when v = 0 then '✅ نجح' else '❌ فشل' end);

  v := app.count_as(u_social,
    format('select 1 from files where department_id = %L', d_social));
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('عزل الإدارات', 'ملفات إدارتها هي', 'نور (السوشيال ميديا)',
     'أكبر من صفر', v::text, case when v > 0 then '✅ نجح' else '❌ فشل' end);

  v := app.count_as(u_social, 'select 1 from file_versions');
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('عزل الإدارات', 'نسخ الملفات الظاهرة لها', 'نور (السوشيال ميديا)',
     '1 (نسخة ملف إدارتها)', v::text, case when v = 1 then '✅ نجح' else '❌ فشل' end);

  v := app.count_as(u_circles,
    format('select 1 from files where department_id = %L', d_social));
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('عزل الإدارات', 'ملفات السوشيال ميديا', 'منى (مديرة الدوائر)',
     '0', v::text, case when v = 0 then '✅ نجح' else '❌ فشل' end);

  -- =================================================================
  -- 5. عضوة الفريق: ما يخصها فقط
  -- =================================================================

  v := app.count_as(u_member, 'select 1 from reports');
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('نطاق العضوة', 'التقارير الظاهرة لها', 'ريم (عضوة فريق)',
     '1 (تقريرها فقط)', v::text, case when v = 1 then '✅ نجح' else '❌ فشل' end);

  v := app.count_as(u_member, 'select 1 from tasks');
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('نطاق العضوة', 'المهام الظاهرة لها', 'ريم (عضوة فريق)',
     '1 (مهمتها فقط)', v::text, case when v = 1 then '✅ نجح' else '❌ فشل' end);

  -- الباب الخلفي المحتمل: العرض tasks_view. بلا security_invoker كان
  -- سيقرأ بصلاحيات مالكه ويكشف كل المهام.
  v := app.count_as(u_member, 'select 1 from tasks_view');
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('نطاق العضوة', 'المهام عبر العرض tasks_view', 'ريم (عضوة فريق)',
     '1 — مطابق للجدول', v::text, case when v = 1 then '✅ نجح' else '❌ فشل' end);

  v := app.count_as(u_member, 'select 1 from audit_log');
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('نطاق العضوة', 'سجل العمليات', 'ريم (عضوة فريق)',
     '0', v::text, case when v = 0 then '✅ نجح' else '❌ فشل' end);

  v := app.count_as(u_member, 'select 1 from user_permissions');
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('نطاق العضوة', 'استثناءات صلاحيات الآخرين', 'ريم (عضوة فريق)',
     '0 (استثناءاتها هي فقط)', v::text, case when v = 0 then '✅ نجح' else '❌ فشل' end);

  -- =================================================================
  -- 6. محاولات الكتابة
  -- =================================================================

  s := app.try_as(u_member, format(
    'update profiles set role_id = (select id from roles where key = ''founder'')
     where id = %L', u_member));
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('رفع الصلاحية ذاتيًا', 'تغيير دورها إلى المؤسسة', 'ريم (عضوة فريق)',
     'رُفض بخطأ من المحفّز', s,
     case when s like 'رُفض%' then '✅ نجح' else '❌ فشل' end);

  s := app.try_as(u_member, format(
    'update profiles set is_active = true where id = %L', u_suspended));
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('إدارة الحسابات', 'تفعيل حساب موقوف', 'ريم (عضوة فريق)',
     'نجح (0 صف) — محجوب', s,
     case when s = 'نجح (0 صف)' or s like 'رُفض%' then '✅ نجح' else '❌ فشل' end);

  s := app.try_as(u_social, format(
    'insert into reports (title, department_id, author_id, status)
     values (''محاولة كتابة في إدارة أخرى'', %L, %L, ''draft'')',
    d_circles, u_social));
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('عزل الإدارات', 'رفع تقرير باسم إدارة الدوائر', 'نور (السوشيال ميديا)',
     'رُفض', s, case when s like 'رُفض%' then '✅ نجح' else '❌ فشل' end);

  s := app.try_as(u_social, format(
    'insert into reports (title, department_id, author_id, status)
     values (''تقرير في إدارتها'', %L, %L, ''draft'')',
    d_social, u_social));
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('عزل الإدارات', 'رفع تقرير في إدارتها هي', 'نور (السوشيال ميديا)',
     'نجح (1 صف)', s, case when s = 'نجح (1 صف)' then '✅ نجح' else '❌ فشل' end);

  s := app.try_as(u_member, 'delete from file_versions where version_no = 1');
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('حفظ الإصدارات', 'حذف نسخة سابقة من ملف', 'ريم (عضوة فريق)',
     'نجح (0 صف) — لا سياسة حذف', s,
     case when s = 'نجح (0 صف)' or s like 'رُفض%' then '✅ نجح' else '❌ فشل' end);

  s := app.try_as(u_founder, 'delete from file_versions where version_no = 1');
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('حفظ الإصدارات', 'حذف نسخة سابقة من ملف', 'سارة (المؤسسة)',
     'نجح (0 صف) — ممنوع على الجميع', s,
     case when s = 'نجح (0 صف)' then '✅ نجح' else '❌ فشل' end);

  s := app.try_as(u_member,
    'insert into audit_log (action) values (''تلاعب بالسجل'')');
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('سجل العمليات', 'الكتابة في السجل', 'ريم (عضوة فريق)',
     'رُفض', s, case when s like 'رُفض%' then '✅ نجح' else '❌ فشل' end);

  s := app.try_as(u_founder,
    'delete from audit_log where true');
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('سجل العمليات', 'مسح السجل', 'سارة (المؤسسة)',
     'رُفض', s, case when s like 'رُفض%' then '✅ نجح' else '❌ فشل' end);

  s := app.try_as(u_member, format(
    'update reports set status = ''approved'' where id = %L', r_submitted));
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('دورة التقارير', 'تغيير الحالة باستعلام مباشر', 'ريم (عضوة فريق)',
     'نجح (0 صف) — محجوب', s,
     case when s = 'نجح (0 صف)' or s like 'رُفض%' then '✅ نجح' else '❌ فشل' end);

  -- =================================================================
  -- 7. دورة مراجعة التقارير
  -- =================================================================

  s := app.try_as(u_member, format(
    'select transition_report(%L, ''approved''::report_status, ''اعتماد بلا صلاحية'')',
    r_submitted));
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('دورة التقارير', 'اعتماد تقرير بلا صلاحية', 'ريم (عضوة فريق)',
     'رُفض', s, case when s like 'رُفض%' then '✅ نجح' else '❌ فشل' end);

  s := app.try_as(u_founder, format(
    'select transition_report(%L, ''approved''::report_status, ''اعتماد تجريبي'')',
    r_submitted));
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('دورة التقارير', 'اعتماد تقرير مُرسَل', 'سارة (المؤسسة)',
     'نجح', s, case when s like 'نجح%' then '✅ نجح' else '❌ فشل' end);

  s := app.try_as(u_founder, format(
    'select transition_report(%L, ''approved''::report_status, ''قفز على المراحل'')',
    r_draft));
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('دورة التقارير', 'اعتماد مسودة لم تُرسل', 'سارة (المؤسسة)',
     'رُفض — لا يُقفز على المراحل', s,
     case when s like 'رُفض%' then '✅ نجح' else '❌ فشل' end);

  -- مسؤولة الأخصائيات تملك reports.review لكن نطاقها إدارتها وحدها.
  -- بلا حارس النطاق داخل transition_report كانت تستطيع مراجعة تقرير
  -- إدارة الدوائر عبر استدعاء الدالة مباشرة، وهو تقرير لا تراه أصلًا.
  s := app.try_as(u_specialists, format(
    'select transition_report(%L, ''needs_revision''::report_status, ''خارج نطاقها'')',
    r_submitted));
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('دورة التقارير', 'مراجعة تقرير إدارة أخرى عبر الدالة', 'ليلى (الأخصائيات)',
     'رُفض — خارج النطاق', s,
     case when s like 'رُفض%' then '✅ نجح' else '❌ فشل' end);

  -- =================================================================
  -- 8. لوحة التحكم تختلف بالصلاحية
  -- =================================================================

  perform set_config('request.jwt.claims',
    json_build_object('sub', u_social::text, 'role','authenticated')::text, true);
  set local role authenticated;
  j := dashboard_stats(null, null) ->> 'departments';
  reset role;
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('لوحة التحكم', 'عدد الإدارات الظاهر لها', 'نور (السوشيال ميديا)',
     '1 (إدارتها فقط)', coalesce(j,'—'),
     case when j = '1' then '✅ نجح' else '❌ فشل' end);

  perform set_config('request.jwt.claims',
    json_build_object('sub', u_founder::text, 'role','authenticated')::text, true);
  set local role authenticated;
  j := dashboard_stats(null, null) ->> 'departments';
  reset role;
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('لوحة التحكم', 'عدد الإدارات الظاهر لها', 'سارة (المؤسسة)',
     '7 (كل الإدارات)', coalesce(j,'—'),
     case when j = '7' then '✅ نجح' else '❌ فشل' end);

  -- العدّاد نفسه معلومة: عضوة الفريق لا تملك reports.view_dept، فلا يجوز
  -- أن يُظهر لها العدّاد تقارير إدارتها.
  perform set_config('request.jwt.claims',
    json_build_object('sub', u_member::text, 'role','authenticated')::text, true);
  set local role authenticated;
  j := dashboard_stats(null, null) ->> 'reports_new';
  reset role;
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('لوحة التحكم', 'عدّاد التقارير الجديدة', 'ريم (عضوة فريق)',
     '1 (تقريرها المُرسَل فقط)', coalesce(j,'—'),
     case when j = '1' then '✅ نجح' else '❌ فشل' end);

  perform set_config('request.jwt.claims',
    json_build_object('sub', u_suspended::text, 'role','authenticated')::text, true);
  begin
    set local role authenticated;
    j := dashboard_stats(null, null) ->> 'departments';
    reset role;
    procedure_marker := coalesce(j,'—');
  exception when others then
    reset role;
    procedure_marker := format('رُفض (%s)', sqlstate);
  end;
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('لوحة التحكم', 'فتح اللوحة بحساب موقوف', 'دانة (موقوفة)',
     'رُفض بخطأ صريح', procedure_marker,
     case when procedure_marker like 'رُفض%' then '✅ نجح' else '❌ فشل' end);
end $$;


-- ---------------------------------------------------------------------
-- 9. مكتبة الملفات — المرحلة الثانية
-- ---------------------------------------------------------------------
-- كل بند هنا يحرس ثغرة ظهرت فعلًا في اختبار اختراق مباشر من المتصفح،
-- لا في المراجعة. راجعي docs/SQL-REVIEW.md القسمين 9 و10.

do $$
declare
  u_social  uuid := 'dddd0005-0000-4000-8000-000000000005';
  f_circles uuid;
  f_general uuid;
  f_own     uuid;
  s text;
  n int;
begin
  select f.id into f_circles
    from folders f join departments d on d.id = f.department_id where d.code = 'circles';
  select f.id into f_own
    from folders f join departments d on d.id = f.department_id where d.code = 'social';
  select id into f_general from folders where department_id is null and is_system limit 1;

  -- الثغرة الأولى: سياسة FOR ALL كانت تمنح القراءة لكل صفوف المجلدات
  n := app.count_as(u_social, format('select 1 from folders where id = %L', f_circles));
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('مكتبة الملفات', 'قراءة صف مجلد إدارة أخرى', 'نور (السوشيال ميديا)',
     '0', n::text, case when n = 0 then '✅ نجح' else '❌ فشل' end);

  n := app.count_as(u_social, 'select 1 from folders');
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('مكتبة الملفات', 'عدد المجلدات الظاهرة', 'نور (السوشيال ميديا)',
     '5 (٤ عامة + مجلد إدارتها)', n::text,
     case when n = 5 then '✅ نجح' else '❌ فشل' end);

  -- الثغرة الثانية: folders.manage كانت مفتاحًا عامًا لا صلاحية ضمن نطاق
  s := app.try_as(u_social,
        format('select create_folder(%L, %L, null, null)', 'اختراق', f_circles));
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('مكتبة الملفات', 'إنشاء مجلد داخل شجرة إدارة أخرى', 'نور (السوشيال ميديا)',
     'رُفض', s, case when s like 'رُفض%' then '✅ نجح' else '❌ فشل' end);

  s := app.try_as(u_social, 'select create_folder(''مجلد عام مزروع'', null, null, null)');
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('مكتبة الملفات', 'إنشاء مجلد عام جديد', 'نور (السوشيال ميديا)',
     'رُفض', s, case when s like 'رُفض%' then '✅ نجح' else '❌ فشل' end);

  -- منح النفس صلاحية على مجلد عام
  s := app.try_as(u_social, format(
        'insert into folder_permissions(folder_id,user_id,can_view,can_upload,can_download,can_manage)'
        || ' values (%L, %L, true, true, true, true)', f_general, u_social));
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('مكتبة الملفات', 'منح نفسها إدارة مجلد عام', 'نور (السوشيال ميديا)',
     'رُفض', s, case when s like 'رُفض%' then '✅ نجح' else '❌ فشل' end);

  -- وفي المقابل: عملها المشروع داخل إدارتها لم يُكسَر
  s := app.try_as(u_social,
        format('select create_folder(%L, %L, null, null)', 'مجلد فرعي تجريبي', f_own));
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('مكتبة الملفات', 'إنشاء مجلد فرعي داخل إدارتها', 'نور (السوشيال ميديا)',
     'نجح', s, case when s like 'نجح%' then '✅ نجح' else '❌ فشل' end);

  -- الرفع خارج النطاق يُرفض في الدالة نفسها، لا في الواجهة
  s := app.try_as(u_social, format(
        'select save_upload(gen_random_uuid(), %L, ''اختراق.csv'', %L, 10, ''text/csv'', null)',
        f_circles, f_circles || '/x/y.csv'));
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('مكتبة الملفات', 'تسجيل رفعة في مجلد إدارة أخرى', 'نور (السوشيال ميديا)',
     'رُفض', s, case when s like 'رُفض%' then '✅ نجح' else '❌ فشل' end);

  -- مسار تخزين لا يطابق المجلد: يُمنع لأن سياسة التخزين تقوم عليه وحده
  s := app.try_as(u_social, format(
        'select save_upload(gen_random_uuid(), %L, ''ملف.csv'', %L, 10, ''text/csv'', null)',
        f_own, f_circles || '/x/y.csv'));
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('مكتبة الملفات', 'مسار تخزين يشير لمجلد آخر', 'نور (السوشيال ميديا)',
     'رُفض', s, case when s like 'رُفض%' then '✅ نجح' else '❌ فشل' end);
end $$;


-- ---------------------------------------------------------------------
-- 10. لا سياسة FOR ALL — حارس بنيوي
-- ---------------------------------------------------------------------
-- FOR ALL تشمل SELECT، فتُوسّع القراءة لمن يملك صلاحية الكتابة. هذا البند
-- يمنع عودة النمط كله، لا الحالة التي ظهرت فقط.

do $$
declare n int;
begin
  select count(*) into n from pg_policies where schemaname = 'public' and cmd = 'ALL';
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('بنية السياسات', 'سياسات FOR ALL المتبقية', '— فحص بنيوي —',
     '0', n::text, case when n = 0 then '✅ نجح' else '❌ فشل' end);
end $$;


-- ---------------------------------------------------------------------
-- 11. دورة مراجعة التقارير — المرحلة الثالثة
-- ---------------------------------------------------------------------
-- القيود هنا كانت مكتوبةً تعليقًا في 0003 («تغيير الحالة لا يتم هنا»)،
-- فصارت قواعد في 0009. راجعي docs/SQL-REVIEW.md القسمين 11 و12.

do $$
declare
  u_social uuid := 'dddd0005-0000-4000-8000-000000000005';
  u_found  uuid := 'dddd0001-0000-4000-8000-000000000001';
  rid uuid; fid uuid; sid uuid;
begin
  select id into rid from reports where author_id = u_social limit 1;
  select f.id into fid from files f
    join folders fo on fo.id = f.folder_id
    join departments d on d.id = fo.department_id
   where d.code = 'circles' limit 1;
  select id into sid from schedules limit 1;

  -- أ) حقول الدورة لا تُكتب مباشرةً. الكاتبة لا تزوّر توقيع اعتماد.
  insert into t_results(area,test,actor,expected,actual,verdict)
  select 'دورة التقارير', 'تزوير approver_id على تقريرها', 'نور (السوشيال ميديا)',
         'رُفض أو 0 صف', x,
         case when x like 'رُفض%' or x = 'نجح (0 صف)' then '✅ نجح' else '❌ فشل' end
  from app.try_as(u_social, format(
    'update reports set approver_id = %L, approved_at = now() where id = %L',
    u_found, rid)) as x;

  -- ب) وهذا هو البند الحاسم: حتى reports.manage_all لا تتجاوز المُشغّل.
  --    بدونه تصير الدورة السداسية كلها اختيارية.
  --
  --    المُشغّل يقارن القيم، فضبط الحالة على قيمتها الحالية ليس تغييرًا
  --    ويمرّ بحق. لذلك نكتب حالةً مغايرةً صراحةً — وإلا «نجح» البند بلا
  --    أن يختبر شيئًا.
  insert into t_results(area,test,actor,expected,actual,verdict)
  select 'دورة التقارير', 'manage_all تضبط الحالة مباشرةً', 'سارة (المؤسِّسة)',
         'رُفض', x, case when x like 'رُفض%' then '✅ نجح' else '❌ فشل' end
  from app.try_as(u_found, format(
    'update reports set status = case when status = ''draft'''
    || ' then ''approved''::report_status else ''draft''::report_status end'
    || ' where id = %L', rid)) as x;

  -- ج) المرفقات: ملف إدارة أخرى مرفوض ولو عُرف معرّفه
  insert into t_results(area,test,actor,expected,actual,verdict)
  select 'دورة التقارير', 'إرفاق ملف إدارة أخرى بتقريرها', 'نور (السوشيال ميديا)',
         'رُفض', x, case when x like 'رُفض%' then '✅ نجح' else '❌ فشل' end
  from app.try_as(u_social, format(
    'insert into report_attachments(report_id,file_id) values (%L,%L)', rid, fid)) as x;

  -- د) إصدارات الخطط: لا إدراج مباشر، والرقم من الخادم
  if sid is not null then
    insert into t_results(area,test,actor,expected,actual,verdict)
    select 'الخطط التشغيلية', 'إدراج إصدار خطة مباشرةً', 'نور (السوشيال ميديا)',
           'رُفض', x, case when x like 'رُفض%' then '✅ نجح' else '❌ فشل' end
    from app.try_as(u_social, format(
      'insert into schedule_versions(schedule_id,version_no,inline_data,uploaded_by)'
      || ' values (%L,99,''{}''::jsonb,%L)', sid, u_social)) as x;
  end if;
end $$;

-- الفصل بين الكتابة والاعتماد.
-- يحتاج دورًا يملك reports.approve بلا reports.manage_all، ولا وجود له في
-- الأدوار الأولية — فالحارس خامل افتراضيًا. والأدوار تُعدَّل من لوحة
-- الإدارة، فالتركيبة متوقَّعة. نمنحها مؤقتًا لنختبر الحارس فعلًا لا نصًّا،
-- ثم نسحب المنح.
do $$
declare
  dep uuid := 'dddd0002-0000-4000-8000-000000000002';
  rl uuid; rid uuid; r text; st text;
begin
  select role_id into rl from profiles where id = dep;
  insert into role_permissions(role_id, permission_key)
    values (rl, 'reports.approve') on conflict do nothing;

  insert into reports (title, department_id, author_id, status, submitted_at)
  select 'تقرير تجريبي — فحص الاعتماد الذاتي', pr.department_id, dep, 'submitted', now()
  from profiles pr where pr.id = dep returning id into rid;

  perform set_config('request.jwt.claims',
    json_build_object('sub', dep::text, 'role','authenticated')::text, true);

  begin
    set local role authenticated;
    perform transition_report(rid, 'approved', 'اعتماد ذاتي');
    reset role; r := 'نجح';
  exception when others then reset role; r := 'رُفض — ' || sqlerrm;
  end;
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('دورة التقارير', 'اعتماد التقرير من كاتبته', 'هدى (ومعها reports.approve)',
     'رُفض', r, case when r like 'رُفض%' then '✅ نجح' else '❌ فشل' end);

  -- البند الموجب: الحارس يمنع الاعتماد الذاتي وحده، لا الاعتماد كلّه
  update reports set author_id = 'dddd0006-0000-4000-8000-000000000006' where id = rid;
  begin
    set local role authenticated;
    perform transition_report(rid, 'approved', 'اعتماد مشروع');
    reset role; r := 'نجح';
  exception when others then reset role; r := 'رُفض — ' || sqlerrm;
  end;
  select status::text into st from reports where id = rid;
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('دورة التقارير', 'اعتماد تقرير عضوة أخرى', 'هدى (ومعها reports.approve)',
     'نجح', r || ' · الحالة=' || st,
     case when r = 'نجح' and st = 'approved' then '✅ نجح' else '❌ فشل' end);

  delete from reports where id = rid;
  delete from role_permissions where role_id = rl and permission_key = 'reports.approve';
end $$;


-- ---------------------------------------------------------------------
-- 12. الخطط التشغيلية
-- ---------------------------------------------------------------------
-- راجعي docs/SQL-REVIEW.md القسم 13: مسار التخزين **هو** الصلاحية، لأن
-- سياسة storage.objects كلها مبنية على أول مقطع فيه.

do $$
declare
  u_social uuid := 'dddd0005-0000-4000-8000-000000000005';
  s_own uuid; s_other uuid; d_other uuid; p_other text; r text; st text;
begin
  select s.id into s_own from schedules s
    join departments d on d.id = s.department_id where d.code = 'social' limit 1;
  select s.id into s_other from schedules s
    join departments d on d.id = s.department_id where d.code = 'circles' limit 1;
  select id into d_other from departments where code = 'circles';

  -- مسار ملف في إدارة لا تنتمي إليها
  select fv.storage_path into p_other
  from file_versions fv
  join files f on f.id = fv.file_id
  join folders fo on fo.id = f.folder_id
  where fo.department_id = d_other limit 1;

  if s_other is not null then
    insert into t_results(area,test,actor,expected,actual,verdict)
    select 'الخطط التشغيلية', 'حفظ إصدار في خطة إدارة أخرى', 'نور (السوشيال ميديا)',
           'رُفض', x, case when x like 'رُفض%' then '✅ نجح' else '❌ فشل' end
    from app.try_as(u_social, format(
      'select save_schedule_version(%L, null, ''{"columns":["أ"],"rows":[["ب"]]}''::jsonb, null)',
      s_other)) as x;

    insert into t_results(area,test,actor,expected,actual,verdict)
    select 'الخطط التشغيلية', 'إنشاء خطة في إدارة أخرى', 'نور (السوشيال ميديا)',
           'رُفض', x, case when x like 'رُفض%' then '✅ نجح' else '❌ فشل' end
    from app.try_as(u_social, format(
      'select create_schedule(''خطة مزروعة'', %L, null, null, null, null, null)',
      d_other)) as x;
  end if;

  -- الثغرة التي أُغلقت في 0010: ربط الخطة بملف خارج النطاق
  if p_other is not null and s_own is not null then
    insert into t_results(area,test,actor,expected,actual,verdict)
    select 'الخطط التشغيلية', 'ربط خطتها بملف إدارة أخرى', 'نور (السوشيال ميديا)',
           'رُفض', x, case when x like 'رُفض%' then '✅ نجح' else '❌ فشل' end
    from app.try_as(u_social, format(
      'select save_schedule_version(%L, %L, null, null)', s_own, p_other)) as x;
  end if;

  -- البند الموجب: عملها المشروع داخل إدارتها
  if s_own is not null then
    insert into t_results(area,test,actor,expected,actual,verdict)
    select 'الخطط التشغيلية', 'حفظ إصدار في خطة إدارتها', 'نور (السوشيال ميديا)',
           'نجح', x, case when x like 'نجح%' then '✅ نجح' else '❌ فشل' end
    from app.try_as(u_social, format(
      'select save_schedule_version(%L, null, ''{"columns":["أ"],"rows":[["ب"]]}''::jsonb, ''اختبار'')',
      s_own)) as x;
  end if;
end $$;

-- عضوة بلا schedules.manage: تقرأ خطط إدارتها ولا تكتب فيها.
-- وهذا هو الفرق الذي أخطأته سياسة الإدراج الأصلية — فحصت القراءة مكان الإدارة.
do $$
declare
  u_member uuid := 'dddd0006-0000-4000-8000-000000000006';
  s_id uuid;
begin
  select s.id into s_id from schedules s
    join departments d on d.id = s.department_id where d.code = 'circles' limit 1;
  if s_id is null then return; end if;

  insert into t_results(area,test,actor,expected,actual,verdict)
  select 'الخطط التشغيلية', 'عضوة بلا صلاحية إدارة تحفظ إصدارًا', 'ريم (عضوة)',
         'رُفض', x, case when x like 'رُفض%' then '✅ نجح' else '❌ فشل' end
  from app.try_as(u_member, format(
    'select save_schedule_version(%L, null, ''{"columns":["أ"],"rows":[["ب"]]}''::jsonb, null)',
    s_id)) as x;

  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('الخطط التشغيلية', 'وتقرأ خطط إدارتها', 'ريم (عضوة)',
     '1 أو أكثر',
     app.count_as(u_member, 'select 1 from schedules')::text,
     case when app.count_as(u_member, 'select 1 from schedules') >= 1
          then '✅ نجح' else '❌ فشل' end);
end $$;


-- ---------------------------------------------------------------------
-- 13. الدوائر — المرحلة الرابعة
-- ---------------------------------------------------------------------
-- صلاحية circles.manage عوملت قبل 0011 معاملة المفتاح العام، فكانت مديرةُ
-- دوائر إدارةٍ تعدّل وتحذف دوائر الإدارات كلها.

do $$
declare
  u_circles uuid := 'dddd0003-0000-4000-8000-000000000003';
  u_member  uuid := 'dddd0006-0000-4000-8000-000000000006';
  c_own uuid; c_other uuid; d_other uuid; d_own uuid;
begin
  select id into d_own   from departments where code = 'circles';
  select id into d_other from departments where code = 'specialists';
  select id into c_own   from circles where department_id = d_own   limit 1;
  select id into c_other from circles where department_id = d_other limit 1;
  if c_own is null or c_other is null then return; end if;

  insert into t_results(area,test,actor,expected,actual,verdict)
  -- سياسةُ USING تمنع بإخفاء الصف لا برفع خطأ، فالرفض هنا «صفر صفوف»
  -- لا استثناء. وعدُّ الاستثناء وحده رفضًا يقلب الحكم: بندٌ ناجح يُقرأ
  -- فاشلًا، وتحديثٌ مرّ فعلًا يُقرأ ناجحًا. فالمعيار واحد: ألّا يُمسّ صف.
  select 'الدوائر', 'تعديل دائرة إدارة أخرى', 'منى (الدوائر)',
         'رُفض أو صفر صفوف', x,
         case when x like 'رُفض%' or x like '%(0 صف)' then '✅ نجح' else '❌ فشل' end
  from app.try_as(u_circles, format(
    'update circles set name_ar = ''مُختطَفة'' where id = %L', c_other)) as x;

  insert into t_results(area,test,actor,expected,actual,verdict)
  select 'الدوائر', 'حذف دائرة إدارة أخرى', 'منى (الدوائر)',
         'رُفض أو صفر صفوف', x,
         case when x like 'رُفض%' or x like '%(0 صف)' then '✅ نجح' else '❌ فشل' end
  from app.try_as(u_circles, format('delete from circles where id = %L', c_other)) as x;

  -- النقل: بلا WITH CHECK على الصف الجديد تُفلِت الدائرةُ من يد مالكتها
  insert into t_results(area,test,actor,expected,actual,verdict)
  select 'الدوائر', 'نقل دائرتها إلى إدارة أخرى', 'منى (الدوائر)', 'رُفض', x,
         case when x like 'رُفض%' then '✅ نجح' else '❌ فشل' end
  from app.try_as(u_circles, format(
    'update circles set department_id = %L where id = %L', d_other, c_own)) as x;

  insert into t_results(area,test,actor,expected,actual,verdict)
  select 'الدوائر', 'إنشاء دائرة في إدارة أخرى', 'منى (الدوائر)', 'رُفض', x,
         case when x like 'رُفض%' then '✅ نجح' else '❌ فشل' end
  from app.try_as(u_circles, format(
    'insert into circles (code, name_ar, department_id) values (''T-X'', ''مزروعة'', %L)',
    d_other)) as x;

  -- البند الموجب: عملها المشروع
  insert into t_results(area,test,actor,expected,actual,verdict)
  select 'الدوائر', 'تعديل دائرة إدارتها', 'منى (الدوائر)', 'نجح', x,
         case when x like 'نجح%' then '✅ نجح' else '❌ فشل' end
  from app.try_as(u_circles, format(
    'update circles set meeting_time = ''الأحد ٨م'' where id = %L', c_own)) as x;

  -- وعضوة بلا الصلاحية لا تعدّل حتى دوائر إدارتها
  insert into t_results(area,test,actor,expected,actual,verdict)
  select 'الدوائر', 'عضوة بلا صلاحية تعدّل دائرة إدارتها', 'ريم (عضوة)',
         'رُفض أو صفر صفوف', x,
         case when x like 'رُفض%' or x like '%(0 صف)' then '✅ نجح' else '❌ فشل' end
  from app.try_as(u_member, format(
    'update circles set name_ar = ''مُعدَّلة'' where id = %L', c_own)) as x;

  -- لكنها تسجّل تقدّم دائرةٍ تشرف عليها: باب المشرفة الضيّق
  insert into t_results(area,test,actor,expected,actual,verdict)
  select 'الدوائر', 'مشرفة تسجّل تقدّم دائرتها', 'ريم (عضوة)', 'نجح', x,
         case when x like 'نجح%' then '✅ نجح' else '❌ فشل' end
  from app.try_as(u_member,
    'select set_circle_progress(c.id, c.sessions_done) from circles c'
    || ' where c.supervisor_id = app.uid() limit 1') as x;

  -- ولا تسجّل تقدّم دائرة ليست لها. والدائرة المختارة بلا مشرفة قصدًا:
  -- هناك كانت الثغرة — null = uid() تساوي null، فسكت الحارس ومرّر.
  insert into t_results(area,test,actor,expected,actual,verdict)
  select 'الدوائر', 'تسجيل تقدّم دائرة بلا مشرفة في إدارة أخرى', 'ريم (عضوة)', 'رُفض', x,
         case when x like 'رُفض%' then '✅ نجح' else '❌ فشل' end
  from app.try_as(u_member, format(
    'select set_circle_progress(%L, 1)', c_other)) as x;
end $$;


-- ---------------------------------------------------------------------
-- 14. المهام والتعاميم والاجتماعات — المرحلة الخامسة
-- ---------------------------------------------------------------------

-- 14-أ: المكلّفة تحدّث الحالة لا التفاصيل
do $$
declare
  u_found uuid := 'dddd0001-0000-4000-8000-000000000001';
  u_member uuid := 'dddd0006-0000-4000-8000-000000000006';
  tid uuid;
  v_today boolean;
begin
  -- مهمةٌ مُسنَدة إلى ريم، أنشأتها سارة
  insert into tasks (title, department_id, assignee_id, created_by, priority)
  select 'مهمة اختبار الحارس', d.id, u_member, u_found, 'normal'
  from departments d where d.code = 'circles'
  returning id into tid;

  insert into t_results(area,test,actor,expected,actual,verdict)
  select 'المهام', 'المكلّفة تحدّث الحالة', 'ريم (مكلَّفة)', 'نجح', x,
         case when x like 'نجح%' then '✅ نجح' else '❌ فشل' end
  from app.try_as(u_member, format(
    'update tasks set status = ''in_progress'' where id = %L', tid)) as x;

  insert into t_results(area,test,actor,expected,actual,verdict)
  select 'المهام', 'المكلّفة تغيّر العنوان', 'ريم (مكلَّفة)', 'رُفض', x,
         case when x like 'رُفض%' then '✅ نجح' else '❌ فشل' end
  from app.try_as(u_member, format(
    'update tasks set title = ''عنوان مُبدَّل'' where id = %L', tid)) as x;

  -- أخطرُها: تُحيل المهمة إلى غيرها فتتخلّص منها
  insert into t_results(area,test,actor,expected,actual,verdict)
  select 'المهام', 'المكلّفة تُحيل المهمة إلى غيرها', 'ريم (مكلَّفة)', 'رُفض', x,
         case when x like 'رُفض%' then '✅ نجح' else '❌ فشل' end
  from app.try_as(u_member, format(
    'update tasks set assignee_id = %L where id = %L', u_found, tid)) as x;

  -- وتنتحل التكليف باسمها
  insert into t_results(area,test,actor,expected,actual,verdict)
  select 'المهام', 'المكلّفة تكتب اسمها في created_by', 'ريم (مكلَّفة)', 'رُفض', x,
         case when x like 'رُفض%' then '✅ نجح' else '❌ فشل' end
  from app.try_as(u_member, format(
    'update tasks set created_by = %L where id = %L', u_member, tid)) as x;

  -- والمنشئة تغيّر كل شيء
  insert into t_results(area,test,actor,expected,actual,verdict)
  select 'المهام', 'المنشئة تغيّر العنوان والاستحقاق', 'سارة (منشئة)', 'نجح', x,
         case when x like 'نجح%' then '✅ نجح' else '❌ فشل' end
  from app.try_as(u_found, format(
    'update tasks set title = ''عنوان جديد'', due_date = current_date where id = %L',
    tid)) as x;

  -- وتاريخ الإنجاز يُكتب من القاعدة لا من العميلة.
  --
  -- وهذا البند لا يصحّ عبر app.try_as: فهي تتراجع بعد المحاولة، فلا
  -- يبقى أثرٌ يُقاس — والقيمة تُقرأ كما كانت، فيبدو الحارسُ عاملًا وهو
  -- لم يُسأل. فنكتب هنا مباشرةً بانتحال الدور، ثم نقرأ، ثم ننظّف.
  perform set_config('request.jwt.claims',
    json_build_object('sub', u_member, 'role', 'authenticated')::text, true);
  set local role authenticated;

  update tasks set status = 'completed', completed_at = '2000-01-01'
   where id = tid;

  reset role;
  perform set_config('request.jwt.claims', '', true);

  select (completed_at::date = current_date) into v_today from tasks where id = tid;

  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('المهام', 'completed_at يُكتب عند الإنجاز لا يدويًا', 'ريم (مكلَّفة)',
     'تاريخُ اليوم لا ٢٠٠٠',
     coalesce(v_today::text, 'null'),
     case when v_today then '✅ نجح' else '❌ فشل' end);

  delete from tasks where id = tid;
end $$;

-- 14-ب: التعميم المُقَرّ به
do $$
declare
  u_found uuid := 'dddd0001-0000-4000-8000-000000000001';
  u_dep   uuid := 'dddd0002-0000-4000-8000-000000000002';
  aid uuid;
  v_kept boolean;
begin
  insert into announcements (title, body, author_id, is_published,
                             published_at, requires_ack)
  values ('تعميم اختبار القفل', 'النصُّ الأصلي.', u_found, true, now(), true)
  returning id into aid;

  -- قبل الإقرار: التعديل مُتاح
  insert into t_results(area,test,actor,expected,actual,verdict)
  select 'التعاميم', 'تعديل تعميم قبل أي إقرار', 'سارة (مؤلِّفة)', 'نجح', x,
         case when x like 'نجح%' then '✅ نجح' else '❌ فشل' end
  from app.try_as(u_found, format(
    'update announcements set body = ''تصحيح قبل الإقرار'' where id = %L', aid)) as x;

  -- ناشرةٌ أخرى لا تملك تعميمَ غيرها، ولو ملكت صلاحية النشر
  insert into t_results(area,test,actor,expected,actual,verdict)
  select 'التعاميم', 'ناشرة تحذف تعميم ناشرة أخرى', 'هدى (نائبة)',
         'رُفض أو صفر صفوف', x,
         case when x like 'رُفض%' or x like '%(0 صف)' then '✅ نجح' else '❌ فشل' end
  from app.try_as(u_dep, format('delete from announcements where id = %L', aid)) as x;

  insert into announcement_reads (announcement_id, user_id, acknowledged)
  values (aid, u_dep, true);

  -- وبعده: النصُّ مقفول
  insert into t_results(area,test,actor,expected,actual,verdict)
  select 'التعاميم', 'تعديل النصّ بعد الإقرار', 'سارة (مؤلِّفة)', 'رُفض', x,
         case when x like 'رُفض%' then '✅ نجح' else '❌ فشل' end
  from app.try_as(u_found, format(
    'update announcements set body = ''نصٌّ مُبدَّل'' where id = %L', aid)) as x;

  insert into t_results(area,test,actor,expected,actual,verdict)
  select 'التعاميم', 'حذف تعميم مُقَرّ به', 'سارة (مؤلِّفة)', 'رُفض', x,
         case when x like 'رُفض%' then '✅ نجح' else '❌ فشل' end
  from app.try_as(u_found, format('delete from announcements where id = %L', aid)) as x;

  -- وإسقاطُ شرط الإقرار بابٌ خلفي لفتح النص: مغلقٌ أيضًا
  insert into t_results(area,test,actor,expected,actual,verdict)
  select 'التعاميم', 'إسقاط شرط الإقرار للتحايل', 'سارة (مؤلِّفة)', 'رُفض', x,
         case when x like 'رُفض%' then '✅ نجح' else '❌ فشل' end
  from app.try_as(u_found, format(
    'update announcements set requires_ack = false where id = %L', aid)) as x;

  -- لكنّ إلغاء النشر مسموح: الأثر يبقى والتعميم يتوقف
  insert into t_results(area,test,actor,expected,actual,verdict)
  select 'التعاميم', 'إلغاء نشر تعميم مُقَرّ به', 'سارة (مؤلِّفة)', 'نجح', x,
         case when x like 'نجح%' then '✅ نجح' else '❌ فشل' end
  from app.try_as(u_found, format(
    'update announcements set is_published = false where id = %L', aid)) as x;

  -- والإقرار لا يُسحب
  insert into t_results(area,test,actor,expected,actual,verdict)
  select 'التعاميم', 'سحب الإقرار بعد إعطائه', 'هدى (مُقِرّة)', 'رُفض', x,
         case when x like 'رُفض%' then '✅ نجح' else '❌ فشل' end
  from app.try_as(u_dep, format(
    'update announcement_reads set acknowledged = false where announcement_id = %L', aid)) as x;

  -- ووقت الإقرار لا يُزوَّر. والطلب هنا لا يُرفض: يمرّ، ويُعيد المُشغّلُ
  -- القيمةَ القديمة بصمت. فالمقياس هو القيمة بعده لا وجودُ استثناء —
  -- ولذلك لا يصحّ app.try_as هنا: تراجُعها يُبقي القيمة على حالها
  -- فيمرّ البندُ وإن كان الحارس غائبًا تمامًا.
  perform set_config('request.jwt.claims',
    json_build_object('sub', u_dep, 'role', 'authenticated')::text, true);
  set local role authenticated;

  update announcement_reads set read_at = '2020-01-01'
   where announcement_id = aid;

  reset role;
  perform set_config('request.jwt.claims', '', true);

  select read_at > '2024-01-01'::timestamptz into v_kept
    from announcement_reads where announcement_id = aid;

  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('التعاميم', 'تزوير وقت الإقرار', 'هدى (مُقِرّة)', 'القيمة لم تتغيّر',
     coalesce(v_kept::text, 'null'),
     case when v_kept then '✅ نجح' else '❌ فشل' end);

  delete from announcement_reads where announcement_id = aid;
  delete from announcements where id = aid;
end $$;

-- 14-ج: الاجتماعات والمرفقات
do $$
declare
  u_circles uuid := 'dddd0003-0000-4000-8000-000000000003';
  m_gen uuid; d_other uuid; f_other uuid; tid uuid;
begin
  select id into m_gen from meetings where department_id is null limit 1;
  select id into d_other from departments where code = 'specialists';
  select f.id into f_other from files f
    join folders fo on fo.id = f.folder_id
   where fo.department_id = d_other limit 1;

  if m_gen is not null then
    -- اجتماعٌ عام يحتاج manage_all، ومنى تملك manage في إدارتها فقط
    insert into t_results(area,test,actor,expected,actual,verdict)
    select 'الاجتماعات', 'كتابة محضر اجتماع عام', 'منى (الدوائر)',
           'رُفض أو صفر صفوف', x,
           case when x like 'رُفض%' or x like '%(0 صف)' then '✅ نجح' else '❌ فشل' end
    from app.try_as(u_circles, format(
      'update meetings set minutes = ''محضرٌ مزروع'' where id = %L', m_gen)) as x;
  end if;

  -- مرفق المهمة: الملف يُرى قبل أن يُرفق
  insert into tasks (title, department_id, assignee_id, created_by)
  select 'مهمة اختبار المرفقات', d.id, u_circles, u_circles
  from departments d where d.code = 'circles'
  returning id into tid;

  if f_other is not null then
    insert into t_results(area,test,actor,expected,actual,verdict)
    select 'الاجتماعات', 'إرفاق ملف إدارة أخرى بمهمة', 'منى (الدوائر)', 'رُفض', x,
           case when x like 'رُفض%' then '✅ نجح' else '❌ فشل' end
    from app.try_as(u_circles, format(
      'insert into task_attachments (task_id, file_id) values (%L, %L)',
      tid, f_other)) as x;
  end if;

  delete from tasks where id = tid;
end $$;


-- ---------------------------------------------------------------------
-- 15. الإحصاء وسجل العمليات — المرحلة السادسة
-- ---------------------------------------------------------------------

-- 15-أ: السجل لا يُكتب ولا يُمسّ من الواجهة
do $$
declare
  u_found  uuid := 'dddd0001-0000-4000-8000-000000000001';  -- تملك audit.view
  u_social uuid := 'dddd0005-0000-4000-8000-000000000005';  -- لا تملكها
  lid bigint;
begin
  select id into lid from audit_log order by id desc limit 1;

  -- حتى مالكةُ audit.view لا تكتب فيه: لا سياسة insert، ومعها revoke
  insert into t_results(area,test,actor,expected,actual,verdict)
  select 'سجل العمليات', 'إدراج سطر في السجل', 'سارة (تملك audit.view)', 'رُفض', x,
         case when x like 'رُفض%' then '✅ نجح' else '❌ فشل' end
  from app.try_as(u_found,
    'insert into audit_log (action, summary) values (''forge'', ''سطر مزروع'')') as x;

  if lid is not null then
    insert into t_results(area,test,actor,expected,actual,verdict)
    select 'سجل العمليات', 'تعديل سطر في السجل', 'سارة (تملك audit.view)', 'رُفض', x,
           case when x like 'رُفض%' then '✅ نجح' else '❌ فشل' end
    from app.try_as(u_found, format(
      'update audit_log set summary = ''مُبدَّل'' where id = %L', lid)) as x;

    insert into t_results(area,test,actor,expected,actual,verdict)
    select 'سجل العمليات', 'حذف سطر من السجل', 'سارة (تملك audit.view)', 'رُفض', x,
           case when x like 'رُفض%' then '✅ نجح' else '❌ فشل' end
    from app.try_as(u_found, format('delete from audit_log where id = %L', lid)) as x;
  end if;

  -- ومن لا تملكها لا تقرأ منه شيئًا
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('سجل العمليات', 'قراءة السجل بلا الصلاحية', 'نور (السوشيال)', '٠',
     app.count_as(u_social, 'select 1 from audit_log')::text,
     case when app.count_as(u_social, 'select 1 from audit_log') = 0
          then '✅ نجح' else '❌ فشل' end);

  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('سجل العمليات', 'وسارة تقرؤه', 'سارة (تملك audit.view)', '١ أو أكثر',
     app.count_as(u_found, 'select 1 from audit_log')::text,
     case when app.count_as(u_found, 'select 1 from audit_log') >= 1
          then '✅ نجح' else '❌ فشل' end);
end $$;

-- 15-ب: المحفّز يسجّل اسم الحقل لا قيمته
do $$
declare
  rid uuid;
  v_secret text := 'نصٌّ لا يجوز أن يُنسَخ إلى السجل ٩٩٧';
  v_leaked int;
  v_named  int;
begin
  select id into rid from reports where status = 'draft' limit 1;
  if rid is null then return; end if;

  update reports set summary = v_secret where id = rid;

  select count(*) into v_leaked from audit_log
   where entity_type = 'reports' and details::text like '%٩٩٧%';

  select count(*) into v_named from audit_log
   where entity_type = 'reports' and entity_id = rid
     and details -> 'fields' ? 'summary';

  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('سجل العمليات', 'نصُّ التقرير لا يُنسَخ إلى السجل', 'النظام (محفّز)',
     '٠ أثر', v_leaked::text,
     case when v_leaked = 0 then '✅ نجح' else '❌ فشل' end),
    ('سجل العمليات', 'لكنّ اسم الحقل يُسجَّل', 'النظام (محفّز)',
     '١ أو أكثر', v_named::text,
     case when v_named >= 1 then '✅ نجح' else '❌ فشل' end);
end $$;

-- 15-ج: الإحصاء لا يتجاوز ما تقرؤه المستخدمة
do $$
declare
  u_found  uuid := 'dddd0001-0000-4000-8000-000000000001';
  u_social uuid := 'dddd0005-0000-4000-8000-000000000005';
  n_found int; n_social int;
  r_found int; r_social int;
  depts_social int;
begin
  -- العدُّ في stats_overview يجب أن يطابق عدَّ الصفوف المرئية تمامًا،
  -- فالدالةُ invoker تَعُدّ فوق الجداول نفسها. وأيُّ فرقٍ بينهما يعني
  -- أن الإحصاء يرى ما لا تراه القائمة — وذاك تسريبُ عدد.
  n_found  := app.count_as(u_found,  'select 1 from reports');
  n_social := app.count_as(u_social, 'select 1 from reports');

  perform set_config('request.jwt.claims',
    json_build_object('sub', u_found, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select (stats_overview() -> 'totals' ->> 'reports')::int into r_found;
  reset role;

  perform set_config('request.jwt.claims',
    json_build_object('sub', u_social, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select (stats_overview() -> 'totals' ->> 'reports')::int into r_social;
  select jsonb_array_length(stats_overview() -> 'reports_by_department')
    into depts_social;
  reset role;
  perform set_config('request.jwt.claims', '', true);

  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('الإحصاء', 'عدُّ التقارير = عدُّ المرئي منها', 'سارة (مؤسِّسة)',
     n_found::text, coalesce(r_found::text, 'null'),
     case when r_found = n_found then '✅ نجح' else '❌ فشل' end),
    ('الإحصاء', 'عدُّ التقارير = عدُّ المرئي منها', 'نور (السوشيال)',
     n_social::text, coalesce(r_social::text, 'null'),
     case when r_social = n_social then '✅ نجح' else '❌ فشل' end),
    ('الإحصاء', 'ولا تُحصي نور إدارةً غير إدارتها', 'نور (السوشيال)',
     '١ إدارة', coalesce(depts_social::text, 'null'),
     case when depts_social <= 1 then '✅ نجح' else '❌ فشل' end);

  -- وبندٌ يحرس الفرق: لو تساوى العددان لكل الحسابات لكان الاختبار
  -- بلا معنى. فنثبت أن النطاقين مختلفان فعلًا.
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('الإحصاء', 'والنطاقان مختلفان فعلًا (وإلا فالبند عبثي)', '—',
     'سارة > نور', format('%s > %s', n_found, n_social),
     case when n_found > n_social then '✅ نجح' else '❌ فشل' end);
end $$;


-- ---------------------------------------------------------------------
-- 16. البحث والإعدادات وحارسُ الصلاحية — المرحلة السابعة
-- ---------------------------------------------------------------------

-- 16-أ: البحث لا يتجاوز نطاق المستخدمة
--
-- وهذا أخطرُ بندٍ في الملف كلِّه: `search_all` تعبر الأقسامَ جميعًا في
-- استعلامٍ واحد. فإن كُتبت definer صارت بابًا خلفيًّا يلتفُّ على كل ما
-- بُني. والبندُ هنا لا يفحص عددًا فحسب، بل يفحص **ألّا يظهر في نتائج
-- نور عنوانٌ من إدارةٍ أخرى** باسمه.
do $$
declare
  u_found  uuid := 'dddd0001-0000-4000-8000-000000000001';
  u_social uuid := 'dddd0005-0000-4000-8000-000000000005';
  u_member uuid := 'dddd0006-0000-4000-8000-000000000006';
  n_found int; n_social int; n_member int;
  v_leak text;
begin
  n_found  := app.count_as(u_found,  'select 1 from search_all(''تجريب'', 200)');
  n_social := app.count_as(u_social, 'select 1 from search_all(''تجريب'', 200)');
  n_member := app.count_as(u_member, 'select 1 from search_all(''تجريب'', 200)');

  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('البحث الشامل', 'نتائج البحث عن «تجريب»', 'سارة (مؤسِّسة)', 'الأكثر',
     n_found::text, case when n_found > n_social and n_found > n_member
                         then '✅ نجح' else '❌ فشل' end),
    ('البحث الشامل', 'نتائج البحث عن «تجريب»', 'نور (السوشيال)', 'أقل من سارة',
     n_social::text, case when n_social < n_found then '✅ نجح' else '❌ فشل' end),
    ('البحث الشامل', 'نتائج البحث عن «تجريب»', 'ريم (عضوة)', 'أقل من سارة',
     n_member::text, case when n_member < n_found then '✅ نجح' else '❌ فشل' end);

  -- والعددُ وحده لا يكفي: نسأل عن عنوانٍ بعينه من إدارةٍ أخرى.
  perform set_config('request.jwt.claims',
    json_build_object('sub', u_social, 'role', 'authenticated')::text, true);
  set local role authenticated;
  select string_agg(title, ' | ') into v_leak
    from search_all('تجريب', 200)
   where kind in ('report', 'file', 'circle')
     and (title like '%الأخصائيات%' or title like '%الدوائر%');
  reset role;
  perform set_config('request.jwt.claims', '', true);

  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('البحث الشامل', 'ولا يظهر عنوانُ تقريرٍ أو ملفٍ من إدارةٍ أخرى',
     'نور (السوشيال)', 'لا شيء', coalesce(v_leak, 'لا شيء'),
     case when v_leak is null then '✅ نجح' else '❌ فشل' end);

  -- حرفٌ واحد: لا يمسح القاعدة
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('البحث الشامل', 'بحثٌ بحرفٍ واحد لا يُعيد شيئًا', 'سارة (مؤسِّسة)',
     '٠', app.count_as(u_found, 'select 1 from search_all(''ت'', 200)')::text,
     case when app.count_as(u_found, 'select 1 from search_all(''ت'', 200)') = 0
          then '✅ نجح' else '❌ فشل' end);
end $$;

-- 16-ب: الإعدادات — القراءة للكلّ، والكتابة بصلاحيتها
do $$
declare
  u_found  uuid := 'dddd0001-0000-4000-8000-000000000001';
  u_member uuid := 'dddd0006-0000-4000-8000-000000000006';
begin
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('الإعدادات', 'قراءة الإعدادات', 'ريم (عضوة)', '١ أو أكثر',
     app.count_as(u_member, 'select 1 from list_settings()')::text,
     case when app.count_as(u_member, 'select 1 from list_settings()') >= 1
          then '✅ نجح' else '❌ فشل' end);

  insert into t_results(area,test,actor,expected,actual,verdict)
  select 'الإعدادات', 'تعديل إعداد بلا settings.manage', 'ريم (عضوة)', 'رُفض', x,
         case when x like 'رُفض%' then '✅ نجح' else '❌ فشل' end
  from app.try_as(u_member,
    'select save_setting(''reports.remind_days'', ''9''::jsonb)') as x;

  insert into t_results(area,test,actor,expected,actual,verdict)
  select 'الإعدادات', 'وتسجيل نسخةٍ احتياطية كذلك', 'ريم (عضوة)', 'رُفض', x,
         case when x like 'رُفض%' then '✅ نجح' else '❌ فشل' end
  from app.try_as(u_member, 'select mark_backup_done(null)') as x;

  -- وسارةُ تُعدِّل — لكنها لا تتجاوز حدَّ الحاوية. فالإعدادُ الذي
  -- يَعِد بما لا يفي به التخزينُ كذبٌ لا مرونة.
  insert into t_results(area,test,actor,expected,actual,verdict)
  select 'الإعدادات', 'ورفعُ حدِّ الملف فوق حدِّ الحاوية (25)', 'سارة (مؤسِّسة)',
         'رُفض', x, case when x like 'رُفض%' then '✅ نجح' else '❌ فشل' end
  from app.try_as(u_found,
    'select save_setting(''files.max_mb'', ''500''::jsonb)') as x;

  insert into t_results(area,test,actor,expected,actual,verdict)
  select 'الإعدادات', 'ومفتاحٌ لا وجود له لا يُخترع من الواجهة', 'سارة (مؤسِّسة)',
         'رُفض', x, case when x like 'رُفض%' then '✅ نجح' else '❌ فشل' end
  from app.try_as(u_found,
    'select save_setting(''evil.key'', ''1''::jsonb)') as x;
end $$;

-- 16-ج: حارسُ الصلاحية على الإحصاء
--
-- البندُ الذي كشف العيب: `member` لا تملك `stats.view`، وكانت
-- `stats_overview` تردّ عليها 200 بالأرقام. والنطاقُ كان صحيحًا (RLS
-- رشّحت)، لكنّ **الصلاحيةَ لم يحرسها إلا إخفاءُ رابطٍ في القائمة** —
-- وذاك نصُّ ما نُهينا عنه.
do $$
declare
  u_member uuid := 'dddd0006-0000-4000-8000-000000000006';
  u_social uuid := 'dddd0005-0000-4000-8000-000000000005';
begin
  insert into t_results(area,test,actor,expected,actual,verdict)
  select 'حارس الصلاحية', 'الإحصاء بلا stats.view', 'ريم (عضوة)', 'رُفض', x,
         case when x like 'رُفض%' then '✅ نجح' else '❌ فشل' end
  from app.try_as(u_member, 'select stats_overview()') as x;

  insert into t_results(area,test,actor,expected,actual,verdict)
  select 'حارس الصلاحية', 'وبها يمرّ', 'نور (لها stats.view)', 'نجح', x,
         case when x not like 'رُفض%' then '✅ نجح' else '❌ فشل' end
  from app.try_as(u_social, 'select stats_overview()') as x;

  -- ولا تبقى نسخةٌ غيرُ محروسة: المحاولةُ الأولى بَنَت `_raw` بلا حارس،
  -- فلو بقيت لكان الحارسُ زينةً يُلتَفُّ حولها باسمٍ آخر.
  insert into t_results(area,test,actor,expected,actual,verdict) values
    ('حارس الصلاحية', 'ولا نسخةَ غيرَ محروسة باسمٍ آخر', '—', '٠ دالة',
     (select count(*)::text from pg_proc p
       join pg_namespace ns on ns.oid = p.pronamespace
      where ns.nspname = 'public' and p.proname like '%\_raw'),
     case when not exists (select 1 from pg_proc p
                             join pg_namespace ns on ns.oid = p.pronamespace
                            where ns.nspname = 'public' and p.proname like '%\_raw')
          then '✅ نجح' else '❌ فشل' end);
end $$;


-- ---------------------------------------------------------------------
-- النتيجة
-- ---------------------------------------------------------------------

select
  area     as "المحور",
  test     as "الاختبار",
  actor    as "المنفِّذة",
  expected as "المتوقع",
  actual   as "الفعلي",
  verdict  as "النتيجة"
from t_results
order by n;

-- الملخص
select
  count(*) filter (where verdict like '✅%') as "نجح",
  count(*) filter (where verdict like '❌%') as "فشل",
  count(*)                                   as "الإجمالي"
from t_results;

rollback;   -- لا يُحفظ أي تغيير من هذا الملف
