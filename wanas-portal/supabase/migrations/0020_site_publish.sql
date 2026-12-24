-- =====================================================================
-- وَنَس | 0020 — النشر على الموقع العام
--
-- الغرض: أن يُدار ظهور الفريق على موقع وَنَس العام من البوابة نفسها،
-- فمن يُوقَف حسابه يختفي من الموقع في اللحظة نفسها بلا تدخّل.
--
-- والمبدأ الحاكم هنا: الموافقةُ على جمع البيانات داخليًّا ليست موافقةً
-- على نشرها. فالأرقام والبُرُد جُمعت ليتواصل الفريق، لا ليقرأها الناس.
-- ولذلك كل مفتاحٍ هنا مغلقٌ افتراضيًّا، ويُفتح باليد ولكل شخصٍ وحده.
-- =====================================================================

alter table public.profiles
  add column if not exists publish_on_site boolean not null default false,
  add column if not exists publish_phone   boolean not null default false,
  add column if not exists public_title    text,
  add column if not exists public_order    integer;

comment on column public.profiles.publish_on_site is
  'مغلق افتراضيًا. لا يُفتح إلا بيد مسؤول، ولكل شخص على حدة.';
comment on column public.profiles.publish_phone is
  'منفصل عن publish_on_site عمدًا: الموافقة على نشر الاسم ليست موافقة على نشر الرقم.';

-- ---------------------------------------------------------------------
-- النافذة الوحيدة المفتوحة للعامة.
--
-- تُعدَّد الحقول صراحةً ولا يُكتب select *، كي لا يُضيف عمودٌ جديد نفسه
-- إلى العلن بلا قرار. ولا بريد هنا ألبتة، ولا معرّفٌ داخلي، ولا إدارة،
-- ولا آخر دخول — لأن شيئًا من ذلك لا يخصّ زائر الموقع.
-- ---------------------------------------------------------------------
drop view if exists public.site_team;
create view public.site_team as
select
  p.full_name                                   as name,
  coalesce(p.public_title, p.position_ar)       as title,
  case when p.publish_phone then p.phone end    as whatsapp,
  coalesce(p.public_order, 999)                 as sort_order,
  coalesce((
    select array_agg(c.name_ar order by c.name_ar)
    from public.circles c
    where c.status = 'active'
      and (c.supervisor_id = p.id or c.specialist_id = p.id)
  ), '{}') as circles,
  case
    when exists (select 1 from public.circles c where c.specialist_id = p.id) then 'أخصائية'
    when exists (select 1 from public.circles c where c.supervisor_id = p.id) then 'مشرفة دائرة'
    else null
  end as role
from public.profiles p
where p.is_active and p.publish_on_site;

-- العرض بصلاحية مالك النافذة لا القارئ، لتتجاوز RLS على profiles.
-- وهذا آمنٌ هنا لأن النافذة نفسها تحمل الشرط: is_active و publish_on_site.
alter view public.site_team set (security_invoker = false);

revoke all on public.site_team from public, anon, authenticated;
grant select on public.site_team to anon, authenticated;
