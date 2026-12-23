-- =====================================================================
-- وَنَس | بوابة الإدارة الداخلية
-- 0008_write_policies.sql — إصلاح أمني: سياسات «for all» تُوسّع القراءة
-- =====================================================================
-- يُنفَّذ بعد 0007، وبعد أي إعادة تنفيذ لـ 0003.
--
-- كشفه اختبار المرحلة الثانية باختراق مباشر من المتصفح، لا بالمراجعة.
-- =====================================================================
--
-- ما حدث:
--   مسؤولة السوشيال ميديا تملك folders.manage (لتدير مجلدات إدارتها).
--   وسياسة الكتابة على المجلدات كانت:
--
--     create policy folders_write on folders FOR ALL
--       using (app.has_perm('folders.manage') or app.folder_access(id,'manage'));
--
--   و FOR ALL في PostgreSQL تشمل SELECT أيضًا. والسياسات المسموحة تُجمع
--   بـ OR. فصارت هذه السياسة تمنحها قراءة **كل** صفوف المجلدات، متجاوزةً
--   folders_read الضيقة. وقد قرأت فعلًا صف «ملفات إدارة الدوائر».
--
--   والأثر عام: 22 سياسة في 0003 معرّفة FOR ALL، وكلٌّ منها تُوسّع القراءة
--   لمن يملك صلاحية الكتابة المقابلة — حتى حيث كانت القراءة مقصودة أضيق.
--
-- الإصلاحان:
--   1. فصل كل سياسة FOR ALL إلى insert و update و delete. فلا تحكم SELECT
--      إلا سياسات القراءة وحدها. (القسم 3)
--   2. folders.manage صلاحية **ضمن نطاقك**، لا مفتاح عام. (القسمان 1 و2)
-- =====================================================================


-- ---------------------------------------------------------------------
-- 1. حقوق المجلد في موضع واحد
-- ---------------------------------------------------------------------
-- تُحسب الحقوق الأربعة مرة واحدة، فيستحيل أن يتسرّب حق من باب ونُغلق الآخر.
-- وهي أيضًا ما يفسّر لماذا لا يُعاد تعريف folders.manage في كل سياسة.

create or replace function app.folder_rights(folder uuid)
returns table (can_view boolean, can_upload boolean, can_download boolean, can_manage boolean)
language sql stable security definer set search_path = '' as $$
  with chain as (
    select c as id from app.folder_chain(folder) c
  ),
  expl as (
    select
      bool_or(fp.can_view)     as v,
      bool_or(fp.can_upload)   as u,
      bool_or(fp.can_download) as d,
      bool_or(fp.can_manage)   as m
    from public.folder_permissions fp
    join public.profiles p on p.id = auth.uid()
    where fp.folder_id in (select id from chain)
      and (
            fp.user_id = p.id
         or fp.role_id = p.role_id
         or fp.department_id in (select app.my_departments())
      )
  ),
  dept as (
    select
      bool_or(app.manages_department(f.department_id))                as mgr,
      bool_or(f.department_id in (select app.my_departments()))       as mine
    from public.folders f
    where f.id in (select id from chain)
      and f.department_id is not null
  ),
  base as (
    select
      coalesce((select v   from expl), false) as ev,
      coalesce((select u   from expl), false) as eu,
      coalesce((select d   from expl), false) as ed,
      coalesce((select m   from expl), false) as em,
      coalesce((select mgr from dept), false) as mgr,
      coalesce((select mine from dept), false) as mine,
      app.has_perm('files.manage_all') as all_files,
      app.has_perm('files.upload')     as may_upload,
      app.has_perm('folders.manage')   as may_manage,
      app.is_active()                  as active
  ),
  seen as (
    select *, (all_files or ev or mgr or mine) as visible from base
  )
  select
    active and visible                                        as can_view,
    active and (all_files or eu or mgr or (mine and may_upload)) as can_upload,
    active and (all_files or ed or mgr or mine)               as can_download,
    -- folders.manage لا تعمل إلا داخل مجلدات إدارة تنتمي إليها.
    -- المجلدات العامة (بلا إدارة) تحتاج files.manage_all أو استثناءً صريحًا،
    -- وإلا لصارت مسؤولة إدارة واحدة تتحكم في لوائح المبادرة كلها.
    active and (all_files or em or mgr or (may_manage and mine)) as can_manage
  from seen;
$$;

comment on function app.folder_rights is
  'حقوق المجلد الأربعة دفعة واحدة — folders.manage مقيّدة بما تراه المستخدمة';


create or replace function app.folder_access(folder uuid, what text)
returns boolean language sql stable security definer set search_path = '' as $$
  select folder is not null and coalesce((
    select case what
             when 'view'     then r.can_view
             when 'upload'   then r.can_upload
             when 'download' then r.can_download
             when 'manage'   then r.can_manage
             else false
           end
    from app.folder_rights(folder) r
  ), false);
$$;


-- ---------------------------------------------------------------------
-- 2. سياسات المجلدات بلا المفتاح العام
-- ---------------------------------------------------------------------
-- كان الطرف `app.has_perm('folders.manage') or …` يجعل الصلاحية عامة مهما
-- ضاق نطاق المستخدمة. الآن القرار كله داخل folder_access.

drop policy if exists folders_write on public.folders;
create policy folders_write on public.folders for all to authenticated
  using (app.folder_access(id, 'manage'))
  with check (app.folder_access(id, 'manage'));

drop policy if exists folder_perms_write on public.folder_permissions;
create policy folder_perms_write on public.folder_permissions for all to authenticated
  using (app.folder_access(folder_id, 'manage'))
  with check (app.folder_access(folder_id, 'manage'));


-- ---------------------------------------------------------------------
-- 3. فصل كل سياسة FOR ALL
-- ---------------------------------------------------------------------
-- يُقرأ التعريف القائم من الكتالوج ويُعاد بناؤه ثلاث سياسات، فلا يوجد نقل
-- يدوي يمكن أن يخطئ، ويشمل أي سياسة FOR ALL تُضاف مستقبلًا بإعادة تنفيذ
-- هذا الملف.
--
-- insert: with_check وحده. update: الاثنان. delete: using وحده.

do $$
declare
  r record;
  n int := 0;
begin
  for r in
    select tablename, policyname, qual, with_check
    from pg_policies
    where schemaname = 'public' and cmd = 'ALL'
    order by tablename, policyname
  loop
    execute format('drop policy %I on public.%I', r.policyname, r.tablename);

    -- إعادة التنفيذ آمنة: القسم 2 يعيد إنشاء سياسات FOR ALL، فلا بد من
    -- إزالة نواتج التشغيل السابق قبل إعادة بنائها.
    execute format('drop policy if exists %I on public.%I',
                   left(r.policyname, 55) || '_ins', r.tablename);
    execute format('drop policy if exists %I on public.%I',
                   left(r.policyname, 55) || '_upd', r.tablename);
    execute format('drop policy if exists %I on public.%I',
                   left(r.policyname, 55) || '_del', r.tablename);

    execute format(
      'create policy %I on public.%I for insert to authenticated with check (%s)',
      left(r.policyname, 55) || '_ins', r.tablename,
      coalesce(r.with_check, r.qual, 'true'));

    execute format(
      'create policy %I on public.%I for update to authenticated using (%s) with check (%s)',
      left(r.policyname, 55) || '_upd', r.tablename,
      coalesce(r.qual, 'true'), coalesce(r.with_check, r.qual, 'true'));

    execute format(
      'create policy %I on public.%I for delete to authenticated using (%s)',
      left(r.policyname, 55) || '_del', r.tablename,
      coalesce(r.qual, 'true'));

    n := n + 1;
  end loop;

  raise notice 'فُصلت % سياسة FOR ALL إلى insert/update/delete', n;
end $$;


-- ---------------------------------------------------------------------
-- 4. إنشاء المجلد — بنطاق صريح
-- ---------------------------------------------------------------------

create or replace function public.create_folder(
  p_name          text,
  p_parent_id     uuid default null,
  p_department_id uuid default null,
  p_description   text default null
) returns public.folders
language plpgsql security definer set search_path = '' as $$
declare
  v_parent public.folders;
  v_dept   uuid := p_department_id;
  v_row    public.folders;
begin
  if coalesce(btrim(p_name), '') = '' then
    raise exception 'اسم المجلد مطلوب' using errcode = '22023';
  end if;

  if p_parent_id is not null then
    select * into v_parent from public.folders where id = p_parent_id;
    if not found then
      raise exception 'المجلد الأب غير موجود' using errcode = 'P0002';
    end if;

    -- المجلد الفرعي يتبع إدارة أبيه دائمًا
    v_dept := v_parent.department_id;

    -- وإدارة الأب هي الشرط الوحيد. لا مفتاح عام يتجاوزها.
    if not app.folder_access(p_parent_id, 'manage') then
      raise exception 'لا تملكين صلاحية إنشاء مجلد داخل هذا المجلد'
        using errcode = '42501';
    end if;

  else
    -- مجلد رئيسي: عمل إداري
    if v_dept is not null then
      if not (app.manages_department(v_dept) or app.has_perm('files.manage_all')) then
        raise exception 'إنشاء مجلد رئيسي لهذه الإدارة يحتاج إدارتها'
          using errcode = '42501';
      end if;
    elsif not app.has_perm('files.manage_all') then
      raise exception 'إنشاء مجلد عام يحتاج صلاحية إدارة كل الملفات'
        using errcode = '42501';
    end if;
  end if;

  insert into public.folders (name, parent_id, department_id, description, created_by)
  values (btrim(p_name), p_parent_id, v_dept,
          nullif(btrim(coalesce(p_description, '')), ''), auth.uid())
  returning * into v_row;

  perform app.log('folder.create', 'folders', v_row.id, v_row.name,
                  jsonb_build_object('parent_id', p_parent_id, 'department_id', v_dept));
  return v_row;
end $$;

revoke all on function public.create_folder(text,uuid,uuid,text) from public, anon;
grant execute on function public.create_folder(text,uuid,uuid,text) to authenticated;
