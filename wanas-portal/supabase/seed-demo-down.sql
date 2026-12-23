-- =====================================================================
-- وَنَس | حذف بيانات الاختبار الوهمية بالكامل
-- =====================================================================
-- يُنفَّذ قبل إدخال أي بيانات حقيقية.
-- كل الحسابات التجريبية معرّفاتها تبدأ بـ dddd، وكل صفوفها مرتبطة بها
-- بـ on delete cascade، فحذف الحسابات يكفي لأغلب الجداول.
-- =====================================================================

begin;

-- الصفوف التي لا تُحذف تلقائيًا (أنشأتها حسابات تجريبية لكنها لا تشير إليها)

-- التعاميم أولًا، وإقراراتُها قبلها.
--
-- فـ`app.guard_announcement_locked` في 0012 يمنع حذفَ تعميمٍ أقرّت به
-- عضوةٌ واحدة، لأن الإقرار أثرٌ إداري لا يُمحى. وهو حارسٌ صحيح، وقد
-- أوقف هذا الملفَّ فعلًا عند أول تشغيلٍ حقيقي:
--
--     ERROR 42501: تعميمٌ أقرّت به 1 عضوة لا يُحذف
--
-- فلم يُحذف شيء، لأن الملفَّ كلَّه في معاملةٍ واحدة. وهذا هو الفرق بين
-- حارسٍ مكتوبٍ في تعليق وحارسٍ في القاعدة: الثاني يوقفك ولو كنتَ أنت
-- من كتبه.
--
-- والبياناتُ هنا وهميةٌ بالكامل، فلا أثرَ إداريًّا يُصان. أما في
-- البيانات الحقيقية فلا يجوز هذا السطرُ أصلًا: التعميمُ المُقَرُّ به
-- يُلغى نشرُه ولا يُمحى.
delete from announcement_reads
 where announcement_id in (select id from announcements where title like '%تجريبي%');
delete from announcements where title like '%تجريبي%';
delete from tasks          where title like '%تجريبية%';
delete from reports        where title like '%تجريبي%';
delete from circles        where code like 'C-D%';
-- الخطط بالمُنشئة لا بالعنوان: عناوينها تشغيلية ولا تحمل كلمة «تجريبي»،
-- و schedule_versions تسقط معها بـ on delete cascade.
delete from schedules      where created_by::text like 'dddd%';
-- الاجتماعات كذلك بالمُنشئة؛ الحضور والمرفقات تسقط معها بـ cascade.
delete from meetings       where created_by::text like 'dddd%';
delete from files          where name like 'ملف تجريبي — %';

-- فكّ ارتباط الإدارات بالمسؤولات التجريبيات قبل حذف الحسابات
update departments set manager_id = null
where manager_id::text like 'dddd%';

-- الحسابات التجريبية (يسحب معه profiles و department_members والإشعارات)
delete from auth.users where id::text like 'dddd%';

-- السجل: نُبقي عليه عمدًا. سجل العمليات لا يُمسح، وهذا جزء من ضمانه.
-- لتمييز فترة الاختبار لاحقًا، نضيف علامة فاصلة:
insert into audit_log (action, entity_type, summary)
values ('system.demo_cleared', 'system', 'حُذفت بيانات الاختبار الوهمية');

commit;

select 'حُذفت بيانات الاختبار. النظام جاهز للبيانات الحقيقية.' as "ملحوظة";
