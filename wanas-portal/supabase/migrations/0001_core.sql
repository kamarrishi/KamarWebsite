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
