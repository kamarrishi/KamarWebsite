-- =====================================================================
-- ونس | بوابة الادارة الداخلية - RUN-ALL
-- =====================================================================
-- دمج آلي للملفات التالية بالترتيب:
--   0001_core.sql  0002_rbac.sql  0003_rls.sql  0005_seed.sql  0006_rpc.sql
--
-- ملف 0004_storage.sql غير مدمج عمدا: نفذيه وحده بعد هذا الملف.
-- لا تعدلي هنا. المصدر هو الملفات المفردة.
-- =====================================================================


-- ##################### 0001_core.sql #####################

-- =====================================================================
-- وَنَس | بوابة الإدارة الداخلية
-- 0001_core.sql — الأنواع والجداول والفهارس
-- =====================================================================
-- يُنفَّذ أولًا. لا يحتوي على أي سياسة وصول (انظر 0003_rls.sql).
-- =====================================================================

create schema if not exists app;

create extension if not exists "pgcrypto";
create extension if not exists "pg_trgm";   -- للبحث النصي السريع

-- ---------------------------------------------------------------------
-- 1. الأنواع المحصورة (جزء من منطق النظام، لا تُعدَّل إداريًا)
-- ---------------------------------------------------------------------

do $$ begin
  create type report_status as enum (
    'draft', 'submitted', 'in_review', 'needs_revision', 'approved', 'archived'
  );
exception when duplicate_object then null; end $$;

do $$ begin
  create type task_status as enum (
    'new', 'in_progress', 'blocked', 'completed'
  );
exception when duplicate_object then null; end $$;

do $$ begin
  create type circle_status as enum ('active', 'paused', 'archived');
exception when duplicate_object then null; end $$;

do $$ begin
  create type priority_level as enum ('low', 'normal', 'high', 'urgent');
exception when duplicate_object then null; end $$;

do $$ begin
  create type announcement_kind as enum (
    'circular', 'announcement', 'decision', 'instructions', 'meeting', 'update'
  );
exception when duplicate_object then null; end $$;

-- ---------------------------------------------------------------------
-- 2. الأدوار والصلاحيات
-- ---------------------------------------------------------------------

create table if not exists roles (
  id          uuid primary key default gen_random_uuid(),
  key         text unique not null,
  name_ar     text not null,
  description text,
  rank        int  not null default 100,   -- الأصغر = الأعلى سلطة
  is_system   boolean not null default false, -- لا يُحذف
  created_at  timestamptz not null default now()
);
comment on table roles is 'الأدوار الوظيفية — قابلة للإضافة والتعديل من اللوحة';

create table if not exists permissions (
  key         text primary key,
  name_ar     text not null,
  category    text not null,
  description text
);
comment on table permissions is 'مفاتيح الصلاحيات الذرّية — ثابتة، يضيفها المطور فقط';

create table if not exists role_permissions (
  role_id        uuid not null references roles(id) on delete cascade,
  permission_key text not null references permissions(key) on delete cascade,
  primary key (role_id, permission_key)
);

-- استثناءات فردية فوق الدور: granted=true منح، granted=false منع صريح
-- (يُنشأ بعد profiles؛ انظر القسم 4)


-- ---------------------------------------------------------------------
-- 3. الإدارات
-- ---------------------------------------------------------------------

create table if not exists departments (
  id          uuid primary key default gen_random_uuid(),
  code        text unique not null,         -- يُستخدم في مسار التخزين
  name_ar     text not null,
  description text,
  manager_id  uuid,                         -- FK يُضاف بعد profiles
  sort_order  int not null default 100,
  is_active   boolean not null default true,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
comment on table departments is 'إدارات وَنَس — تُضاف وتُحذف بلا تعديل كود';

-- ---------------------------------------------------------------------
-- 4. الملفات الشخصية
-- ---------------------------------------------------------------------

create table if not exists profiles (
  id            uuid primary key references auth.users(id) on delete cascade,
  full_name     text not null,
  email         text not null,
  phone         text,
  position_ar   text,                       -- المنصب الوظيفي
  role_id       uuid references roles(id) on delete restrict,
  department_id uuid references departments(id) on delete set null,
  avatar_path   text,
  is_active     boolean not null default true,
  must_change_password boolean not null default true,
  last_sign_in_at timestamptz,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
comment on table profiles is 'بيانات عضوات الفريق — مرتبطة 1:1 بـ auth.users';

alter table departments
  drop constraint if exists departments_manager_fk;
alter table departments
  add constraint departments_manager_fk
  foreign key (manager_id) references profiles(id) on delete set null;

-- استثناءات الصلاحيات الفردية — تشير إلى profiles لا إلى auth.users، حتى
-- تستطيع الواجهة ضمّ اسم العضوة في استعلام واحد.
create table if not exists user_permissions (
  user_id        uuid not null references profiles(id) on delete cascade,
  permission_key text not null references permissions(key) on delete cascade,
  granted        boolean not null default true,
  granted_by     uuid references profiles(id) on delete set null,
  note           text,
  created_at     timestamptz not null default now(),
  primary key (user_id, permission_key)
);

-- عضوية الإدارات (عضوة واحدة قد تنتمي لأكثر من إدارة)
create table if not exists department_members (
  department_id uuid not null references departments(id) on delete cascade,
  user_id       uuid not null references profiles(id) on delete cascade,
  is_manager    boolean not null default false,
  added_at      timestamptz not null default now(),
  primary key (department_id, user_id)
);

create index if not exists idx_dept_members_user on department_members(user_id);
create index if not exists idx_profiles_dept     on profiles(department_id);
create index if not exists idx_profiles_role     on profiles(role_id);

-- ---------------------------------------------------------------------
-- 5. الجداول المرجعية القابلة للتعديل إداريًا
-- ---------------------------------------------------------------------

create table if not exists report_types (
  id         uuid primary key default gen_random_uuid(),
  key        text unique not null,
  name_ar    text not null,
  department_id uuid references departments(id) on delete cascade, -- null = لكل الإدارات
  sort_order int not null default 100,
  is_active  boolean not null default true
);

create table if not exists schedule_types (
  id         uuid primary key default gen_random_uuid(),
  key        text unique not null,
  name_ar    text not null,
  sort_order int not null default 100,
  is_active  boolean not null default true
);

-- ---------------------------------------------------------------------
-- 6. المجلدات والملفات
-- ---------------------------------------------------------------------

create table if not exists folders (
  id            uuid primary key default gen_random_uuid(),
  name          text not null,
  parent_id     uuid references folders(id) on delete cascade,
  department_id uuid references departments(id) on delete cascade, -- null = عام
  description   text,
  is_system     boolean not null default false,
  created_by    uuid references profiles(id) on delete set null,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
create index if not exists idx_folders_parent on folders(parent_id);
create index if not exists idx_folders_dept   on folders(department_id);

-- صلاحيات المجلد: لدور أو لإدارة أو لمستخدمة بعينها
create table if not exists folder_permissions (
  id            uuid primary key default gen_random_uuid(),
  folder_id     uuid not null references folders(id) on delete cascade,
  role_id       uuid references roles(id) on delete cascade,
  department_id uuid references departments(id) on delete cascade,
  user_id       uuid references profiles(id) on delete cascade,
  can_view      boolean not null default true,
  can_upload    boolean not null default false,
  can_download  boolean not null default true,
  can_manage    boolean not null default false,
  constraint folder_perm_subject check (
    num_nonnulls(role_id, department_id, user_id) = 1
  )
);
create index if not exists idx_folder_perms_folder on folder_permissions(folder_id);

create table if not exists files (
  id            uuid primary key default gen_random_uuid(),
  folder_id     uuid not null references folders(id) on delete cascade,
  department_id uuid references departments(id) on delete set null,
  name          text not null,
  description   text,
  mime_type     text,
  current_version int not null default 1,
  size_bytes    bigint,
  uploaded_by   uuid references profiles(id) on delete set null,
  is_archived   boolean not null default false,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
create index if not exists idx_files_folder on files(folder_id);
create index if not exists idx_files_dept   on files(department_id);
create index if not exists idx_files_name   on files using gin (name gin_trgm_ops);

-- كل رفع جديد = صف جديد. لا تُحذف النسخ السابقة أبدًا.
create table if not exists file_versions (
  id           uuid primary key default gen_random_uuid(),
  file_id      uuid not null references files(id) on delete cascade,
  version_no   int not null,
  storage_path text not null,
  size_bytes   bigint,
  mime_type    text,
  note         text,
  uploaded_by  uuid references profiles(id) on delete set null,
  created_at   timestamptz not null default now(),
  unique (file_id, version_no)
);
create index if not exists idx_file_versions_file on file_versions(file_id);

-- ---------------------------------------------------------------------
-- 7. الدوائر
-- ---------------------------------------------------------------------

create table if not exists circles (
  id             uuid primary key default gen_random_uuid(),
  code           text unique not null,
  name_ar        text not null,
  description    text,
  topic          text,
  target_group   text,
  age_group      text,
  supervisor_id  uuid references profiles(id) on delete set null,
  department_id  uuid references departments(id) on delete set null,
  status         circle_status not null default 'active',
  meeting_time   text,
  sessions_done  int not null default 0,
  notes          text,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);
create index if not exists idx_circles_status on circles(status);
create index if not exists idx_circles_dept   on circles(department_id);

create table if not exists circle_assistants (
  circle_id uuid not null references circles(id) on delete cascade,
  user_id   uuid not null references profiles(id) on delete cascade,
  role_ar   text,
  primary key (circle_id, user_id)
);

-- ---------------------------------------------------------------------
-- 8. التقارير
-- ---------------------------------------------------------------------

create table if not exists reports (
  id              uuid primary key default gen_random_uuid(),
  title           text not null,
  department_id   uuid not null references departments(id) on delete restrict,
  author_id       uuid not null references profiles(id) on delete restrict,
  report_type_id  uuid references report_types(id) on delete set null,
  circle_id       uuid references circles(id) on delete set null,
  period_start    date,
  period_end      date,
  summary         text,
  details         text,
  achievements    text,
  challenges      text,
  recommendations text,
  status          report_status not null default 'draft',
  submitted_at    timestamptz,
  reviewer_id     uuid references profiles(id) on delete set null,
  reviewed_at     timestamptz,
  approver_id     uuid references profiles(id) on delete set null,
  approved_at     timestamptz,
  archived_at     timestamptz,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);
create index if not exists idx_reports_dept   on reports(department_id);
create index if not exists idx_reports_author on reports(author_id);
create index if not exists idx_reports_status on reports(status);
create index if not exists idx_reports_period on reports(period_start, period_end);
create index if not exists idx_reports_title  on reports using gin (title gin_trgm_ops);

create table if not exists report_attachments (
  report_id uuid not null references reports(id) on delete cascade,
  file_id   uuid not null references files(id) on delete cascade,
  primary key (report_id, file_id)
);

create table if not exists report_comments (
  id         uuid primary key default gen_random_uuid(),
  report_id  uuid not null references reports(id) on delete cascade,
  author_id  uuid not null references profiles(id) on delete cascade,
  body       text not null,
  created_at timestamptz not null default now()
);
create index if not exists idx_report_comments on report_comments(report_id);

create table if not exists report_status_history (
  id          uuid primary key default gen_random_uuid(),
  report_id   uuid not null references reports(id) on delete cascade,
  from_status report_status,
  to_status   report_status not null,
  actor_id    uuid references profiles(id) on delete set null,
  note        text,
  created_at  timestamptz not null default now()
);
create index if not exists idx_report_history on report_status_history(report_id);

-- ---------------------------------------------------------------------
-- 9. الجداول والخطط التشغيلية
-- ---------------------------------------------------------------------

create table if not exists schedules (
  id               uuid primary key default gen_random_uuid(),
  title            text not null,
  schedule_type_id uuid references schedule_types(id) on delete set null,
  department_id    uuid not null references departments(id) on delete cascade,
  period_label     text,                    -- "ديسمبر 2026" مثلًا
  period_start     date,
  period_end       date,
  description      text,
  current_version  int not null default 1,
  is_inline        boolean not null default false, -- جدول مُنشأ داخل الموقع
  inline_data      jsonb,                   -- {columns:[],rows:[[]]}
  created_by       uuid references profiles(id) on delete set null,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now()
);
create index if not exists idx_schedules_dept on schedules(department_id);

create table if not exists schedule_versions (
  id           uuid primary key default gen_random_uuid(),
  schedule_id  uuid not null references schedules(id) on delete cascade,
  version_no   int not null,
  storage_path text,
  inline_data  jsonb,
  note         text,
  uploaded_by  uuid references profiles(id) on delete set null,
  created_at   timestamptz not null default now(),
  unique (schedule_id, version_no)
);

-- ---------------------------------------------------------------------
-- 10. المهام والتكليفات
-- ---------------------------------------------------------------------

create table if not exists tasks (
  id            uuid primary key default gen_random_uuid(),
  title         text not null,
  description   text,
  department_id uuid references departments(id) on delete set null,
  assignee_id   uuid references profiles(id) on delete set null,
  created_by    uuid not null references profiles(id) on delete restrict,
  assigned_at   timestamptz not null default now(),
  due_date      date,
  priority      priority_level not null default 'normal',
  status        task_status not null default 'new',
  completed_at  timestamptz,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
create index if not exists idx_tasks_assignee on tasks(assignee_id);
create index if not exists idx_tasks_dept     on tasks(department_id);
create index if not exists idx_tasks_status   on tasks(status);
create index if not exists idx_tasks_due      on tasks(due_date);

-- "متأخرة" حالة محسوبة لا مخزّنة — حتى لا تتقادم
--
-- security_invoker = true ضروري ولا يُحذف: بدونه يعمل العرض بصلاحيات مالكه
-- (postgres)، فيتجاوز RLS على tasks تمامًا، ويصبح بابًا خلفيًا يقرأ منه أي
-- مستخدمة كل مهام المبادرة. مع هذا الخيار تُطبَّق سياسات tasks على كل من
-- يستعلم من العرض.
drop view if exists tasks_view;
create view tasks_view with (security_invoker = true) as
  select t.*,
         (t.status <> 'completed'
          and t.due_date is not null
          and t.due_date < current_date) as is_overdue
  from tasks t;

create table if not exists task_comments (
  id         uuid primary key default gen_random_uuid(),
  task_id    uuid not null references tasks(id) on delete cascade,
  author_id  uuid not null references profiles(id) on delete cascade,
  body       text not null,
  created_at timestamptz not null default now()
);
create index if not exists idx_task_comments on task_comments(task_id);

create table if not exists task_attachments (
  task_id uuid not null references tasks(id) on delete cascade,
  file_id uuid not null references files(id) on delete cascade,
  primary key (task_id, file_id)
);

-- ---------------------------------------------------------------------
-- 11. الإعلانات والتعاميم
-- ---------------------------------------------------------------------

create table if not exists announcements (
  id            uuid primary key default gen_random_uuid(),
  title         text not null,
  body          text not null,
  kind          announcement_kind not null default 'announcement',
  author_id     uuid not null references profiles(id) on delete restrict,
  is_published  boolean not null default false,
  published_at  timestamptz,
  requires_ack  boolean not null default false,
  target_all    boolean not null default true,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);

create table if not exists announcement_targets (
  announcement_id uuid not null references announcements(id) on delete cascade,
  department_id   uuid references departments(id) on delete cascade,
  role_id         uuid references roles(id) on delete cascade,
  constraint ann_target_subject check (num_nonnulls(department_id, role_id) = 1)
);
create index if not exists idx_ann_targets on announcement_targets(announcement_id);

create table if not exists announcement_reads (
  announcement_id uuid not null references announcements(id) on delete cascade,
  user_id         uuid not null references profiles(id) on delete cascade,
  read_at         timestamptz not null default now(),
  acknowledged    boolean not null default false,
  primary key (announcement_id, user_id)
);

-- ---------------------------------------------------------------------
-- 12. الاجتماعات
-- ---------------------------------------------------------------------

create table if not exists meetings (
  id            uuid primary key default gen_random_uuid(),
  title         text not null,
  meeting_date  timestamptz not null,
  department_id uuid references departments(id) on delete set null,
  agenda        text,
  decisions     text,
  minutes       text,
  created_by    uuid not null references profiles(id) on delete restrict,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
create index if not exists idx_meetings_date on meetings(meeting_date desc);

create table if not exists meeting_attendees (
  meeting_id uuid not null references meetings(id) on delete cascade,
  user_id    uuid not null references profiles(id) on delete cascade,
  attended   boolean not null default true,
  primary key (meeting_id, user_id)
);

create table if not exists meeting_attachments (
  meeting_id uuid not null references meetings(id) on delete cascade,
  file_id    uuid not null references files(id) on delete cascade,
  primary key (meeting_id, file_id)
);

-- ربط قرارات الاجتماع بالمهام التنفيذية
create table if not exists meeting_tasks (
  meeting_id uuid not null references meetings(id) on delete cascade,
  task_id    uuid not null references tasks(id) on delete cascade,
  primary key (meeting_id, task_id)
);

-- ---------------------------------------------------------------------
-- 13. الإشعارات
-- ---------------------------------------------------------------------

create table if not exists notifications (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references profiles(id) on delete cascade,
  kind        text not null,              -- report.submitted, task.assigned …
  title       text not null,
  body        text,
  entity_type text,
  entity_id   uuid,
  link        text,
  is_read     boolean not null default false,
  created_at  timestamptz not null default now()
);
create index if not exists idx_notif_user_unread
  on notifications(user_id, is_read, created_at desc);

-- ---------------------------------------------------------------------
-- 14. سجل العمليات
-- ---------------------------------------------------------------------

create table if not exists audit_log (
  id          bigserial primary key,
  actor_id    uuid references profiles(id) on delete set null,
  actor_name  text,                        -- لقطة الاسم وقت العملية
  action      text not null,               -- login, create, update, delete, upload, download, approve
  entity_type text,
  entity_id   uuid,
  summary     text,
  details     jsonb,
  created_at  timestamptz not null default now()
);
create index if not exists idx_audit_created on audit_log(created_at desc);
create index if not exists idx_audit_actor   on audit_log(actor_id, created_at desc);
create index if not exists idx_audit_entity  on audit_log(entity_type, entity_id);

-- ---------------------------------------------------------------------
-- 15. إعدادات النظام
-- ---------------------------------------------------------------------

create table if not exists settings (
  key         text primary key,
  value       jsonb not null,
  name_ar     text,
  description text,
  updated_by  uuid references profiles(id) on delete set null,
  updated_at  timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- 16. محفّز updated_at العام
-- ---------------------------------------------------------------------

create or replace function app.touch_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at := now();
  return new;
end $$;

do $$
declare t text;
begin
  foreach t in array array[
    'departments','profiles','folders','files','circles','reports',
    'schedules','tasks','announcements','meetings','settings'
  ] loop
    execute format(
      'drop trigger if exists trg_touch_%1$s on %1$I;
       create trigger trg_touch_%1$s before update on %1$I
       for each row execute function app.touch_updated_at();', t);
  end loop;
end $$;


-- ##################### 0002_rbac.sql #####################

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


-- ##################### 0003_rls.sql #####################

-- =====================================================================
-- وَنَس | بوابة الإدارة الداخلية
-- 0003_rls.sql — سياسات الوصول على مستوى الصف
-- =====================================================================
-- المبدأ: RLS مفعّل على كل جدول بلا استثناء، والافتراضي هو المنع.
-- من لم تسجّل دخولها (anon) لا تقرأ ولا تكتب صفًا واحدًا.
-- إخفاء الأزرار في الواجهة ليس حماية — الحماية هنا.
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


-- ##################### 0005_seed.sql #####################

-- =====================================================================
-- وَنَس | بوابة الإدارة الداخلية
-- 0005_seed.sql — الصلاحيات والأدوار والإدارات والأنواع
-- =====================================================================
-- بيانات تأسيسية للنظام نفسه، لا بيانات عمل. آمن لإعادة التنفيذ.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. مفاتيح الصلاحيات
-- ---------------------------------------------------------------------

insert into permissions (key, name_ar, category, description) values
  ('system.admin',          'صلاحية كاملة على النظام',        'النظام',      'تمنح كل الصلاحيات ضمنًا عبر الأدوار'),
  ('users.view',            'عرض كل أعضاء الفريق',            'المستخدمات',  null),
  ('users.manage',          'إدارة الحسابات وإيقافها',        'المستخدمات',  'إنشاء وتعديل وتفعيل وإيقاف'),
  ('roles.manage',          'إدارة الأدوار والصلاحيات',       'المستخدمات',  null),
  ('departments.view_own',  'عرض إدارتي',                     'الإدارات',    null),
  ('departments.view_all',  'عرض كل الإدارات',                'الإدارات',    null),
  ('departments.manage',    'إضافة وتعديل وحذف الإدارات',     'الإدارات',    null),
  ('reports.create',        'رفع التقارير',                   'التقارير',    null),
  ('reports.view_dept',     'عرض تقارير إدارتي',              'التقارير',    null),
  ('reports.view_all',      'عرض كل التقارير',                'التقارير',    null),
  ('reports.review',        'مراجعة التقارير وإعادتها',       'التقارير',    null),
  ('reports.approve',       'اعتماد التقارير',                'التقارير',    null),
  ('reports.archive',       'أرشفة التقارير',                 'التقارير',    null),
  ('reports.manage_all',    'تعديل وحذف أي تقرير',            'التقارير',    null),
  ('files.upload',          'رفع الملفات',                    'الملفات',     null),
  ('files.manage_all',      'إدارة كل الملفات والمجلدات',     'الملفات',     'يتجاوز صلاحيات المجلد'),
  ('folders.manage',        'إنشاء المجلدات وتحديد صلاحياتها','الملفات',     null),
  ('schedules.view_all',    'عرض كل الجداول',                 'الجداول',     null),
  ('schedules.manage',      'رفع وتحديث الجداول',             'الجداول',     null),
  ('circles.view_all',      'عرض كل الدوائر',                 'الدوائر',     null),
  ('circles.manage',        'إضافة وتعديل الدوائر',           'الدوائر',     null),
  ('tasks.create',          'إنشاء المهام والتكليف بها',      'المهام',      null),
  ('tasks.view_dept',       'متابعة مهام إدارتي',             'المهام',      null),
  ('tasks.view_all',        'متابعة كل المهام',               'المهام',      null),
  ('announcements.publish', 'نشر التعاميم والإعلانات',        'التواصل',     null),
  ('meetings.view_dept',    'عرض اجتماعات إدارتي',            'التواصل',     null),
  ('meetings.view_all',     'عرض كل الاجتماعات',              'التواصل',     null),
  ('meetings.manage',       'توثيق الاجتماعات ومحاضرها',      'التواصل',     null),
  ('stats.view',            'عرض إحصائيات إدارتي',            'الإحصائيات',  null),
  ('stats.view_all',        'عرض إحصائيات المبادرة كاملة',    'الإحصائيات',  null),
  ('audit.view',            'الاطلاع على سجل العمليات',       'النظام',      null),
  ('settings.manage',       'إعدادات النظام والنسخ الاحتياطي','النظام',      null)
on conflict (key) do update set
  name_ar = excluded.name_ar,
  category = excluded.category,
  description = excluded.description;

-- ---------------------------------------------------------------------
-- 2. الأدوار
-- ---------------------------------------------------------------------

insert into roles (key, name_ar, description, rank, is_system) values
  ('founder',             'المؤسسة والمشرفة الرئيسية', 'صلاحية كاملة على جميع أقسام النظام', 1,  true),
  ('deputy',              'نائب المؤسسة',              'متابعة الإدارات والتقارير والمهام',  10, true),
  ('circles_manager',     'مدير إدارة الدوائر',        'إدارة الدوائر والجداول والمشرفات',   20, false),
  ('specialists_officer', 'مسؤولة الأخصائيات والمشرفات','متابعة الأخصائيات والتقييمات',      20, false),
  ('social_officer',      'مسؤولة السوشيال ميديا',     'خطط المحتوى وجداول النشر',           20, false),
  ('dept_officer',        'مسؤولة إدارة',              'مساحة إدارتها: ملفات وتقارير وجداول',30, false),
  ('member',              'مشرفة أو عضوة فريق',        'المهام والملفات المخصصة لها فقط',    50, true)
on conflict (key) do update set
  name_ar = excluded.name_ar,
  description = excluded.description,
  rank = excluded.rank;

-- ---------------------------------------------------------------------
-- 3. ربط الأدوار بالصلاحيات
-- ---------------------------------------------------------------------
-- هذه نقطة البداية فقط — تُعدَّل بالكامل من صفحة إدارة الصلاحيات.
--
-- تحذير كان لا بد من معالجته: النسخة الأولى من هذا الملف كانت تحذف صلاحيات
-- الأدوار ثم تعيد كتابتها. فلو أُعيد تنفيذ الملف بعد أشهر — لتحديث مفاتيح
-- جديدة مثلًا — لمحا كل تخصيص أجرته المؤسسة من اللوحة بلا إنذار.
-- الآن: الأدوار الافتراضية تُبذَر مرة واحدة فقط (إن لم يكن لها أي صلاحية)،
-- بينما تُضمَن صلاحيات المؤسسة دائمًا حتى تشمل أي مفتاح جديد.

-- المؤسسة: كل شيء، دائمًا وبلا حذف — إضافة فقط لما ينقص
insert into role_permissions (role_id, permission_key)
select r.id, p.key
from roles r, permissions p
where r.key = 'founder'
on conflict (role_id, permission_key) do nothing;

-- بقية الأدوار: البذر مرة واحدة فقط، ثم تُترك للوحة
do $$
begin
  if exists (
    select 1 from role_permissions rp
    join roles r on r.id = rp.role_id
    where r.key <> 'founder'
  ) then
    raise notice 'صلاحيات الأدوار مضبوطة سلفًا — لم يُمس شيء (التعديل من لوحة الصلاحيات).';
    return;
  end if;

-- نائب المؤسسة: قراءة شاملة ومتابعة، بلا إدارة حسابات ولا إعدادات
insert into role_permissions (role_id, permission_key)
select r.id, k from roles r,
  unnest(array[
    'users.view','departments.view_own','departments.view_all',
    'reports.create','reports.view_dept','reports.view_all','reports.review',
    'files.upload','schedules.view_all','circles.view_all',
    'tasks.create','tasks.view_dept','tasks.view_all',
    'meetings.view_dept','meetings.view_all','meetings.manage',
    'announcements.publish','stats.view','stats.view_all','audit.view'
  ]) as k
where r.key = 'deputy';

-- مدير إدارة الدوائر
insert into role_permissions (role_id, permission_key)
select r.id, k from roles r,
  unnest(array[
    'users.view','departments.view_own',
    'reports.create','reports.view_dept',
    'files.upload','folders.manage',
    'schedules.manage','schedules.view_all',
    'circles.view_all','circles.manage',
    'tasks.create','tasks.view_dept',
    'meetings.view_dept','stats.view'
  ]) as k
where r.key = 'circles_manager';

-- مسؤولة الأخصائيات والمشرفات
insert into role_permissions (role_id, permission_key)
select r.id, k from roles r,
  unnest(array[
    'users.view','departments.view_own',
    'reports.create','reports.view_dept','reports.review',
    'files.upload','folders.manage',
    'schedules.manage','circles.view_all',
    'tasks.create','tasks.view_dept',
    'meetings.view_dept','stats.view'
  ]) as k
where r.key = 'specialists_officer';

-- مسؤولة السوشيال ميديا
insert into role_permissions (role_id, permission_key)
select r.id, k from roles r,
  unnest(array[
    'departments.view_own',
    'reports.create','reports.view_dept',
    'files.upload','folders.manage','schedules.manage',
    'tasks.create','tasks.view_dept','stats.view'
  ]) as k
where r.key = 'social_officer';

-- مسؤولة إدارة أخرى
insert into role_permissions (role_id, permission_key)
select r.id, k from roles r,
  unnest(array[
    'departments.view_own',
    'reports.create','reports.view_dept',
    'files.upload','schedules.manage',
    'tasks.create','tasks.view_dept','stats.view'
  ]) as k
where r.key = 'dept_officer';

-- عضوة الفريق: المخصص لها فقط
insert into role_permissions (role_id, permission_key)
select r.id, k from roles r,
  unnest(array[
    'departments.view_own','reports.create','files.upload'
  ]) as k
where r.key = 'member';

  raise notice 'بُذرت صلاحيات الأدوار الافتراضية.';
end $$;

-- ---------------------------------------------------------------------
-- 4. الإدارات
-- ---------------------------------------------------------------------

insert into departments (code, name_ar, description, sort_order) values
  ('exec',        'الإدارة العليا',            'الإشراف العام واتخاذ القرار',           10),
  ('circles',     'إدارة الدوائر',             'تشغيل دوائر وَنَس ومتابعتها',           20),
  ('specialists', 'إدارة الأخصائيات والمشرفات','متابعة الأخصائيات والمشرفات وتقييمهن',  30),
  ('volunteers',  'إدارة المتطوعات',           'استقبال المتطوعات وتنظيم مشاركتهن',     40),
  ('social',      'إدارة السوشيال ميديا',      'المحتوى والنشر والتواصل الرقمي',        50),
  ('resources',   'إدارة الموارد والتنظيم',    'الموارد واللوائح والتنظيم الإداري',     60),
  ('quality',     'إدارة الجودة والمتابعة',    'متابعة الأداء وجودة العمل',             70)
on conflict (code) do update set
  name_ar = excluded.name_ar,
  description = excluded.description,
  sort_order = excluded.sort_order;

-- ---------------------------------------------------------------------
-- 5. أنواع التقارير
-- ---------------------------------------------------------------------

insert into report_types (key, name_ar, sort_order) values
  ('daily',        'التقرير اليومي',            10),
  ('weekly',       'التقرير الأسبوعي',          20),
  ('monthly',      'التقرير الشهري',            30),
  ('achievements', 'تقرير إنجازات الإدارة',     40),
  ('tasks',        'تقرير متابعة المهام',       50),
  ('issues',       'تقرير المشكلات والتحديات',  60),
  ('performance',  'تقرير تقييم الأداء',        70),
  ('meetings',     'تقرير الاجتماعات واللقاءات',80)
on conflict (key) do update set name_ar = excluded.name_ar;

-- ---------------------------------------------------------------------
-- 6. أنواع الجداول
-- ---------------------------------------------------------------------

insert into schedule_types (key, name_ar, sort_order) values
  ('circles',      'جدول الدوائر',              10),
  ('weekly_meets', 'جدول اللقاءات الأسبوعية',   20),
  ('supervision',  'جدول الإشراف',              30),
  ('specialists',  'جدول الأخصائيات والمشرفات', 40),
  ('admin_tasks',  'جدول المهام الإدارية',      50),
  ('meetings',     'جدول الاجتماعات',           60),
  ('events',       'جدول الفعاليات',            70),
  ('monthly_plan', 'خطة العمل الشهرية',         80),
  ('annual_plan',  'الخطة التشغيلية السنوية',   90)
on conflict (key) do update set name_ar = excluded.name_ar;

-- ---------------------------------------------------------------------
-- 7. مجلدات المكتبة الأساسية
-- ---------------------------------------------------------------------
-- مجلد جذر لكل إدارة + مجلدات عامة. is_system يمنع حذفها.

insert into folders (name, department_id, is_system, description)
select 'ملفات ' || d.name_ar, d.id, true, 'المجلد الرئيسي لـ' || d.name_ar
from departments d
where not exists (
  select 1 from folders f where f.department_id = d.id and f.parent_id is null
);

insert into folders (name, department_id, is_system, description)
select v.name, null, true, v.descr
from (values
  ('اللوائح والسياسات',  'اللوائح المعتمدة وسياسات العمل'),
  ('النماذج الإدارية',   'نماذج التقارير والطلبات'),
  ('الخطط التشغيلية',    'الخطط السنوية والشهرية'),
  ('التقارير المؤرشفة',  'التقارير المعتمدة والمؤرشفة')
) as v(name, descr)
where not exists (select 1 from folders f where f.name = v.name and f.department_id is null);

-- صلاحيات المجلدات العامة: الجميع يشاهد ويحمّل، والإدارة العليا تدير
insert into folder_permissions (folder_id, role_id, can_view, can_upload, can_download, can_manage)
select f.id, r.id, true, false, true, false
from folders f, roles r
where f.department_id is null and f.is_system
  and r.key in ('deputy','circles_manager','specialists_officer','social_officer','dept_officer','member')
  and not exists (
    select 1 from folder_permissions fp where fp.folder_id = f.id and fp.role_id = r.id
  );

-- ---------------------------------------------------------------------
-- 8. إعدادات النظام
-- ---------------------------------------------------------------------

insert into settings (key, value, name_ar, description) values
  ('org.name',        '"وَنَس | بوابة الإدارة الداخلية"'::jsonb, 'اسم النظام', null),
  ('org.tagline',     '"رفيقة النفس في وحدتها"'::jsonb,          'الشعار',     null),
  ('files.max_mb',    '25'::jsonb,              'الحد الأقصى لحجم الملف (ميجابايت)', 'يجب أن يطابق حد الحاوية في 0004'),
  ('reports.remind_days', '3'::jsonb,           'التذكير قبل موعد التسليم بأيام',    null),
  ('backup.last_run', 'null'::jsonb,            'آخر نسخة احتياطية يدوية',           null)
on conflict (key) do nothing;


-- ##################### 0006_rpc.sql #####################

-- =====================================================================
-- وَنَس | بوابة الإدارة الداخلية
-- 0006_rpc.sql — الدوال التي تستدعيها الواجهة
-- =====================================================================

-- التحقق من صلاحية المستدعية. تستخدمها Edge Function قبل أي عملية حساسة،
-- وتستخدمها الواجهة لرسم القوائم. الواجهة ليست حماية — السياسات هي الحماية.
create or replace function public.caller_has_perm(perm text)
returns boolean language sql stable security definer set search_path = '' as $$
  select app.has_perm(perm);
$$;

-- جلسة المستخدمة كاملة في طلب واحد: ملفها، دورها، صلاحياتها، إداراتها
create or replace function public.my_session()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_profile jsonb;
  v_perms text[];
  v_depts jsonb;
begin
  select to_jsonb(p) || jsonb_build_object(
           'role_key', r.key,
           'role_name', r.name_ar,
           'department_name', d.name_ar,
           'department_code', d.code
         )
    into v_profile
  from public.profiles p
  left join public.roles r on r.id = p.role_id
  left join public.departments d on d.id = p.department_id
  where p.id = auth.uid();

  if v_profile is null then
    return jsonb_build_object('authenticated', false);
  end if;

  if (v_profile->>'is_active')::boolean is not true then
    return jsonb_build_object(
      'authenticated', true,
      'is_active', false,
      'reason', 'الحساب موقوف. راجعي الإدارة.'
    );
  end if;

  -- الصلاحيات الفعلية: صلاحيات الدور، ناقص الممنوع فرديًا، زائد الممنوح فرديًا
  select array_agg(distinct k) into v_perms from (
    select rp.permission_key as k
    from public.role_permissions rp
    join public.profiles p on p.role_id = rp.role_id
    where p.id = auth.uid()
      and not exists (
        select 1 from public.user_permissions up
        where up.user_id = auth.uid()
          and up.permission_key = rp.permission_key
          and not up.granted
      )
    union
    select up.permission_key
    from public.user_permissions up
    where up.user_id = auth.uid() and up.granted
  ) s;

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', d.id, 'code', d.code, 'name_ar', d.name_ar,
           'is_manager', (d.manager_id = auth.uid())
         ) order by d.sort_order), '[]'::jsonb)
    into v_depts
  from public.departments d
  where d.id in (select app.my_departments());

  return jsonb_build_object(
    'authenticated', true,
    'is_active', true,
    'profile', v_profile,
    'permissions', coalesce(to_jsonb(v_perms), '[]'::jsonb),
    'departments', v_depts
  );
end $$;

-- نبضة التحقق الدوري: هل ما زال الحساب مفعّلًا؟
create or replace function public.session_still_valid()
returns boolean language sql stable security definer set search_path = '' as $$
  select app.is_active();
$$;

-- تعليم الإشعارات مقروءة
create or replace function public.mark_notifications_read(p_ids uuid[] default null)
returns int language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  update public.notifications
     set is_read = true
   where user_id = auth.uid()
     and not is_read
     and (p_ids is null or id = any(p_ids));
  get diagnostics n = row_count;
  return n;
end $$;

-- تسجيل عملية من الواجهة (دخول، تحميل ملف …)
create or replace function public.log_action(
  p_action text,
  p_entity_type text default null,
  p_entity_id uuid default null,
  p_summary text default null,
  p_details jsonb default null
) returns void language sql security definer set search_path = '' as $$
  select app.log(p_action, p_entity_type, p_entity_id, p_summary, p_details);
$$;

-- تحديث وقت آخر دخول
create or replace function public.touch_last_sign_in()
returns void language sql security definer set search_path = '' as $$
  update public.profiles set last_sign_in_at = now() where id = auth.uid();
$$;

-- ---------------------------------------------------------------------
-- الصلاحيات على الدوال: لا شيء لـ anon
-- ---------------------------------------------------------------------

do $$
declare f text;
begin
  foreach f in array array[
    'public.caller_has_perm(text)',
    'public.my_session()',
    'public.session_still_valid()',
    'public.mark_notifications_read(uuid[])',
    'public.log_action(text,text,uuid,text,jsonb)',
    'public.touch_last_sign_in()',
    'public.dashboard_stats(date,date)',
    'public.transition_report(uuid,public.report_status,text)'
  ] loop
    execute format('revoke all on function %s from public, anon;', f);
    execute format('grant execute on function %s to authenticated;', f);
  end loop;
end $$;
