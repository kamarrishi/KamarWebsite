-- =====================================================================
-- وَنَس | المرحلة السادسة — الإحصائيات وسجل العمليات
-- =====================================================================
--
-- يُنفَّذ بعد 0012_comms.sql.
--
-- هنا قرارٌ واحد يحكم الملف كلَّه: **كل دوال الإحصاء security invoker**.
--
-- و dashboard_stats في 0002 هي definer، ولذلك اضطرّت أن تُعيد بناء
-- منطق كل سياسة قراءة بيدها: علمٌ لكل محور، و CTE لكل جدول يحاكي
-- سياسته. وقد صحّ ذلك — بعد إصلاح — لكنه نسخةٌ ثانية من الحقيقة، تُصان
-- يدويًا كلما تغيّرت سياسة. وأيُّ غفلةٍ فيها تسريبُ **عدد**، والعددُ
-- معلومة: «في إدارة الأخصائيات ١٧ تقريرًا» يُقال لمن لا تقرأ منها شيئًا.
--
-- فالإحصاء هنا يَعُدّ فوق الجداول نفسها، وتتكفّل RLS بالترشيح. فما
-- تُحصيه المستخدمة هو ما تستطيع قراءته، بناءً على السياسة الواحدة التي
-- في القاعدة، لا على محاكاةٍ لها.
--
-- وثمنُ ذلك أداءٌ أقل: كل عدٍّ يمرّ بالسياسة. وهذا ثمنٌ زهيد في نظامٍ
-- بعشرات المستخدمات، ومقابله أن يستحيل تسريبُ عددٍ بسهوٍ في كود.

begin;

-- ---------------------------------------------------------------------
-- 0. حارسُ الصلاحية
-- ---------------------------------------------------------------------
-- يُطلِق 42501 بدل أن يَرُدّ صفرًا.
--
-- والفرقُ بينه وبين RLS دقيقٌ ويستحقّ التصريح، فهما لا يتنازعان بل
-- يجيبان سؤالين:
--
--   • **ماذا ترين** → ترشيحُ صفوف، وهذا شغلُ RLS.
--   • **هل لكِ أن تنظري أصلًا** → قرارُ وصول، وهذا شغلُ الحارس.
--
-- فصفحةُ الإحصاء قرارٌ من النوع الثاني: المبادرةُ قد تقرّر أن الأرقام
-- المجمَّعة — ولو كانت أرقامَ المرء نفسه — لا تُفتح لكل عضوة. تُعبّر عن
-- ذلك بمنح `stats.view` أو منعها، ولا يصحّ أن يُفرَّغ القرارُ من معناه
-- لأن الحراسة في `NAV` لا في القاعدة. و`member` لا تملكها، وكانت
-- `stats_overview` تردّ عليها 200 بالأرقام.
--
-- وكلُّ شرطٍ داخله coalesce: الثلاثيّةُ المنطقية أطفأت حارسًا من قبل
-- (SQL-REVIEW القسم 15) ولا تُطفئ ثانيًا.

create or replace function app.require_perm(variadic p_keys text[])
returns void language plpgsql stable security definer set search_path = '' as $$
declare k text;
begin
  if not coalesce(app.is_active(), false) then
    raise exception 'الحساب موقوف أو غير مسجَّل' using errcode = '42501';
  end if;

  foreach k in array p_keys loop
    if coalesce(app.has_perm(k), false) then
      return;
    end if;
  end loop;

  raise exception 'لا تملكين صلاحية هذا الإجراء (%)', array_to_string(p_keys, ' أو ')
    using errcode = '42501';
end $$;

comment on function app.require_perm is
  'يرفض بـ 42501 بدل أن يردّ صفرًا: الصفرُ لا يسرّب لكنه يكذب — يقول '
  '«لم يجرِ شيء» بدل «ليس لكِ أن تنظري».';


-- ---------------------------------------------------------------------
-- 1. الإحصاء
-- ---------------------------------------------------------------------

create or replace function public.stats_overview(
  p_from       date default null,
  p_to         date default null,
  p_department uuid default null
) returns jsonb
-- plpgsql لا sql، لأن الحارسَ أدناه عبارةُ تنفيذٍ لا جزءٌ من تعبير.
-- و`security invoker` باقيةٌ كما هي: الحارسُ يفحص **هل لكِ أن تنظري**،
-- وRLS ترشّح **ماذا ترين**. سؤالان، وطبقتان لكلٍّ منهما جوابُه.
--
-- والحارسُ هنا داخل الدالة لا في غلافٍ فوقها: غلافٌ `invoker` لا يقدر
-- أن يستدعي دالةً مسحوبًا تنفيذُها من `authenticated`، وغلافٌ `definer`
-- يُجري الجسمَ بهويّة المالك فتتجاوز RLS. فلا موضع للحارس إلا هنا.
language plpgsql stable security invoker set search_path = public as $$
begin
  perform app.require_perm('stats.view', 'stats.view_all');
  return (
with
  bounds as (
    select coalesce(p_from, '1900-01-01'::date) as d1,
           coalesce(p_to,   '2999-12-31'::date) as d2
  ),
  -- الجداول كما تراها المستخدمة: لا علمَ ولا محاكاة، بل السياسة نفسها
  r as (
    select rp.* from reports rp, bounds b
     where rp.created_at::date between b.d1 and b.d2
       and (p_department is null or rp.department_id = p_department)
  ),
  t as (
    select tk.* from tasks tk, bounds b
     where tk.created_at::date between b.d1 and b.d2
       and (p_department is null or tk.department_id = p_department)
  ),
  c as (
    select ci.* from circles ci
     where p_department is null or ci.department_id = p_department
  ),
  fv as (
    select v.*, f.folder_id from file_versions v
      join files f on f.id = v.file_id, bounds b
     where v.created_at::date between b.d1 and b.d2
  ),
  m as (
    select mt.* from meetings mt, bounds b
     where mt.meeting_date::date between b.d1 and b.d2
       and (p_department is null or mt.department_id = p_department)
  )
select jsonb_build_object(

  'period', jsonb_build_object('from', p_from, 'to', p_to),

  'totals', jsonb_build_object(
    'reports',   (select count(*) from r),
    'tasks',     (select count(*) from t),
    'circles',   (select count(*) from c),
    'sessions',  (select coalesce(sum(sessions_done), 0) from c),
    'versions',  (select count(*) from fv),
    'bytes',     (select coalesce(sum(size_bytes), 0) from fv),
    'meetings',  (select count(*) from m)
  ),

  'reports_by_status', (
    select coalesce(jsonb_agg(jsonb_build_object('key', status, 'n', n)
                              order by n desc), '[]'::jsonb)
    from (select status, count(*) as n from r group by status) s),

  'reports_by_department', (
    select coalesce(jsonb_agg(jsonb_build_object(
             'id', department_id, 'name', name, 'n', n) order by n desc), '[]'::jsonb)
    from (select r.department_id, d.name_ar as name, count(*) as n
            from r left join departments d on d.id = r.department_id
           group by r.department_id, d.name_ar) s),

  'reports_by_month', (
    select coalesce(jsonb_agg(jsonb_build_object('m', m, 'n', n) order by m), '[]'::jsonb)
    from (select to_char(date_trunc('month', created_at), 'YYYY-MM') as m,
                 count(*) as n
            from r group by 1) s),

  -- متوسط أيام المراجعة: من الإرسال إلى الاعتماد. يُحسب على المعتمَدة
  -- وحدها، فالمعلَّقة ليس لها زمنٌ بعد — وإدخالها يُجمّل الرقم كذبًا.
  'review_days', (
    select jsonb_build_object(
      'avg',   round(avg(extract(epoch from (approved_at - submitted_at)) / 86400.0)::numeric, 1),
      'max',   round(max(extract(epoch from (approved_at - submitted_at)) / 86400.0)::numeric, 1),
      'n',     count(*))
    from r where approved_at is not null and submitted_at is not null),

  'awaiting_review', (
    select count(*) from r where status in ('submitted', 'in_review')),

  'tasks_by_status', (
    select coalesce(jsonb_agg(jsonb_build_object('key', status, 'n', n)
                              order by n desc), '[]'::jsonb)
    from (select status, count(*) as n from t group by status) s),

  'tasks_by_priority', (
    select coalesce(jsonb_agg(jsonb_build_object('key', priority, 'n', n)
                              order by n desc), '[]'::jsonb)
    from (select priority, count(*) as n from t group by priority) s),

  'tasks_overdue', (
    select count(*) from t
     where due_date is not null and status <> 'completed' and due_date < current_date),

  'circles_by_status', (
    select coalesce(jsonb_agg(jsonb_build_object('key', status, 'n', n)
                              order by n desc), '[]'::jsonb)
    from (select status, count(*) as n from c group by status) s),

  'circles_by_department', (
    select coalesce(jsonb_agg(jsonb_build_object(
             'name', name, 'n', n, 'sessions', sessions) order by n desc), '[]'::jsonb)
    from (select d.name_ar as name, count(*) as n,
                 coalesce(sum(c.sessions_done), 0) as sessions
            from c left join departments d on d.id = c.department_id
           group by d.name_ar) s),

  -- نسبة الإقرار: على التعاميم التي تطلبه وحدها.
  --
  -- والمقام هنا **عدد من تراهنّ المستخدمة** لا عدد الفريق: جدول profiles
  -- يمرّ بـ RLS كغيره، فمن لا تملك users.view ترى زميلات إدارتها وحدهن.
  -- فتصير «١٠٠٪ أقرّوا» وهي لا ترى إلا اثنتين من ستّ. والرقم حينئذ ليس
  -- مسرِّبًا بل **مضلِّلًا** — وذلك عيبٌ آخر لا أهون.
  -- فنُخرج المقام صراحةً لتقوله الواجهة، ولا تُقدَّم نسبةٌ بلا سياقها.
  'ack', (
    select jsonb_build_object(
      'announcements', count(*),
      'acked', coalesce(sum(case when acks >= team then 1 else 0 end), 0),
      'visible_team', coalesce(max(team), 0),
      'rate', case when sum(team) > 0
                   then round(100.0 * sum(acks) / sum(team), 0) else null end)
    from (
      select (select count(*) from announcement_reads x
               where x.announcement_id = a.id and x.acknowledged) as acks,
             (select count(*) from profiles p where p.is_active) as team
        from announcements a, bounds b
       where a.requires_ack and a.is_published
         and a.created_at::date between b.d1 and b.d2) s)
));
end $$;

comment on function public.stats_overview is
  'إحصاء ما تراه المستخدمة. security invoker عمدًا: الترشيح من RLS لا من كود، '
  'وحارسُ stats.view فوقه لأن «هل لكِ أن تنظري» سؤالٌ آخر غير «ماذا ترين».';


-- ---------------------------------------------------------------------
-- 2. سجل العمليات
-- ---------------------------------------------------------------------
-- القراءة محكومة بسياسة audit_read (audit.view)، ولا سياسة كتابة
-- البتة — مع revoke صريح على insert/update/delete في 0003. فالسجل
-- يُكتب من app.log وحدها (definer)، ولا يُمسّ من الواجهة بحال.
--
-- وهذه الدالة للترشيح والصفحات فقط، لا لتوسيع الوصول: invoker.

create or replace function public.list_audit(
  p_action text default null,
  p_entity text default null,
  p_actor  uuid default null,
  p_from   date default null,
  p_to     date default null,
  p_search text default null,
  p_limit  int  default 100,
  p_offset int  default 0
) returns table (
  id bigint, actor_id uuid, actor_name text, action text,
  entity_type text, entity_id uuid, summary text, details jsonb,
  created_at timestamptz, total_count bigint
)
language plpgsql stable security invoker set search_path = public as $$
begin
  perform app.require_perm('audit.view');
  return query
  with f as (
    select a.* from audit_log a
     where (p_action is null or a.action = p_action)
       and (p_entity is null or a.entity_type = p_entity)
       and (p_actor  is null or a.actor_id = p_actor)
       and (p_from   is null or a.created_at::date >= p_from)
       and (p_to     is null or a.created_at::date <= p_to)
       and (p_search is null or a.summary ilike '%' || p_search || '%'
                             or a.actor_name ilike '%' || p_search || '%')
  )
  select f.id, f.actor_id, f.actor_name, f.action,
         f.entity_type, f.entity_id, f.summary, f.details,
         f.created_at,
         -- العدد الكلي مع كل صف: الصفحاتُ تحتاجه، ونداءٌ واحد أوفر
         count(*) over () as total_count
    from f
   order by f.created_at desc
   limit greatest(1, least(coalesce(p_limit, 100), 500))
  offset greatest(0, coalesce(p_offset, 0));
end $$;


-- ملخّص السجل: للأرقام العلوية في الصفحة
create or replace function public.audit_summary(
  p_from date default null,
  p_to   date default null
) returns jsonb
language plpgsql stable security invoker set search_path = public as $$
begin
  perform app.require_perm('audit.view');
  return (
  with f as (
    select a.* from audit_log a
     where (p_from is null or a.created_at::date >= p_from)
       and (p_to   is null or a.created_at::date <= p_to)
  )
  select jsonb_build_object(
    'total',   (select count(*) from f),
    'actors',  (select count(distinct actor_id) from f),
    'by_action', (
      select coalesce(jsonb_agg(jsonb_build_object('key', action, 'n', n)
                                order by n desc), '[]'::jsonb)
      from (select action, count(*) as n from f group by action) s),
    'by_actor', (
      select coalesce(jsonb_agg(jsonb_build_object('name', actor_name, 'n', n)
                                order by n desc), '[]'::jsonb)
      from (select actor_name, count(*) as n from f
             where actor_name is not null group by actor_name limit 12) s),
    'last_at', (select max(created_at) from f),
    'downloads', (select count(*) from f where action = 'file.download'),
    'logins',    (select count(*) from f where action like 'auth.%')
  ));
end $$;


-- ---------------------------------------------------------------------
-- 3. تسجيل التصدير
-- ---------------------------------------------------------------------
-- المواصفة تشترط تسجيل التحميل. والتصدير تحميلٌ أيضًا: بياناتٌ تخرج من
-- النظام إلى ملفٍ على جهاز. فيُسجَّل ما صُدِّر وكم صفًّا وعن أي مدة.
--
-- ولا يُكتب في السجل محتوى الصفوف، فالسجل يقول «ماذا جرى» لا «ما هي
-- البيانات» — وإلا صار السجلُّ نسخةً ثانية منها.

create or replace function public.log_export(
  p_what   text,
  p_format text,
  p_rows   int default null,
  p_from   date default null,
  p_to     date default null
) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not app.is_active() then
    raise exception 'الحساب موقوف' using errcode = '42501';
  end if;
  if p_format not in ('xlsx', 'csv', 'pdf') then
    raise exception 'صيغة غير معروفة' using errcode = '22023';
  end if;

  perform app.log('export', 'report',
    null,
    format('تصدير %s بصيغة %s', coalesce(p_what, '—'), p_format),
    jsonb_build_object('what', p_what, 'format', p_format,
                       'rows', p_rows, 'from', p_from, 'to', p_to));
end $$;


-- ---------------------------------------------------------------------
-- 4. الصلاحيات
-- ---------------------------------------------------------------------

do $$
declare f text;
begin
  foreach f in array array[
    'public.stats_overview(date,date,uuid)',
    'public.list_audit(text,text,uuid,date,date,text,int,int)',
    'public.audit_summary(date,date)',
    'public.log_export(text,text,int,date,date)'
  ] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

commit;
