/* ============================================================
   وَنَس — مصدر الأشخاص: بوابة الإدارة الداخلية
   ============================================================

   هذا الملف يجلب الأخصائيات والمشرفات من قاعدة بيانات البوابة،
   فيصير الموقع مرآةً لها لا نسخةً منفصلة.

   ولماذا لم تُترك البيانات في الملف الثابت كما كانت؟
   لأنها كانت تُحرَّر في مكانين: من يخرج من الفريق يُحذف من البوابة
   ويبقى على الموقع حتى ينتبه أحدٌ إليه. وقد حدث ذلك فعلًا: خمسة
   عشر اسمًا ظلّت معروضةً بعد خروج أصحابها.

   فلا نسخة احتياطية هنا عمدًا. فلو تعطّل الاتصال ظهرت الصفحة
   فارغةً لا قديمة، وفراغُ ساعةٍ أهونُ من عرض اسمٍ أو رقمِ شخصٍ
   طلب حذفه.

   ولا يصل من القاعدة إلا ما فُتح نشرُه صراحةً لكل شخص على حدة،
   ومفتاح الرقم منفصلٌ عن مفتاح الاسم: فالموافقة على نشر الاسم
   ليست موافقةً على نشر الرقم.
   ============================================================ */
(function () {
  'use strict';

  var URL_BASE = 'https://uezbwrqgbnqawgxkoaqp.supabase.co';
  var KEY = 'sb_publishable_rzAjpWCY6FGjfGxt57d--A_jVR-WKhB';

  // مفتاحٌ عامٌّ بطبيعته. لا يفتح إلا ما مُنح لغير المسجَّلين،
  // وهو هنا نافذةٌ واحدة محدودة الحقول لا تحمل بريدًا ولا معرّفًا.

  function fetchPeople() {
    var url = URL_BASE + '/rest/v1/site_team?select=*&order=sort_order.asc,name.asc';
    return fetch(url, {
      headers: { apikey: KEY, Authorization: 'Bearer ' + KEY }
    }).then(function (r) {
      if (!r.ok) throw new Error('HTTP ' + r.status);
      return r.json();
    });
  }

  function toSpecialist(row) {
    return {
      status: 'active',
      name: row.name,
      title: row.title || '',
      role: row.role || '',
      whatsapp: row.whatsapp || '',
      qualifications: row.qualifications || [],
      interests: row.interests || [],
      circles: row.circles || []
    };
  }

  function toSupervisor(row) {
    // المشرفات بلا رقم تواصل على الموقع العام — قرارٌ صريح.
    // والحقل يصل فارغًا من القاعدة أصلًا، فلا يعتمد الأمر على
    // هذا السطر وحده: المنع في موضعين، لا في واحد.
    return {
      status: 'active',
      section: ['supervision'],
      name: row.name,
      role: row.title || 'مشرفة دائرة',
      duties: row.circles || []
    };
  }

  function fetchCircles() {
    var url = URL_BASE + '/rest/v1/site_circles?select=*&order=name.asc';
    return fetch(url, {
      headers: { apikey: KEY, Authorization: 'Bearer ' + KEY }
    }).then(function (r) {
      if (!r.ok) throw new Error('HTTP ' + r.status);
      return r.json();
    });
  }

  // الدوائرُ تأتي من البوابة، إلا مواعيدَ اللقاءات.
  //
  // فالبوابةُ تحمل للدائرة أخصائيةً واحدةً ومشرفةً واحدة، والموقعُ
  // يعرض لبعض الدوائر ثلاثةَ لقاءاتٍ بأيامٍ وأوقاتٍ مختلفة. فالبِنيتان
  // لا تتطابقان بعد، ولو نقلنا اليومَ لضاع ثلاثةٌ وثلاثون موعدًا.
  // فتبقى المواعيدُ في الملف حتى يصير لها في البوابة موضعُها.
  function mergeCircles(rows, old) {
    var prev = {};
    (old || []).forEach(function (c) { if (c && c.name) prev[c.name] = c; });

    return rows.map(function (r) {
      var p = prev[r.name] || {};
      return {
        status: 'active',
        name: r.name,
        description: r.description || '',
        topic: r.topic || '',
        group: r.grp || '',
        ages: r.ages || '',
        format: r.format || '',
        tags: r.tags || [],
        // ما لم تحمله البوابةُ بعد:
        sessions: p.sessions || [],
        image: p.image || ''
      };
    });
  }

  window.WANAS_LIVE = Promise.all([fetchPeople(), fetchCircles()])
    .then(function (res) {
      var rows = res[0], circleRows = res[1];
      var D = window.WANAS_DATA;
      if (!D) return;

      D.specialists = rows
        .filter(function (r) { return r.grp === 'specialists'; })
        .map(toSpecialist);

      // القيادة تبقى في الملف الثابت: سيَرُها ومؤهلاتها محتوًى تحريري
      // لا تحمله البوابة. والمشرفات يُضفن إليها، ولا يُستبدَل بها أحد.
      var sup = rows
        .filter(function (r) { return r.grp === 'supervisors'; })
        .map(toSupervisor);

      D.team = (D.team || []).filter(function (m) {
        var s = m.section;
        var isSup = Array.isArray(s) ? s.indexOf('supervision') !== -1 : s === 'supervision';
        return !isSup;
      }).concat(sup);

      D.circles = mergeCircles(circleRows, D.circles);
    }).catch(function (e) {
      // لا نُسقط الصفحة. القوائم تبقى فارغة ورسالتها الافتراضية تظهر.
      if (window.console) console.warn('تعذّر جلب البيانات من البوابة:', e);
    });
})();
