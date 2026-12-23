-- =====================================================================
-- وَنَس | بوابة الإدارة الداخلية
-- 0007_files.sql — المرحلة الثانية: مكتبة الملفات والمجلدات والإصدارات
-- =====================================================================
-- يُنفَّذ بعد 0001…0006.
--
-- ثلاث إضافات:
--   1. وراثة صلاحيات المجلدات من الأب إلى الأبناء.
--   2. صلاحية مديرة الإدارة على مجلدات إدارتها.
--   3. دالة رفع واحدة تضمن ألا يُفقد إصدار أبدًا.
-- =====================================================================


-- ---------------------------------------------------------------------
-- 1. سلسلة المجلد: هو وكل آبائه
-- ---------------------------------------------------------------------
-- بدون هذا، المجلد الفرعي لا يرث شيئًا: تُضبط الصلاحية على مجلد الإدارة
-- فلا يراها أي مجلد بداخله، فتضطر الإدارة لضبط كل مجلد فرعي يدويًا.
--
-- الوراثة تُضيف ولا تُقيّد: صف صريح على المجلد الفرعي يمنح صلاحية أوسع،
-- ولا يسحب ما ورثه. القيد يكون بعدم المنح من الأصل.

create or replace function app.folder_chain(folder uuid)
returns setof uuid language sql stable security definer set search_path = '' as $$
  with recursive up as (
    select f.id, f.parent_id, 1 as depth
      from public.folders f
     where f.id = folder
    union all
    select p.id, p.parent_id, up.depth + 1
      from public.folders p
      join up on p.id = up.parent_id
     where up.depth < 20          -- حارس ضد دورة في البيانات
  )
  select id from up;
$$;

comment on function app.folder_chain is
  'المجلد وكل آبائه حتى الجذر — أساس وراثة الصلاحيات';


-- ---------------------------------------------------------------------
-- 2. صلاحية المجلد — نسخة المرحلة الثانية
-- ---------------------------------------------------------------------
-- ما تغيّر عن 0002:
--   • تُفحص الصلاحيات على المجلد وكل آبائه (وراثة).
--   • مديرة الإدارة تدير مجلدات إدارتها كاملةً.
--   • من تملك files.upload ترفع في مجلدات إدارتها.
--
-- ما لم يتغيّر: الحساب الموقوف لا يمر، وعضوة إدارة أخرى لا ترى شيئًا.

create or replace function app.folder_access(folder uuid, what text)
returns boolean language sql stable security definer set search_path = '' as $$
  select app.is_active() and folder is not null and (

    app.has_perm('files.manage_all')

    -- استثناء صريح على المجلد أو على أحد آبائه
    or exists (
      select 1
      from public.folder_permissions fp
      join public.profiles p on p.id = auth.uid()
      where fp.folder_id in (select app.folder_chain(folder))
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

    -- المجلد تابع لإدارة (أو داخل مجلد تابع لإدارة)
    or exists (
      select 1 from public.folders f
      where f.id in (select app.folder_chain(folder))
        and f.department_id is not null
        and (
              -- مديرة الإدارة: صلاحية كاملة على مجلداتها
              app.manages_department(f.department_id)

              -- عضوة الإدارة: مشاهدة وتحميل افتراضيًا
           or (f.department_id in (select app.my_departments())
               and what in ('view','download'))

              -- عضوة الإدارة ومعها صلاحية الرفع
           or (f.department_id in (select app.my_departments())
               and what = 'upload'
               and app.has_perm('files.upload'))
        )
    )
  );
$$;

comment on function app.folder_access is
  'صلاحية المجلد: استثناء صريح موروث من الآباء، أو الإدارة المالكة';


-- ---------------------------------------------------------------------
-- 3. إنشاء مجلد
-- ---------------------------------------------------------------------
-- لا يُنشأ المجلد بإدراج مباشر: سياسة folders_write تفحص
-- app.folder_access(id,'manage') على صف لم يوجد بعد، وهو فحص لا معنى له
-- عند الإنشاء. فالقرار هنا صريح: من تدير الأب، أو تدير الإدارة، أو تملك
-- folders.manage.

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
    -- المجلد الفرعي يتبع إدارة أبيه دائمًا، فلا يُهرَّب محتوى إدارة
    -- إلى شجرة إدارة أخرى.
    v_dept := v_parent.department_id;
  end if;

  if not (
       app.has_perm('folders.manage')
    or (p_parent_id is not null and app.folder_access(p_parent_id, 'manage'))
    or (v_dept is not null and app.manages_department(v_dept))
  ) then
    raise exception 'لا تملكين صلاحية إنشاء مجلد هنا' using errcode = '42501';
  end if;

  insert into public.folders (name, parent_id, department_id, description, created_by)
  values (btrim(p_name), p_parent_id, v_dept, nullif(btrim(coalesce(p_description,'')), ''), auth.uid())
  returning * into v_row;

  perform app.log('folder.create', 'folders', v_row.id, v_row.name,
                  jsonb_build_object('parent_id', p_parent_id, 'department_id', v_dept));
  return v_row;
end $$;


-- ---------------------------------------------------------------------
-- 4. تسجيل رفعة — الدالة الوحيدة التي تُنشئ إصدارًا
-- ---------------------------------------------------------------------
-- الترتيب المقصود في الواجهة:
--   1. تولّد المتصفحة معرّفًا للملف ومسارًا فريدًا.
--   2. ترفع البايتات إلى التخزين (سياسة insert تفحص المجلد).
--   3. تستدعي هذه الدالة لتسجيل ما رُفع.
--
-- فلو فشل الرفع لا يبقى صف يتيم، ولو فشل التسجيل لا يظهر الملف.
--
-- رقم الإصدار يُحسب هنا لا في المتصفح، والمسار فريد بمعرّف عشوائي،
-- فلا يستطيع رفعان متزامنان أن يدهس أحدهما الآخر. وقيد
-- unique (file_id, version_no) هو الحارس الأخير.

create or replace function public.save_upload(
  p_file_id      uuid,
  p_folder_id    uuid,
  p_name         text,
  p_storage_path text,
  p_size         bigint,
  p_mime         text,
  p_note         text default null
) returns public.file_versions
language plpgsql security definer set search_path = '' as $$
declare
  v_file   public.files;
  v_ver    public.file_versions;
  v_no     int;
  v_max_mb numeric;
begin
  if not app.folder_access(p_folder_id, 'upload') then
    raise exception 'لا تملكين صلاحية الرفع في هذا المجلد' using errcode = '42501';
  end if;

  -- المسار يجب أن يبدأ بمعرّف المجلد: عليه وحده تقوم سياسة التخزين.
  -- لولا هذا الفحص لأمكن تسجيل مسار يخص مجلدًا آخر.
  if app.path_folder(p_storage_path) is distinct from p_folder_id then
    raise exception 'مسار التخزين لا يطابق المجلد' using errcode = '22023';
  end if;

  if coalesce(btrim(p_name), '') = '' then
    raise exception 'اسم الملف مطلوب' using errcode = '22023';
  end if;

  select (value #>> '{}')::numeric into v_max_mb
    from public.settings where key = 'files.max_mb';
  if v_max_mb is not null and p_size > v_max_mb * 1024 * 1024 then
    raise exception 'حجم الملف يتجاوز الحد المسموح (% ميجابايت)', v_max_mb
      using errcode = '22023';
  end if;

  select * into v_file from public.files where id = p_file_id;

  if not found then
    insert into public.files (id, folder_id, department_id, name, mime_type,
                              size_bytes, uploaded_by, current_version)
    select p_file_id, p_folder_id, f.department_id, btrim(p_name), p_mime,
           p_size, auth.uid(), 0
      from public.folders f where f.id = p_folder_id
    returning * into v_file;

    if v_file.id is null then
      raise exception 'المجلد غير موجود' using errcode = 'P0002';
    end if;

  elsif v_file.folder_id is distinct from p_folder_id then
    raise exception 'الملف لا ينتمي لهذا المجلد' using errcode = '42501';
  elsif v_file.is_archived then
    raise exception 'الملف مؤرشف، لا يُضاف إليه إصدار' using errcode = '42501';
  end if;

  select coalesce(max(version_no), 0) + 1 into v_no
    from public.file_versions where file_id = v_file.id;

  insert into public.file_versions (file_id, version_no, storage_path,
                                    size_bytes, mime_type, note, uploaded_by)
  values (v_file.id, v_no, p_storage_path, p_size, p_mime,
          nullif(btrim(coalesce(p_note,'')), ''), auth.uid())
  returning * into v_ver;

  update public.files
     set current_version = v_no,
         size_bytes      = p_size,
         mime_type       = p_mime,
         updated_at      = now()
   where id = v_file.id;

  perform app.log(
    case when v_no = 1 then 'file.upload' else 'file.version' end,
    'files', v_file.id,
    format('%s — إصدار %s', v_file.name, v_no),
    jsonb_build_object('folder_id', p_folder_id, 'version', v_no, 'size', p_size)
  );

  return v_ver;
end $$;


-- ---------------------------------------------------------------------
-- 5. شجرة المجلدات الظاهرة للمستخدمة
-- ---------------------------------------------------------------------
-- استدعاء واحد بدل استعلام لكل مستوى. ما لا تراه لا يعود.

create or replace function public.my_folders()
returns table (
  id            uuid,
  name          text,
  parent_id     uuid,
  department_id uuid,
  department    text,
  description   text,
  is_system     boolean,
  file_count    bigint,
  can_upload    boolean,
  can_download  boolean,
  can_manage    boolean
) language sql stable security definer set search_path = '' as $$
  select
    f.id, f.name, f.parent_id, f.department_id,
    d.name_ar, f.description, f.is_system,
    (select count(*) from public.files x
      where x.folder_id = f.id and not x.is_archived),
    app.folder_access(f.id, 'upload'),
    app.folder_access(f.id, 'download'),
    app.folder_access(f.id, 'manage')
  from public.folders f
  left join public.departments d on d.id = f.department_id
  where app.folder_access(f.id, 'view')
  order by f.department_id nulls first, f.name;
$$;


-- ---------------------------------------------------------------------
-- 6. الصلاحيات على الدوال الجديدة
-- ---------------------------------------------------------------------

do $$
declare f text;
begin
  foreach f in array array[
    'public.create_folder(text,uuid,uuid,text)',
    'public.save_upload(uuid,uuid,text,text,bigint,text,text)',
    'public.my_folders()'
  ] loop
    execute format('revoke all on function %s from public, anon;', f);
    execute format('grant execute on function %s to authenticated;', f);
  end loop;
end $$;
