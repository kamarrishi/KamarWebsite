-- 0022 — ربط الموقع العام بالبوابة: الحقول العامة وتصنيفها
--
-- تُكمل 0020. وفُصلت عنها لا دُمجت فيها، لأن 0020 مُطبَّقة في القاعدة
-- منذ أمس: وتعديلُ هجرةٍ طُبّقت يجعل الملف يكذب على من يقرؤه بعد حين.

-- ١) محتوى البطاقة العامة.
--
-- كان مكتوبًا في ملف الموقع الثابت، ونُقل إلى هنا كي لا يضيع عند تحوّل
-- الموقع إلى القراءة من القاعدة. وهو محتوًى عامٌّ بطبعه، لا بيانات
-- داخلية: مؤهلٌ تُعلنه صاحبته، ومجالٌ تعمل فيه.
alter table public.profiles
  add column if not exists public_qualifications text[] not null default '{}',
  add column if not exists public_interests     text[] not null default '{}';

-- ٢) تجاوزٌ يدوي للتصنيف، لمن تظهر في غير موضع إدارتها.
--
-- مثالُه عضوةٌ في الإدارة العليا تمارس العمل النفسي فتُعرَض مع
-- الأخصائيات. والأصل أن يُشتقّ التصنيف من الإدارة فلا يختلف اثنان
-- على موضع أحد؛ وهذا العمود استثناءٌ يُكتب عن قصد، لا قاعدة.
alter table public.profiles add column if not exists public_group text
  check (public_group is null or public_group in ('specialists','supervisors','team'));

-- ٣) توحيد صيغة الأرقام في المصدر، لا في العرض وحده.
--
-- وصلت الأرقام بخمس صيغ: عربية ٠١٠، وبمسافات، وبـ+20، وسليمة.
-- وتصحيحها هنا ينفع البوابة والموقع معًا، ولا يُعاد عند كل واجهة.
--
-- ولولا ذلك لَما عمل رابط واتساب لمن كُتب رقمها بالعربية: فـ \D في
-- جافاسكريبت لا تَعُدّ ٠-٩ العربية أرقامًا، فتمسحها ويبقى الرابط فارغًا.
update public.profiles p set phone = sub.p
from (
  select id,
    case when left(d,2) = '20' and length(d) = 12 then '0' || substr(d,3) else d end as p
  from (
    select id, regexp_replace(translate(phone,'٠١٢٣٤٥٦٧٨٩','0123456789'), '[^0-9]', '', 'g') as d
    from public.profiles where phone is not null
  ) x
) sub
where p.id = sub.id and p.phone <> sub.p;

-- ٤) إعادة بناء النافذة العامة بالحقول الجديدة.
--
-- تبقى security_invoker = false عمدًا: النافذة مملوكةٌ لدورٍ مُخوَّل،
-- فتقرأ الجدول نيابةً عن غير المسجَّلين وتُظهر لهم المسموح وحده،
-- دون أن يُمنح anon أيَّ حقٍّ على profiles نفسه.
drop view if exists public.site_team;
create view public.site_team as
select
  p.full_name                             as name,
  coalesce(p.public_title, p.position_ar) as title,
  -- الرقم مرهونٌ بمفتاحه وحده. والموافقة على نشر الاسم ليست
  -- موافقةً على نشر الرقم، فلذلك فُصل المفتاحان من الأصل.
  case when p.publish_phone then p.phone end as whatsapp,
  coalesce(p.public_order, 999)           as sort_order,
  p.public_qualifications                 as qualifications,
  p.public_interests                      as interests,
  coalesce(p.public_group, case d.code
    when 'specialists' then 'specialists'
    when 'circles'     then 'supervisors'
    else 'team' end)                      as grp,
  coalesce((
    select array_agg(c.name_ar order by c.name_ar) from public.circles c
    where c.status = 'active' and (c.supervisor_id = p.id or c.specialist_id = p.id)
  ), '{}') as circles,
  case
    when exists (select 1 from public.circles c where c.specialist_id = p.id) then 'أخصائية'
    when exists (select 1 from public.circles c where c.supervisor_id = p.id) then 'مشرفة دائرة'
    else null
  end as role
from public.profiles p
left join public.departments d on d.id = p.department_id
-- الشرطان معًا: من أُوقف حسابه يختفي من الموقع ولو بقي مفتاحه مفتوحًا.
where p.is_active and p.publish_on_site;

alter view public.site_team set (security_invoker = false);
revoke all on public.site_team from public, anon, authenticated;
grant select on public.site_team to anon, authenticated;
