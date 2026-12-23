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
