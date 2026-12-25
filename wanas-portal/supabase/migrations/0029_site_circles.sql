-- ============================================================
-- نافذةُ الدوائر للموقع العام
-- ============================================================
--
-- على منوال site_team: نافذةٌ واحدةٌ محدودةُ الحقول، تُقرأ نيابةً
-- عن غير المسجَّلين، ولا يُمنح anon حقٌّ على الجدول نفسه. فالدوائرُ
-- تبقى مغلقةً كما كانت، ولا يخرج منها إلا ما في هذه النافذة.
--
-- وما لا يخرج:
--   notes          — ملاحظاتُ التنسيق الداخلية
--   sessions_done  — متابعةُ الإدارة لعدد اللقاءات
--   supervisor_id  — أسماءُ الأشخاص تخرج من site_team وحدها،
--   specialist_id    حيث يحرسها مفتاحُ النشر لكلِّ امرأةٍ على حدة.
--                    فمن خرجت من الفريق اختفى اسمُها، ومن لم تأذن
--                    لم يظهر. ولو نُسخ الاسم هنا نصًّا لانفلت من
--                    ذلك الحرس.
--
-- والدائرةُ الموقوفة لا تخرج: الموقعُ يعرض ما هو قائمٌ اليوم.
-- ============================================================

drop view if exists public.site_circles;
create view public.site_circles as
select
  c.name_ar      as name,
  c.description  as description,
  c.topic        as topic,
  c.target_group as grp,
  c.age_group    as ages,
  c.format       as format,
  c.tags         as tags
from public.circles c
where c.status = 'active';

alter view public.site_circles set (security_invoker = false);
revoke all on public.site_circles from public, anon, authenticated;
grant select on public.site_circles to anon, authenticated;

comment on view public.site_circles is
  'الدوائرُ كما تُعرض على الموقع العام. بلا ملاحظاتٍ داخلية وبلا أسماء.';
