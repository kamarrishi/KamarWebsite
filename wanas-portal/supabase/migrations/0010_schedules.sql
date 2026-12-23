-- =====================================================================
-- وَنَس | المرحلة الثالثة (ب) — الخطط التشغيلية
-- =====================================================================
--
-- يُنفَّذ بعد 0009_reports.sql.
--
-- ثغرة واحدة من عائلة ثغرة المرفقات، ودالتا قراءة.
--
-- الثغرة: save_schedule_version في 0009 تفحص صلاحية **الخطة** ولا تفحص
-- **المسار** إطلاقًا. ومن تملك schedules.manage في إدارتها تستطيع أن
-- تمرّر مسار ملف إدارة أخرى، فتربط خطتها بملف لا تراه. هي لن تحمّله —
-- سياسة storage.objects تمنعها — لكن من تملك صلاحية أوسع ستفتح الخطة
-- فتحمّل ملف إدارة أخرى من داخلها. نفس اتجاه التسريب في المرفقات:
-- لأعلى، بيد من لا تملك الوصول.
--
-- والقيد هنا ليس تجميليًا: سياسة التخزين كلها مبنية على أن أول مقطع في
-- المسار هو معرّف المجلد، فالمسار **هو** الصلاحية.

begin;

-- ---------------------------------------------------------------------
-- 1. حارس المسار
-- ---------------------------------------------------------------------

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
  v_folder uuid;
begin
  if not app.is_active() then
    raise exception 'الحساب موقوف' using errcode = '42501';
  end if;

  select * into s from public.schedules where id = p_schedule for update;
  if not found then
    raise exception 'الخطة غير موجودة' using errcode = 'P0002';
  end if;

  -- الفحص على الإدارة لا على القراءة
  if not (
       app.has_perm('schedules.manage')
   and (app.has_perm('schedules.view_all') or app.in_department(s.department_id))
  ) then
    raise exception 'لا تملكين صلاحية تعديل هذه الخطة' using errcode = '42501';
  end if;

  if p_storage_path is null and p_inline_data is null then
    raise exception 'الإصدار يحتاج ملفًا أو بيانات جدول' using errcode = '22023';
  end if;

  -- الإصلاح: الملف لا بد أن يكون في مجلد تراه هي فعلًا. بلا هذا السطر
  -- يصير مسار التخزين بابًا جانبيًا حول سياسات المكتبة كلها.
  if p_storage_path is not null then
    v_folder := app.path_folder(p_storage_path);
    if v_folder is null then
      raise exception 'مسار التخزين غير صالح' using errcode = '22023';
    end if;
    if not app.folder_access(v_folder, 'view') then
      raise exception 'الملف خارج نطاق صلاحيتك' using errcode = '42501';
    end if;
  end if;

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
         is_inline       = (p_inline_data is not null),
         updated_at      = now()
   where id = p_schedule;

  perform app.log('schedule.version', 'schedule', p_schedule, s.title,
                  jsonb_build_object('version', v_no, 'note', p_note,
                                     'kind', case when p_inline_data is not null
                                                  then 'inline' else 'file' end));
  return v;
end $$;


-- ---------------------------------------------------------------------
-- 2. إنشاء خطة — لتكون الإدارة مفحوصةً في مكان واحد
-- ---------------------------------------------------------------------

create or replace function public.create_schedule(
  p_title        text,
  p_department   uuid,
  p_type         uuid default null,
  p_period_label text default null,
  p_period_start date default null,
  p_period_end   date default null,
  p_description  text default null
) returns public.schedules
language plpgsql security definer set search_path = '' as $$
declare s public.schedules;
begin
  if not app.is_active() then
    raise exception 'الحساب موقوف' using errcode = '42501';
  end if;
  if coalesce(trim(p_title), '') = '' then
    raise exception 'عنوان الخطة مطلوب' using errcode = '22023';
  end if;
  if not (
       app.has_perm('schedules.manage')
   and (app.has_perm('schedules.view_all') or app.in_department(p_department))
  ) then
    raise exception 'لا تملكين صلاحية إنشاء خطة في هذه الإدارة' using errcode = '42501';
  end if;

  insert into public.schedules
    (title, department_id, schedule_type_id, period_label,
     period_start, period_end, description, created_by, current_version)
  values
    (trim(p_title), p_department, p_type, p_period_label,
     p_period_start, p_period_end, p_description, auth.uid(), 0)
  returning * into s;

  perform app.log('schedule.create', 'schedule', s.id, s.title, null);
  return s;
end $$;

-- current_version = 0 عمدًا: الخطة تُنشأ فارغة ولا إصدار لها بعد.
-- أول حفظ يجعلها 1 عبر save_schedule_version، فلا يكذب العدّاد.


-- ---------------------------------------------------------------------
-- 3. القائمة
-- ---------------------------------------------------------------------
-- security invoker: القراءة تمرّ بسياسة schedules_read كاملةً.

create or replace function public.list_schedules(
  p_department uuid default null,
  p_type       uuid default null,
  p_search     text default null
) returns table (
  id uuid, title text, department_id uuid, department text,
  schedule_type text, period_label text,
  period_start date, period_end date, description text,
  current_version int, is_inline boolean,
  versions bigint, created_by_name text,
  last_note text, last_at timestamptz, updated_at timestamptz,
  can_manage boolean
)
language sql stable security invoker set search_path = public as $$
  select
    s.id, s.title, s.department_id, d.name_ar,
    st.name_ar, s.period_label,
    s.period_start, s.period_end, s.description,
    s.current_version, s.is_inline,
    (select count(*) from schedule_versions v where v.schedule_id = s.id),
    p.full_name,
    (select v.note from schedule_versions v
      where v.schedule_id = s.id order by v.version_no desc limit 1),
    (select v.created_at from schedule_versions v
      where v.schedule_id = s.id order by v.version_no desc limit 1),
    s.updated_at,
    -- نفس شرط الدالتين أعلاه حرفيًا، فلا تَعِد الواجهة بما ترفضه القاعدة
    (app.has_perm('schedules.manage')
     and (app.has_perm('schedules.view_all') or app.in_department(s.department_id)))
  from schedules s
  join departments d on d.id = s.department_id
  left join schedule_types st on st.id = s.schedule_type_id
  left join profiles p on p.id = s.created_by
  where (p_department is null or s.department_id = p_department)
    and (p_type       is null or s.schedule_type_id = p_type)
    and (p_search     is null or s.title ilike '%' || p_search || '%')
  order by d.sort_order, s.period_start desc nulls last, s.title;
$$;


-- ---------------------------------------------------------------------
-- 4. الصلاحيات
-- ---------------------------------------------------------------------

do $$
declare f text;
begin
  foreach f in array array[
    'public.save_schedule_version(uuid,text,jsonb,text)',
    'public.create_schedule(text,uuid,uuid,text,date,date,text)',
    'public.list_schedules(uuid,uuid,text)'
  ] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

commit;
