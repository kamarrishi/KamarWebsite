-- التنبيهُ يخرج من البوابة إلى بريدها
--
-- الملخّصُ الأسبوعيُّ يحمل الخبرَ إلى مجموعةِ الإدارة، وهذا يحمله
-- إلى كلِّ امرأةٍ على حدة. فما يخصّها وحدها لا يُكتب في مجموعة.
--
-- ولم تُبنَ دالةُ حافّة (Edge Function): القاعدةُ تكفي. pg_net يرسل،
-- وpg_cron يوقّت، والمفتاحُ في الخزنة لا يراه أحد — لا الواجهة،
-- ولا من كتب هذا الملفّ.

create extension if not exists pg_net with schema extensions;

insert into settings (key, value, name_ar, description) values
  ('email_from', '"وَنَس <no-reply@kamarrishi.com>"'::jsonb, 'عنوانُ المُرسِل',
   'يجب أن يكون نطاقُه موثَّقًا عند مزوّد البريد، وإلا رُفضت الرسائل')
on conflict (key) do nothing;

alter table notifications add column if not exists emailed_at timestamptz;
comment on column notifications.emailed_at is 'متى خرج هذا التنبيهُ بريدًا. فارغٌ يعني لم يخرج بعد.';

-- سبعةٌ وسبعون تنبيهًا قديمًا غيرُ مقروء. ولو تُركت لخرجت كلُّها
-- دفعةً واحدة في أول ليلة، فتصل المرأةَ أخبارُ أسبوعٍ مضى. تُعدّ
-- مُرسَلةً، ويبدأ البريدُ من اليوم.
update notifications set emailed_at = now() where emailed_at is null;

alter table profiles add column if not exists email_notifications boolean not null default true;
comment on column profiles.email_notifications is 'هل تصلها التنبيهاتُ بريدًا. لها أن تُغلقه عن نفسها.';

create table if not exists email_log (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid references profiles(id) on delete set null,
  to_email    text not null,
  subject     text not null,
  how_many    int not null,
  request_id  bigint,
  created_at  timestamptz not null default now()
);
alter table email_log enable row level security;
create policy email_log_read on email_log for select to authenticated
  using (app.has_perm('users.manage'));
comment on table email_log is 'ما أُرسل ومتى. لا نصَّ الرسالة، بل أثرُها — ليُعرف إن سكت البريد.';

-- المفتاحُ من الخزنة. إن لم يكن ثَمّ مفتاحٌ سكت كلُّ شيء ولم يُخطئ.
create or replace function app.resend_key()
returns text language sql stable security definer set search_path = '' as $fn$
  select decrypted_secret from vault.decrypted_secrets where name = 'RESEND_API_KEY' limit 1;
$fn$;

create or replace function app.send_pending_emails()
returns int language plpgsql security definer set search_path = '' as $fn$
declare
  v_key     text := app.resend_key();
  v_from    text;
  v_row     record;
  v_item    record;
  v_list    text;
  v_subject text;
  v_html    text;
  v_req     bigint;
  v_count   int := 0;
begin
  if coalesce(v_key, '') = '' then
    return 0;                       -- لا مفتاحَ بعد. يُنتظر، ولا يُشتكى.
  end if;
  -- settings.value من نوع jsonb، فيُستخرج نصُّه لا يُؤخذ كما هو.
  select coalesce((select s.value #>> '{}' from public.settings s where s.key = 'email_from'),
                  'وَنَس <no-reply@kamarrishi.com>') into v_from;

  for v_row in
    select p.id, p.full_name, u.email
    from public.profiles p
    join auth.users u on u.id = p.id
    where p.is_active and p.email_notifications
      and u.email is not null
      and exists (select 1 from public.notifications n
                  where n.user_id = p.id and not n.is_read and n.emailed_at is null)
  loop
    v_list := '';
    for v_item in
      select n.title, n.body, n.link
      from public.notifications n
      where n.user_id = v_row.id and not n.is_read and n.emailed_at is null
      order by n.created_at
      limit 20
    loop
      v_list := v_list
        || '<li style="margin-bottom:10px"><b>'
        || replace(replace(v_item.title, '&', '&amp;'), '<', '&lt;')
        || '</b>'
        || case when coalesce(v_item.body, '') = '' then ''
                else '<br><span style="color:#6b5240">'
                     || replace(replace(v_item.body, '&', '&amp;'), '<', '&lt;')
                     || '</span>' end
        || '</li>';
    end loop;

    select count(*) into v_count
      from public.notifications n
      where n.user_id = v_row.id and not n.is_read and n.emailed_at is null;

    v_subject := case when v_count = 1 then 'عندكِ شيءٌ في بوابة وَنَس'
                      else 'عندكِ ' || v_count::text || ' أشياءَ في بوابة وَنَس' end;

    v_html :=
      '<div dir="rtl" style="font-family:system-ui,Segoe UI,Arial;background:#f5ece0;'
      || 'padding:26px;color:#4a3728">'
      || '<div style="max-width:560px;margin:auto;background:#fdfaf6;border:1px solid #ddcbb5;'
      || 'border-radius:14px;padding:24px">'
      || '<h2 style="margin:0 0 4px;font-size:19px">وَنَس</h2>'
      || '<p style="margin:0 0 18px;color:#8c6f57;font-size:13px">رفيقة النفس في وحدتها</p>'
      || '<p style="font-size:15px;line-height:1.9">أهلًا '
      || replace(coalesce(v_row.full_name, ''), '<', '&lt;') || '،</p>'
      || '<ul style="font-size:14.5px;line-height:1.85;padding-inline-start:20px">'
      || v_list || '</ul>'
      || '<p style="margin-top:22px"><a href="https://wanas-portal.pages.dev/app/" '
      || 'style="background:#4a3728;color:#fdfaf6;text-decoration:none;padding:11px 22px;'
      || 'border-radius:9px;display:inline-block;font-size:14px">افتحي البوابة</a></p>'
      || '<p style="margin-top:22px;color:#8c6f57;font-size:12px;line-height:1.8">'
      || 'تصلكِ هذه الرسالةُ لأن لكِ حسابًا في بوابة وَنَس الإدارية. '
      || 'ولكِ أن توقفيها من صفحة «ملفّي».</p>'
      || '</div></div>';

    select net.http_post(
      url := 'https://api.resend.com/emails',
      headers := jsonb_build_object(
        'Authorization', 'Bearer ' || v_key,
        'Content-Type', 'application/json'),
      body := jsonb_build_object(
        'from', v_from, 'to', array[v_row.email],
        'subject', v_subject, 'html', v_html)
    ) into v_req;

    insert into public.email_log (user_id, to_email, subject, how_many, request_id)
      values (v_row.id, v_row.email, v_subject, v_count, v_req);

    update public.notifications set emailed_at = now()
      where user_id = v_row.id and not is_read and emailed_at is null;
  end loop;

  return (select count(*)::int from public.email_log where created_at > now() - interval '1 minute');
end $fn$;

revoke all on function app.send_pending_emails() from public, anon, authenticated;

-- مرّةً في اليوم، لا مع كلِّ تنبيه: الرسالةُ الواحدةُ تُقرأ، والعشرُ
-- تُهمل. 17:00 ت.ع = 19:00 بتوقيت القاهرة، حين يكون المساءُ قد بدأ.
select cron.schedule(
  'wanas-notification-emails',
  '0 17 * * *',
  $cmd$ select app.send_pending_emails(); $cmd$
);
