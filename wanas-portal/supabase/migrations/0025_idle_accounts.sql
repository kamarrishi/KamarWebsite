-- 0025 — إيقاف الحساب الذي لم يُستعمل ثلاثين يومًا
--
-- طلبت كمار أن يُحذف الحساب الذي لا يُفتح. وهو إيقافٌ لا حذف:
-- فالحذف يُسقط معه التقارير والمهام والمحاضر المنسوبة إلى صاحبته،
-- ويُفقد النظامَ تاريخَه. والإيقاف يقطع الوصول في لحظته ويُبقي
-- السجلّ — وهو المقصود من الطلب لا حرفُه.
--
-- وثلاثون يومًا باختيارها، والمهلة تبدأ من اليوم لا من تاريخ إنشاء
-- الحساب: فاثنتا عشرة لم تدخل البوابة قطّ منذ أُنشئت لها، ولو حُسبت
-- من الإنشاء لأُوقِفن جميعًا في أول تشغيلٍ لهذه المهمّة — عقوبةً على
-- أيامٍ مضت قبل أن يُقال لهنّ إن ثمّة مهلة.

-- ---------------------------------------------------------------------
-- ١) الإعدادات — في اللوحة لا في الكود
-- ---------------------------------------------------------------------

insert into public.settings (key, value, name_ar, description) values
  ('accounts.idle_days', '30'::jsonb,
   'إيقاف الحساب بعد كم يوم بلا دخول',
   'صفر أو أقل يُعطّل الإيقاف التلقائي كلّه'),
  ('accounts.idle_grace_start', '"2026-12-25"'::jsonb,
   'بداية احتساب المهلة لمن لم تدخل قطّ',
   'لا تُحسب المهلة من تاريخ إنشاء الحساب، بل من هذا اليوم')
on conflict (key) do nothing;

-- ---------------------------------------------------------------------
-- ٢) الدالة
-- ---------------------------------------------------------------------

create or replace function app.suspend_idle_accounts()
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_days  int;
  v_start timestamptz;
  v_count int;
begin
  select (value #>> '{}')::int into v_days
  from public.settings where key = 'accounts.idle_days';

  -- مفتاحُ إيقافٍ للمهمّة نفسها.
  -- فقد يُحتاج إلى تعطيلها يومًا — في إجازةٍ جماعية مثلًا — ومن غير
  -- هذا السطر لا سبيل إلى ذلك إلا بتعديل الكود ونشره من جديد.
  if v_days is null or v_days <= 0 then
    return 0;
  end if;

  select (value #>> '{}')::timestamptz into v_start
  from public.settings where key = 'accounts.idle_grace_start';
  v_start := coalesce(v_start, now());

  with raked as (
    select p.id
    from public.profiles p
    join auth.users u on u.id = p.id
    join public.roles r on r.id = p.role_id
    where p.is_active
      and r.key <> 'founder'
      -- ولا تُوقَف المؤسِّسة أبدًا.
      --
      -- فهي وحدها من يملك إعادة تشغيل الحسابات، ولو أوقفها هذا
      -- السطر في سفرٍ أو مرضٍ لأُغلق النظام على أهله: لا أحد يدخل،
      -- ولا أحد يملك فتح الباب. وخطرٌ كهذا لا يُترك لحسن الظن.
      and greatest(coalesce(u.last_sign_in_at, u.created_at), v_start)
          < now() - make_interval(days => v_days)
  )
  update public.profiles p
     set is_active = false
    from raked k
   where p.id = k.id;

  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

comment on function app.suspend_idle_accounts is
  'إيقاف الحسابات الخاملة — يُستثنى منها دور المؤسِّسة دائمًا';

revoke all on function app.suspend_idle_accounts() from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- ٣) الجدولة — كل يوم في الثالثة فجرًا بتوقيت القاهرة
-- ---------------------------------------------------------------------

create extension if not exists pg_cron;

select cron.schedule(
  'suspend-idle-accounts',
  '0 1 * * *',          -- 01:00 UTC = 03:00 بتوقيت القاهرة
  $cmd$ select app.suspend_idle_accounts(); $cmd$
);

-- والمهمّة تعمل ولو لم يفتح أحدٌ البوابة، وهذا هو المراد: الحساب
-- المهجور يُغلق من تلقائه، لا حين يتذكّره أحد.
