-- الموضوعاتُ الإدارية: ما تتحدّث فيه المسؤولاتُ بعضُهنّ إلى بعض
--
-- التعليقُ على التقرير حيٌّ يُستعمل، لكنه لا يقوم إلا حيث يكون
-- تقرير. وما تحتاج فيه مسؤولةٌ إلى مسؤولةٍ ليس كلُّه تقريرًا. فكان
-- الكلامُ يذهب إلى واتساب، ويمضي فيه، ولا يبقى منه قرار.
--
-- فالموضوعُ هنا ليس محادثة: له من يوجَّه إليهنّ، وله حالٌ مفتوحة،
-- ولا يُغلق إلا بقرارٍ مكتوب. وهذا وحده ما لا تحسنه المحادثات.

create type topic_status as enum ('open', 'closed');

create table if not exists topics (
  id          uuid primary key default gen_random_uuid(),
  title       text not null,
  body        text not null,
  author_id   uuid not null references profiles(id) on delete restrict,
  status      topic_status not null default 'open',
  decision    text,
  closed_by   uuid references profiles(id) on delete set null,
  closed_at   timestamptz,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
comment on table topics is 'موضوعٌ إداريٌّ يُفتح بين المسؤولات ولا يُغلق إلا بقرار';
comment on column topics.decision is 'القرارُ الذي انتهى إليه. لا يُغلق الموضوعُ بدونه.';

create table if not exists topic_participants (
  topic_id uuid not null references topics(id) on delete cascade,
  user_id  uuid not null references profiles(id) on delete cascade,
  added_at timestamptz not null default now(),
  primary key (topic_id, user_id)
);
comment on table topic_participants is 'من وُجّه إليهنّ الموضوع. هنّ وحدهنّ من يقرأنه مع صاحبته.';

create table if not exists topic_replies (
  id         uuid primary key default gen_random_uuid(),
  topic_id   uuid not null references topics(id) on delete cascade,
  author_id  uuid not null references profiles(id) on delete restrict,
  body       text not null,
  created_at timestamptz not null default now()
);

create index if not exists idx_topics_status     on topics(status, created_at desc);
create index if not exists idx_topic_parts_user  on topic_participants(user_id);
create index if not exists idx_topic_replies_top on topic_replies(topic_id, created_at);

-- الصلاحيتان
insert into permissions (key, name_ar, category, description) values
  ('topics.use',      'فتحُ الموضوعات الإدارية والمشاركةُ فيها', 'الموضوعات', 'تفتح موضوعًا وتوجّهه إلى مسؤولاتٍ بعينها'),
  ('topics.view_all', 'الاطّلاعُ على كلّ الموضوعات',             'الموضوعات', 'تقرأ ما لم تُوجَّه إليها')
on conflict (key) do nothing;

-- رئيساتُ الأقسام. ومن أردتِ زيادتَها فمن صفحة الأدوار، لا من هنا.
-- ولم تُمنح «مسؤولة الحماية والخصوصية» عمدًا: دورُها رقابةٌ بلا اطّلاع.
insert into role_permissions (role_id, permission_key)
select r.id, 'topics.use' from roles r
where r.key in ('founder','deputy','circles_manager','specialists_officer','dept_officer','social_officer')
on conflict do nothing;

insert into role_permissions (role_id, permission_key)
select r.id, 'topics.view_all' from roles r where r.key = 'founder'
on conflict do nothing;

-- من يقرأ الموضوع: صاحبتُه، ومن وُجّه إليهنّ، ومن لها الاطّلاعُ على الكلّ.
create or replace function app.can_read_topic(p_topic uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select app.is_active() and exists (
    select 1 from public.topics t
    where t.id = p_topic and (
         app.has_perm('topics.view_all')
      or t.author_id = auth.uid()
      or exists (select 1 from public.topic_participants tp
                 where tp.topic_id = t.id and tp.user_id = auth.uid())
    )
  );
$$;

alter table topics             enable row level security;
alter table topic_participants enable row level security;
alter table topic_replies      enable row level security;

create policy topics_read on topics for select to authenticated
  using (app.can_read_topic(id));
create policy topics_insert on topics for insert to authenticated
  with check (app.is_active() and app.has_perm('topics.use')
              and author_id = auth.uid() and status = 'open');
-- لا يُغلق الموضوعَ إلا من فتحه أو من لها الاطّلاعُ على الكلّ.
create policy topics_update on topics for update to authenticated
  using (app.is_active() and (author_id = auth.uid() or app.has_perm('topics.view_all')))
  with check (app.is_active() and (author_id = auth.uid() or app.has_perm('topics.view_all')));

create policy topic_parts_read on topic_participants for select to authenticated
  using (app.can_read_topic(topic_id));
create policy topic_parts_insert on topic_participants for insert to authenticated
  with check (app.is_active() and exists (
    select 1 from topics t where t.id = topic_id and t.author_id = auth.uid()));
create policy topic_parts_delete on topic_participants for delete to authenticated
  using (app.is_active() and exists (
    select 1 from topics t where t.id = topic_id and t.author_id = auth.uid()));

create policy topic_replies_read on topic_replies for select to authenticated
  using (app.can_read_topic(topic_id));
-- ولا يُكتب في موضوعٍ أُغلق: القرارُ آخرُ ما فيه.
create policy topic_replies_insert on topic_replies for insert to authenticated
  with check (app.is_active() and author_id = auth.uid()
              and app.can_read_topic(topic_id)
              and exists (select 1 from topics t
                          where t.id = topic_id and t.status = 'open'));

-- لا يُغلق موضوعٌ بلا قرار، ولا تُبدَّل صاحبتُه، ولا يُفتح ما أُغلق
-- إلا بمحو قراره، فيبقى الغلقُ دائمًا مقرونًا بسببه.
create or replace function app.guard_topic_update()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.author_id is distinct from old.author_id then
    raise exception 'لا تُنقل الموضوعاتُ إلى صاحبةٍ أخرى';
  end if;
  if new.status = 'closed' and coalesce(btrim(new.decision), '') = '' then
    raise exception 'لا يُغلق الموضوعُ بلا قرارٍ مكتوب';
  end if;
  if new.status = 'closed' and old.status = 'open' then
    new.closed_by := auth.uid();
    new.closed_at := now();
  elsif new.status = 'open' then
    new.closed_by := null;
    new.closed_at := null;
  end if;
  new.updated_at := now();
  return new;
end $$;

create trigger trg_guard_topic_update before update on topics
  for each row execute function app.guard_topic_update();

-- التنبيهات: من وُجّه إليها تُخبَر، ومن في الموضوع يُخبَرن بكلِّ ردّ
-- وبالقرار. ولا تُخبَر المرأةُ بفعلِ نفسها.
create or replace function app.notify_topic_participant()
returns trigger language plpgsql security definer set search_path = '' as $$
declare t_title text; t_author uuid;
begin
  select title, author_id into t_title, t_author from public.topics where id = new.topic_id;
  if new.user_id is distinct from auth.uid() then
    perform app.notify(new.user_id, 'topic.added', 'وُجّه إليكِ موضوع',
      t_title, '/app/topics/?t=' || new.topic_id, 'topic', new.topic_id);
  end if;
  return new;
end $$;

create trigger trg_topic_participant_notify after insert on topic_participants
  for each row execute function app.notify_topic_participant();

create or replace function app.notify_topic_reply()
returns trigger language plpgsql security definer set search_path = '' as $$
declare t_title text; who text;
begin
  select title into t_title from public.topics where id = new.topic_id;
  select full_name into who from public.profiles where id = new.author_id;
  perform app.notify(u, 'topic.reply', 'ردٌّ جديد من ' || coalesce(who, 'عضوة'),
    t_title, '/app/topics/?t=' || new.topic_id, 'topic', new.topic_id)
  from (
    select author_id as u from public.topics where id = new.topic_id
    union
    select user_id from public.topic_participants where topic_id = new.topic_id
  ) s where s.u is distinct from new.author_id;
  return new;
end $$;

create trigger trg_topic_reply_notify after insert on topic_replies
  for each row execute function app.notify_topic_reply();

create or replace function app.notify_topic_closed()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status = 'closed' and old.status = 'open' then
    perform app.notify(u, 'topic.closed', 'أُغلق الموضوع بقرار',
      new.title, '/app/topics/?t=' || new.id, 'topic', new.id)
    from (
      select new.author_id as u
      union
      select user_id from public.topic_participants where topic_id = new.id
    ) s where s.u is distinct from auth.uid();
  end if;
  return new;
end $$;

create trigger trg_topic_closed_notify after update on topics
  for each row execute function app.notify_topic_closed();
