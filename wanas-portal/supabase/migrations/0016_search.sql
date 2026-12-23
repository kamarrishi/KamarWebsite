-- =====================================================================
-- وَنَس | المرحلة السابعة — البحث الشامل
-- =====================================================================
--
-- يُنفَّذ بعد 0015_settings.sql.
--
-- ## لماذا هذه الدالة أخطرُ ما في المشروع
--
-- كلُّ صفحةٍ قبلها تسأل عن بابٍ واحد: التقارير، أو الملفات، أو الدوائر.
-- وهذه تسأل عن **الأبواب كلِّها دفعةً واحدة**. فإن كُتبت `security
-- definer` صارت بابًا خلفيًّا يلتفّ على كل سياسةٍ بُنيت في سبع مراحل:
-- عضوةٌ تكتب كلمةً في مربّع بحثٍ فتقرأ عناوينَ تقارير إدارةٍ أخرى،
-- وأسماءَ ملفاتٍ لا تملك مجلَّداتِها.
--
-- ولا يكفي أن «أضيف شرطَ الإدارة» في كل فرع: ذاك نسخةٌ ثالثةٌ من
-- السياسات بعد نسختها في RLS، وأيُّ غفلةٍ فيها تسريب. وقد رأينا هذا
-- مرتين: في `dashboard_stats` (نسخةٌ يدوية لكل سياسة) وفي `audit_row`
-- (نسخةٌ من البيانات نفسها).
--
-- فهي `security invoker`، والفروعُ كلُّها تختار من **الجداول الأساسية
-- مباشرةً**: لا view، ولا دالةٍ definer، ولا جدولٍ وسيط. فتمرُّ كلُّ
-- قراءةٍ بسياستها هي، ويصير البحثُ عاجزًا بنيويًّا عن إظهار ما لا
-- يُفتح في صفحته.
--
-- ## وما لا يُبحَث فيه
--
-- لا يُبحَث في `audit_log`: سياستُه تحرسه (audit.view)، لكن إقحامَه هنا
-- يجعل كلمةً واحدة تَمسح السجلَّ كلَّه لمن تملك الصلاحية بلا مرشّحاته
-- ولا ترقيمِ صفحاته. وللسجل صفحتُه.
--
-- ولا يُبحَث في `file_versions.storage_path`: المسارُ **هو** الصلاحية
-- (SQL-REVIEW القسم 13)، ولا يُعرض في نتيجةٍ بحالٍ.

begin;

create or replace function public.search_all(
  p_q     text,
  p_limit int default 40
)
returns table (
  kind    text,
  id      uuid,
  title   text,
  snippet text,
  meta    text,
  link    text,
  at      timestamptz,
  rank    int
)
language sql stable security invoker set search_path = public as $$
  with q as (
    -- نصٌّ أقصر من حرفين يُعيد لا شيء: بحثٌ بحرفٍ واحد يمسح كل شيء
    -- بلا فائدة، ويُثقل القاعدة.
    select case when length(trim(coalesce(p_q, ''))) >= 2
                then '%' || trim(p_q) || '%' end as pat
  )

  -- التقارير
  -- ترتيبُ الوصلات مقصود: `from a, b left join c on c.x = a.y` تُفسَّر
  -- `a, (b left join c)` فيصير `a` خارج الوصلة ويُرفض الاستعلام. فـ q
  -- أولًا دائمًا، والوصلةُ كلُّها بعدها.
  select 'report', r.id, r.title,
         left(coalesce(r.summary, ''), 160),
         coalesce(d.name_ar, 'بلا إدارة'),
         '/app/reports/view.html?id=' || r.id,
         r.created_at,
         case when r.title ilike q.pat then 1 else 2 end
    from q, reports r
    left join departments d on d.id = r.department_id
   where q.pat is not null
     and (r.title ilike q.pat or r.summary ilike q.pat or r.details ilike q.pat)

  union all

  -- الملفات. والمجلَّدُ يظهر في meta، فإن كان خارج نطاقها لم يظهر الملفُّ
  -- أصلًا: سياسةُ files تشترط folder_access.
  select 'file', f.id, f.name,
         left(coalesce(f.description, ''), 160),
         coalesce(fo.name, '—'),
         '/app/files/index.html?folder=' || f.folder_id,
         f.created_at,
         case when f.name ilike q.pat then 1 else 2 end
    from q, files f
    left join folders fo on fo.id = f.folder_id
   where q.pat is not null
     and (f.name ilike q.pat or f.description ilike q.pat)
     and not f.is_archived

  union all

  -- المجلَّدات
  select 'folder', fo.id, fo.name,
         left(coalesce(fo.description, ''), 160),
         'مجلد',
         '/app/files/index.html?folder=' || fo.id,
         fo.created_at,
         1
    from q, folders fo
   where q.pat is not null and fo.name ilike q.pat

  union all

  -- الدوائر
  select 'circle', c.id, c.name_ar,
         left(coalesce(c.description, coalesce(c.topic, '')), 160),
         coalesce(d.name_ar, 'بلا إدارة'),
         '/app/circles/index.html',
         c.created_at,
         case when c.name_ar ilike q.pat then 1 else 2 end
    from q, circles c
    left join departments d on d.id = c.department_id
   where q.pat is not null
     and (c.name_ar ilike q.pat or c.description ilike q.pat
          or c.topic ilike q.pat or c.code ilike q.pat)

  union all

  -- المهام
  select 'task', t.id, t.title,
         left(coalesce(t.description, ''), 160),
         coalesce(d.name_ar, 'بلا إدارة'),
         '/app/tasks/index.html',
         t.created_at,
         case when t.title ilike q.pat then 1 else 2 end
    from q, tasks t
    left join departments d on d.id = t.department_id
   where q.pat is not null
     and (t.title ilike q.pat or t.description ilike q.pat)

  union all

  -- التعاميم. المسودّاتُ تظهر لمن تراها بسياستها، لا لكل باحثة.
  select 'announcement', a.id, a.title,
         left(coalesce(a.body, ''), 160),
         case when a.is_published then 'منشور' else 'مسودة' end,
         '/app/announcements/index.html',
         a.created_at,
         case when a.title ilike q.pat then 1 else 2 end
    from q, announcements a
   where q.pat is not null
     and (a.title ilike q.pat or a.body ilike q.pat)

  union all

  -- الاجتماعات: العنوانُ وجدولُ الأعمال والقرارات. والمحضرُ كذلك،
  -- فمن تقرأ الاجتماعَ تقرأ محضره — وسياسةُ meetings هي التي تقرّر.
  select 'meeting', m.id, m.title,
         left(coalesce(m.decisions, coalesce(m.agenda, '')), 160),
         to_char(m.meeting_date, 'YYYY-MM-DD'),
         '/app/meetings/index.html',
         m.created_at,
         case when m.title ilike q.pat then 1 else 2 end
    from q, meetings m
   where q.pat is not null
     and (m.title ilike q.pat or m.agenda ilike q.pat
          or m.decisions ilike q.pat or m.minutes ilike q.pat)

  union all

  -- الخطط
  select 'schedule', s.id, s.title,
         left(coalesce(s.description, ''), 160),
         coalesce(d.name_ar, 'بلا إدارة'),
         '/app/schedules/index.html',
         s.created_at,
         case when s.title ilike q.pat then 1 else 2 end
    from q, schedules s
    left join departments d on d.id = s.department_id
   where q.pat is not null
     and (s.title ilike q.pat or s.description ilike q.pat
          or s.period_label ilike q.pat)

  union all

  -- الفريق: الاسمُ والمنصب. ولا بريدَ ولا هاتف في نتيجة بحث — من
  -- أرادتهما ففي صفحة الفريق، حيث تحرسهما سياستُها.
  select 'person', p.id, p.full_name,
         coalesce(p.position_ar, ''),
         coalesce(d.name_ar, 'بلا إدارة'),
         '/app/team/index.html',
         p.created_at,
         case when p.full_name ilike q.pat then 1 else 2 end
    from q, profiles p
    left join departments d on d.id = p.department_id
   where q.pat is not null
     and (p.full_name ilike q.pat or p.position_ar ilike q.pat)

  union all

  -- الإدارات
  select 'department', d.id, d.name_ar,
         left(coalesce(d.description, ''), 160),
         'إدارة',
         '/app/departments/index.html',
         d.created_at,
         1
    from q, departments d
   where q.pat is not null
     and (d.name_ar ilike q.pat or d.description ilike q.pat)

  -- الترتيبُ بالرقم لا بالاسم: في `union` تُنسَب أسماءُ الأعمدة إلى
  -- الفرع الأول لا إلى معاملات الخرج، فـ `order by rank` تُرفض.
  -- والرقمان: 8 = rank (مطابقةُ العنوان قبل مطابقةِ المتن)، 7 = at.
  order by 8, 7 desc nulls last
   limit greatest(1, least(coalesce(p_limit, 40), 120));
$$;

comment on function public.search_all is
  'بحثٌ عابرٌ للأقسام. security invoker إلزامًا: كلُّ فرعٍ يختار من '
  'الجدول الأساسي فيمرّ بسياسته. انظر 0016 — definer هنا بابٌ خلفي.';

revoke all on function public.search_all(text, int) from public, anon;
grant execute on function public.search_all(text, int) to authenticated;


-- ---------------------------------------------------------------------
-- فهارس البحث
-- ---------------------------------------------------------------------
-- ilike '%…%' لا يستفيد من فهرس btree. و pg_trgm يجعلها تستفيد.
-- والبديل — tsvector — أدقُّ للغات الأوروبية، لكن ترتيبَه العربيَّ
-- يحتاج معجمًا لا تملكه القاعدة، فيصير البحثُ عن «تقرير» لا يجد
-- «التقارير». فالثلاثيّاتُ أصدقُ هنا.

create extension if not exists pg_trgm;

create index if not exists idx_reports_title_trgm
  on public.reports using gin (title gin_trgm_ops);
create index if not exists idx_files_name_trgm
  on public.files using gin (name gin_trgm_ops);
create index if not exists idx_folders_name_trgm
  on public.folders using gin (name gin_trgm_ops);
create index if not exists idx_circles_name_trgm
  on public.circles using gin (name_ar gin_trgm_ops);
create index if not exists idx_tasks_title_trgm
  on public.tasks using gin (title gin_trgm_ops);
create index if not exists idx_announcements_title_trgm
  on public.announcements using gin (title gin_trgm_ops);
create index if not exists idx_meetings_title_trgm
  on public.meetings using gin (title gin_trgm_ops);
create index if not exists idx_profiles_name_trgm
  on public.profiles using gin (full_name gin_trgm_ops);

commit;
