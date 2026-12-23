-- =====================================================================
-- وَنَس | بوابة الإدارة الداخلية
-- 0002_rbac.sql — دوال الصلاحيات، دورة التقارير، الإشعارات، سجل العمليات
-- =====================================================================
-- كل سياسات RLS في 0003 مبنية على الدوال هنا. تغيير منطق الصلاحيات
-- يتم في هذا الملف وحده.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. دوال القرار
-- ---------------------------------------------------------------------
-- SECURITY DEFINER ضروري: الدالة تقرأ profiles و role_permissions بينما
-- سياسات تلك الجداول تستدعي الدالة نفسها — بلا ذلك يحدث تكرار لا نهائي.
-- search_path مثبّت لمنع حقن الدوال.

create or replace function app.uid()
returns uuid language sql stable security definer set search_path = '' as $$
  select auth.uid();
$$;

create or replace function app.is_active()
returns boolean language sql stable security definer set search_path = '' as $$
  select coalesce(
    (select p.is_active from public.profiles p where p.id = auth.uid()),
    false
  );
$$;
comment on function app.is_active is
  'إيقاف الحساب (is_active=false) يُسقط كل صلاحيات القراءة والكتابة فورًا';

create or replace function app.has_perm(perm text)
returns boolean language sql stable security definer set search_path = '' as $$
  with me as (
    select p.id, p.role_id, p.is_active
    from public.profiles p where p.id = auth.uid()
  ),
  override as (
    select up.granted
    from public.user_permissions up, me
    where up.user_id = me.id and up.permission_key = perm
  ),
  from_role as (
    select true as ok
    from public.role_permissions rp, me
    where rp.role_id = me.role_id and rp.permission_key = perm
  )
  select
    (select is_active from me) is true
    and coalesce(
      (select granted from override),          -- الاستثناء الفردي يغلب الدور
      (select ok from from_role),
      false
    );
$$;
comment on function app.has_perm is
  'ترتيب القرار: استثناء فردي ← صلاحية الدور ← منع. الحساب الموقوف دائمًا false';

create or replace function app.is_admin()
returns boolean language sql stable security definer set search_path = '' as $$
  select app.has_perm('system.admin');
$$;

-- الإدارات التي تنتمي إليها المستخدمة: إدارتها الأساسية + عضوياتها
create or replace function app.my_departments()
returns setof uuid language sql stable security definer set search_path = '' as $$
  select p.department_id
  from public.profiles p
  where p.id = auth.uid() and p.department_id is not null
  union
  select dm.department_id
  from public.department_members dm
  where dm.user_id = auth.uid()
  union
  select d.id
  from public.departments d
  where d.manager_id = auth.uid();
$$;

create or replace function app.in_department(dept uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select dept is not null and dept in (select app.my_departments());
$$;

create or replace function app.manages_department(dept uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.departments d
    where d.id = dept and d.manager_id = auth.uid()
  ) or exists (
    select 1 from public.department_members dm
    where dm.department_id = dept and dm.user_id = auth.uid() and dm.is_manager
  );
$$;

-- النطاق الموحّد للقراءة: كل الإدارات / إدارتي / لا شيء
create or replace function app.can_read_department(dept uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select app.is_active() and (
       app.has_perm('departments.view_all')
    or (app.has_perm('departments.view_own') and app.in_department(dept))
  );
$$;

-- ---------------------------------------------------------------------
-- 2. صلاحيات المجلدات
-- ---------------------------------------------------------------------

create or replace function app.folder_access(folder uuid, what text)
returns boolean language sql stable security definer set search_path = '' as $$
  select app.is_active() and (
    app.has_perm('files.manage_all')
    or exists (
      select 1
      from public.folder_permissions fp
      join public.profiles p on p.id = auth.uid()
      where fp.folder_id = folder
        and (
              fp.user_id = p.id
           or fp.role_id = p.role_id
           or fp.department_id in (select app.my_departments())
        )
        and case what
              when 'view'     then fp.can_view
              when 'upload'   then fp.can_upload
              when 'download' then fp.can_download
              when 'manage'   then fp.can_manage
              else false
            end
    )
    -- المجلد التابع لإدارة أنتمي إليها: مشاهدة وتحميل افتراضيًا
    or exists (
      select 1 from public.folders f
      where f.id = folder
        and f.department_id in (select app.my_departments())
        and what in ('view','download')
    )
  );
$$;
comment on function app.folder_access is
  'صلاحية المجلد: استثناء صريح، أو انتماء للإدارة المالكة (مشاهدة وتحميل)';

-- ---------------------------------------------------------------------
-- 2.b كاسرات التكرار بين السياسات
-- ---------------------------------------------------------------------
-- مشكلة حقيقية في PostgreSQL: لو كانت سياسة الجدول «أ» تقرأ الجدول «ب»،
-- وسياسة «ب» تقرأ «أ»، فإن أول استعلام يفجّر الخطأ:
--   infinite recursion detected in policy for relation ...
--
-- وهذا ينطبق على ثلاث علاقات هنا:
--   circles       ↔ circle_assistants
--   meetings      ↔ meeting_attendees
--   announcements ↔ announcement_targets
--
-- الحل: تُقرأ العلاقة المقابلة داخل دالة SECURITY DEFINER تتجاوز RLS،
-- فتُقطع الحلقة ويبقى القرار واحدًا في مكان واحد.

create or replace function app.can_read_circle(p_circle uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select app.is_active() and exists (
    select 1 from public.circles c
    where c.id = p_circle and (
         app.has_perm('circles.view_all')
      or c.supervisor_id = auth.uid()
      or c.department_id in (select app.my_departments())
      or exists (
           select 1 from public.circle_assistants ca
           where ca.circle_id = c.id and ca.user_id = auth.uid())
    )
  );
$$;

create or replace function app.can_read_meeting(p_meeting uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select app.is_active() and exists (
    select 1 from public.meetings m
    where m.id = p_meeting and (
         app.has_perm('meetings.view_all')
      or m.created_by = auth.uid()
      or (app.has_perm('meetings.view_dept')
          and m.department_id in (select app.my_departments()))
      or exists (
           select 1 from public.meeting_attendees ma
           where ma.meeting_id = m.id and ma.user_id = auth.uid())
    )
  );
$$;

-- هل المستخدمة ضمن الجهات المستهدفة بهذا التعميم؟
create or replace function app.ann_targeted(p_ann uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select app.is_active() and exists (
    select 1
    from public.announcement_targets t
    join public.profiles p on p.id = auth.uid()
    where t.announcement_id = p_ann
      and (
           t.department_id in (select app.my_departments())
        or t.role_id = p.role_id
      )
  );
$$;

-- ---------------------------------------------------------------------
-- 3. إنشاء الملف الشخصي تلقائيًا عند إنشاء الحساب
-- ---------------------------------------------------------------------
-- الحسابات تُنشأ من لوحة الإدارة عبر Supabase Admin API، والبيانات
-- الإضافية تُمرَّر في user_metadata فيلتقطها هذا المحفّز.

create or replace function app.handle_new_user()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  default_role uuid;
begin
  select id into default_role from public.roles where key = 'member' limit 1;

  insert into public.profiles (id, full_name, email, position_ar, role_id, department_id)
  values (
    new.id,
    coalesce(new.raw_user_meta_data->>'full_name', split_part(new.email, '@', 1)),
    new.email,
    new.raw_user_meta_data->>'position_ar',
    coalesce((new.raw_user_meta_data->>'role_id')::uuid, default_role),
    (new.raw_user_meta_data->>'department_id')::uuid
  )
  on conflict (id) do nothing;

  return new;
end $$;

drop trigger if exists trg_on_auth_user_created on auth.users;
create trigger trg_on_auth_user_created
  after insert on auth.users
  for each row execute function app.handle_new_user();

-- ---------------------------------------------------------------------
-- 4. سجل العمليات
-- ---------------------------------------------------------------------

create or replace function app.log(
  p_action text,
  p_entity_type text default null,
  p_entity_id uuid default null,
  p_summary text default null,
  p_details jsonb default null
) returns void language plpgsql security definer set search_path = '' as $$
begin
  insert into public.audit_log (actor_id, actor_name, action, entity_type, entity_id, summary, details)
  values (
    auth.uid(),
    (select full_name from public.profiles where id = auth.uid()),
    p_action, p_entity_type, p_entity_id, p_summary, p_details
  );
end $$;
comment on function app.log is 'تُستدعى من الواجهة عبر rpc، ومن المحفزات الحساسة';

-- محفّز عام للجداول الحساسة: يسجّل كل إنشاء وتعديل وحذف
create or replace function app.audit_row()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_id uuid;
  v_action text;
begin
  if (tg_op = 'DELETE') then
    v_id := (to_jsonb(old)->>'id')::uuid; v_action := 'delete';
  elsif (tg_op = 'UPDATE') then
    v_id := (to_jsonb(new)->>'id')::uuid; v_action := 'update';
  else
    v_id := (to_jsonb(new)->>'id')::uuid; v_action := 'create';
  end if;

  insert into public.audit_log (actor_id, actor_name, action, entity_type, entity_id, details)
  values (
    auth.uid(),
    (select full_name from public.profiles where id = auth.uid()),
    v_action,
    tg_table_name,
    v_id,
    case when tg_op = 'DELETE' then to_jsonb(old) else to_jsonb(new) end
  );

  return case when tg_op = 'DELETE' then old else new end;
end $$;

do $$
declare t text;
begin
  foreach t in array array[
    'profiles','roles','role_permissions','user_permissions',
    'departments','folders','folder_permissions','files','file_versions',
    'reports','schedules','circles','tasks','announcements','meetings','settings'
  ] loop
    execute format(
      'drop trigger if exists trg_audit_%1$s on %1$I;
       create trigger trg_audit_%1$s after insert or update or delete on %1$I
       for each row execute function app.audit_row();', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- 5. الإشعارات
-- ---------------------------------------------------------------------

create or replace function app.notify(
  p_user uuid, p_kind text, p_title text,
  p_body text default null, p_link text default null,
  p_entity_type text default null, p_entity_id uuid default null
) returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_user is null or p_user = auth.uid() then
    return;   -- لا نُشعر المستخدمة بفعل قامت به بنفسها
  end if;
  insert into public.notifications (user_id, kind, title, body, link, entity_type, entity_id)
  values (p_user, p_kind, p_title, p_body, p_link, p_entity_type, p_entity_id);
end $$;

-- إشعار كل من يملك صلاحية معيّنة (لمراجعي التقارير مثلًا)
create or replace function app.notify_perm(
  p_perm text, p_kind text, p_title text,
  p_body text default null, p_link text default null,
  p_entity_type text default null, p_entity_id uuid default null
) returns void language plpgsql security definer set search_path = '' as $$
begin
  insert into public.notifications (user_id, kind, title, body, link, entity_type, entity_id)
  select p.id, p_kind, p_title, p_body, p_link, p_entity_type, p_entity_id
  from public.profiles p
  where p.is_active
    and p.id <> coalesce(auth.uid(), '00000000-0000-0000-0000-000000000000'::uuid)
    and (
      exists (select 1 from public.user_permissions up
              where up.user_id = p.id and up.permission_key = p_perm and up.granted)
      or (
        exists (select 1 from public.role_permissions rp
                where rp.role_id = p.role_id and rp.permission_key = p_perm)
        and not exists (select 1 from public.user_permissions up
                        where up.user_id = p.id and up.permission_key = p_perm and not up.granted)
      )
    );
end $$;

-- ---------------------------------------------------------------------
-- 6. دورة مراجعة التقارير — محروسة في قاعدة البيانات
-- ---------------------------------------------------------------------
-- الواجهة لا تغيّر report.status مباشرة. تستدعي هذه الدالة، فلا يمكن
-- تجاوز مرحلة ولا اعتماد تقرير بلا صلاحية.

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

  -- حارس النطاق الإداري.
  -- الدالة SECURITY DEFINER، فهي تتجاوز RLS بطبيعتها — وهذا مقصود لتحديث
  -- الحالة وكتابة التاريخ. لكن بلا هذا الفحص تستطيع مراجعة نطاقُها إدارتها
  -- وحدها (مسؤولة الأخصائيات مثلًا) أن تستدعي الدالة بمعرّف تقرير إدارة
  -- أخرى — تقرير لا تستطيع حتى قراءته — فتعيده للتعديل أو تراجعه.
  -- النطاق هنا يطابق نطاق القراءة في سياسة reports_read.
  if not (
       v_is_author
    or app.has_perm('reports.view_all')
    or app.has_perm('reports.manage_all')
    or app.in_department(r.department_id)
  ) then
    raise exception 'هذا التقرير خارج نطاق إدارتك' using errcode = '42501';
  end if;

  -- الانتقالات المسموحة ومن يملكها
  v_allowed := case
    -- الكاتبة ترسل مسودتها أو تعيد إرسال المعاد للتعديل
    when p_to = 'submitted' and v_from in ('draft','needs_revision')
         and (v_is_author or app.has_perm('reports.manage_all')) then true
    -- المراجعة تلتقط التقرير
    when p_to = 'in_review' and v_from = 'submitted'
         and app.has_perm('reports.review') then true
    -- إعادة للتعديل
    when p_to = 'needs_revision' and v_from in ('submitted','in_review')
         and app.has_perm('reports.review') then true
    -- الاعتماد
    when p_to = 'approved' and v_from in ('submitted','in_review')
         and app.has_perm('reports.approve') then true
    -- الأرشفة
    when p_to = 'archived' and v_from = 'approved'
         and app.has_perm('reports.archive') then true
    -- سحب التقرير إلى مسودة قبل التقاطه
    when p_to = 'draft' and v_from = 'submitted' and v_is_author then true
    else false
  end;

  if not v_allowed then
    raise exception 'انتقال غير مسموح: % ← % (أو لا تملكين الصلاحية)', v_from, p_to
      using errcode = '42501';
  end if;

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

  insert into public.report_status_history (report_id, from_status, to_status, actor_id, note)
  values (p_report, v_from, p_to, auth.uid(), p_note);

  if p_note is not null and length(trim(p_note)) > 0 then
    insert into public.report_comments (report_id, author_id, body)
    values (p_report, auth.uid(), p_note);
  end if;

  -- الإشعارات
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
-- 7. إشعارات المهام والتعاميم
-- ---------------------------------------------------------------------

create or replace function app.on_task_change()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' and new.assignee_id is not null then
    perform app.notify(new.assignee_id, 'task.assigned',
      'كُلِّفتِ بمهمة جديدة', new.title,
      '/app/tasks/view.html?id=' || new.id, 'task', new.id);

  elsif tg_op = 'UPDATE' then
    if new.assignee_id is distinct from old.assignee_id and new.assignee_id is not null then
      perform app.notify(new.assignee_id, 'task.assigned',
        'كُلِّفتِ بمهمة', new.title,
        '/app/tasks/view.html?id=' || new.id, 'task', new.id);
    end if;
    if new.status = 'completed' and old.status <> 'completed' then
      perform app.notify(new.created_by, 'task.completed',
        'اكتملت مهمة كلّفتِ بها', new.title,
        '/app/tasks/view.html?id=' || new.id, 'task', new.id);
    end if;
  end if;
  return new;
end $$;

drop trigger if exists trg_task_notify on tasks;
create trigger trg_task_notify after insert or update on tasks
  for each row execute function app.on_task_change();

create or replace function app.on_announcement_published()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.is_published and (tg_op = 'INSERT' or not old.is_published) then
    insert into public.notifications (user_id, kind, title, body, link, entity_type, entity_id)
    select p.id, 'announcement.published', 'تعميم جديد', new.title,
           '/app/announcements/view.html?id=' || new.id, 'announcement', new.id
    from public.profiles p
    where p.is_active
      and (
        new.target_all
        or p.department_id in (
             select at.department_id from public.announcement_targets at
             where at.announcement_id = new.id and at.department_id is not null)
        or p.role_id in (
             select at.role_id from public.announcement_targets at
             where at.announcement_id = new.id and at.role_id is not null)
      );
    new.published_at := coalesce(new.published_at, now());
  end if;
  return new;
end $$;

drop trigger if exists trg_announcement_notify on announcements;
create trigger trg_announcement_notify before insert or update on announcements
  for each row execute function app.on_announcement_published();

-- ---------------------------------------------------------------------
-- 8. إدارة جديدة ← مجلد جذر تلقائي
-- ---------------------------------------------------------------------
-- حتى تكون للإدارة مساحة ملفات لحظة إنشائها، بلا خطوة يدوية.

create or replace function app.on_department_created()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  insert into public.folders (name, department_id, is_system, description, created_by)
  values ('ملفات ' || new.name_ar, new.id, true,
          'المجلد الرئيسي لـ' || new.name_ar, auth.uid())
  on conflict do nothing;
  return new;
end $$;

drop trigger if exists trg_department_folder on departments;
create trigger trg_department_folder after insert on departments
  for each row execute function app.on_department_created();

-- ---------------------------------------------------------------------
-- 9. دالة لوحة التحكم — أرقام حقيقية من قاعدة البيانات
-- ---------------------------------------------------------------------

create or replace function public.dashboard_stats(
  p_from date default null,
  p_to   date default null
) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_from date := coalesce(p_from, '1900-01-01'::date);
  v_to   date := coalesce(p_to,   '2999-12-31'::date);
  v_me   uuid := auth.uid();
  v_depts uuid[];

  -- نطاق كل محور على حدة. لا يكفي علم واحد:
  -- عضوة الفريق لا تملك reports.view_dept، فلا يجوز أن يُظهر لها العدّاد
  -- عدد تقارير إدارتها بينما لا تستطيع قراءة أيٍّ منها. العدد نفسه معلومة.
  v_dept_all    boolean;
  v_users_all   boolean;
  v_reports_all boolean;  v_reports_dept boolean;
  v_tasks_all   boolean;  v_tasks_dept   boolean;
  v_circles_all boolean;

  result jsonb;
begin
  if not app.is_active() then
    raise exception 'الحساب موقوف' using errcode = '42501';
  end if;

  v_depts := array(select app.my_departments());

  v_dept_all    := app.has_perm('departments.view_all');
  v_users_all   := app.has_perm('users.view');
  v_reports_all := app.has_perm('reports.view_all') or app.has_perm('reports.review');
  v_reports_dept:= v_reports_all or app.has_perm('reports.view_dept');
  v_tasks_all   := app.has_perm('tasks.view_all');
  v_tasks_dept  := v_tasks_all or app.has_perm('tasks.view_dept');
  v_circles_all := app.has_perm('circles.view_all');

  with
  -- التقارير المرئية لها فعلًا، بنفس منطق سياسة reports_read
  vis_reports as (
    select r.* from public.reports r
    where r.author_id = v_me
       or v_reports_all
       or (v_reports_dept and r.department_id = any(v_depts))
  ),
  -- المهام المرئية لها فعلًا، بنفس منطق سياسة tasks_read
  vis_tasks as (
    select t.* from public.tasks t
    where t.assignee_id = v_me
       or t.created_by  = v_me
       or v_tasks_all
       or (v_tasks_dept and t.department_id = any(v_depts))
  ),
  vis_circles as (
    select c.* from public.circles c
    where v_circles_all
       or c.supervisor_id = v_me
       or c.department_id = any(v_depts)
       or exists (select 1 from public.circle_assistants ca
                  where ca.circle_id = c.id and ca.user_id = v_me)
  )
  select jsonb_build_object(
    'departments', (
      select count(*) from public.departments d
      where d.is_active and (v_dept_all or d.id = any(v_depts))),
    'members', (
      select count(*) from public.profiles p
      where p.is_active and (v_users_all or p.department_id = any(v_depts))),

    'circles_total',  (select count(*) from vis_circles),
    'circles_active', (select count(*) from vis_circles where status = 'active'),
    'circles_paused', (select count(*) from vis_circles where status = 'paused'),

    'reports_new', (
      select count(*) from vis_reports
      where status = 'submitted' and created_at::date between v_from and v_to),
    'reports_in_review', (
      select count(*) from vis_reports
      where status = 'in_review' and created_at::date between v_from and v_to),
    'reports_approved', (
      select count(*) from vis_reports
      where status = 'approved' and created_at::date between v_from and v_to),
    'reports_needs_revision', (
      select count(*) from vis_reports
      where status = 'needs_revision' and created_at::date between v_from and v_to),

    'tasks_open',      (select count(*) from vis_tasks where status <> 'completed'),
    'tasks_completed', (
      select count(*) from vis_tasks
      where status = 'completed' and created_at::date between v_from and v_to),
    'tasks_overdue', (
      select count(*) from vis_tasks
      where status <> 'completed' and due_date < current_date),

    'my_tasks_open', (
      select count(*) from public.tasks t
      where t.assignee_id = v_me and t.status <> 'completed'),
    'my_reports_revision', (
      select count(*) from public.reports r
      where r.author_id = v_me and r.status = 'needs_revision'),
    'unread_notifications', (
      select count(*) from public.notifications n
      where n.user_id = v_me and not n.is_read)
  ) into result;

  return result;
end $$;

revoke all on function public.dashboard_stats(date, date) from public;
grant execute on function public.dashboard_stats(date, date) to authenticated;

grant usage on schema app to authenticated;
