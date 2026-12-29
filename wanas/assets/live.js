/* ============================================================
   وَنَس — مصدر الدوائر: بوابة الإدارة الداخلية
   ============================================================

   يجلب الدوائر من قاعدة بيانات البوابة. ولا يجلب بيانات أشخاص:
   صفحتا الأخصائيات والإشراف أُزيلتا من الموقع العام.
   ============================================================ */
(function () {
  'use strict';

  var URL_BASE = 'https://uezbwrqgbnqawgxkoaqp.supabase.co';
  var KEY = 'sb_publishable_rzAjpWCY6FGjfGxt57d--A_jVR-WKhB';

  // مفتاحٌ عامٌّ بطبيعته. لا يفتح إلا ما مُنح لغير المسجَّلين،
  // وهو هنا نافذةٌ واحدة محدودة الحقول لا تحمل بريدًا ولا معرّفًا.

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

  window.WANAS_LIVE = fetchCircles()
    .then(function (circleRows) {
      var D = window.WANAS_DATA;
      if (!D) return;

      D.circles = mergeCircles(circleRows, D.circles);
    }).catch(function (e) {
      // لا نُسقط الصفحة. القوائم تبقى فارغة ورسالتها الافتراضية تظهر.
      if (window.console) console.warn('تعذّر جلب البيانات من البوابة:', e);
    });
})();
