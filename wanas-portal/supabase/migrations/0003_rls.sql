-- =====================================================================
-- وَنَس | بوابة الإدارة الداخلية
-- 0003_rls.sql — سياسات الوصول على مستوى الصف
-- =====================================================================
-- المبدأ: RLS مفعّل على كل جدول بلا استثناء، والافتراضي هو المنع.
-- من لم تسجّل دخولها (anon) لا تقرأ ولا تكتب صفًا واحدًا.
-- إخفاء الأزرار في الواجهة ليس حماية — الحماية هنا.
-- =====================================================================
--
-- ⚠ سياسات الكتابة هنا معرَّفة FOR ALL، و FOR ALL في PostgreSQL تشمل
--   SELECT أيضًا — فتُوسّع القراءة لمن يملك صلاحية الكتابة. لذلك:
--
--       كل إعادة تنفيذ لهذا الملف يجب أن يتبعها 0008_write_policies.sql
--
--   وهو يفصل كل سياسة FOR ALL إلى insert و update و delete آليًا.
--   التفصيل الكامل في 0008 نفسه وفي docs/SQL-REVIEW.md.
-- =====================================================================

-- إعادة التنفيذ آمنة: نحذف سياسات هذه الجداول أولًا ثم نعيد إنشاءها.
do $$
declare r record;
begin
  for r in
    select schemaname, tablename, policyname
    from pg_policies
    where schemaname = 'public'
  loop
    execute format('drop policy if exists %I on %I.%I',
                   r.policyname, r.schemaname, r.tablename);
  end loop;
end $$;

do $$
declare t text;
begin
  foreach t in array array[
    'roles','permissions','role_permissions','user_permissions',
    'departments','profiles','department_members',
    'report_types','schedule_types',
    'folders','folder_permissions','files','file_versions',
    'circles','circle_assistants',
    'reports','report_attachments','report_comments','report_status_history',
    'schedules','schedule_versions',
    'tasks','task_comments','task_attachments',
    'announcements','announcement_targets','announcement_reads',
    'meetings','meeting_attendees','meeting_attachments','meeting_tasks',
    'notifications','audit_log','settings'
  ] loop
    execute format('alter table %I enable row level security;', t);
  end loop;
end $$;
-- ملحوظة مقصودة: لا نستخدم FORCE ROW LEVEL SECURITY. دوال القرار في 0002
-- تعمل بـ SECURITY DEFINER وتقرأ profiles و role_permissions، بينما سياسة
-- profiles نفسها تستدعي app.has_perm — فـ FORCE يُحدث تكرارًا لا نهائيًا.
-- دور authenticated ليس مالك الجداول، فالسياسات تنطبق عليه كاملة بلا FORCE.

-- منع صريح لدور anon على كل الجداول: لا سياسة تمنحه شيئًا، وهذا السحب
-- يقطع حتى الوصول عبر أي سياسة مستقبلية تُكتب بلا تحديد دور.
revoke all on all tables in schema public from anon;
grant usage on schema public to authenticated;
grant select, insert, update, delete on all tables in schema public to authenticated;

-- السجل يُكتب بالمحفزات وحدها، ولا يُعدَّل ولا يُمسح من البوابة إطلاقًا
revoke insert, update, delete on audit_log from authenticated;

-- العرض للقراءة فقط؛ التعديل يمر على جدول tasks وسياساته
revoke insert, update, delete on tasks_view from authenticated;

-- الأهم: الجداول التي تُنشأ لاحقًا.
-- Supabase يضبط صلاحيات افتراضية تمنح anon وصولًا على كل جدول جديد ينشئه
-- postgres. السحب أعلاه يعالج الجداول الحالية فقط، فلو أضفنا جدولًا في
-- ترحيل لاحق لعاد ليُمنح anon تلقائيًا. هذا يغلق الباب مرة واحدة:
alter default privileges in schema public revoke all on tables from anon;
alter default privileges in schema public revoke all on sequences from anon;
alter default privileges in schema public revoke all on functions from anon;

-- ---------------------------------------------------------------------
-- 1. الأدوار والصلاحيات
-- ---------------------------------------------------------------------

create policy roles_read on roles for select to authenticated
  using (app.is_active());

create policy roles_write on roles for all to authenticated
  using (app.has_perm('roles.manage'))
  with check (app.has_perm('roles.manage'));

create policy permissions_read on permissions for select to authenticated
  using (app.is_active());

create policy role_perms_read on role_permissions for select to authenticated
  using (app.is_active());

create policy role_perms_write on role_permissions for all to authenticated
  using (app.has_perm('roles.manage'))
  with check (app.has_perm('roles.manage'));

-- المستخدمة ترى استثناءاتها فقط؛ تعديلها لمن يملك إدارة الصلاحيات
create policy user_perms_read on user_permissions for select to authenticated
  using (user_id = app.uid() or app.has_perm('roles.manage'));

create policy user_perms_write on user_permissions for all to authenticated
  using (app.has_perm('roles.manage'))
  with check (app.has_perm('roles.manage'));

-- ---------------------------------------------------------------------
-- 2. الإدارات
-- ---------------------------------------------------------------------

create policy departments_read on departments for select to authenticated
  using (
    app.is_active() and (
      app.has_perm('departments.view_all') or app.in_department(id)
    )
  );

create policy departments_write on departments for all to authenticated
  using (app.has_perm('departments.manage'))
  with check (app.has_perm('departments.manage'));

create policy dept_members_read on department_members for select to authenticated
  using (
    app.is_active() and (
      user_id = app.uid()
      or app.has_perm('users.view')
      or app.in_department(department_id)
    )
  );

create policy dept_members_write on department_members for all to authenticated
  using (app.has_perm('users.manage') or app.manages_department(department_id))
  with check (app.has_perm('users.manage') or app.manages_department(department_id));

-- ---------------------------------------------------------------------
-- 3. الملفات الشخصية
-- ---------------------------------------------------------------------
-- كل عضوة ترى ملفها، وزميلاتها في إدارتها، ومن يملك users.view يرى الجميع.
-- التعديل على الدور وحالة التفعيل ممنوع على المستخدمة نفسها (انظر المحفّز).

create policy profiles_read on profiles for select to authenticated
  using (
    id = app.uid()
    or (
      app.is_active() and (
        app.has_perm('users.view')
        or department_id in (select app.my_departments())
      )
    )
  );

create policy profiles_self_update on profiles for update to authenticated
  using (id = app.uid() and app.is_active())
  with check (id = app.uid());

create policy profiles_admin_write on profiles for all to authenticated
  using (app.has_perm('users.manage'))
  with check (app.has_perm('users.manage'));

-- حارس: لا ترفع المستخدمة صلاحيتها عن نفسها ولو ملكت تعديل ملفها
create or replace function app.guard_profile_self_edit()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() = new.id and not app.has_perm('users.manage') then
    if new.role_id       is distinct from old.role_id
       or new.is_active  is distinct from old.is_active
       or new.department_id is distinct from old.department_id then
      raise exception 'لا يمكن تعديل الدور أو الإدارة أو حالة التفعيل ذاتيًا'
        using errcode = '42501';
    end if;
    -- البريد يتغيّر من auth.users عبر Edge Function، لا من هنا، وإلا
    -- لاختلف البريد المعروض عن بريد تسجيل الدخول الفعلي.
    if new.email is distinct from old.email then
      raise exception 'تغيير البريد يتم من إدارة الحسابات' using errcode = '42501';
    end if;
  end if;
  return new;
end $$;

drop trigger if exists trg_guard_profile on profiles;
create trigger trg_guard_profile before update on profiles
  for each row execute function app.guard_profile_self_edit();

-- ---------------------------------------------------------------------
-- 4. الجداول المرجعية
-- ---------------------------------------------------------------------

create policy report_types_read on report_types for select to authenticated
  using (app.is_active());
create policy report_types_write on report_types for all to authenticated
  using (app.has_perm('settings.manage'))
  with check (app.has_perm('settings.manage'));

create policy schedule_types_read on schedule_types for select to authenticated
  using (app.is_active());
create policy schedule_types_write on schedule_types for all to authenticated
  using (app.has_perm('settings.manage'))
  with check (app.has_perm('settings.manage'));

-- ---------------------------------------------------------------------
-- 5. المجلدات والملفات
-- ---------------------------------------------------------------------
-- هذا هو البند الحرج: عضوة إدارة لا تفتح ملفات إدارة أخرى بلا تصريح.

create policy folders_read on folders for select to authenticated
  using (app.folder_access(id, 'view'));

create policy folders_write on folders for all to authenticated
  using (app.has_perm('folders.manage') or app.folder_access(id, 'manage'))
  with check (app.has_perm('folders.manage') or app.folder_access(id, 'manage'));

create policy folder_perms_read on folder_permissions for select to authenticated
  using (app.folder_access(folder_id, 'view'));

create policy folder_perms_write on folder_permissions for all to authenticated
  using (app.has_perm('folders.manage') or app.folder_access(folder_id, 'manage'))
  with check (app.has_perm('folders.manage') or app.folder_access(folder_id, 'manage'));

create policy files_read on files for select to authenticated
  using (app.folder_access(folder_id, 'view'));

create policy files_insert on files for insert to authenticated
  with check (
    app.folder_access(folder_id, 'upload')
    and uploaded_by = app.uid()
  );

create policy files_update on files for update to authenticated
  using (
    app.folder_access(folder_id, 'manage')
    or (uploaded_by = app.uid() and app.folder_access(folder_id, 'upload'))
  )
  with check (
    app.folder_access(folder_id, 'manage')
    or (uploaded_by = app.uid() and app.folder_access(folder_id, 'upload'))
  );

create policy files_delete on files for delete to authenticated
  using (app.has_perm('files.manage_all') or app.folder_access(folder_id, 'manage'));

create policy file_versions_read on file_versions for select to authenticated
  using (exists (
    select 1 from files f
    where f.id = file_versions.file_id and app.folder_access(f.folder_id, 'view')
  ));

create policy file_versions_insert on file_versions for insert to authenticated
  with check (
    exists (
      select 1 from files f
      where f.id = file_versions.file_id and app.folder_access(f.folder_id, 'upload')
    )
    and uploaded_by = app.uid()
  );

-- لا تعديل ولا حذف على النسخ: شرط قبول «عدم فقدان النسخ القديمة»
-- (غياب السياسة = منع تام، حتى لمن يملك system.admin)

-- ---------------------------------------------------------------------
-- 6. الدوائر
-- ---------------------------------------------------------------------

-- القرار في app.can_read_circle (دالة definer)، لا في سياسة تقرأ
-- circle_assistants — وإلا لتكوّنت حلقة مع سياسة ذلك الجدول.
create policy circles_read on circles for select to authenticated
  using (app.can_read_circle(id));

create policy circles_write on circles for all to authenticated
  using (app.has_perm('circles.manage'))
  with check (app.has_perm('circles.manage'));

create policy circle_assistants_read on circle_assistants for select to authenticated
  using (user_id = app.uid() or app.can_read_circle(circle_id));

create policy circle_assistants_write on circle_assistants for all to authenticated
  using (app.has_perm('circles.manage'))
  with check (app.has_perm('circles.manage'));

-- ---------------------------------------------------------------------
-- 7. التقارير
-- ---------------------------------------------------------------------

create policy reports_read on reports for select to authenticated
  using (
    app.is_active() and (
      author_id = app.uid()
      or app.has_perm('reports.view_all')
      or app.has_perm('reports.review')
      or (app.has_perm('reports.view_dept') and app.in_department(department_id))
    )
  );

-- الإنشاء: لإدارة تنتمي إليها فقط، وباسمها هي
create policy reports_insert on reports for insert to authenticated
  with check (
    app.has_perm('reports.create')
    and author_id = app.uid()
    and app.in_department(department_id)
    and status = 'draft'
  );

-- التعديل: الكاتبة ما دام مسودة أو معادًا للتعديل، أو من يملك الإدارة الكاملة.
-- تغيير الحالة لا يتم هنا بل عبر transition_report.
create policy reports_update on reports for update to authenticated
  using (
    (author_id = app.uid() and status in ('draft','needs_revision'))
    or app.has_perm('reports.manage_all')
  )
  with check (
    (author_id = app.uid() and status in ('draft','needs_revision'))
    or app.has_perm('reports.manage_all')
  );

create policy reports_delete on reports for delete to authenticated
  using (
    (author_id = app.uid() and status = 'draft')
    or app.has_perm('reports.manage_all')
  );

create policy report_attach_read on report_attachments for select to authenticated
  using (exists (select 1 from reports r where r.id = report_id));

create policy report_attach_write on report_attachments for all to authenticated
  using (exists (select 1 from reports r
                 where r.id = report_id
                   and (r.author_id = app.uid() or app.has_perm('reports.manage_all'))))
  with check (exists (select 1 from reports r
                 where r.id = report_id
                   and (r.author_id = app.uid() or app.has_perm('reports.manage_all'))));

create policy report_comments_read on report_comments for select to authenticated
  using (exists (select 1 from reports r where r.id = report_id));

create policy report_comments_insert on report_comments for insert to authenticated
  with check (
    author_id = app.uid()
    and exists (select 1 from reports r where r.id = report_id)
  );

create policy report_history_read on report_status_history for select to authenticated
  using (exists (select 1 from reports r where r.id = report_id));

-- التاريخ لا يُكتب ولا يُعدَّل من الواجهة: transition_report فقط

-- ---------------------------------------------------------------------
-- 8. الجداول والخطط
-- ---------------------------------------------------------------------

create policy schedules_read on schedules for select to authenticated
  using (
    app.is_active() and (
      app.has_perm('schedules.view_all') or app.in_department(department_id)
    )
  );

create policy schedules_write on schedules for all to authenticated
  using (
    app.has_perm('schedules.manage')
    and (app.has_perm('schedules.view_all') or app.in_department(department_id))
  )
  with check (
    app.has_perm('schedules.manage')
    and (app.has_perm('schedules.view_all') or app.in_department(department_id))
  );

create policy schedule_versions_read on schedule_versions for select to authenticated
  using (exists (select 1 from schedules s where s.id = schedule_id));

create policy schedule_versions_insert on schedule_versions for insert to authenticated
  with check (
    uploaded_by = app.uid()
    and exists (select 1 from schedules s where s.id = schedule_id)
  );

-- ---------------------------------------------------------------------
-- 9. المهام
-- ---------------------------------------------------------------------

create policy tasks_read on tasks for select to authenticated
  using (
    app.is_active() and (
      assignee_id = app.uid()
      or created_by = app.uid()
      or app.has_perm('tasks.view_all')
      or (app.has_perm('tasks.view_dept') and app.in_department(department_id))
    )
  );

create policy tasks_insert on tasks for insert to authenticated
  with check (
    app.has_perm('tasks.create')
    and created_by = app.uid()
    and (app.has_perm('tasks.view_all') or app.in_department(department_id))
  );

-- المكلّفة تحدّث الحالة؛ المنشئة ومن يملك المتابعة يحدّثان كل شيء
create policy tasks_update on tasks for update to authenticated
  using (
    assignee_id = app.uid()
    or created_by = app.uid()
    or app.has_perm('tasks.view_all')
    or (app.has_perm('tasks.view_dept') and app.manages_department(department_id))
  )
  with check (
    assignee_id = app.uid()
    or created_by = app.uid()
    or app.has_perm('tasks.view_all')
    or (app.has_perm('tasks.view_dept') and app.manages_department(department_id))
  );

create policy tasks_delete on tasks for delete to authenticated
  using (created_by = app.uid() or app.has_perm('tasks.view_all'));

create policy task_comments_read on task_comments for select to authenticated
  using (exists (select 1 from tasks t where t.id = task_id));

create policy task_comments_insert on task_comments for insert to authenticated
  with check (author_id = app.uid() and exists (select 1 from tasks t where t.id = task_id));

create policy task_attach_read on task_attachments for select to authenticated
  using (exists (select 1 from tasks t where t.id = task_id));

create policy task_attach_write on task_attachments for all to authenticated
  using (exists (select 1 from tasks t where t.id = task_id))
  with check (exists (select 1 from tasks t where t.id = task_id));

-- ---------------------------------------------------------------------
-- 10. الإعلانات والتعاميم
-- ---------------------------------------------------------------------

-- الاستهداف يُفحص في app.ann_targeted (دالة definer) لا بقراءة
-- announcement_targets من هنا، وإلا لتكوّنت حلقة مع سياسة ذلك الجدول.
create policy announcements_read on announcements for select to authenticated
  using (
    app.is_active() and (
      app.has_perm('announcements.publish')
      or author_id = app.uid()
      or (is_published and (target_all or app.ann_targeted(id)))
    )
  );

create policy announcements_write on announcements for all to authenticated
  using (app.has_perm('announcements.publish'))
  with check (app.has_perm('announcements.publish') and author_id = app.uid());

create policy ann_targets_read on announcement_targets for select to authenticated
  using (app.has_perm('announcements.publish') or app.ann_targeted(announcement_id));

create policy ann_targets_write on announcement_targets for all to authenticated
  using (app.has_perm('announcements.publish'))
  with check (app.has_perm('announcements.publish'));

-- تأكيد الاطلاع: كل عضوة تكتب صفها فقط، والناشرة ترى الجميع
create policy ann_reads_read on announcement_reads for select to authenticated
  using (user_id = app.uid() or app.has_perm('announcements.publish'));

create policy ann_reads_insert on announcement_reads for insert to authenticated
  with check (user_id = app.uid());

create policy ann_reads_update on announcement_reads for update to authenticated
  using (user_id = app.uid())
  with check (user_id = app.uid());

-- ---------------------------------------------------------------------
-- 11. الاجتماعات
-- ---------------------------------------------------------------------

-- كما في الدوائر: القرار في دالة definer، لا في سياسة تقرأ meeting_attendees.
create policy meetings_read on meetings for select to authenticated
  using (app.can_read_meeting(id));

create policy meetings_write on meetings for all to authenticated
  using (app.has_perm('meetings.manage'))
  with check (app.has_perm('meetings.manage') and created_by = app.uid());

create policy meeting_attendees_read on meeting_attendees for select to authenticated
  using (user_id = app.uid() or app.can_read_meeting(meeting_id));

create policy meeting_attendees_write on meeting_attendees for all to authenticated
  using (app.has_perm('meetings.manage'))
  with check (app.has_perm('meetings.manage'));

create policy meeting_attach_read on meeting_attachments for select to authenticated
  using (exists (select 1 from meetings m where m.id = meeting_id));
create policy meeting_attach_write on meeting_attachments for all to authenticated
  using (app.has_perm('meetings.manage'))
  with check (app.has_perm('meetings.manage'));

create policy meeting_tasks_read on meeting_tasks for select to authenticated
  using (exists (select 1 from meetings m where m.id = meeting_id));
create policy meeting_tasks_write on meeting_tasks for all to authenticated
  using (app.has_perm('meetings.manage'))
  with check (app.has_perm('meetings.manage'));

-- ---------------------------------------------------------------------
-- 12. الإشعارات
-- ---------------------------------------------------------------------
-- تُنشأ بالمحفزات (security definer). المستخدمة تقرأ إشعاراتها وتعلّمها مقروءة.

create policy notifications_read on notifications for select to authenticated
  using (user_id = app.uid());

create policy notifications_update on notifications for update to authenticated
  using (user_id = app.uid())
  with check (user_id = app.uid());

create policy notifications_delete on notifications for delete to authenticated
  using (user_id = app.uid());

-- ---------------------------------------------------------------------
-- 13. سجل العمليات — قراءة فقط، ولمن يملك الصلاحية
-- ---------------------------------------------------------------------

create policy audit_read on audit_log for select to authenticated
  using (app.has_perm('audit.view'));

-- لا سياسة insert/update/delete: السجل لا يُكتب ولا يُمسح من الواجهة إطلاقًا

-- ---------------------------------------------------------------------
-- 14. الإعدادات
-- ---------------------------------------------------------------------

create policy settings_read on settings for select to authenticated
  using (app.is_active());

create policy settings_write on settings for all to authenticated
  using (app.has_perm('settings.manage'))
  with check (app.has_perm('settings.manage'));
