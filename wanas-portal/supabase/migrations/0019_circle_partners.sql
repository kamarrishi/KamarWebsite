-- ---------------------------------------------------------------------
-- 0019 — مَن يشتركان في دائرةٍ يعرف أحدهما الآخر
-- ---------------------------------------------------------------------
--
-- الدائرة في وَنَس تقوم عليها اثنتان: مشرفةٌ تدير الجلسة، وأخصائيةٌ
-- تسندها. وهما في إدارتين مختلفتين — المشرفة في الدوائر تحت تقى،
-- والأخصائية في الأخصائيات تحت نور — لأن كلًّا منهما تُراجَع من جهتها.
--
-- وسياسةُ قراءة الملفات الشخصية في 0003 تقول: ترى العضوةُ نفسَها، أو
-- مَن في إدارتها، أو الكلَّ إن ملكت `users.view`. وعضوةُ الفريق لا
-- تملكها. فنشأ من ذلك أن الأخصائية والمشرفة على الدائرة الواحدة
-- **لا ترى إحداهما الأخرى**: لا اسمًا، ولا رقمًا، ولا أنها هناك أصلًا.
--
-- وهذا ليس تضييقًا محمودًا. الخصوصيةُ التي يحرسها النظام هي خصوصية
-- المشارِكات، لا أن تُخفى عاملتان تعملان على شيءٍ واحد عن بعضهما.
--
-- فتُضاف حالةٌ واحدة: تُرى العضوةُ إن جمعتكما دائرة. ولا يُفتح بذلك
-- شيءٌ آخر — لا التقارير، ولا الملفات، ولا بقية الفريق.
-- ---------------------------------------------------------------------

create or replace function app.shares_circle_with(p_other uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.circles c
    where (c.supervisor_id = auth.uid() or c.specialist_id = auth.uid())
      and (c.supervisor_id = p_other    or c.specialist_id = p_other)
      and p_other is distinct from auth.uid()
  );
$$;

comment on function app.shares_circle_with(uuid) is
  'هل تجمعني بهذه العضوة دائرةٌ واحدة، مشرفةً أو أخصائية؟';

drop policy if exists profiles_read on profiles;

create policy profiles_read on profiles for select to authenticated
  using (
    id = app.uid()
    or (
      app.is_active() and (
        app.has_perm('users.view')
        or department_id in (select app.my_departments())
        or app.shares_circle_with(id)
      )
    )
  );
