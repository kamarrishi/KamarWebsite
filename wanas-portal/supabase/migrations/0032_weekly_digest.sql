-- ملخّصُ الأسبوع: نصٌّ يُنسخ إلى حيث يقرأ الفريقُ فعلًا
--
-- البوابةُ تُنبّه، لكنّ التنبيهَ لا يخرج منها. ثلاثٌ وعشرون امرأةً
-- لها تنبيهٌ لم تدخل بعده، وتقريران ينتظران من يفتحهما منذ ستٍّ
-- وثلاثين ساعةً وثلاثَ عشرة. فالبناءُ كلُّه معلَّقٌ على أن تتذكّر
-- المرأةُ أن تفتح موقعًا، ولا أحد يتذكّر.
--
-- فلا يُنتظر أن يأتين إلى الخبر، بل يُحمل الخبرُ إلى حيث هنّ.
--
-- وفي النصّ قاعدةٌ واحدة: يُذكر الاسمُ حيث يَنفع صاحبتَه — من
-- أرسلت تقريرًا تنتظر — ولا يُذكر حيث يَجرحها. فمن لم تدخل
-- البوابةَ تُعدّ ولا تُسمّى، لأن هذا النصَّ يُلصق في مجموعة.

create or replace function public.weekly_digest()
returns text language plpgsql stable security definer set search_path = '' as $$
declare
  v_out text;
  v_lines text := '';
  v_n int;
  v_row record;
  v_months text[] := array['يناير','فبراير','مارس','أبريل','مايو','يونيو',
                           'يوليو','أغسطس','سبتمبر','أكتوبر','نوفمبر','ديسمبر'];
  v_today date := current_date;
begin
  if not app.is_active() then
    raise exception 'الحسابُ موقوف';
  end if;
  if not (app.has_perm('stats.view_all') or app.has_perm('users.manage')) then
    raise exception 'ليس لكِ هذا الملخّص';
  end if;

  v_out := 'وَنَس — ملخّص الأسبوع' || chr(10)
        || extract(day from v_today)::text || ' '
        || v_months[extract(month from v_today)::int] || ' '
        || extract(year from v_today)::text || chr(10);

  -- ما ينتظر فعلًا. هذا أولُ ما يُقرأ، ولذلك هو أولُ ما يُكتب.
  v_lines := '';
  for v_row in
    select r.title, p.full_name,
           round(extract(epoch from (now() - r.submitted_at)) / 3600)::int as saa
    from public.reports r join public.profiles p on p.id = r.author_id
    where r.status in ('submitted', 'in_review')
    order by r.submitted_at
  loop
    v_lines := v_lines || '   – ' || v_row.full_name || ' · '
            || v_row.title || ' · منذ ' || v_row.saa::text || ' ساعة' || chr(10);
  end loop;
  if v_lines = '' then
    v_out := v_out || chr(10) || '• لا تقارير تنتظر المراجعة. ✓' || chr(10);
  else
    v_out := v_out || chr(10) || '• تقارير تنتظر من يفتحها:' || chr(10) || v_lines;
  end if;

  -- الموضوعاتُ المفتوحة التي لم يردّ عليها أحد
  v_lines := '';
  for v_row in
    select t.title, p.full_name,
           round(extract(epoch from (now() - t.created_at)) / 86400)::int as ayyam
    from public.topics t join public.profiles p on p.id = t.author_id
    where t.status = 'open'
      and not exists (select 1 from public.topic_replies tr where tr.topic_id = t.id)
    order by t.created_at
  loop
    v_lines := v_lines || '   – ' || v_row.full_name || ' · '
            || v_row.title || ' · منذ ' || v_row.ayyam::text || ' يوم' || chr(10);
  end loop;
  if v_lines <> '' then
    v_out := v_out || chr(10) || '• موضوعات مفتوحة بلا ردّ:' || chr(10) || v_lines;
  end if;

  -- ما جرى في الأسبوع
  -- العددُ العربيُّ لا يستقيم بالتركيب الواحد: الثلاثةُ إلى العشرة
  -- جمعٌ، وما فوقها مفردٌ منصوب. والفعلُ يُقدَّم ليسلمَ من ذلك كلِّه.
  select count(*) into v_n from public.reports where created_at > now() - interval '7 days';
  v_out := v_out || chr(10) || '• هذا الأسبوع: ' || case
    when v_n = 0 then 'لم يُكتب تقرير'
    when v_n = 1 then 'كُتب تقريرٌ واحد'
    when v_n = 2 then 'كُتب تقريران'
    when v_n <= 10 then 'كُتبت ' || v_n::text || ' تقارير'
    else 'كُتب ' || v_n::text || ' تقريرًا' end;
  select count(*) into v_n from public.reports
    where status = 'approved' and approved_at > now() - interval '7 days';
  v_out := v_out || case when v_n = 0 then '، ولم يُعتمد منها شيء.'
                         else '، واعتُمد منها ' || v_n::text || '.' end || chr(10);

  -- تُعدّ ولا تُسمّى
  select count(*) into v_n
    from public.profiles p
    where p.is_active and (p.last_sign_in_at is null or p.last_sign_in_at < now() - interval '7 days');
  if v_n > 0 then
    v_out := v_out || chr(10) || '• ' || v_n::text
          || ' عضوةً لم تفتح البوابة هذا الأسبوع.' || chr(10);
  end if;

  select count(*) into v_n from public.circles
    where status = 'active' and supervisor_id is null;
  if v_n > 0 then
    v_out := v_out || chr(10) || '• ' || v_n::text || ' دائرةً ما زالت بلا مشرفة.' || chr(10);
  end if;

  v_out := v_out || chr(10) || 'البوابة: wanas-portal.pages.dev';
  return v_out;
end $$;

revoke all on function public.weekly_digest() from public, anon;
grant execute on function public.weekly_digest() to authenticated;
comment on function public.weekly_digest is 'نصُّ ملخّصِ الأسبوع، يُنسخ إلى حيث يقرأ الفريق. يُسمّي من ينتظرها خير، ويَعُدّ من سواها.';
