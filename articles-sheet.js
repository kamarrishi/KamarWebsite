/* =========================================================
   مقالات من جدول Google

   يقرأ الجدول المذكور في data/articles-sheet.js ويحوّل صفوفه
   إلى مقالات، ثم يسلّمها إلى العرض عبر window.ARTICLES_MERGE
   في الصفحة الرئيسية وصفحة المكتبة، وإلى صفحة العرض
   articles/view.html حين تُفتح على مقال بعينه.

   كل نص قادم من الجدول يُعامَل كنص لا ككود: التحويل إلى HTML
   يتم بعد تهريب المحارف الخطرة، فلا يمكن لصفٍّ في الجدول أن
   يُدخل سكربتًا إلى الصفحة.
   ========================================================= */
(() => {
  const CFG = window.ARTICLES_SHEET || {};
  if (!CFG.sheetId) return; // لا جدول مضبوط: الموقع يكتفي بمقالات الملفات

  const COLS = CFG.columns || {};

  const esc = (s) =>
    String(s == null ? '' : s).replace(/[&<>"']/g, (c) =>
      ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c])
    );

  /* ---------- قراءة الجدول ---------- */

  /* gviz يعيد JSON داخل غلاف، والتواريخ فيه غير مقتبسة */
  const parseGviz = (raw) => {
    const start = raw.indexOf('{');
    const end = raw.lastIndexOf('}');
    if (start < 0 || end < 0) throw new Error('bad payload');
    const toIso = (y, mo, d) => {
      const p = (n) => String(n).padStart(2, '0');
      return y + '-' + p(Number(mo) + 1) + '-' + p(d);
    };
    let body = raw.slice(start, end + 1);
    body = body.replace(
      /"Date\((\d+),(\d+),(\d+)(?:,(\d+),(\d+),(\d+))?\)"/g,
      (m, y, mo, d) => JSON.stringify(toIso(y, mo, d))
    );
    body = body.replace(
      /(?<!")Date\((\d+),(\d+),(\d+)(?:,(\d+),(\d+),(\d+))?\)/g,
      (m, y, mo, d) => JSON.stringify(toIso(y, mo, d))
    );
    return JSON.parse(body);
  };

  /* توحيد شكل التاريخ.
     الكيبورد العربي يضع «التطويل» (ـ) مكان الشرطة، فيصل التاريخ
     مكتوبًا 2026ـ12ـ22 فلا تفهمه جوجل كتاريخ ويمرّ كنصّ خام.
     وقد يُكتب بشرطة مائلة أو نقطة أو بأرقام عربية.
     كل هذه الصور تُردّ هنا إلى 2026-12-22، وما عجز عن ذلك
     يُترك كما هو ليظهر للكاتبة أن فيه خطأ. */
  const normalizeDate = (s) => {
    let v = String(s || '').trim();
    if (!v) return '';
    // الأرقام العربية والفارسية إلى أرقام إنجليزية
    v = v.replace(/[\u0660-\u0669]/g, (d) => String(d.charCodeAt(0) - 0x0660));
    v = v.replace(/[\u06F0-\u06F9]/g, (d) => String(d.charCodeAt(0) - 0x06F0));
    // التطويل والشرطات والنقط والمسافات إلى شرطة واحدة
    v = v.replace(/[\u0640\u2010-\u2015./\\\s]+/g, '-');
    const m = /^(\d{4})-(\d{1,2})-(\d{1,2})$/.exec(v);
    if (!m) return String(s || '').trim();
    const p = (n) => String(n).padStart(2, '0');
    return m[1] + '-' + p(m[2]) + '-' + p(m[3]);
  };

  const cellText = (c) => {
    if (!c || c.v === null || c.v === undefined) return '';
    const raw = String(c.v);
    const m = /^Date\((\d+),(\d+),(\d+)/.exec(raw);
    if (m) {
      const p = (n) => String(n).padStart(2, '0');
      return m[1] + '-' + p(Number(m[2]) + 1) + '-' + p(m[3]);
    }
    return raw.replace(/\u0000/g, '').trim();
  };

  const findCol = (labels, needle, fallback) => {
    if (!needle) return fallback;
    const n = String(needle).trim();
    for (let i = 0; i < labels.length; i++) {
      if (labels[i].indexOf(n) > -1) return i;
    }
    return fallback;
  };

  /* ---------- تحويل نص المقال إلى HTML ----------
     علامات بسيطة تكفي لكتابة مقال مرتّب من الهاتف:
       ## عنوان فرعي
       - عنصر قائمة
       > اقتباس
       *نص عريض*
     وكل سطر فارغ يفصل فقرة عن فقرة. */
  const inline = (s) =>
    esc(s).replace(/\*([^*\n]+)\*/g, '<b>$1</b>');

  const toHtml = (text) => {
    const lines = String(text || '').replace(/\r/g, '').split('\n');
    const out = [];
    let list = null;
    let para = [];

    const flushPara = () => {
      if (para.length) {
        out.push('<p>' + inline(para.join(' ')) + '</p>');
        para = [];
      }
    };
    const flushList = () => {
      if (list && list.length) {
        out.push('<ul>' + list.map((li) => '<li>' + inline(li) + '</li>').join('') + '</ul>');
      }
      list = null;
    };

    lines.forEach((raw) => {
      const line = raw.trim();

      if (!line) { flushPara(); flushList(); return; }

      if (/^##\s+/.test(line)) {
        flushPara(); flushList();
        out.push('<h2>' + inline(line.replace(/^##\s+/, '')) + '</h2>');
        return;
      }
      if (/^[-•]\s+/.test(line)) {
        flushPara();
        if (!list) list = [];
        list.push(line.replace(/^[-•]\s+/, ''));
        return;
      }
      if (/^>\s?/.test(line)) {
        flushPara(); flushList();
        out.push('<blockquote><p>' + inline(line.replace(/^>\s?/, '')) + '</p></blockquote>');
        return;
      }
      flushList();
      para.push(line);
    });

    flushPara();
    flushList();
    return out.join('');
  };

  /* ---------- جلب الصفوف وتحويلها إلى مقالات ---------- */
  const load = () => {
    const base =
      'https://docs.google.com/spreadsheets/d/' +
      encodeURIComponent(CFG.sheetId) + '/gviz/tq';

    const attempt = (withSheet) => {
      const q = ['tqx=out:json', 'headers=1'];
      if (withSheet && CFG.sheetName) q.push('sheet=' + encodeURIComponent(CFG.sheetName));
      q.push('_=' + Date.now());
      return fetch(base + '?' + q.join('&'), { cache: 'no-store' })
        .then((res) => {
          if (!res.ok) throw new Error('http ' + res.status);
          return res.text();
        })
        .then((raw) => {
          const data = parseGviz(raw);
          if (!data || !data.table || data.status === 'error') throw new Error('no table');
          return data.table;
        });
    };

    return attempt(true)
      .catch(() => (CFG.sheetName ? attempt(false) : Promise.reject(new Error('fail'))))
      .then((table) => {
        const labels = (table.cols || []).map((c) => (c.label || '').trim());
        const idx = {
          status: findCol(labels, COLS.status, -1),
          date: findCol(labels, COLS.date, -1),
          series: findCol(labels, COLS.series, -1),
          title: findCol(labels, COLS.title, -1),
          excerpt: findCol(labels, COLS.excerpt, -1),
          slug: findCol(labels, COLS.slug, -1),
          /* عمود النص: لو ضاع عنوانه من الجدول — وهو يضيع فعلًا
             حين يُلصق المقال في خانة العنوان بالخطأ — فالبحث
             بالاسم يفشل، وتختفي كل المقالات بلا أي تفسير.
             لذلك يُرجع هنا إلى موضعه المعتاد: العمود السابع. */
          body: findCol(labels, COLS.body, labels.length > 6 ? 6 : -1)
        };
        const at = (c, i) => (i > -1 ? cellText(c[i]) : '');
        const published = String(CFG.publishedValue || 'منشور').trim();

        return (table.rows || [])
          .map((r, n) => {
            const c = r.c || [];
            const date = normalizeDate(at(c, idx.date));
            const slug = at(c, idx.slug) || ('sheet-' + (date || n));
            return {
              source: 'sheet',
              status: at(c, idx.status),
              date: date,
              series: at(c, idx.series),
              title: at(c, idx.title),
              excerpt: at(c, idx.excerpt),
              slug: slug,
              body: at(c, idx.body)
            };
          })
          /* المسودة لا تظهر، ولا الصف الناقص عنوانه أو نصّه */
          .filter((a) => a.title && a.body && a.status.indexOf(published) > -1);
      });
  };

  /* يستعمله articles/view.html لعرض مقال بعينه */
  window.ARTICLES_SHEET_LOAD = load;
  window.ARTICLES_SHEET_HTML = toHtml;

  /* الصفحة الرئيسية وصفحة المكتبة: تُحدَّث حين تصل المقالات */
  if (typeof window.ARTICLES_MERGE === 'function') {
    load()
      .then((list) => window.ARTICLES_MERGE(list))
      .catch(() => { /* تعذّر الوصول للجدول: تبقى مقالات الملفات ظاهرة */ });
  }
})();
