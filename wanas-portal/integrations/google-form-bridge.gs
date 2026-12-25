/* ============================================================
   وَنَس — من استمارة الانضمام إلى بوابة الإدارة
   ============================================================

   يُلصَق هذا في محرّر البرمجة النصية المرتبط بجدول ردود الاستمارة،
   ويُربَط بمشغّلٍ عند كل إرسال. فيصل الطلب إلى البوابة في ثانيته،
   بدل أن ينتظر من يفتح الجدول ويقرأ.

   وثلاثُ خاناتٍ تُنقل لا أكثر: الاسم، ووسيلة التواصل، والدائرة
   المطلوبة — ومعها السن إن كُتب.

   وما عداها يبقى في الاستمارة حيث كُتب: الحالة الاجتماعية، وسببُ
   التسجيل، وما ترغب الطالبة في الدعم بشأنه. فتلك إفصاحاتٌ عن حالِ
   إنسانةٍ، والبوابة نظامٌ إداري لا سجلٌّ نفسي، وبينهما حدٌّ قام
   عليه النظام منذ أول يوم.

   والمنع هنا بقائمةِ مسموحٍ لا بقائمةِ ممنوع: ما ليس مذكورًا في
   WANTED أدناه لا يُرسَل، حتى لو أُضيف إلى الاستمارة غدًا سؤالٌ
   لم يخطر لأحد اليوم.
   ============================================================ */

var URL_BASE = 'https://uezbwrqgbnqawgxkoaqp.supabase.co';

/* المفتاح العام، وهو منشورٌ على الموقع أصلًا ولا سرَّ فيه.
   وليس له على هذا الجدول إلا الإضافة: لا قراءة ولا تعديل ولا حذف.
   فلو تسرّب هذا الملف كلُّه لم يُقرأ به طلبٌ واحد. */
var KEY = 'sb_publishable_rzAjpWCY6FGjfGxt57d--A_jVR-WKhB';

/* مفتاحُ كلِّ خانةٍ: جزءٌ من نصّ السؤال كما هو في الاستمارة.
   والمطابقة بالاحتواء لا بالتطابق، لأن عناوين أسئلة Google تحمل
   مسافاتٍ وأسطرًا زائدة لا تُرى في الصفحة وتُفسد أي مقارنةٍ حرفية. */
var WANTED = {
  full_name:   ['الإسم بالكامل', 'الاسم بالكامل'],
  contact:     ['رقم الهاتف', 'واتساب'],
  circle_name: ['الدائرة التي ترغبين'],
  age:         ['العمر']
};

function onJoinFormSubmit(e) {
  try {
    var answers = readAnswers(e);

    var payload = {
      /* بدائلُ عند الفراغ، لا رفض.
         فالعمود لا يقبل فراغًا، ولو رُفض الصفُّ لضاع الطلب كلّه
         من البوابة بسبب خانةٍ تُركت. وظهورُه ناقصًا خيرٌ من غيابه:
         الاسم في الجدول، ومن تفتحه تجده. */
      full_name:   answers.full_name   || 'بلا اسم',
      contact:     answers.contact     || 'لم تصل وسيلة تواصل',
      circle_name: answers.circle_name || 'بلا دائرة محدّدة',
      age:         parseAge(answers.age)
    };

    var res = UrlFetchApp.fetch(URL_BASE + '/rest/v1/join_requests', {
      method: 'post',
      contentType: 'application/json',
      headers: { apikey: KEY, Authorization: 'Bearer ' + KEY },
      payload: JSON.stringify(payload),
      muteHttpExceptions: true
    });

    var code = res.getResponseCode();
    if (code < 200 || code >= 300) {
      Logger.log('وَنَس: لم يصل الطلب — ' + code + ' — ' + res.getContentText());
    }
  } catch (err) {
    /* لا يُرمى الخطأ.
       فالطالبة أرسلت استمارتها وانتهى أمرها، وردُّها محفوظٌ في
       الجدول على كل حال. وانقطاعُ هذه الوصلة لا ينبغي أن يظهر لها
       خطأً ولا أن يمنع حفظ ردّها. */
    Logger.log('وَنَس: تعذّر إرسال الطلب — ' + err);
  }
}

/* قراءة الردّ من الحدث، مهما كان مصدره.
   فمشغّل الاستمارة يعطي e.response، ومشغّل الجدول يعطي e.namedValues،
   والشكلان مختلفان. وقبولُهما معًا يجعل الربط يعمل أيًّا كان ما
   اختِير عند الإعداد. */
function readAnswers(e) {
  var out = {};

  if (e && e.response && e.response.getItemResponses) {
    var items = e.response.getItemResponses();
    for (var i = 0; i < items.length; i++) {
      assign(out, items[i].getItem().getTitle(), items[i].getResponse());
    }
    return out;
  }

  if (e && e.namedValues) {
    for (var title in e.namedValues) {
      var v = e.namedValues[title];
      assign(out, title, (v && v.join) ? v.join('، ') : v);
    }
    return out;
  }

  return out;
}

function assign(out, title, value) {
  var t = String(title || '').replace(/\s+/g, ' ').trim();
  var v = String(value == null ? '' : value).trim();
  if (!t || !v) return;

  for (var field in WANTED) {
    if (out[field]) continue;             // أولُ تطابقٍ يكفي
    var keys = WANTED[field];
    for (var i = 0; i < keys.length; i++) {
      if (t.indexOf(keys[i]) !== -1) { out[field] = v; return; }
    }
  }
  /* وما لم يطابق شيئًا يُهمَل هنا بلا تسجيل.
     فتسجيلُه في السجلّ نقلٌ له إلى مكانٍ آخر، وهو عينُ ما نتجنّبه. */
}

/* السن اختياري ويُكتب كيفما اتُّفق: رقمًا، أو بالعربية، أو جملةً.
   فإن لم يخرج منه عددٌ معقول أُرسل فارغًا، ولا يُرفض الطلب لأجله. */
function parseAge(raw) {
  if (!raw) return null;
  var s = String(raw).replace(/[\u0660-\u0669]/g, function (c) {
    return String.fromCharCode(c.charCodeAt(0) - 0x0660 + 48);
  });
  var m = s.match(/\d{1,3}/);
  if (!m) return null;
  var n = parseInt(m[0], 10);
  return (n >= 5 && n <= 120) ? n : null;
}
