-- ============================================================
-- أن ترى الأخصائيةُ دائرتَها
-- ============================================================
--
-- كُتبت app.can_read_circle يوم كانت الدائرةُ تعرف مشرفتَها وحدها.
-- ثم أُضيف إليها عمودُ specialist_id ولم تُحدَّث الدالة. فبقيت
-- الأخصائيةُ لا ترى الدائرةَ التي تقودها: هي في «إدارة الأخصائيات
-- والمشرفات»، والدوائرُ كلُّها في «إدارة الدوائر»، فلا يُسعفها شرطُ
-- الإدارة ولا شرطُ الإشراف.
--
-- أربعٌ وعشرون امرأةً على هذا الحال. ولم يظهر الخللُ لأن أحدًا لم
-- يحتج إلى اختيار دائرته من قبل، حتى صار التقريرُ يُنسب إلى دائرة.
--
-- ولا يُوسَّع هنا شيءٌ آخر: من لم تكن أخصائيةَ دائرةٍ ولا مشرفتَها
-- ولا من إدارتها ولا مساعدةً فيها، فحالُها كما كانت.
-- ============================================================

create or replace function app.can_read_circle(p_circle uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select app.is_active() and exists (
    select 1 from public.circles c
    where c.id = p_circle and (
         app.has_perm('circles.view_all')
      or c.supervisor_id = auth.uid()
      or c.specialist_id = auth.uid()
      or c.department_id in (select app.my_departments())
      or exists (
           select 1 from public.circle_assistants ca
           where ca.circle_id = c.id and ca.user_id = auth.uid())
    )
  );
$$;
