-- ---------------------------------------------------------------------
-- الظهورُ على الموقع ليس من البيانات الشخصية
-- ---------------------------------------------------------------------
--
-- الحارسُ القديم (0003_rls.sql) منع العضوةَ أن ترفع صلاحيتَها عن نفسها:
-- الدور، والإدارة، وحالة التفعيل، والبريد. وهذا صحيحٌ وباقٍ كما هو.
--
-- لكنه ترك مفاتيحَ النشر مفتوحة. فكان في وسع أيِّ عضوةٍ نشطة أن تُظهر
-- نفسَها على موقع وَنَس العام، أو تكتب قدام اسمها أيَّ لقبٍ يقرؤه
-- الزوّار، أو تنقل نفسها من قائمة الإشراف إلى قائمة الأخصائيات.
--
-- والفرقُ الذي يقوم عليه هذا التعديل: أن تكتبَ المرأةُ عن نفسها شيءٌ،
-- وأن تُعلنَ نفسَها على الناس شيءٌ آخر. الأولُ حقُّها، فيُترك مفتوحًا
-- على سعته: المؤهلات، والاهتمامات، والصورة، والهاتف، والاسم.
-- والثاني قرارُ المبادرة، لأن قمر اشترطت ألا تظهر أخصائيةٌ لم تستقرَّ
-- في دائرتها بعد — وشرطٌ يُفرض من الواجهة وحدَها ليس شرطًا.
--
-- ويبقى رقمُها مفتوحًا لها: نشرُ رقمها إذنٌ تملكه هي، لا نحن.
-- ---------------------------------------------------------------------

create or replace function app.guard_profile_self_edit()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() = new.id and not app.has_perm('users.manage') then
    if new.role_id       is distinct from old.role_id
       or new.is_active  is distinct from old.is_active
       or new.department_id is distinct from old.department_id then
      raise exception 'لا يمكن تعديل الدور أو الإدارة أو حالة التفعيل ذاتيًا'
        using errcode = '42501';
    end if;

    -- البريد يتغيّر من auth.users عبر Edge Function، لا من هنا، وإلا
    -- لاختلف البريد المعروض عن بريد تسجيل الدخول الفعلي.
    if new.email is distinct from old.email then
      raise exception 'تغيير البريد يتم من إدارة الحسابات' using errcode = '42501';
    end if;

    -- الظهورُ على الموقع العام، واللقبُ الذي يُقرأ فيه، والقائمةُ التي
    -- تُعرض تحتها، وترتيبُها: هذه أربعةٌ تخصّ المبادرة لا صاحبةَ الملف.
    if new.publish_on_site is distinct from old.publish_on_site
       or new.public_title is distinct from old.public_title
       or new.public_group is distinct from old.public_group
       or new.public_order is distinct from old.public_order then
      raise exception 'الظهور على الموقع واللقب المعروض يُضبطان من إدارة الحسابات'
        using errcode = '42501';
    end if;
  end if;
  return new;
end $$;

-- المشغّلُ نفسُه قائمٌ من 0003، ويشير إلى الدالة بالاسم، فيلتقط
-- هذا التعريفَ الجديد من غير إعادة إنشاء.
