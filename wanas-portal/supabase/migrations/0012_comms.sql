-- =====================================================================
-- وَنَس | المرحلة الخامسة — المهام والتعاميم والاجتماعات والإشعارات
-- =====================================================================
--
-- يُنفَّذ بعد 0011_circles.sql.
--
-- ستة عيوب في سياسات 0003، أربعةٌ منها من عائلةٍ واحدة صارت مألوفة:
-- قيدٌ كُتب تعليقًا فوق السياسة بدل أن يُكتب فيها.
--
--   1. «المكلّفة تحدّث الحالة» — تعليق. والسياسة تُجيز لها كلَّ حقل.
--   2. التعميم يُعدَّل بعد أن تُقرّ به العضوات، فيصير الإقرارُ توقيعًا
--      على نصٍّ لم يعد موجودًا.
--   3. مرفقات المهام والاجتماعات تقبل أي ملف بلا فحص رؤية — ثغرة
--      مرفقات التقارير (العيب 11) مكرّرةً في موضعين.
--   4. ناشرةٌ تحذف تعميم ناشرةٍ أخرى: شرط المؤلِّفة في with check وحده.
--   5. وقت الإقرار يأتي من العميلة.
--   6. meetings.manage بلا نطاق إداري.

begin;

-- ---------------------------------------------------------------------
-- 1. المهام: المكلّفة تحدّث الحالة — قاعدةً لا تعليقًا
-- ---------------------------------------------------------------------
--
-- سياسة tasks_update تُجيز التحديث لأربعة: المكلّفة، والمنشئة، ومن تملك
-- المتابعة الشاملة، ومديرةُ الإدارة. وهذا صحيح للقراءة والكتابة معًا،
-- لكنه لا يفرّق بينهم فيما **يجوز تغييره**.
--
-- فالمكلّفة تستطيع — بتحديثٍ واحد تُجيزه السياسة — أن تغيّر العنوان
-- والوصف وتاريخ الاستحقاق والأولوية والإدارة، وأن تُحيل المهمة إلى
-- غيرها، بل أن تكتب اسمها في created_by فتنتحل التكليف.
--
-- والمقصود — كما يقول تعليق 0003 نفسه — أن تحدّث **الحالة**.

create or replace function app.guard_task_fields()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_privileged boolean;
begin
  -- من تملك تغيير كل شيء: المنشئة، والمتابعة الشاملة، ومديرة الإدارة.
  -- coalesce لأن department_id يقبل null، و null داخل حارسٍ يعني المرور.
  v_privileged := coalesce(
       old.created_by = app.uid()
    or app.has_perm('tasks.view_all')
    or (app.has_perm('tasks.view_dept') and app.manages_department(old.department_id)),
    false);

  if v_privileged then
    return new;
  end if;

  -- ما بقي: المكلّفة. لها الحالة وتاريخ الإنجاز، لا غير.
  if row(new.title, new.description, new.department_id, new.assignee_id,
         new.created_by, new.due_date, new.priority, new.assigned_at)
     is distinct from
     row(old.title, old.description, old.department_id, old.assignee_id,
         old.created_by, old.due_date, old.priority, old.assigned_at)
  then
    raise exception 'المكلّفة تحدّث حالة المهمة لا تفاصيلها'
      using errcode = '42501',
            hint = 'العنوان والوصف والإحالة والاستحقاق تُغيَّر من أنشأت المهمة أو من تتابعها.';
  end if;

  -- وتاريخ الإنجاز يتبع الحالة لا يُكتب يدويًا
  if new.status = 'completed' and old.status <> 'completed' then
    new.completed_at := now();
  elsif new.status <> 'completed' then
    new.completed_at := null;
  else
    new.completed_at := old.completed_at;
  end if;

  return new;
end $$;

drop trigger if exists trg_guard_task_fields on public.tasks;
create trigger trg_guard_task_fields
  before update on public.tasks
  for each row execute function app.guard_task_fields();


-- ---------------------------------------------------------------------
-- 2. التعميم المُقَرّ به لا يُعدَّل
-- ---------------------------------------------------------------------
--
-- «الإعلانات مع تأكيد الاطلاع» ميزةٌ مطلوبة في المواصفة. ومعناها أن
-- يبقى أثرٌ يقول: هذه قرأت هذا النص في هذا الوقت.
--
-- وسياسة 0003 تُجيز للناشرة تعديل النص بعد الإقرار. فيصير الصفُّ في
-- announcement_reads توقيعًا على نصٍّ لم تره صاحبته. وهذا أسوأ من غياب
-- الإقرار: غيابُه يُعلِم بأنه غائب، وهذا يُوهِم بأنه موجود.
--
-- فالنصُّ يُقفل عند أول إقرار. ولمن أرادت تصحيحًا: تعميمٌ جديد.

create or replace function app.guard_announcement_locked()
returns trigger language plpgsql security definer set search_path = '' as $$
declare v_acks int;
begin
  select count(*) into v_acks
    from public.announcement_reads r
   where r.announcement_id = old.id and r.acknowledged;

  if v_acks = 0 then
    return case when tg_op = 'DELETE' then old else new end;
  end if;

  if tg_op = 'DELETE' then
    raise exception 'تعميمٌ أقرّت به % عضوة لا يُحذف', v_acks
      using errcode = '42501',
            hint = 'الإقرار أثرٌ إداري. يمكن إلغاء النشر، ولا يُمحى الأثر.';
  end if;

  if row(new.title, new.body, new.kind, new.requires_ack)
     is distinct from
     row(old.title, old.body, old.kind, old.requires_ack)
  then
    raise exception 'تعميمٌ أقرّت به % عضوة لا يُعدَّل نصُّه', v_acks
      using errcode = '42501',
            hint = 'الإقرار توقيعٌ على نصٍّ بعينه. للتصحيح: تعميمٌ جديد.';
  end if;

  return new;
end $$;

drop trigger if exists trg_guard_ann_locked on public.announcements;
create trigger trg_guard_ann_locked
  before update or delete on public.announcements
  for each row execute function app.guard_announcement_locked();


-- ---------------------------------------------------------------------
-- 3. وقت الإقرار يُكتب هنا لا هناك
-- ---------------------------------------------------------------------
-- read_at كان يأتي من العميلة، فيُكتب أي تاريخ. وسحبُ الإقرار بعد
-- إعطائه يمحو الأثر الذي وُجد الجدولُ لحفظه.

create or replace function app.guard_ann_read()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    new.read_at := now();
    return new;
  end if;

  new.read_at := old.read_at;

  if old.acknowledged and not new.acknowledged then
    raise exception 'الإقرار لا يُسحب' using errcode = '42501';
  end if;

  -- وزمنُ الإقرار نفسه: نحفظه عند أول انتقال إلى true
  if new.acknowledged and not old.acknowledged then
    new.read_at := now();
  end if;

  return new;
end $$;

drop trigger if exists trg_guard_ann_read on public.announcement_reads;
create trigger trg_guard_ann_read
  before insert or update on public.announcement_reads
  for each row execute function app.guard_ann_read();


-- ---------------------------------------------------------------------
-- 4. تعميمُ غيرها ليس لها
-- ---------------------------------------------------------------------
-- announcements_write: using (publish) وحدها، وشرطُ المؤلِّفة في
-- with check فقط. فالناشرةُ تعدّل وتحذف تعاميم زميلاتها، إذ using هي
-- التي تحكم الحذف.

do $$
declare p text;
begin
  foreach p in array array['announcements_write','announcements_write_ins',
                           'announcements_write_upd','announcements_write_del',
                           'announcements_insert','announcements_update',
                           'announcements_delete'] loop
    execute format('drop policy if exists %I on public.announcements', p);
  end loop;
end $$;

create policy announcements_insert on public.announcements
  for insert to authenticated
  with check (app.has_perm('announcements.publish') and author_id = app.uid());

create policy announcements_update on public.announcements
  for update to authenticated
  using (coalesce(author_id = app.uid() or app.is_admin(), false))
  with check (coalesce(author_id = app.uid() or app.is_admin(), false));

create policy announcements_delete on public.announcements
  for delete to authenticated
  using (coalesce(author_id = app.uid() or app.is_admin(), false));


-- ---------------------------------------------------------------------
-- 5. الاجتماعات: نطاقٌ كالدوائر
-- ---------------------------------------------------------------------
-- meetings.manage لا تحمل اليوم إلا المؤسِّسة والنائبة، وكلتاهما على
-- مستوى المبادرة. لكن الأدوار تُعدَّل من لوحة الإدارة — وهذا شرطٌ من
-- شروط المشروع — فمتى مُنحت لمسؤولة إدارة صارت مفتاحًا عامًّا.
-- والعلاج هو عينه: صلاحيةٌ ضمن نطاق، ومفتاحٌ صريح لمن تدير الكل.

insert into public.permissions (key, name_ar, category, description)
values ('meetings.manage_all', 'توثيق اجتماعات المبادرة كلها', 'التواصل',
        'كتابة محاضر أي اجتماع في أي إدارة، والاجتماعات العامة')
on conflict (key) do nothing;

insert into public.role_permissions (role_id, permission_key)
select r.id, 'meetings.manage_all' from public.roles r
where r.key in ('founder', 'deputy')
on conflict do nothing;

create or replace function app.manages_meeting(p_meeting uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select app.is_active() and coalesce(
    app.has_perm('meetings.manage_all')
    or exists (
      select 1 from public.meetings m
      where m.id = p_meeting
        and app.has_perm('meetings.manage')
        and m.department_id is not null
        and app.in_department(m.department_id)
    ), false);
$$;

create or replace function app.may_add_meeting(p_department uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select app.is_active() and coalesce(
    app.has_perm('meetings.manage_all')
    or (p_department is not null
        and app.has_perm('meetings.manage')
        and app.in_department(p_department)), false);
$$;

do $$
declare t text; p text;
begin
  foreach t in array array['meetings','meeting_attendees','meeting_attachments',
                           'meeting_tasks'] loop
    foreach p in array array['_write','_write_ins','_write_upd','_write_del',
                             '_insert','_update','_delete'] loop
      execute format('drop policy if exists %I on public.%I',
                     replace(t, 'meeting_attachments', 'meeting_attach') || p, t);
      execute format('drop policy if exists %I on public.%I', t || p, t);
    end loop;
  end loop;
end $$;

create policy meetings_insert on public.meetings
  for insert to authenticated
  with check (app.may_add_meeting(department_id) and created_by = app.uid());

create policy meetings_update on public.meetings
  for update to authenticated
  using (app.manages_meeting(id))
  with check (app.may_add_meeting(department_id));

create policy meetings_delete on public.meetings
  for delete to authenticated
  using (app.manages_meeting(id));

create policy meeting_attendees_insert on public.meeting_attendees
  for insert to authenticated with check (app.manages_meeting(meeting_id));
create policy meeting_attendees_update on public.meeting_attendees
  for update to authenticated
  using (app.manages_meeting(meeting_id))
  with check (app.manages_meeting(meeting_id));
create policy meeting_attendees_delete on public.meeting_attendees
  for delete to authenticated using (app.manages_meeting(meeting_id));

create policy meeting_tasks_insert on public.meeting_tasks
  for insert to authenticated
  with check (app.manages_meeting(meeting_id)
              and exists (select 1 from public.tasks t where t.id = task_id));
create policy meeting_tasks_delete on public.meeting_tasks
  for delete to authenticated using (app.manages_meeting(meeting_id));


-- ---------------------------------------------------------------------
-- 6. المرفقات: الملف يُرى قبل أن يُرفق
-- ---------------------------------------------------------------------
--
-- سياسةُ 0003 تفحص أن المهمة — أو الاجتماع — مقروءة، ولا تفحص الملف
-- البتة. وهذه ثغرة مرفقات التقارير بعينها (العيب 11)، في موضعين آخرين.
--
-- واتجاهُ التسريب لأعلى: المُرفِقةُ لا ترى الملف ولا تستطيع تحميله، لكن
-- من تملك اطّلاعًا أوسع تفتح المهمة فتجد زرّ تحميلٍ يعمل — فتُنزّل ملف
-- إدارة أخرى من داخل مهمة. فالمرفق جسرٌ بين نطاقين، ولا بد أن يقوم
-- طرفاه في نطاق واحد.

do $$
declare t text; p text;
begin
  foreach t in array array['task_attachments','meeting_attachments'] loop
    foreach p in array array['_write','_write_ins','_write_upd','_write_del',
                             '_insert','_update','_delete'] loop
      execute format('drop policy if exists %I on public.%I', t || p, t);
    end loop;
  end loop;
  foreach p in array array['task_attach_write','task_attach_write_ins',
                           'task_attach_write_upd','task_attach_write_del',
                           'task_attach_insert','task_attach_delete'] loop
    execute format('drop policy if exists %I on public.task_attachments', p);
  end loop;
  foreach p in array array['meeting_attach_write','meeting_attach_write_ins',
                           'meeting_attach_write_upd','meeting_attach_write_del',
                           'meeting_attach_insert','meeting_attach_delete'] loop
    execute format('drop policy if exists %I on public.meeting_attachments', p);
  end loop;
end $$;

create policy task_attach_insert on public.task_attachments
  for insert to authenticated
  with check (
    exists (select 1 from public.tasks t where t.id = task_id)
    and exists (
      select 1 from public.files f
      where f.id = file_id and app.folder_access(f.folder_id, 'view'))
  );

create policy task_attach_delete on public.task_attachments
  for delete to authenticated
  using (exists (select 1 from public.tasks t where t.id = task_id));

-- لا سياسة تعديل: المرفق يُضاف ويُزال، ولا يُستبدَل تحت اسمه.

create policy meeting_attach_insert on public.meeting_attachments
  for insert to authenticated
  with check (
    app.manages_meeting(meeting_id)
    and exists (
      select 1 from public.files f
      where f.id = file_id and app.folder_access(f.folder_id, 'view'))
  );

create policy meeting_attach_delete on public.meeting_attachments
  for delete to authenticated using (app.manages_meeting(meeting_id));


-- ---------------------------------------------------------------------
-- 7. دوال العرض
-- ---------------------------------------------------------------------
-- security invoker في كلها: القراءة تمرّ بالسياسات كاملةً.

create or replace function public.list_tasks(
  p_status     public.task_status default null,
  p_department uuid default null,
  p_mine       boolean default false,
  p_search     text default null
) returns table (
  id uuid, title text, description text,
  status public.task_status, priority public.priority_level,
  due_date date, completed_at timestamptz,
  department_id uuid, department text,
  assignee_id uuid, assignee text,
  created_by uuid, creator text,
  is_assignee boolean, may_edit_details boolean,
  comments bigint, attachments bigint,
  created_at timestamptz, updated_at timestamptz
)
language sql stable security invoker set search_path = public as $$
  select
    t.id, t.title, t.description,
    t.status, t.priority, t.due_date, t.completed_at,
    t.department_id, d.name_ar,
    t.assignee_id, a.full_name,
    t.created_by, c.full_name,
    (t.assignee_id = app.uid()),
    -- المعيارُ عينه الذي يفرضه المُشغّل، فلا تَعِد الواجهةُ بما يرفضه
    coalesce(t.created_by = app.uid()
             or app.has_perm('tasks.view_all')
             or (app.has_perm('tasks.view_dept')
                 and app.manages_department(t.department_id)), false),
    (select count(*) from task_comments tc where tc.task_id = t.id),
    (select count(*) from task_attachments ta where ta.task_id = t.id),
    t.created_at, t.updated_at
  from tasks t
  left join departments d on d.id = t.department_id
  left join profiles a on a.id = t.assignee_id
  left join profiles c on c.id = t.created_by
  where (p_status     is null or t.status = p_status)
    and (p_department is null or t.department_id = p_department)
    and (not p_mine or t.assignee_id = app.uid())
    and (p_search is null or t.title ilike '%' || p_search || '%')
  order by
    case t.status when 'new' then 0 when 'in_progress' then 1
                  when 'blocked' then 2 else 3 end,
    case t.priority when 'urgent' then 0 when 'high' then 1
                    when 'normal' then 2 else 3 end,
    t.due_date nulls last, t.created_at desc;
$$;


create or replace function public.list_announcements(
  p_unread_only boolean default false
) returns table (
  id uuid, title text, body text, kind public.announcement_kind,
  is_published boolean, published_at timestamptz, requires_ack boolean,
  target_all boolean,
  author_id uuid, author text,
  my_read_at timestamptz, my_ack boolean,
  ack_count bigint, read_count bigint, locked boolean,
  mine boolean, created_at timestamptz, updated_at timestamptz
)
language sql stable security invoker set search_path = public as $$
  select
    n.id, n.title, n.body, n.kind,
    n.is_published, n.published_at, n.requires_ack, n.target_all,
    n.author_id, p.full_name,
    r.read_at, coalesce(r.acknowledged, false),
    (select count(*) from announcement_reads x
      where x.announcement_id = n.id and x.acknowledged),
    (select count(*) from announcement_reads x where x.announcement_id = n.id),
    -- مقفولٌ بالإقرار: تقوله الدالةُ للواجهة صراحةً بدل أن تكتشفه بخطأ
    exists (select 1 from announcement_reads x
             where x.announcement_id = n.id and x.acknowledged),
    (n.author_id = app.uid()),
    n.created_at, n.updated_at
  from announcements n
  left join profiles p on p.id = n.author_id
  left join announcement_reads r
         on r.announcement_id = n.id and r.user_id = app.uid()
  where (not p_unread_only or r.read_at is null)
  order by n.is_published desc, coalesce(n.published_at, n.created_at) desc;
$$;


create or replace function public.list_meetings(
  p_department uuid default null,
  p_search     text default null
) returns table (
  id uuid, title text, meeting_date timestamptz,
  department_id uuid, department text,
  agenda text, decisions text, minutes text,
  created_by uuid, creator text,
  attendees bigint, attendee_names text, i_attended boolean,
  attachments bigint, linked_tasks bigint,
  can_manage boolean, updated_at timestamptz
)
language sql stable security invoker set search_path = public as $$
  select
    m.id, m.title, m.meeting_date,
    m.department_id, d.name_ar,
    m.agenda, m.decisions, m.minutes,
    m.created_by, c.full_name,
    (select count(*) from meeting_attendees x where x.meeting_id = m.id),
    (select string_agg(p.full_name, '، ' order by p.full_name)
       from meeting_attendees x join profiles p on p.id = x.user_id
      where x.meeting_id = m.id and x.attended),
    exists (select 1 from meeting_attendees x
             where x.meeting_id = m.id and x.user_id = app.uid()),
    (select count(*) from meeting_attachments x where x.meeting_id = m.id),
    (select count(*) from meeting_tasks x where x.meeting_id = m.id),
    app.manages_meeting(m.id),
    m.updated_at
  from meetings m
  left join departments d on d.id = m.department_id
  left join profiles c on c.id = m.created_by
  where (p_department is null or m.department_id = p_department)
    and (p_search is null or m.title ilike '%' || p_search || '%'
                          or m.decisions ilike '%' || p_search || '%')
  order by m.meeting_date desc;
$$;


-- تأكيد الاطّلاع: صفٌّ واحد للعضوة، والوقت من القاعدة
create or replace function public.ack_announcement(
  p_announcement uuid,
  p_acknowledge  boolean default true
) returns public.announcement_reads
language plpgsql security invoker set search_path = public as $$
declare r public.announcement_reads;
begin
  insert into announcement_reads (announcement_id, user_id, acknowledged)
  values (p_announcement, app.uid(), p_acknowledge)
  on conflict (announcement_id, user_id) do update
    -- لا يُسحب الإقرار: or القديمة تحفظه ولو أُرسل false
    set acknowledged = announcement_reads.acknowledged or excluded.acknowledged
  returning * into r;
  return r;
end $$;


create or replace function public.create_task(
  p_title       text,
  p_assignee    uuid default null,
  p_department  uuid default null,
  p_description text default null,
  p_due_date    date default null,
  p_priority    public.priority_level default 'normal'
) returns public.tasks
language plpgsql security invoker set search_path = public as $$
declare t public.tasks;
begin
  insert into tasks (title, description, department_id, assignee_id,
                     created_by, due_date, priority)
  values (p_title, p_description, p_department, p_assignee,
          app.uid(), p_due_date, p_priority)
  returning * into t;

  if p_assignee is not null and p_assignee <> app.uid() then
    -- بالأسماء لا بالترتيب: توقيع app.notify يضع link قبل entity_type،
    -- والترتيبُ الحدسيُّ يكتب معرّف المهمة في حقل الرابط بلا خطأ.
    perform app.notify(
      p_user        => p_assignee,
      p_kind        => 'task.assigned',
      p_title       => 'كُلِّفتِ بمهمة جديدة',
      p_body        => t.title,
      p_link        => '/app/tasks/',
      p_entity_type => 'task',
      p_entity_id   => t.id);
  end if;
  return t;
end $$;


-- ---------------------------------------------------------------------
-- 8. الصلاحيات
-- ---------------------------------------------------------------------

do $$
declare f text;
begin
  foreach f in array array[
    'public.list_tasks(public.task_status,uuid,boolean,text)',
    'public.list_announcements(boolean)',
    'public.list_meetings(uuid,text)',
    'public.ack_announcement(uuid,boolean)',
    'public.create_task(text,uuid,uuid,text,date,public.priority_level)'
  ] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

commit;
