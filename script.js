/* =========================================================
   موقع قمر ريشي — سكربت الموقع
   1) قائمة الهاتف   2) السنة   3) الروابط التجريبية
   4) ظهور الأقسام مع التمرير   5) الهيدر وشريط التقدّم
   6) الرابط النشط في القائمة   7) زر العودة للأعلى
   8) حركة خفيفة للصورة مع الماوس
   ========================================================= */
  /* mirror: relative links that work from root and from inside /articles */
  /* داخل مجلد articles تُحسب الروابط من داخله، وخارجه تُسبق باسمه.
     الحالة الوحيدة المخادعة هي /articles بلا شرطة مائلة، فالمتصفح
     يحسب الروابط ساعتها من الجذر لا من داخل المجلد. */
  const IN_ART = /\/articles(\/|$)/.test(location.pathname);
  const AT_DIR_NO_SLASH = /\/articles$/.test(location.pathname);
  const ART_DIR = IN_ART && !AT_DIR_NO_SLASH ? '' : 'articles/';
  const ART_PAGE = ART_DIR + 'index.html';


const reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches;

/* ---------- 1) قائمة الهاتف ---------- */
const menuToggle = document.getElementById('menuToggle');
const mainNav = document.getElementById('mainNav');

const closeNav = () => {
  mainNav.classList.remove('open');
  menuToggle.setAttribute('aria-expanded', 'false');
  menuToggle.textContent = '☰';
};

menuToggle.addEventListener('click', () => {
  const isOpen = mainNav.classList.toggle('open');
  menuToggle.setAttribute('aria-expanded', String(isOpen));
  menuToggle.textContent = isOpen ? '×' : '☰';
});

mainNav.querySelectorAll('a').forEach((link) => {
  link.addEventListener('click', closeNav);
});

document.addEventListener('keydown', (e) => {
  if (e.key === 'Escape') closeNav();
});

/* ---------- 2) السنة الحالية ---------- */
document.getElementById('year').textContent = new Date().getFullYear();

/* ---------- 3) الروابط التجريبية ---------- */
document.querySelectorAll('[data-placeholder-link]').forEach((link) => {
  link.addEventListener('click', (event) => {
    event.preventDefault();
    alert('أضيفي رابط حسابك الحقيقي قبل نشر الموقع.');
  });
});

/* ---------- 3.5) المكتبة المعرفية ----------
   يبني بطاقات السلاسل في الصفحة الرئيسية، وقائمة المقالات في
   articles.html، من ملف data/articles.js.
   يعمل قبل القسم 4 عمدًا، حتى تلتقط حركةُ الظهور البطاقاتِ الجديدة. */
(() => {
  const DATA = window.ARTICLES_DATA;
  if (!DATA) return;

  /* مصدرا المقالات:
     1) ملفات HTML في مجلد articles، مفهرسة في data/articles.js
     2) صفوف في جدول Google، تصل لاحقًا عبر articles-sheet.js
     المصدر الثاني غير متزامن، فالعرض كله مبنيّ ليُعاد تشغيله
     عند وصوله، بدل أن يُرسم مرة واحدة عند التحميل. */

  const esc = (s) =>
    String(s == null ? '' : s).replace(/[&<>"']/g, (c) =>
      ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c])
    );

  // المسودات لا تظهر على الموقع
  const filePosts = (DATA.articles || []).filter((a) => a.status !== 'draft');
  let posts = filePosts.slice();

  const prettyDate = (iso) => {
    const d = new Date(iso);
    if (isNaN(d.getTime())) return iso || '';
    return d.toLocaleDateString('ar-EG', { year: 'numeric', month: 'long', day: 'numeric' });
  };

  /* مقال من ملف يفتح صفحته الخاصة، ومقال من الجدول يفتح
     صفحة العرض الموحّدة ومعه معرّفه. */
  const articleHref = (a) =>
    a.source === 'sheet'
      ? ART_DIR + 'view.html?a=' + encodeURIComponent(a.slug)
      : ART_DIR + esc(a.slug) + '.html';

  /* دمج مقالات الجدول مع مقالات الملفات.
     الملفات لها الأولوية: لو تكرّر المعرّف يبقى ملفُّه هو الظاهر،
     حتى لا يحجب صفٌّ في الجدول مقالًا منشورًا فعلًا.
     الترتيب بالتاريخ، الأحدث أولًا. */
  const mergePosts = (extra) => {
    const seen = {};
    const all = filePosts.slice();
    all.forEach((a) => { seen[a.slug] = true; });
    (extra || []).forEach((a) => {
      if (a && a.slug && !seen[a.slug]) { seen[a.slug] = true; all.push(a); }
    });
    return all.sort((x, y) => String(y.date || '').localeCompare(String(x.date || '')));
  };

  const countLabel = (n) => {
    if (n === 1) return 'مقال واحد';
    if (n === 2) return 'مقالان';
    if (n <= 10) return n + ' مقالات';
    return n + ' مقالًا';
  };

  /* --- بطاقات السلاسل في الصفحة الرئيسية --- */
  const knowledgeGrid = document.getElementById('knowledgeGrid');
  const drawSeriesCards = () => {
    if (!knowledgeGrid) return;
    knowledgeGrid.innerHTML = (DATA.seriesList || [])
      .map((s) => {
        const n = posts.filter((a) => a.series === s.name).length;
        // سلسلة بلا مقالات تبقى معروضة لكن بلا رابط يوهم بوجود محتوى
        const link = n
          ? '<a href="' + ART_PAGE + '?series=' + encodeURIComponent(s.name) + '">' +
              countLabel(n) + ' ←</a>'
          : '<a class="is-soon" href="' + ART_PAGE + '">قريبًا ←</a>';
        return (
          '<article data-reveal>' +
            '<span>' + esc(s.kicker) + '</span>' +
            '<h3>' + esc(s.name) + '</h3>' +
            '<p>' + esc(s.text) + '</p>' +
            link +
          '</article>'
        );
      })
      .join('');
  };
  drawSeriesCards();

  /* --- قائمة المقالات في صفحة المكتبة --- */
  const grid = document.getElementById('articlesGrid');
  if (!grid) {
    // الصفحة الرئيسية: يكفي أن تُحدَّث بطاقات السلاسل عند وصول الجدول
    window.ARTICLES_MERGE = (extra) => {
      posts = mergePosts(extra);
      drawSeriesCards();
      if (window.REVEAL_SCAN) window.REVEAL_SCAN();
    };
    return;
  }

  const search = document.getElementById('articleSearch');
  const seriesSel = document.getElementById('articleSeries');
  const countEl = document.getElementById('articleCount');

  // تعبئة قائمة السلاسل من السلاسل التي لها مقالات فعلًا
  const fillSeriesOptions = () => {
    const keep = seriesSel.value;
    seriesSel.length = 1; // يبقى «كل السلاسل» وحده
    const used = [];
    posts.forEach((a) => {
      if (a.series && used.indexOf(a.series) === -1) used.push(a.series);
    });
    used.forEach((name) => {
      const o = document.createElement('option');
      o.value = name;
      o.textContent = name;
      seriesSel.appendChild(o);
    });
    // يسمح بفتح الصفحة على سلسلة بعينها: ‎?series=...
    const wanted = keep || new URLSearchParams(location.search).get('series');
    if (wanted && used.indexOf(wanted) > -1) seriesSel.value = wanted;
  };
  fillSeriesOptions();

  const haystack = (a) => [a.title, a.excerpt, a.series].filter(Boolean).join(' ');

  const card = (a) =>
    '<article class="archive-card" data-reveal>' +
      '<a href="' + articleHref(a) + '">' +
        '<span class="archive-series">' + esc(a.series) + '</span>' +
        '<h3>' + esc(a.title) + '</h3>' +
        '<p>' + esc(a.excerpt) + '</p>' +
        '<span class="archive-foot">' +
          '<time datetime="' + esc(a.date) + '">' + esc(prettyDate(a.date)) + '</time>' +
          '<i>قراءة المقال ←</i>' +
        '</span>' +
      '</a>' +
    '</article>';

  const draw = () => {
    const q = (search.value || '').trim();
    const list = posts.filter((a) => {
      if (seriesSel.value && a.series !== seriesSel.value) return false;
      if (q && haystack(a).indexOf(q) === -1) return false;
      return true;
    });

    grid.innerHTML = list.length
      ? list.map(card).join('')
      : '<p class="archive-empty">لا توجد مقالات مطابقة لهذا البحث.</p>';
    countEl.textContent = list.length ? 'عدد المقالات: ' + list.length : '';
  };

  search.addEventListener('input', draw);
  seriesSel.addEventListener('change', draw);
  draw();

  /* ينادِيه articles-sheet.js حين تصل مقالات الجدول */
  window.ARTICLES_MERGE = (extra) => {
    posts = mergePosts(extra);
    fillSeriesOptions();
    drawSeriesCards();
    draw();
    if (window.REVEAL_SCAN) window.REVEAL_SCAN();
  };
})();

/* ---------- 4) ظهور الأقسام مع التمرير ---------- */
const revealItems = document.querySelectorAll('[data-reveal]');

// تدرّج زمني لعناصر الشبكة الواحدة (بطاقات بجانب بعض)
document.querySelectorAll('[data-stagger]').forEach((group) => {
  group.querySelectorAll('[data-reveal]').forEach((el, i) => {
    el.style.setProperty('--rd', (i * 0.05).toFixed(2) + 's');
  });
});

if (reduceMotion || !('IntersectionObserver' in window)) {
  revealItems.forEach((el) => el.classList.add('is-visible'));
  /* البطاقات التي تُحقن لاحقًا تظهر فورًا بلا حركة */
  window.REVEAL_SCAN = () => {
    document.querySelectorAll('[data-reveal]').forEach((el) => el.classList.add('is-visible'));
  };
} else {
  const revealObserver = new IntersectionObserver(
    (entries) => {
      entries.forEach((entry) => {
        if (entry.isIntersecting) {
          entry.target.classList.add('is-visible');
          revealObserver.unobserve(entry.target);
        }
      });
    },
    { rootMargin: '0px 0px -12% 0px', threshold: 0.12 }
  );
  revealItems.forEach((el) => revealObserver.observe(el));

  /* البطاقات التي تصل من جدول Google تُحقن بعد هذه السطور،
     فلا يراها المراقب أعلاه. هذه الدالة تضمّها إليه،
     وإلا بقيت شفافة إلى الأبد. */
  const watched = new WeakSet();
  revealItems.forEach((el) => watched.add(el));
  window.REVEAL_SCAN = () => {
    document.querySelectorAll('[data-reveal]').forEach((el) => {
      if (watched.has(el) || el.classList.contains('is-visible')) return;
      watched.add(el);
      revealObserver.observe(el);
    });
  };
}

/* ---------- 5) الهيدر + شريط التقدّم ---------- */
const header = document.querySelector('.site-header');

const progressBar = document.createElement('div');
progressBar.className = 'scroll-progress';
progressBar.innerHTML = '<i></i>';
document.body.appendChild(progressBar);
const progressFill = progressBar.querySelector('i');

/* ---------- 7) زر العودة للأعلى ---------- */
const toTop = document.createElement('button');
toTop.className = 'to-top';
toTop.type = 'button';
toTop.setAttribute('aria-label', 'العودة لأعلى الصفحة');
toTop.textContent = '↑';
document.body.appendChild(toTop);
toTop.addEventListener('click', () => {
  window.scrollTo({ top: 0, behavior: reduceMotion ? 'auto' : 'smooth' });
});

/* ---------- 7b) رابط «العودة للأعلى» في الفوتر ---------- */
document.querySelectorAll('.back-top').forEach((el) => {
  el.addEventListener('click', (e) => {
    e.preventDefault();
    window.scrollTo({ top: 0, behavior: reduceMotion ? 'auto' : 'smooth' });
  });
});

/* ---------- 6) الرابط النشط ---------- */
const navLinks = [...mainNav.querySelectorAll('a[href^="#"]')];
const sections = navLinks
  .map((link) => document.querySelector(link.getAttribute('href')))
  .filter(Boolean);

let ticking = false;

const onScroll = () => {
  const y = window.scrollY;
  const max = document.documentElement.scrollHeight - window.innerHeight;

  header.classList.toggle('is-scrolled', y > 24);
  toTop.classList.toggle('is-shown', y > 520);
  progressFill.style.width = max > 0 ? ((y / max) * 100).toFixed(2) + '%' : '0%';

  // أي قسم يملأ أعلى الشاشة الآن
  let current = null;
  sections.forEach((section) => {
    if (section.getBoundingClientRect().top <= 140) current = section;
  });
  navLinks.forEach((link) => {
    link.classList.toggle(
      'is-active',
      !!current && link.getAttribute('href') === '#' + current.id
    );
  });

  ticking = false;
};

window.addEventListener(
  'scroll',
  () => {
    if (!ticking) {
      ticking = true;
      window.requestAnimationFrame(onScroll);
    }
  },
  { passive: true }
);
onScroll();

/* ---------- 8) حركة خفيفة للصورة مع الماوس (سطح المكتب فقط) ---------- */
const heroArt = document.querySelector('.hero-art');
const artFrame = document.querySelector('.art-frame');

if (heroArt && artFrame && !reduceMotion && window.matchMedia('(hover:hover)').matches) {
  heroArt.addEventListener('mousemove', (e) => {
    const r = heroArt.getBoundingClientRect();
    const dx = (e.clientX - r.left) / r.width - 0.5;
    const dy = (e.clientY - r.top) / r.height - 0.5;
    artFrame.style.transform =
      `rotate(${(2 - dx * 2.5).toFixed(2)}deg) translate(${(dx * -12).toFixed(1)}px, ${(dy * -12).toFixed(1)}px) scale(1.015)`;
  });
  heroArt.addEventListener('mouseleave', () => {
    artFrame.style.transform = '';
  });
}

/* ---------------------------------------------------------------
   3.6 — أزرار مشاركة المقال
   تُبنى الروابط من عنوان الصفحة الحقيقي وقت الضغط، فلا يحتاج
   كل مقال جديد إلى كتابة رابطه بيده.
   --------------------------------------------------------------- */
(function () {
  var box = document.querySelector('.share-box');
  if (!box) return;

  var url = (document.querySelector('link[rel=canonical]') || {}).href || location.href;
  var title = (document.querySelector('meta[property="og:title"]') || {}).content
           || document.title.split('|')[0].trim();

  var fb = box.querySelector('[data-share="facebook"]');
  if (fb) fb.href = 'https://www.facebook.com/sharer/sharer.php?u=' + encodeURIComponent(url);

  var wa = box.querySelector('[data-share="whatsapp"]');
  if (wa) wa.href = 'https://wa.me/?text=' + encodeURIComponent(title + '\n' + url);

  var copy = box.querySelector('[data-share="copy"]');
  var note = box.querySelector('.share-done');
  if (!copy) return;

  function say(msg) {
    if (!note) return;
    note.textContent = msg;
    setTimeout(function () { note.textContent = ''; }, 3000);
  }

  copy.addEventListener('click', function () {
    /* clipboard API لا يعمل خارج https، فيبقى التحديد اليدوي بديلًا */
    if (navigator.clipboard && window.isSecureContext) {
      navigator.clipboard.writeText(url).then(
        function () { say('اتنسخ الرابط ✓'); },
        function () { say('مقدرناش ننسخ — انسخي الرابط من شريط المتصفح.'); }
      );
    } else {
      var t = document.createElement('textarea');
      t.value = url; t.setAttribute('readonly', '');
      t.style.position = 'fixed'; t.style.opacity = '0';
      document.body.appendChild(t); t.select();
      try { document.execCommand('copy'); say('اتنسخ الرابط ✓'); }
      catch (e) { say('مقدرناش ننسخ — انسخي الرابط من شريط المتصفح.'); }
      document.body.removeChild(t);
    }
  });
})();
