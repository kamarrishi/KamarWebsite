-- =====================================================================
-- وَنَس | فحص السلامة قبل النشر
-- =====================================================================
--
-- يُنفَّذ بعد كل الترحيلات، وقبل كل نشر.
--
-- `rls-tests.sql` يسأل: «هل الصلاحيات صحيحة؟» — وهذا يسأل سؤالًا آخر
-- أسبق منه: **«هل ما تستدعيه الواجهة موجودٌ أصلًا؟»**
--
-- والفرق عملي: دالةٌ ناقصة لا تُطلق خطأ أمنيًّا، بل تُعيد 404 فتعرض
-- الصفحةُ «تعذّر التحميل» — أو أسوأ: جدولًا فارغًا بلا رسالة. وصلاحيةٌ
-- يفحصها `can()` ولا وجود لها في `permissions` تُعيد false دائمًا، فيختفي
-- زرٌّ لا يعرف أحدٌ لماذا اختفى. وكلاهما عطبٌ صامت.
--
-- فالأسماء المذكورة هنا مستخرَجةٌ من ملفات الواجهة نفسها: كل
-- `rpc('…')`، وكل `from('…')`، وكل `can('…')`.

with want_fn(n) as (values
  ('ack_announcement'),('audit_summary'),('create_folder'),('create_schedule'),
  ('create_task'),('dashboard_stats'),('list_announcements'),('list_audit'),
  ('list_circles'),('list_meetings'),('list_reports'),('list_schedules'),
  ('list_tasks'),('log_action'),('log_export'),('mark_notifications_read'),
  ('my_folders'),('my_session'),('save_schedule_version'),('save_upload'),
  ('session_still_valid'),('set_circle_progress'),('stats_overview'),
  ('touch_last_sign_in'),('transition_report')),

want_tb(n) as (values
  ('announcement_reads'),('announcements'),('audit_log'),('circle_assistants'),
  ('circles'),('department_members'),('departments'),('file_versions'),
  ('files'),('folder_permissions'),('meeting_attendees'),('meetings'),
  ('notifications'),('permissions'),('profiles'),('report_attachments'),
  ('report_comments'),('report_status_history'),('report_types'),('reports'),
  ('role_permissions'),('roles'),('schedule_types'),('schedule_versions'),
  ('settings'),('tasks'),('user_permissions')),

want_pk(n) as (values
  ('announcements.publish'),('audit.view'),('circles.manage'),
  ('circles.manage_all'),('departments.manage'),('meetings.manage'),
  ('meetings.manage_all'),('reports.approve'),('reports.archive'),
  ('reports.create'),('reports.manage_all'),('reports.review'),
  ('roles.manage'),('schedules.manage'),('tasks.create'),('tasks.view_all'),
  ('users.manage'),('users.view'))

select jsonb_pretty(jsonb_build_object(

  -- 1. دوالُّ تستدعيها الواجهة ولا وجود لها
  'دوال ناقصة', (select coalesce(jsonb_agg(n order by n), '[]'::jsonb) from want_fn w
     where not exists (select 1 from pg_proc p
                         join pg_namespace ns on ns.oid = p.pronamespace
                        where ns.nspname = 'public' and p.proname = w.n)),

  -- 2. جداولُ تقرؤها الواجهة ولا وجود لها
  'جداول ناقصة', (select coalesce(jsonb_agg(n order by n), '[]'::jsonb) from want_tb w
     where not exists (select 1 from information_schema.tables t
                        where t.table_schema = 'public' and t.table_name = w.n)),

  -- 3. صلاحياتٌ يفحصها can() ولا وجود لها: تُعيد false أبدًا
  'صلاحيات ناقصة', (select coalesce(jsonb_agg(n order by n), '[]'::jsonb) from want_pk w
     where not exists (select 1 from public.permissions p where p.key = w.n)),

  -- 4. صلاحيةٌ لا يحرسها شيء: لا الواجهةُ تفحصها بـ can()، ولا سياسةٌ
  --    ولا دالّةٌ تذكرها. وهذه وحدها هي العطب.
  --
  --    وكان هذا البندُ أولَ أمرِه «غيرُ مستعملة في الواجهة» فحسب،
  --    فأخرج ستة عشر مفتاحًا أحدُها فقط كان عيبًا (stats.view، انظر
  --    SQL-REVIEW القسم 20) والخمسةَ عشر الباقية سليمة: تحرسها RLS لا
  --    `can()`. وقائمةٌ تصيح بلا ذئبٍ خمسَ عشرةَ مرّة يتوقّف المرءُ عن
  --    قراءتها — فصار البندُ يفتّش في أجسام الدوالّ وتعابير السياسات
  --    كذلك، ولا يُخرج إلا ما لا يحرسه موضعٌ واحد.
  'صلاحيات لا يحرسها شيء', (
     select coalesce(jsonb_agg(p.key order by p.key), '[]'::jsonb)
       from public.permissions p
      where p.key not in (select n from want_pk)
        -- لا تذكرها دالّة (require_perm / has_perm داخل جسمها)
        and not exists (
          select 1 from pg_proc pr
            join pg_namespace ns on ns.oid = pr.pronamespace
           where ns.nspname in ('public', 'app')
             and pr.prosrc like '%' || p.key || '%')
        -- ولا تذكرها سياسةُ صفوف
        and not exists (
          select 1 from pg_policy pol
           where coalesce(pg_get_expr(pol.polqual, pol.polrelid), '')
                 like '%' || p.key || '%'
              or coalesce(pg_get_expr(pol.polwithcheck, pol.polrelid), '')
                 like '%' || p.key || '%')),

  -- 5. جدولٌ بلا RLS = جدولٌ مكشوف
  'جداول بلا RLS', (select coalesce(jsonb_agg(c.relname order by c.relname), '[]'::jsonb)
     from pg_class c join pg_namespace ns on ns.oid = c.relnamespace
    where ns.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity),

  -- 6. جدولٌ عليه RLS بلا سياسةٍ واحدة: مغلقٌ تمامًا، وذاك عطبٌ أيضًا
  'جداول بلا سياسة أصلًا', (
     select coalesce(jsonb_agg(c.relname order by c.relname), '[]'::jsonb)
       from pg_class c join pg_namespace ns on ns.oid = c.relnamespace
      where ns.nspname = 'public' and c.relkind = 'r' and c.relrowsecurity
        and not exists (select 1 from pg_policy pol where pol.polrelid = c.oid)),

  -- 7. أيُّ صلاحيةٍ لدور anon: غير المسجَّلة لا تقرأ شيئًا
  'صلاحيات anon', (select coalesce(jsonb_agg(distinct table_name), '[]'::jsonb)
     from information_schema.role_table_grants
    where grantee = 'anon' and table_schema = 'public'),

  -- 8. سياسات FOR ALL: تحكم SELECT أيضًا، فتوسّع القراءة بإذن الكتابة
  'سياسات FOR ALL باقية', (
     select coalesce(jsonb_agg(c.relname || '.' || pol.polname order by c.relname), '[]'::jsonb)
       from pg_policy pol
       join pg_class c on c.oid = pol.polrelid
       join pg_namespace ns on ns.oid = c.relnamespace
      where ns.nspname = 'public' and pol.polcmd = '*'),

  -- 9. دوالُّ definer في public: كلُّ واحدةٍ تتجاوز RLS، فكلُّ واحدةٍ
  --    تحتاج حارسَها بيدها. تُراجَع واحدةً واحدة، ولا تزيد بلا سبب.
  'دوال definer في public', (
     select coalesce(jsonb_agg(p.proname order by p.proname), '[]'::jsonb)
       from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
      where ns.nspname = 'public' and p.prosecdef),

  -- 10. محفّزاتُ التدقيق: الستة عشر كلُّها موجودة؟
  'جداول حساسة بلا محفّز تدقيق', (
     select coalesce(jsonb_agg(t order by t), '[]'::jsonb)
       from unnest(array['profiles','roles','role_permissions','user_permissions',
                         'departments','folders','folder_permissions','files',
                         'file_versions','reports','schedules','circles','tasks',
                         'announcements','meetings','settings']) as t
      where not exists (
        select 1 from pg_trigger tg
          join pg_class c on c.oid = tg.tgrelid
          join pg_namespace ns on ns.oid = c.relnamespace
         where ns.nspname = 'public' and c.relname = t
           and tg.tgname = 'trg_audit_' || t)),

  -- 11. الدِّلاء خاصة؟ دلوٌ عام = كل ملفٍ فيه مقروءٌ بلا تسجيل دخول
  'دلاء عامة', (select coalesce(jsonb_agg(id), '[]'::jsonb)
     from storage.buckets where public),

  -- 12. وأخيرًا: هل بقي صفٌّ في السجل من المحفّز القديم؟
  'أسطر سجل بنسخ صفوف كاملة', (
     select count(*) from public.audit_log
      where summary is null and action in ('create','update','delete'))
)) as "فحص السلامة";
