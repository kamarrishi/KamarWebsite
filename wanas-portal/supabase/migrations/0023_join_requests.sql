-- 0023 — طلبات الانضمام: من الموقع العام إلى البوابة
--
-- كانت كل طلبات الانضمام تصل رسائلَ واتساب على رقم واحد. والرسالة
-- تُقرأ أو لا تُقرأ، ولا يبقى منها أثرٌ يقول إن أحدًا طلب أصلًا، ولا
-- يُعرف كم طلبًا على أي دائرة.
--
-- وهذا الجدول يجعل الطلب سجلًّا: يُرى، ويُسنَد، ويُقفَل.

-- ---------------------------------------------------------------------
-- ١) الجدول
-- ---------------------------------------------------------------------

create table if not exists public.join_requests (
  id          uuid primary key default gen_random_uuid(),

  -- ما تكتبه الزائرة. والحدود مكتوبة في الجدول لا في الصفحة وحدها:
  -- الصفحة يمكن تجاوزها، والجدول لا.
  full_name   text not null check (length(btrim(full_name)) between 2 and 80),
  contact     text not null check (length(btrim(contact))   between 5 and 120),

  -- اسم الدائرة كما رأته الزائرة على الموقع، لا معرّفها.
  --
  -- فالموقع يعرض خمسين دائرة والبوابة فيها تسع وثلاثون: ليستا قائمةً
  -- واحدة. ولو رُبط الطلب بمعرّفٍ لسقط كل طلبٍ على دائرةٍ ليست في
  -- البوابة بعد، وهي أولى الدوائر بالانتباه لا آخرها.
  circle_name text not null check (length(btrim(circle_name)) between 2 and 160),

  -- السن اختياري: الدوائر مقسّمة بالأعمار، ومعرفته تضع الطالبة في
  -- موضعها الصحيح من أول مرة. ولا يُلزَم به أحد.
  age         int  check (age is null or age between 5 and 120),

  -- ولا حقل هنا لسبب الطلب ولا لحال الطالبة، ولن يُضاف.
  --
  -- فالبوابة نظامٌ إداري لا سجلٌّ نفسي، وهذا شرطٌ قام عليه النظام كلّه
  -- منذ أول يوم. وما تقوله المشاركة داخل الدائرة يبقى في الدائرة.

  status      text not null default 'new'
              check (status in ('new','assigned','contacted','joined','closed')),
  assigned_to uuid references public.profiles(id) on delete set null,
  note        text,                                  -- ملاحظة إدارية داخلية

  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

comment on table public.join_requests is
  'طلبات الانضمام الواردة من الموقع العام — سجلٌّ إداري، لا بيانات نفسية';

create index if not exists join_requests_status_idx  on public.join_requests (status, created_at desc);
create index if not exists join_requests_circle_idx  on public.join_requests (circle_name);

drop trigger if exists join_requests_touch on public.join_requests;
create trigger join_requests_touch before update on public.join_requests
  for each row execute function app.touch_updated_at();

-- ---------------------------------------------------------------------
-- ٢) الصلاحيات
-- ---------------------------------------------------------------------

insert into public.permissions (key, name_ar, category, description)
values ('join_requests.view', 'الاطّلاع على طلبات الانضمام', 'الدوائر',
        'رؤية الطلبات الواردة من الموقع العام وأسماء أصحابها ووسيلة التواصل')
on conflict (key) do nothing;

insert into public.permissions (key, name_ar, category, description)
values ('join_requests.manage', 'إدارة طلبات الانضمام', 'الدوائر',
        'إسناد الطلب إلى عضوة، وتغيير حالته، وكتابة ملاحظة إدارية عليه')
on conflict (key) do nothing;

-- وتُمنحان للمؤسِّسة وحدها ابتداءً، كما يفعل كل مفتاحٍ في هذا النظام.
--
-- وليس هذا تفضيلًا لها: لوحةُ الصلاحيات تعرض عمود المؤسِّسة معلَّمًا
-- ومقفلًا، على أن دورها يملك كل شيء. فإن لم تُمنح هنا كذبت اللوحة،
-- وامتنع عليها الوصول، ولم تجد في اللوحة خانةً تُصلح بها الأمر
-- لأن الخانة مقفلة. فالمنحُ هنا هو ما يجعل ما تعرضه اللوحة صدقًا.
--
-- وما عدا المؤسِّسة فيُمنح من اللوحة: القرار إداريٌّ يُتَّخذ في مكانه،
-- لا مخبوءٌ في هجرةٍ لا يقرؤها من يتّخذه.
--
-- وقد منحت كمار المفتاحين كذلك لدور «مدير إدارة الدوائر» في
-- 2026-12-25، وهما من يوزّعان الطلبات على الدوائر فعلًا. ولم يُكتب
-- ذلك المنح هنا سطرًا يُنفَّذ، بل خبرًا يُقرأ: فلو كُتب لعاد عند كل
-- إعادة بناءٍ للقاعدة، ونقض قرارًا قد تتّخذه اللوحة بعد حين بإلغائه.
-- وموضعُ الحقيقة في ذلك هو اللوحة، لا هذا الملف.
insert into public.role_permissions (role_id, permission_key)
select r.id, k.key
from public.roles r
cross join (values ('join_requests.view'), ('join_requests.manage')) as k(key)
where r.key = 'founder'
on conflict do nothing;

-- ---------------------------------------------------------------------
-- ٣) سياسات الوصول
-- ---------------------------------------------------------------------

alter table public.join_requests enable row level security;

-- الزائرة تكتب ولا تقرأ.
--
-- وهذا هو بيت القصيد: المفتاح العام منشورٌ في صفحةٍ يقرؤها كل أحد، فلو
-- مُنح anon حقَّ القراءة لصار بالإمكان سحب أسماء من طلبن الانضمام
-- وأرقامهنّ بسطرٍ واحد. فالكتابة وحدها، بلا قراءة ولا تعديل ولا حذف.
drop policy if exists join_requests_public_insert on public.join_requests;
create policy join_requests_public_insert on public.join_requests
  for insert to anon, authenticated
  with check (
    -- الحالة والإسناد والملاحظة شؤونٌ إدارية لا تُملى من الخارج.
    status = 'new' and assigned_to is null and note is null
  );

drop policy if exists join_requests_read on public.join_requests;
create policy join_requests_read on public.join_requests
  for select to authenticated
  using (app.has_perm('join_requests.view'));

drop policy if exists join_requests_write on public.join_requests;
create policy join_requests_write on public.join_requests
  for update to authenticated
  using (app.has_perm('join_requests.manage'))
  with check (app.has_perm('join_requests.manage'));

-- لا سياسة حذف عمدًا.
--
-- فالطلب أثرُ إنسانةٍ طرقت الباب، ولا ينبغي أن يُمحى لأن أحدًا رآه
-- مزعجًا. وللإهمال حالةٌ اسمها closed تكفي.

revoke all on public.join_requests from anon, authenticated;
grant insert on public.join_requests to anon, authenticated;
grant select, update on public.join_requests to authenticated;
