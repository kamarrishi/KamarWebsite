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
