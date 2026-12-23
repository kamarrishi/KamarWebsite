-- =====================================================================
-- وَنَس | بوابة الإدارة الداخلية
-- 0004_storage.sql — حاويات الملفات وسياساتها
-- =====================================================================
-- الحاويات خاصة (public=false). لا يوجد رابط عام لأي ملف إطلاقًا.
-- التحميل يتم بـ createSignedUrl صالح 60 ثانية فقط.
-- =====================================================================

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'wanas-files', 'wanas-files', false,
  26214400,   -- 25 ميجابايت
  array[
    'application/pdf',
    'application/msword',
    'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'application/vnd.ms-excel',
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'text/csv',
    'image/jpeg',
    'image/png',
    'image/webp'
  ]
)
on conflict (id) do update set
  public = false,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'wanas-avatars', 'wanas-avatars', false,
  2097152,   -- 2 ميجابايت
  array['image/jpeg','image/png','image/webp']
)
on conflict (id) do update set
  public = false,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

-- ---------------------------------------------------------------------
-- مسار التخزين المعتمد:  {folder_id}/{file_id}/v{n}-{اسم الملف}
-- المقطع الأول هو معرّف المجلد، وعليه تُبنى صلاحية الوصول.
-- ---------------------------------------------------------------------

create or replace function app.path_folder(object_name text)
returns uuid language plpgsql immutable set search_path = '' as $$
declare v text;
begin
  v := split_part(object_name, '/', 1);
  if v ~ '^[0-9a-fA-F-]{36}$' then
    return v::uuid;
  end if;
  return null;
exception when others then
  return null;
end $$;

-- ---------------------------------------------------------------------
-- سياسات wanas-files
-- ---------------------------------------------------------------------

drop policy if exists wanas_files_select on storage.objects;
create policy wanas_files_select on storage.objects for select to authenticated
  using (
    bucket_id = 'wanas-files'
    and app.folder_access(app.path_folder(name), 'download')
  );

drop policy if exists wanas_files_insert on storage.objects;
create policy wanas_files_insert on storage.objects for insert to authenticated
  with check (
    bucket_id = 'wanas-files'
    and app.folder_access(app.path_folder(name), 'upload')
  );

-- لا تحديث ولا حذف لأي كائن: الإصدارات لا تُستبدل ولا تُفقد.
-- (غياب السياسة = منع تام لدور authenticated)

-- ---------------------------------------------------------------------
-- سياسات wanas-avatars — كل عضوة في مجلدها باسم معرّفها
-- ---------------------------------------------------------------------

drop policy if exists wanas_avatars_select on storage.objects;
create policy wanas_avatars_select on storage.objects for select to authenticated
  using (bucket_id = 'wanas-avatars' and app.is_active());

drop policy if exists wanas_avatars_write on storage.objects;
create policy wanas_avatars_write on storage.objects for insert to authenticated
  with check (
    bucket_id = 'wanas-avatars'
    and split_part(name, '/', 1) = auth.uid()::text
  );

drop policy if exists wanas_avatars_update on storage.objects;
create policy wanas_avatars_update on storage.objects for update to authenticated
  using (
    bucket_id = 'wanas-avatars'
    and split_part(name, '/', 1) = auth.uid()::text
  );

-- ---------------------------------------------------------------------
-- منع anon من التخزين كله
-- ---------------------------------------------------------------------
-- حتى لو سُرّب المفتاح العام، لا يصل حامله إلى كائن واحد.

drop policy if exists wanas_anon_block on storage.objects;
-- لا سياسة لدور anon = لا وصول. مذكور هنا توثيقًا فقط.
