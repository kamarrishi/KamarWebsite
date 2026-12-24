-- =====================================================================
-- وَنَس | 0021 — عدّادا النقص على لوحة التحكم
--
-- فُصلا عن dashboard_stats عمدًا: تلك دالةٌ تعتمد عليها اللوحة كلها،
-- وتعديلها لإضافة حقلين يُعرّضها لخطرٍ لا داعي له. وإن تعطّلت هذه،
-- بقيت اللوحة تعمل بلا العدّادين.
-- =====================================================================

create or replace function public.dashboard_extra()
returns jsonb language plpgsql stable security definer set search_path = '' as $fn$
declare
  v_depts uuid[];
  v_users_all boolean;
  v_circles_all boolean;
  result jsonb;
begin
  if not app.is_active() then
    raise exception 'الحساب موقوف' using errcode = '42501';
  end if;
  v_depts := array(select app.my_departments());
  v_users_all   := app.has_perm('users.view');
  v_circles_all := app.has_perm('circles.view_all');

  -- «لم تدخل قط» تُقاس بـ last_sign_in_at لا بـ must_change_password.
  -- فالثانية تبقى مرفوعة عند من دخلت ولم تغيّر كلمتها بعد، وهؤلاء
  -- ستة عشر حسابًا لا علاقة لهم بالنقص المقصود هنا.
  select jsonb_build_object(
    'never_logged_in', (
      select count(*) from public.profiles p
      where p.is_active and p.last_sign_in_at is null
        and (v_users_all or p.department_id = any(v_depts))),
    'never_changed_pw', (
      select count(*) from public.profiles p
      where p.is_active and p.must_change_password and p.last_sign_in_at is not null
        and (v_users_all or p.department_id = any(v_depts))),
    'circles_no_supervisor', (
      select count(*) from public.circles c
      where c.supervisor_id is null and c.status = 'active'
        and (v_circles_all or c.department_id = any(v_depts))),
    'circles_no_specialist', (
      select count(*) from public.circles c
      where c.specialist_id is null and c.status = 'active'
        and (v_circles_all or c.department_id = any(v_depts)))
  ) into result;
  return result;
end $fn$;

revoke all on function public.dashboard_extra() from public;
grant execute on function public.dashboard_extra() to authenticated;
