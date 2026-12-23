-- =====================================================================
-- وَنَس | المرحلة السادسة — إصلاح سجل العمليات
-- =====================================================================
--
-- يُنفَّذ بعد 0013_stats.sql.
--
-- ## العيب
--
-- محفّزُ التدقيق في 0002 ينسخ الصفَّ كاملًا:
--
--     insert into audit_log (…, details) values (…, to_jsonb(new));
--
-- على ستة عشر جدولًا، في كل إنشاء وتعديل وحذف. فصار السجلُّ **نسخةً
-- ثانية من قاعدة البيانات**، لا سجلًّا لما جرى فيها:
--
--   • `profiles` → البريد والهاتف والمنصب في كل تعديل.
--   • `reports`  → نصُّ التقرير كاملًا: الملخّص والتفاصيل والإنجازات
--     والتحديات والتوصيات. ومسودّةٌ عُدِّلت عشر مرات تترك عشر نسخٍ
--     كاملة.
--   • `meetings` → المحضر والقرارات. `announcements` → النصّ.
--
-- وثلاثةُ آثار لذلك:
--
--   1. **سطحُ اطّلاعٍ ثانٍ.** سياسات القراءة كلها مبنيّة على الإدارة
--      والدور، ثم يُجمَع المحتوى كلُّه في جدولٍ واحد يُقرأ بمفتاحٍ واحد
--      هو `audit.view`. فما مُنع في `reports` يُقرأ في `audit_log`.
--   2. **الحذفُ لا يَحذف.** صفٌّ يُمحى من `profiles` يبقى كاملًا في
--      السجل — والسجلُّ لا يُحذف منه شيء بحال، وذاك مقصودٌ فيه.
--   3. **نموٌّ بلا حدّ**، وبلا فائدة تُقابله.
--
-- وقد كتبتُ في 0013 نفسه، فوق log_export: «لا يُكتب في السجل محتوى
-- الصفوف، فالسجل يقول ماذا جرى لا ما هي البيانات — وإلا صار السجلُّ
-- نسخةً ثانية منها». ثم كان المحفّزُ يفعل ذلك منذ المرحلة الأولى وأنا
-- أمرُّ عليه. فالمبدأُ مكتوبًا لا يحرس شيئًا؛ ما يحرس هو الكود.
--
-- ## العلاج
--
-- السجلُّ يُسجّل **أيَّ حقلٍ تغيّر**، لا قيمتَه — إلا حقولَ الحالة
-- الإدارية: فتلك هي المقصودةُ بالتدقيق أصلًا («من اعتمد؟» «من أوقف
-- الحساب؟»)، وليست محتوًى.
--
-- ويُكتب معها سطرُ وصفٍ عربيٌّ مقروء، فالسجلُّ يُقرأ لا يُفكّ.

begin;

-- ---------------------------------------------------------------------
-- 1. الحقول التي تُسجَّل قيمتُها
-- ---------------------------------------------------------------------
-- حالاتٌ ومعرّفاتٌ وأعلام، لا نصوص. ومعها معرّفاتُ الإحالة (الإدارة،
-- الدور، المكلَّفة) لأن «أُحيلت إلى من» سؤالُ تدقيقٍ لا محتوى.

create or replace function app.audit_value_keys()
returns text[] language sql immutable set search_path = '' as $$
  select array[
    'status', 'is_active', 'is_published', 'requires_ack', 'acknowledged',
    'priority', 'version_no', 'current_version', 'sort_order', 'is_manager',
    'is_inline', 'attended', 'sessions_done', 'kind',
    'role_id', 'department_id', 'assignee_id', 'supervisor_id',
    'reviewer_id', 'approver_id', 'author_id', 'created_by', 'uploaded_by',
    'can_view', 'can_download', 'can_upload', 'can_manage',
    'permission_key', 'granted'
  ]::text[];
$$;

-- حقولٌ لا تُذكر أصلًا: ضوضاءُ تدقيقٍ لا أكثر
create or replace function app.audit_skip_keys()
returns text[] language sql immutable set search_path = '' as $$
  select array['updated_at', 'created_at', 'id']::text[];
$$;

-- أسماء الجداول بالعربية، ليُقرأ السطر
create or replace function app.audit_table_ar(p_table text)
returns text language sql immutable set search_path = '' as $$
  select case p_table
    when 'profiles'           then 'عضوة'
    when 'roles'              then 'دور'
    when 'role_permissions'   then 'صلاحية دور'
    when 'user_permissions'   then 'صلاحية خاصة'
    when 'departments'        then 'إدارة'
    when 'folders'            then 'مجلد'
    when 'folder_permissions' then 'صلاحية مجلد'
    when 'files'              then 'ملف'
    when 'file_versions'      then 'إصدار ملف'
    when 'reports'            then 'تقرير'
    when 'schedules'          then 'خطة'
    when 'circles'            then 'دائرة'
    when 'tasks'              then 'مهمة'
    when 'announcements'      then 'تعميم'
    when 'meetings'           then 'اجتماع'
    when 'settings'           then 'إعداد'
    else p_table
  end;
$$;


-- ---------------------------------------------------------------------
-- 2. المحفّز
-- ---------------------------------------------------------------------

create or replace function app.audit_row()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_old   jsonb;
  v_new   jsonb;
  v_id    uuid;
  v_action text;
  v_label text;
  v_changed text[] := '{}';
  v_vals  jsonb := '{}'::jsonb;
  v_ar    text;
  v_sum   text;
  k text;
begin
  v_old := case when tg_op = 'INSERT' then null else to_jsonb(old) end;
  v_new := case when tg_op = 'DELETE' then null else to_jsonb(new) end;

  v_action := case tg_op when 'DELETE' then 'delete'
                         when 'UPDATE' then 'update' else 'create' end;
  v_id := ((coalesce(v_new, v_old))->>'id')::uuid;
  v_ar := app.audit_table_ar(tg_table_name);

  -- اسمٌ يدلّ على الصفّ. وهذا هو الاستثناء الوحيد: عنوانٌ أو اسمٌ
  -- واحد، لأن سجلًّا يقول «حُذف صفٌّ ما» لا يُسجّل شيئًا.
  v_label := coalesce(
    (coalesce(v_new, v_old))->>'name_ar',
    (coalesce(v_new, v_old))->>'title',
    (coalesce(v_new, v_old))->>'full_name',
    (coalesce(v_new, v_old))->>'name',
    (coalesce(v_new, v_old))->>'code',
    (coalesce(v_new, v_old))->>'key');

  if tg_op = 'UPDATE' then
    -- أيُّ حقلٍ تغيّر؟ الأسماءُ تُجمَع، والقيمُ لا — إلا المسموحَ منها.
    for k in select jsonb_object_keys(v_new) loop
      if k = any(app.audit_skip_keys()) then continue; end if;
      if (v_new -> k) is distinct from (v_old -> k) then
        v_changed := v_changed || k;
        if k = any(app.audit_value_keys()) then
          v_vals := v_vals || jsonb_build_object(
            k, jsonb_build_object('من', v_old -> k, 'إلى', v_new -> k));
        end if;
      end if;
    end loop;

    -- تعديلٌ لم يُغيّر حقلًا محسوبًا (updated_at وحده مثلًا) لا يُسجَّل:
    -- وإلا امتلأ السجلُّ بأسطرٍ لا تقول شيئًا.
    if array_length(v_changed, 1) is null then
      return new;
    end if;

    v_sum := format('عُدِّل %s%s: %s', v_ar,
                    case when v_label is null then '' else ' «' || v_label || '»' end,
                    array_to_string(v_changed, '، '));

  elsif tg_op = 'INSERT' then
    foreach k in array app.audit_value_keys() loop
      if v_new ? k and (v_new -> k) <> 'null'::jsonb then
        v_vals := v_vals || jsonb_build_object(k, v_new -> k);
      end if;
    end loop;
    v_sum := format('أُنشئ %s%s', v_ar,
                    case when v_label is null then '' else ' «' || v_label || '»' end);

  else
    v_sum := format('حُذف %s%s', v_ar,
                    case when v_label is null then '' else ' «' || v_label || '»' end);
  end if;

  insert into public.audit_log (actor_id, actor_name, action, entity_type,
                                entity_id, summary, details)
  values (
    auth.uid(),
    (select full_name from public.profiles where id = auth.uid()),
    v_action,
    tg_table_name,
    v_id,
    v_sum,
    -- details يحمل الحقولَ المتغيّرة والقيمَ المسموحة فقط. ولا يحمل
    -- نصًّا من محتوى الصف بحال.
    nullif(jsonb_strip_nulls(jsonb_build_object(
      'fields', case when array_length(v_changed, 1) is null then null
                     else to_jsonb(v_changed) end,
      'values', nullif(v_vals, '{}'::jsonb)
    )), '{}'::jsonb)
  );

  return case when tg_op = 'DELETE' then old else new end;
end $$;

comment on function app.audit_row is
  'يسجّل أي حقلٍ تغيّر لا قيمتَه، إلا حقول الحالة الإدارية. انظر 0014.';


-- ---------------------------------------------------------------------
-- 3. إعادة ربط المحفّزات
-- ---------------------------------------------------------------------
-- نفس الجداول الستة عشر. create or replace وحدها تكفي لتغيير السلوك،
-- لكن إعادةَ الربط تضمن ألّا يبقى جدولٌ بلا محفّز إن نُسي في تشغيلٍ سابق.

do $$
declare t text;
begin
  foreach t in array array[
    'profiles','roles','role_permissions','user_permissions',
    'departments','folders','folder_permissions','files','file_versions',
    'reports','schedules','circles','tasks','announcements','meetings','settings'
  ] loop
    execute format(
      'drop trigger if exists trg_audit_%1$s on public.%1$I;
       create trigger trg_audit_%1$s after insert or update or delete on public.%1$I
       for each row execute function app.audit_row();', t);
  end loop;
end $$;


-- ---------------------------------------------------------------------
-- 4. فهارس السجل
-- ---------------------------------------------------------------------
-- list_audit ترشّح بالفعل والمنفِّذة والتاريخ، وتُرتّب بالتاريخ نازلًا.

create index if not exists idx_audit_created on public.audit_log (created_at desc);
create index if not exists idx_audit_action  on public.audit_log (action, created_at desc);
create index if not exists idx_audit_actor   on public.audit_log (actor_id, created_at desc);
create index if not exists idx_audit_entity  on public.audit_log (entity_type, entity_id);

commit;
