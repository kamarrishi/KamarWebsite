-- =====================================================================
-- وَنَس | المرحلة السابعة — حراسةُ الإحصاء والسجل، وإعدادات النظام
-- =====================================================================
--
-- يُنفَّذ بعد 0014_audit.sql.
--
-- ## العيب: صلاحيةٌ يحرسها إخفاءُ الرابط وحده
--
-- `stats.view` موجودةٌ في `permissions`، ومذكورةٌ في `NAV` فتُخفي رابط
-- الإحصائيات عمّن لا يملكها. و`member` لا تملكها. لكنّ الاختبار المباشر:
--
--     POST /rest/v1/rpc/stats_overview   (بتوكن ريم، عضوةُ فريق)
--     → 200 OK   {"totals":{"reports":1,"tasks":1,"circles":2, …}}
--
-- والأرقامُ نطاقُها صحيح — RLS رشّحتها إلى ما تراه ريم وحده، فلا تسريبَ
-- بيانات. لكنّ **الصلاحيةَ نفسها لم يحرسها إلا إخفاءُ زرّ**. وذاك نصُّ
-- ما نُهينا عنه: «طبّق الصلاحيات من قاعدة البيانات بـ RLS، مش بإخفاء
-- الأزرار».
--
-- والفرق بين الحالتين دقيقٌ ويستحقّ التصريح:
--
--   • **ماذا ترى** → ترشيحُ صفوف. وهذا كان مضبوطًا: RLS تفعله.
--   • **هل لكِ أن تنظر أصلًا** → قرارُ وصول. وهذا لم يكن يُفحَص.
--
-- فصفحةُ الإحصاء قرارٌ من النوع الثاني: المبادرةُ قد تقرّر أن الأرقام
-- المجمَّعة — ولو كانت أرقامَ المرء نفسه — لا تُفتح لكل عضوة. وذاك
-- قرارُها، تُعبّر عنه بمنح `stats.view` أو منعها، ولا يصحّ أن يُفرَّغ
-- القرارُ من معناه لأن الحراسة في `NAV` لا في القاعدة.
--
-- ونفسُ العلّة في `audit_summary`: من لا تملك `audit.view` كانت تراها
-- تردّ `{"total":0}` — صفرًا لا رفضًا. ولا تسريبَ في الصفر، لكنه **يكذب**:
-- يقول «لم يجرِ شيء» بدل «ليس لكِ أن تنظري». وهو أخو العيبين اللذين
-- سبقا: «بلا إدارة» عن إدارةٍ مخفيّة، و«١٠٠٪» على مقامٍ مرشَّح.
--
-- ## وإعدادات النظام
--
-- `settings.manage` كانت صلاحيةً بلا بابٍ تفتحه: الصفحة هيكلٌ فارغ.
-- فهنا بابُها، وفيه الحارس.

begin;

-- ---------------------------------------------------------------------
-- 2. حراسةُ الإحصاء والسجل — في 0013 لا هنا
-- ---------------------------------------------------------------------
-- الحارسُ أُضيف **داخل** `stats_overview` و`list_audit` و`audit_summary`
-- في `0013_stats.sql` نفسه، حيث تعيش أجسامُها. والسبب يستحقّ التدوين،
-- لأني جرّبتُ البديلَ أولًا فكسرتُه:
--
-- جعلتُ الدوالَّ الثلاثَ `_raw` وبنيتُ فوق كلٍّ منها غلافًا يحرسها، ثم
-- سحبتُ التنفيذَ من `_raw` كيلا يُستدعى مباشرةً. فرُفضت ريم كما أردتُ —
-- **ورُفضت سارةُ ونور كذلك**، وهما تملكان الصلاحية:
--
--     ⛔ 403 42501  permission denied for function stats_overview_raw
--
-- فالغلافُ `security invoker` يجري بهويّة المتصلة، فلا يقدر أن يستدعي
-- دالةً سُحب تنفيذُها من `authenticated`. ولو جعلتُه `definer` لجرى
-- الجسمُ بهويّة المالك، **فتجاوز RLS** — أي هدمُ تصميم 0013 كلِّه من
-- أجل حراسةِ بابٍ واحد.
--
-- فلا موضعَ للحارس إلا داخل الدالة: طبقتان في جسمٍ واحد — الحارسُ يفحص
-- «هل لكِ أن تنظري»، وRLS ترشّح «ماذا ترين».
--
-- ويبقى تنظيفُ ما خلّفته تلك المحاولة، إن كانت نُفِّذت:

do $$
declare f text;
begin
  foreach f in array array[
    'public.stats_overview_raw(date, date, uuid)',
    'public.audit_summary_raw(date, date)',
    'public.list_audit_raw(text, text, uuid, date, date, text, int, int)'
  ] loop
    execute format('drop function if exists %s;', f);
  end loop;
end $$;


-- ---------------------------------------------------------------------
-- 3. إعدادات النظام
-- ---------------------------------------------------------------------
-- القراءة: مفتوحةٌ لكل مَن سُجِّل دخولُها — فاسمُ النظام وشعارُه وحدُّ حجم
-- الملف تحتاجها الواجهةُ نفسها لتعمل. ولا شيء فيها سرّ.
--
-- الكتابة: `settings.manage` وحدها. وهي أضيقُ من الإدارة: تغييرُ حدّ
-- حجم الملف أو مدةِ التذكير قرارٌ يخصّ النظام كلَّه.

create or replace function public.list_settings()
returns table (key text, value jsonb, name_ar text, description text,
               updated_at timestamptz, updated_by_name text, may_edit boolean)
language sql stable security invoker set search_path = public as $$
  select s.key, s.value, s.name_ar, s.description, s.updated_at,
         p.full_name,
         coalesce(app.has_perm('settings.manage'), false)
    from public.settings s
    left join public.profiles p on p.id = s.updated_by
   order by s.key;
$$;

-- الكتابة definer، فالحارسُ بيدها: مفتاحٌ موجودٌ سلفًا فقط — لا تُخترع
-- مفاتيحُ من الواجهة، وإلا امتلأ الجدول بما لا يقرؤه أحد.
create or replace function public.save_setting(p_key text, p_value jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_old jsonb;
  v_name text;
begin
  perform app.require_perm('settings.manage');

  select value, name_ar into v_old, v_name
    from public.settings where key = p_key;

  if not found then
    raise exception 'لا إعداد بهذا المفتاح: %', p_key using errcode = '22023';
  end if;

  -- تحقّقٌ لكل مفتاحٍ على حدة. والحدُّ الأعلى 25 ليس اعتباطًا: هو حدُّ
  -- الحاوية في 0004، ورفعُه من هنا لا يرفعه هناك — فيصير الإعدادُ وعدًا
  -- يكذّبه التخزين.
  if p_key = 'files.max_mb' then
    if jsonb_typeof(p_value) <> 'number'
       or (p_value)::text::numeric not between 1 and 25 then
      raise exception 'حدّ حجم الملف رقمٌ بين 1 و25 (حدّ الحاوية نفسه)'
        using errcode = '22023';
    end if;
  elsif p_key = 'reports.remind_days' then
    if jsonb_typeof(p_value) <> 'number'
       or (p_value)::text::numeric not between 0 and 60 then
      raise exception 'مدة التذكير رقمٌ بين 0 و60 يومًا' using errcode = '22023';
    end if;
  elsif p_key in ('org.name', 'org.tagline') then
    if jsonb_typeof(p_value) <> 'string'
       or length(trim(both '"' from p_value::text)) < 2 then
      raise exception 'النص لا يقلّ عن حرفين' using errcode = '22023';
    end if;
  end if;

  update public.settings
     set value = p_value, updated_by = app.uid(), updated_at = now()
   where key = p_key;

  -- يُسجَّل المفتاحُ وقيمتاه: الإعداداتُ ليست محتوًى شخصيًّا، وتتبُّعُ
  -- «من غيّر حدَّ الحجم ومن ماذا إلى ماذا» هو عينُ ما يُدقَّق فيه.
  perform app.log('settings.update', 'setting', null,
    format('غُيِّر إعداد «%s»', coalesce(v_name, p_key)),
    jsonb_build_object('key', p_key, 'من', v_old, 'إلى', p_value));

  return p_value;
end $$;


-- ---------------------------------------------------------------------
-- 4. تسجيل النسخة الاحتياطية اليدوية
-- ---------------------------------------------------------------------
-- النسخُ نفسه يجري خارج النظام (DEPLOY القسم 10). وهذا يسجّل أنه جرى،
-- فمعرفةُ «متى آخر نسخة» جزءٌ من المسؤولية لا رفاهية.

create or replace function public.mark_backup_done(p_note text default null)
returns timestamptz language plpgsql security definer set search_path = '' as $$
declare v_now timestamptz := now();
begin
  perform app.require_perm('settings.manage');

  update public.settings
     set value = to_jsonb(v_now), updated_by = app.uid(), updated_at = v_now
   where key = 'backup.last_run';

  perform app.log('backup.marked', 'setting', null,
    'سُجِّلت نسخةٌ احتياطية يدوية',
    jsonb_build_object('at', v_now, 'note', left(coalesce(p_note, ''), 200)));

  return v_now;
end $$;


-- ---------------------------------------------------------------------
-- 5. الصلاحيات
-- ---------------------------------------------------------------------

do $$
declare f text;
begin
  foreach f in array array[
    'public.stats_overview(date, date, uuid)',
    'public.audit_summary(date, date)',
    'public.list_audit(text, text, uuid, date, date, text, int, int)',
    'public.list_settings()',
    'public.save_setting(text, jsonb)',
    'public.mark_backup_done(text)'
  ] loop
    execute format('revoke all on function %s from public, anon;', f);
    execute format('grant execute on function %s to authenticated;', f);
  end loop;
end $$;

commit;
