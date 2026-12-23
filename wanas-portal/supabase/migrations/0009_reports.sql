-- =====================================================================
-- وَنَس | المرحلة الثالثة — التقارير ودورة المراجعة والخطط
-- =====================================================================
--
-- يُنفَّذ بعد 0008_write_policies.sql.
--
-- هذا الملف يغلق ثلاث ثغرات ظهرت في مراجعة سياسات المرحلة الثالثة، قبل
-- كتابة أي واجهة. الثلاث من عائلة واحدة: **قيد مكتوب كتعليق لا كقاعدة.**
--
--   أ) حقول دورة المراجعة كانت قابلة للكتابة مباشرة. في 0003 سطرٌ يقول
--      «تغيير الحالة لا يتم هنا بل عبر transition_report» — وهو تعليق،
--      لا يمنع شيئًا. الكاتبة تستطيع بطلب PATCH واحد أن تكتب
--      approver_id و approved_at على مسودتها، فيظهر التقرير «معتمدًا من
--      سارة» بلا أن تراه سارة. ومن تملك reports.manage_all تستطيع نقل
--      الحالة إلى approved مباشرةً — بلا صف في سجل الحالات، وبلا إشعار،
--      وبلا قيد الترتيب. فتصير الدورة السداسية كلها اختيارية.
--
--   ب) المرفقات بلا نطاق. report_attachments كانت تقبل أي file_id،
--      فتستطيع عضوة أن تُرفق ملف إدارة أخرى بتقريرها. هي لا تقرأ الملف
--      (سياسة files تمنعها)، لكن المراجعة ذات الصلاحية الأوسع تفتح
--      التقرير فترى ملفًا من إدارة أخرى معروضًا كأنه جزء منه. التسريب
--      هنا باتجاه الأعلى، وهو أخطر: الفصل بين الإدارات يُخترق بيد من
--      لا تملك الوصول أصلًا. وكانت تقبل الإرفاق بعد الاعتماد كذلك.
--
--   ج) إصدارات الخطط كانت تُكتب مباشرة. شرط الإدراج يفحص أن الخطة
--      *مقروءة* لا أنها *مُدارة* — وسياسة القراءة هي «إدارتي»، فأي عضوة
--      في الإدارة تضيف إصدارًا لأي خطة بلا صلاحية schedules.manage.
--      و version_no يأتي من العميلة. وهي بعينها الثغرة التي أُغلقت في
--      ملفات المكتبة بدالة save_upload، فتُغلق هنا بالطريقة نفسها.

begin;

-- ---------------------------------------------------------------------
-- 1. قفل دورة المراجعة: الحالة لا تتغيّر إلا من transition_report
-- ---------------------------------------------------------------------
-- transition_report تضع علامة داخل المعاملة قبل التحديث، والمُشغّل يسمح
-- بتغيير حقول الدورة إذا طابقت العلامة معرّف التقرير وحده. العلامة
-- transaction-local، وكل طلب عبر PostgREST معاملة مستقلة، فلا تتسرّب
-- بين طلبين.

create or replace function app.guard_report_cycle()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if row(new.status, new.submitted_at, new.reviewer_id, new.reviewed_at,
         new.approver_id, new.approved_at, new.archived_at)
     is distinct from
     row(old.status, old.submitted_at, old.reviewer_id, old.reviewed_at,
         old.approver_id, old.approved_at, old.archived_at)
  then
    if coalesce(current_setting('app.transition', true), '') <> old.id::text then
      raise exception
        'حقول دورة المراجعة تُغيَّر عبر transition_report وحدها'
        using errcode = '42501',
              hint = 'استخدمي rpc/transition_report بدل تعديل الحالة مباشرة';
    end if;
  end if;
  return new;
end $$;

drop trigger if exists trg_guard_report_cycle on public.reports;
create trigger trg_guard_report_cycle
  before update on public.reports
  for each row execute function app.guard_report_cycle();

-- المُشغّل يسري على الجميع بلا استثناء: لا دور، ولا صلاحية، ولا
-- reports.manage_all تتجاوزه. هذا هو الفرق بين قاعدة وتعليق.

-- والآن تضع الدالة علامتها. نُعيد تعريف جسمها بالكامل لأن
-- create or replace لا يُعدّل جزءًا منه.

create or replace function public.transition_report(
  p_report uuid,
  p_to     public.report_status,
  p_note   text default null
) returns public.reports
language plpgsql security definer set search_path = '' as $$
declare
  r public.reports;
  v_from public.report_status;
  v_allowed boolean := false;
  v_is_author boolean;
begin
  select * into r from public.reports where id = p_report for update;
  if not found then
    raise exception 'التقرير غير موجود' using errcode = 'P0002';
  end if;

  if not app.is_active() then
    raise exception 'الحساب موقوف' using errcode = '42501';
  end if;

  v_from := r.status;
  v_is_author := (r.author_id = auth.uid());

  -- حارس النطاق الإداري: الدالة تتجاوز RLS بطبيعتها، فبلا هذا الفحص
  -- تستطيع مراجعةٌ نطاقُها إدارتها أن تراجع تقرير إدارة أخرى لا تقرأه.
  if not (
       v_is_author
    or app.has_perm('reports.view_all')
    or app.has_perm('reports.manage_all')
    or app.in_department(r.department_id)
  ) then
    raise exception 'هذا التقرير خارج نطاق إدارتك' using errcode = '42501';
  end if;

  v_allowed := case
    when p_to = 'submitted' and v_from in ('draft','needs_revision')
         and (v_is_author or app.has_perm('reports.manage_all')) then true
    when p_to = 'in_review' and v_from = 'submitted'
         and app.has_perm('reports.review') then true
    when p_to = 'needs_revision' and v_from in ('submitted','in_review')
         and app.has_perm('reports.review') then true
    when p_to = 'approved' and v_from in ('submitted','in_review')
         and app.has_perm('reports.approve') then true
    when p_to = 'archived' and v_from = 'approved'
         and app.has_perm('reports.archive') then true
    when p_to = 'draft' and v_from = 'submitted' and v_is_author then true
    else false
  end;

  if not v_allowed then
    raise exception 'انتقال غير مسموح: % ← % (أو لا تملكين الصلاحية)', v_from, p_to
      using errcode = '42501';
  end if;

  -- لا تعتمد تقريرًا كتبتِه بنفسك ولو ملكتِ reports.approve. الفصل بين
  -- الكتابة والاعتماد شرط إداري لا تقني: بدونه التوقيع بلا معنى.
  if p_to = 'approved' and v_is_author and not app.has_perm('reports.manage_all') then
    raise exception 'لا يُعتمد التقرير من كاتبته' using errcode = '42501';
  end if;

  -- العلامة التي يقبلها المُشغّل، محصورة بهذا التقرير وهذه المعاملة
  perform set_config('app.transition', p_report::text, true);

  update public.reports set
    status       = p_to,
    submitted_at = case when p_to = 'submitted' then now() else submitted_at end,
    reviewer_id  = case when p_to in ('in_review','needs_revision') then auth.uid() else reviewer_id end,
    reviewed_at  = case when p_to in ('in_review','needs_revision') then now() else reviewed_at end,
    approver_id  = case when p_to = 'approved' then auth.uid() else approver_id end,
    approved_at  = case when p_to = 'approved' then now() else approved_at end,
    archived_at  = case when p_to = 'archived' then now() else archived_at end
  where id = p_report
  returning * into r;

  perform set_config('app.transition', '', true);

  insert into public.report_status_history (report_id, from_status, to_status, actor_id, note)
  values (p_report, v_from, p_to, auth.uid(), p_note);

  if p_note is not null and length(trim(p_note)) > 0 then
    insert into public.report_comments (report_id, author_id, body)
    values (p_report, auth.uid(), p_note);
  end if;

  if p_to = 'submitted' then
    perform app.notify_perm('reports.review', 'report.submitted',
      'تقرير جديد بانتظار المراجعة', r.title, '/app/reports/review.html', 'report', r.id);
  elsif p_to = 'needs_revision' then
    perform app.notify(r.author_id, 'report.needs_revision',
      'أُعيد تقريرك للتعديل', r.title, '/app/reports/view.html?id=' || r.id, 'report', r.id);
  elsif p_to = 'approved' then
    perform app.notify(r.author_id, 'report.approved',
      'تم اعتماد تقريرك', r.title, '/app/reports/view.html?id=' || r.id, 'report', r.id);
  end if;

  perform app.log('report.' || p_to::text, 'report', r.id, r.title,
                  jsonb_build_object('from', v_from, 'to', p_to, 'note', p_note));

  return r;
end $$;

revoke all on function public.transition_report(uuid, public.report_status, text) from public;
grant execute on function public.transition_report(uuid, public.report_status, text) to authenticated;


-- ---------------------------------------------------------------------
-- 2. المرفقات: ملف تراه هي، وتقرير ما زال قابلًا للتعديل
-- ---------------------------------------------------------------------

drop policy if exists report_attach_write     on public.report_attachments;
drop policy if exists report_attach_write_ins on public.report_attachments;
drop policy if exists report_attach_write_upd on public.report_attachments;
drop policy if exists report_attach_write_del on public.report_attachments;

create policy report_attach_insert on public.report_attachments
  for insert to authenticated with check (
    exists (
      select 1 from public.reports r
      where r.id = report_id
        and (r.author_id = app.uid() or app.has_perm('reports.manage_all'))
        and r.status in ('draft','needs_revision')
    )
    -- الشرط الثاني هو الإصلاح: الملف لا بد أن يكون في مجلد تراه هي.
    -- استعلام files يمرّ بسياساته أصلًا، و folder_access يوثّق القصد
    -- ويغلق الباب لو تراخت سياسة files يومًا.
    and exists (
      select 1 from public.files f
      where f.id = file_id and app.folder_access(f.folder_id, 'view')
    )
  );

create policy report_attach_delete on public.report_attachments
  for delete to authenticated using (
    exists (
      select 1 from public.reports r
      where r.id = report_id
        and (r.author_id = app.uid() or app.has_perm('reports.manage_all'))
        and r.status in ('draft','needs_revision')
    )
  );

-- لا تعديل: المرفق يُضاف أو يُزال، ولا يُستبدل في مكانه بملف آخر.


-- ---------------------------------------------------------------------
-- 3. إصدارات الخطط: رقم الإصدار من الخادم، والإضافة لمن تُدير
-- ---------------------------------------------------------------------

drop policy if exists schedule_versions_insert on public.schedule_versions;

-- لا إدراج مباشر البتة. الطريق الوحيد هو الدالة أدناه.
create policy schedule_versions_no_insert on public.schedule_versions
  for insert to authenticated with check (false);

create or replace function public.save_schedule_version(
  p_schedule    uuid,
  p_storage_path text default null,
  p_inline_data  jsonb default null,
  p_note         text default null
) returns public.schedule_versions
language plpgsql security definer set search_path = '' as $$
declare
  s public.schedules;
  v public.schedule_versions;
  v_no int;
begin
  if not app.is_active() then
    raise exception 'الحساب موقوف' using errcode = '42501';
  end if;

  select * into s from public.schedules where id = p_schedule for update;
  if not found then
    raise exception 'الخطة غير موجودة' using errcode = 'P0002';
  end if;

  -- الفحص على الإدارة لا القراءة — وهذا جوهر الإصلاح
  if not (
       app.has_perm('schedules.manage')
   and (app.has_perm('schedules.view_all') or app.in_department(s.department_id))
  ) then
    raise exception 'لا تملكين صلاحية تعديل هذه الخطة' using errcode = '42501';
  end if;

  if p_storage_path is null and p_inline_data is null then
    raise exception 'الإصدار يحتاج ملفًا أو بيانات جدول' using errcode = '22023';
  end if;

  -- الرقم من الخادم، لا من العميلة
  select coalesce(max(version_no), 0) + 1 into v_no
    from public.schedule_versions where schedule_id = p_schedule;

  insert into public.schedule_versions
    (schedule_id, version_no, storage_path, inline_data, note, uploaded_by)
  values
    (p_schedule, v_no, p_storage_path, p_inline_data, p_note, auth.uid())
  returning * into v;

  update public.schedules
     set current_version = v_no,
         inline_data     = coalesce(p_inline_data, inline_data),
         updated_at      = now()
   where id = p_schedule;

  perform app.log('schedule.version', 'schedule', p_schedule, s.title,
                  jsonb_build_object('version', v_no, 'note', p_note));
  return v;
end $$;


-- ---------------------------------------------------------------------
-- 4. قائمة التقارير مع مرشّحات المدى الزمني
-- ---------------------------------------------------------------------
-- القراءة تمرّ بسياسة reports_read كاملةً: الدالة ليست security definer.

create or replace function public.list_reports(
  p_status     public.report_status default null,
  p_department uuid default null,
  p_from       date default null,
  p_to         date default null,
  p_mine       boolean default false,
  p_search     text default null
) returns table (
  id uuid, title text, status public.report_status,
  department_id uuid, department text,
  author_id uuid, author text,
  report_type text, period_start date, period_end date,
  submitted_at timestamptz, approved_at timestamptz,
  reviewer text, approver text,
  attachments bigint, comments bigint,
  created_at timestamptz, updated_at timestamptz
)
language sql stable security invoker set search_path = public as $$
  select
    r.id, r.title, r.status,
    r.department_id, d.name_ar,
    r.author_id, pa.full_name,
    rt.name_ar, r.period_start, r.period_end,
    r.submitted_at, r.approved_at,
    pr.full_name, pap.full_name,
    (select count(*) from report_attachments x where x.report_id = r.id),
    (select count(*) from report_comments  c where c.report_id = r.id),
    r.created_at, r.updated_at
  from reports r
  join departments d on d.id = r.department_id
  join profiles pa   on pa.id = r.author_id
  left join report_types rt on rt.id = r.report_type_id
  left join profiles pr  on pr.id = r.reviewer_id
  left join profiles pap on pap.id = r.approver_id
  where (p_status     is null or r.status = p_status)
    and (p_department is null or r.department_id = p_department)
    and (p_from       is null or coalesce(r.period_end, r.created_at::date) >= p_from)
    and (p_to         is null or coalesce(r.period_start, r.created_at::date) <= p_to)
    and (not p_mine or r.author_id = app.uid())
    and (p_search is null or r.title ilike '%' || p_search || '%')
  order by
    case r.status when 'needs_revision' then 0 when 'submitted' then 1
                  when 'in_review' then 2 when 'draft' then 3
                  when 'approved' then 4 else 5 end,
    r.updated_at desc;
$$;


-- ---------------------------------------------------------------------
-- 5. الصلاحيات على الدوال الجديدة
-- ---------------------------------------------------------------------

do $$
declare f text;
begin
  foreach f in array array[
    'public.save_schedule_version(uuid,text,jsonb,text)',
    'public.list_reports(public.report_status,uuid,date,date,boolean,text)'
  ] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

commit;
