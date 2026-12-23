-- =====================================================================
-- وَنَس | المرحلة الرابعة — الدوائر
-- =====================================================================
--
-- يُنفَّذ بعد 0010_schedules.sql.
--
-- الثغرة: سياسة الكتابة على الدوائر بلا نطاق إداري البتة.
--
--     create policy circles_write on circles for all to authenticated
--       using (app.has_perm('circles.manage'));
--
-- وهذه هي ثغرة folders.manage نفسها (العيب 9) في موضع آخر: صلاحية
-- ممنوحة لمسؤولة إدارة، عوملت كمفتاح عام. فمديرة دوائر إدارةٍ تستطيع
-- تعديل — وحذف — دوائر الإدارات كلها.
--
-- والتناقض ظاهر داخل الملف نفسه: سياسة **القراءة** مقيَّدة بالإدارة
-- (app.can_read_circle تفحص department_id والإشراف والمساعدة)، بينما
-- **الكتابة** مفتوحة. أي أن المخطط يَعرف أن للدائرة إدارةً تملكها، ثم
-- تتجاهل سياسةُ الكتابة ذلك.
--
-- وأضيف هنا أمران يحتاجهما التشغيل اليومي:
--   • صلاحية صريحة circles.manage_all لمن تدير دوائر المبادرة كلها،
--     بدل أن تُشتقّ هذه القدرة ضمنًا من صلاحية قراءة.
--   • دالة ضيّقة تسمح لمشرفة الدائرة بتحديث عدد جلساتها وملاحظاتها،
--     فذاك عملها، ولا يصح أن يحتاج صلاحية إدارة كاملة.

begin;

-- ---------------------------------------------------------------------
-- 1. صلاحية الإدارة الشاملة — صريحة لا مشتقّة
-- ---------------------------------------------------------------------

insert into public.permissions (key, name_ar, category, description)
values ('circles.manage_all', 'إدارة دوائر المبادرة كلها', 'الدوائر',
        'تعديل وحذف أي دائرة في أي إدارة، والدوائر التي لا إدارة لها')
on conflict (key) do nothing;

-- تُمنح للمؤسِّسة وحدها ابتداءً. وتُمنح لغيرها من لوحة الإدارة عند الحاجة
-- — وهذا هو المقصود: القرار إداري يُتَّخذ في اللوحة، لا مخبوء في الكود.
insert into public.role_permissions (role_id, permission_key)
select r.id, 'circles.manage_all' from public.roles r where r.key = 'founder'
on conflict do nothing;


-- ---------------------------------------------------------------------
-- 2. من تدير هذه الدائرة؟
-- ---------------------------------------------------------------------

create or replace function app.manages_circle(p_circle uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select app.is_active() and (
    app.has_perm('circles.manage_all')
    or exists (
      select 1 from public.circles c
      where c.id = p_circle
        and app.has_perm('circles.manage')
        -- دائرة بلا إدارة ملكٌ للمبادرة لا لإدارة بعينها، فتحتاج الشاملة
        and c.department_id is not null
        and app.in_department(c.department_id)
    )
  );
$$;

-- والإنشاء يُفحص بالإدارة المقصودة لا بدائرة قائمة
create or replace function app.may_add_circle(p_department uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select app.is_active() and (
    app.has_perm('circles.manage_all')
    or (p_department is not null
        and app.has_perm('circles.manage')
        and app.in_department(p_department))
  );
$$;


-- ---------------------------------------------------------------------
-- 3. السياسات — مفصولة، لأن FOR ALL تشمل SELECT
-- ---------------------------------------------------------------------

do $$
declare t text; p text;
begin
  foreach t in array array['circles','circle_assistants'] loop
    -- تشمل الحلقةُ نواتجَ هذا الملف نفسه (‎_insert‎ وأختيها)، وإلا لم
    -- تَقبل إعادةَ التنفيذ. وهذا سهوُ 0008 الذي أُصلح من قبل، تكرّر هنا.
    foreach p in array array['_write','_write_ins','_write_upd','_write_del',
                             '_insert','_update','_delete'] loop
      execute format('drop policy if exists %I on public.%I', t || p, t);
    end loop;
  end loop;
end $$;

create policy circles_insert on public.circles
  for insert to authenticated
  with check (app.may_add_circle(department_id));

create policy circles_update on public.circles
  for update to authenticated
  using (app.manages_circle(id))
  -- والشرط على الصف الجديد كذلك: بلا هذا السطر تستطيع مديرةٌ أن تَنقل
  -- دائرةً من إدارتها إلى إدارة أخرى، فتُفلتها من يد من تملكها.
  with check (app.may_add_circle(department_id));

create policy circles_delete on public.circles
  for delete to authenticated
  using (app.manages_circle(id));

create policy circle_assistants_insert on public.circle_assistants
  for insert to authenticated
  with check (app.manages_circle(circle_id));

create policy circle_assistants_update on public.circle_assistants
  for update to authenticated
  using (app.manages_circle(circle_id))
  with check (app.manages_circle(circle_id));

create policy circle_assistants_delete on public.circle_assistants
  for delete to authenticated
  using (app.manages_circle(circle_id));


-- ---------------------------------------------------------------------
-- 4. عمل المشرفة على دائرتها
-- ---------------------------------------------------------------------
-- تحديث عدد الجلسات والملاحظات التشغيلية عمل المشرفة لا عمل الإدارة.
-- ولأن سياسة التعديل تشترط الإدارة، نفتح هذا الباب الضيّق وحده.
--
-- وما يُكتب هنا تشغيليٌّ لا علاجي: عدد الجلسات وملاحظة تنظيمية. ولا
-- يُكتب في هذا النظام سجل تشخيصي ولا إفصاح نفسي عن أي مشاركة.

create or replace function public.set_circle_progress(
  p_circle   uuid,
  p_sessions int,
  p_note     text default null
) returns public.circles
language plpgsql security definer set search_path = '' as $$
declare c public.circles;
begin
  if not app.is_active() then
    raise exception 'الحساب موقوف' using errcode = '42501';
  end if;

  select * into c from public.circles where id = p_circle for update;
  if not found then
    raise exception 'الدائرة غير موجودة' using errcode = 'P0002';
  end if;

  -- coalesce ليس تزيّدًا: supervisor_id قد يكون null، و null = uid()
  -- تساوي null لا false. فيصير الشرط كله null، و «if null then raise»
  -- لا تفعل شيئًا — فيمرّ الطلب بلا استثناء ولا إذن. حارسٌ يسكت عند
  -- المجهول ليس حارسًا، والثلاثيّةُ المنطقية تُطفئه من حيث لا يُرى.
  if not coalesce(
       app.manages_circle(p_circle)
    or c.supervisor_id = app.uid()
    or exists (select 1 from public.circle_assistants ca
                where ca.circle_id = p_circle and ca.user_id = app.uid()),
     false) then
    raise exception 'لستِ مشرفةً على هذه الدائرة ولا تديرينها' using errcode = '42501';
  end if;

  if p_sessions is null or p_sessions < 0 or p_sessions > 1000 then
    raise exception 'عدد الجلسات غير مقبول' using errcode = '22023';
  end if;

  update public.circles
     set sessions_done = p_sessions,
         notes         = coalesce(p_note, notes),
         updated_at    = now()
   where id = p_circle
  returning * into c;

  perform app.log('circle.progress', 'circle', p_circle, c.name_ar,
                  jsonb_build_object('sessions', p_sessions));
  return c;
end $$;


-- ---------------------------------------------------------------------
-- 5. القائمة
-- ---------------------------------------------------------------------
-- security invoker: القراءة تمرّ بسياسة circles_read كاملةً.

-- create or replace لا يغيّر نوع الإرجاع، فالإسقاط أولًا ليبقى الملف
-- قابلًا لإعادة التنفيذ بعد تغيير الأعمدة.
drop function if exists public.list_circles(uuid, public.circle_status, text);

create or replace function public.list_circles(
  p_department uuid default null,
  p_status     public.circle_status default null,
  p_search     text default null
) returns table (
  id uuid, code text, name_ar text, description text,
  topic text, target_group text, age_group text,
  status public.circle_status, meeting_time text, sessions_done int,
  notes text,
  department_id uuid, department text,
  supervisor_id uuid, supervisor text,
  assistants bigint, assistant_names text,
  can_manage boolean, is_supervisor boolean, is_assistant boolean,
  updated_at timestamptz
)
language sql stable security invoker set search_path = public as $$
  select
    c.id, c.code, c.name_ar, c.description,
    c.topic, c.target_group, c.age_group,
    c.status, c.meeting_time, c.sessions_done,
    c.notes,
    c.department_id, d.name_ar,
    c.supervisor_id, s.full_name,
    (select count(*) from circle_assistants ca where ca.circle_id = c.id),
    (select string_agg(p.full_name, '، ' order by p.full_name)
       from circle_assistants ca join profiles p on p.id = ca.user_id
      where ca.circle_id = c.id),
    app.manages_circle(c.id),
    (c.supervisor_id = app.uid()),
    -- الدالة تأذن للمساعِدة كما تأذن للمشرفة، فلتعرف الواجهةُ ذلك أيضًا:
    -- زرٌّ غائب عمّن تملك الإذن نقصٌ كالزرّ الكاذب، وإن كان أسلم منه.
    exists (select 1 from circle_assistants ca
             where ca.circle_id = c.id and ca.user_id = app.uid()),
    c.updated_at
  from circles c
  left join departments d on d.id = c.department_id
  left join profiles s on s.id = c.supervisor_id
  where (p_department is null or c.department_id = p_department)
    and (p_status     is null or c.status = p_status)
    and (p_search     is null or c.name_ar ilike '%' || p_search || '%'
                              or c.code    ilike '%' || p_search || '%')
  order by
    case c.status when 'active' then 0 when 'paused' then 1 else 2 end,
    c.code;
$$;


-- ---------------------------------------------------------------------
-- 6. الصلاحيات
-- ---------------------------------------------------------------------

do $$
declare f text;
begin
  foreach f in array array[
    'public.set_circle_progress(uuid,int,text)',
    'public.list_circles(uuid,public.circle_status,text)'
  ] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

commit;
