/* =====================================================================
   مبادرة وَنَس — محرك الموقع
   يقرأ البيانات من data/content.js ويعرضها في الصفحات.
   لا تحتاجين تعديل هذا الملف لتحديث المحتوى.
   ===================================================================== */
/* mirror: asset base taken from this script's own URL, so images resolve from any page depth */
var WANAS_BASE = (function () {
  var s = document.currentScript;
  var u = s ? s.src : '';
  var i = u.indexOf('/assets/wanas.js');
  return i >= 0 ? u.slice(0, i + 1) : 'images/';
})();



(function () {
  'use strict';

  var DATA = window.WANAS_DATA || {};
  var CFG = DATA.config || {};
  var reduce = window.matchMedia('(prefers-reduced-motion: reduce)').matches;

  /* ---------- أدوات مساعدة ---------- */
  function $(sel, root) { return (root || document).querySelector(sel); }
  function $$(sel, root) { return Array.prototype.slice.call((root || document).querySelectorAll(sel)); }

  // يمنع حقن HTML من ملف البيانات
  function esc(s) {
    return String(s == null ? '' : s)
      .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;').replace(/'/g, '&#39;');
  }
  function firstLetter(name) {
    var n = String(name || '').trim().replace(/^د\.\s*/, '');
    return n ? n.charAt(0) : 'و';
  }
  function visible(item) { return item && item.status !== 'archived'; }
  function isActive(item) { return item && item.status === 'active'; }

  /* ---------- 1) الروابط القابلة للتعديل من ملف البيانات ---------- */
  function applyLinks() {
    $$('[data-link]').forEach(function (el) {
      var key = el.getAttribute('data-link');
      var url = CFG[key];
      if (url) {
        el.setAttribute('href', url);
        if (/^https?:/i.test(url)) {
          el.setAttribute('target', '_blank');
          el.setAttribute('rel', 'noopener');
        }
        el.classList.remove('off');
      } else {
        // رابط غير محدد بعد: يبقى ظاهرًا لكن معطّلًا، مع توضيح للمسؤولة
        el.setAttribute('href', '#');
        el.classList.add('off');
        el.setAttribute('aria-disabled', 'true');
        el.setAttribute('title', 'لم يُحدَّد هذا الرابط بعد في data/content.js');
      }
    });

    // قيم نصية (البريد مثلًا)
    $$('[data-text]').forEach(function (el) {
      var v = CFG[el.getAttribute('data-text')];
      if (v) el.textContent = v;
    });
  }

  /* ---------- 2) الدوائر ---------- */
  function circleCard(c) {
    var paused = c.status === 'paused';
    // بلا صورة خاصة: يظهر رمز المبادرة بدل حرف مكرر في كل البطاقات
    var art = c.image
      ? '<img src="' + WANAS_BASE + 'images/' + esc(c.image) + '" alt="">'
      : '<img class="circle-mark" src="' + WANAS_BASE + 'images/logo-mark.png" alt="">';

    var rows = '';
    function row(label, value) {
      if (!value) return '';
      return '<div><span>' + label + '</span><b>' + esc(value) + '</b></div>';
    }
    rows += row('الموضوع', c.topic);
    rows += row('الفئة', c.group);
    rows += row('الفئة العمرية', c.ages);
    rows += row('طبيعة اللقاءات', c.format);

    // المجموعات: لكل مجموعة مشرفتها وموعدها.
    // الدائرة الواحدة قد تُعقد أكثر من مرة بمشرفات مختلفة.
    var ses = (c.sessions || []).filter(function (s) {
      return s && (s.supervisor || s.day || s.time);
    });
    var sessions = '';
    if (ses.length) {
      // العنوان يتغيّر حسب ما هو متاح: مشرفة فقط، أو مشرفة وموعد
      var anyWhen = ses.some(function (s) { return s.day || s.time; });
      var head = anyWhen
        ? (ses.length > 1 ? 'المجموعات ومواعيدها' : 'المشرفة والموعد')
        : (ses.length > 1 ? 'المشرفات' : 'المشرفة');
      sessions =
        '<div class="sessions">' +
          '<h4>' + head + '</h4>' +
          '<ul>' + ses.map(function (s) {
            var when = [s.day, s.time].filter(Boolean).join(' · ');
            return '<li>' +
              (s.supervisor ? '<b>' + esc(s.supervisor) + '</b>' : '') +
              (when ? '<span>' + esc(when) + '</span>' : '') +
              (s.alt ? '<i>موعد بديل: ' + esc(s.alt) + '</i>' : '') +
            '</li>';
          }).join('') + '</ul>' +
        '</div>';
    }

    return '' +
      '<article class="circle-card" data-rv>' +
        '<div class="circle-top">' + art + '</div>' +
        '<div class="circle-body">' +
          (paused ? '<span class="tag paused">متوقفة مؤقتًا</span>' : '<span class="tag">دائرة نشطة</span>') +
          '<h3>' + esc(c.name) + '</h3>' +
          '<p>' + esc(c.description) + '</p>' +
          (rows ? '<div class="meta">' + rows + '</div>' : '') +
          sessions +
        '</div>' +
      '</article>';
  }

  function renderCircles() {
    var wrap = $('#circlesGrid');
    if (!wrap) return;

    var all = (DATA.circles || []).filter(visible);
    var onlyActive = wrap.hasAttribute('data-active-only');
    var limit = parseInt(wrap.getAttribute('data-limit') || '0', 10);
    var search = $('#circleSearch');
    var fTopic = $('#circleTopic');
    var fGroup = $('#circleGroup');
    var fStatus = $('#circleStatus');
    var countEl = $('#circleCount');

    // تعبئة قوائم التصنيف من البيانات نفسها
    // القيمة قد تكون نصًا مفردًا (group) أو مصفوفة (tags)
    function fill(select, key) {
      if (!select) return;
      var seen = {};
      all.forEach(function (c) {
        var v = c[key];
        if (!v) return;
        (Array.isArray(v) ? v : [v]).forEach(function (one) {
          if (one) seen[one] = 1;
        });
      });
      Object.keys(seen).sort().forEach(function (v) {
        var o = document.createElement('option');
        o.value = v; o.textContent = v;
        select.appendChild(o);
      });
    }
    fill(fTopic, 'tags');
    fill(fGroup, 'group');

    // نص البحث لكل دائرة: الاسم والوصف والموضوع والفئة
    // والتصنيفات وأسماء المشرفات وأيام اللقاءات
    function haystack(c) {
      var parts = [c.name, c.description, c.topic, c.group, c.ages]
        .concat(c.tags || []);
      (c.sessions || []).forEach(function (s) {
        parts.push(s.supervisor, s.day, s.time);
      });
      return parts.filter(Boolean).join(' ');
    }

    function draw() {
      var q = search ? search.value.trim() : '';
      var list = all.filter(function (c) {
        if (onlyActive && !isActive(c)) return false;
        if (fStatus && fStatus.value === 'active' && !isActive(c)) return false;
        if (fTopic && fTopic.value && (c.tags || []).indexOf(fTopic.value) === -1) return false;
        if (fGroup && fGroup.value && c.group !== fGroup.value) return false;
        if (q && haystack(c).indexOf(q) === -1) return false;
        return true;
      });
      if (limit > 0) list = list.slice(0, limit);

      wrap.innerHTML = list.length
        ? list.map(circleCard).join('')
        : '<p class="empty">لا توجد دوائر مطابقة لبحثك حاليًا.</p>';

      if (countEl) {
        countEl.textContent = list.length
          ? 'عدد الدوائر المعروضة: ' + list.length
          : '';
      }
      observeNew(wrap);
    }

    [search, fTopic, fGroup, fStatus].forEach(function (el) {
      if (!el) return;
      el.addEventListener(el.tagName === 'INPUT' ? 'input' : 'change', draw);
    });
    draw();
  }

  /* ---------- 3) الأخصائيات ---------- */
  // تحويل الأرقام العربية-الهندية إلى لاتينية قبل أي معالجة.
  //
  // \d في جافاسكريبت لا تشمل ٠-٩ العربية، فـ \D تَعُدُّها حروفًا وتمسحها.
  // ولولا هذا السطر لخرج من رقمٍ مكتوبٍ بالعربية نصٌّ فارغ، ولصار
  // الرابط https://wa.me/ بلا رقم: زرٌّ يُفتح ولا يوصل إلى أحد.
  function toLatinDigits(s) {
    return String(s || '').replace(/[\u0660-\u0669]/g, function (c) {
      return String.fromCharCode(c.charCodeAt(0) - 0x0660 + 48);
    });
  }

  // الرقم يُحفظ محليًا (01xxxxxxxxx) ويُشتق منه رابط واتساب الدولي
  function waDigits(num) {
    var d = toLatinDigits(num).replace(/\D/g, '');
    if (d.indexOf('0') === 0) d = '20' + d.slice(1);
    return d;
  }
  function waPretty(num) {
    var d = toLatinDigits(num).replace(/\D/g, '');
    if (d.length !== 11) return d || num;
    return d.slice(0, 3) + ' ' + d.slice(3, 7) + ' ' + d.slice(7);
  }

  function personCard(p, opts) {
    opts = opts || {};
    var photo = p.photo
      ? '<img src="' + WANAS_BASE + 'images/' + esc(p.photo) + '" alt="">'
      : esc(firstLetter(p.name));
    // لوجو لا صورة شخصية: يُعرض كاملًا على خلفية فاتحة بدل أن يُقصّ
    var avatarClass = 'avatar' + (p.photoFit === 'contain' ? ' avatar-logo' : '');

    // bdi يعزل الرقم عن اتجاه الصفحة، وإلا انعكس ترتيب مجموعات الأرقام
    var wa = p.whatsapp
      ? '<a class="person-wa" href="https://wa.me/' + esc(waDigits(p.whatsapp)) + '"' +
        ' target="_blank" rel="noopener">' +
          '<span>واتساب</span>' +
          '<bdi dir="ltr">' + esc(waPretty(p.whatsapp)) + '</bdi>' +
          '<span aria-hidden="true">↗</span>' +
        '</a>'
      : '';

    var chips = '';
    if (opts.chips && opts.chips.length) {
      chips = '<ul class="chips">' + opts.chips.map(function (t) {
        return '<li>' + esc(t) + '</li>';
      }).join('') + '</ul>';
    }

    var dl = '';
    (opts.rows || []).forEach(function (r) {
      if (!r[1] || (Array.isArray(r[1]) && !r[1].length)) return;
      var v = Array.isArray(r[1]) ? r[1].join('، ') : r[1];
      dl += '<div><span>' + r[0] + '</span><b>' + esc(v) + '</b></div>';
    });

    return '' +
      '<article class="person" data-rv>' +
        '<div class="person-head">' +
          '<div class="' + avatarClass + '">' + photo + '</div>' +
          '<div><h3>' + esc(p.name) + '</h3><span>' + esc(opts.subtitle || '') + '</span></div>' +
        '</div>' +
        (p.bio ? '<p>' + esc(p.bio) + '</p>' : '') +
        chips +
        (dl ? '<div class="dl">' + dl + '</div>' : '') +
        wa +
      '</article>';
  }

  function renderSpecialists() {
    var wrap = $('#specialistsGrid');
    if (!wrap) return;
    var limit = parseInt(wrap.getAttribute('data-limit') || '0', 10);
    var all = (DATA.specialists || []).filter(isActive);
    var search = $('#specialistSearch');
    var countEl = $('#specialistCount');

    function hay(p) {
      return [p.name, p.title, p.role]
        .concat(p.interests || []).concat(p.circles || [])
        .filter(Boolean).join(' ');
    }

    function draw() {
      var q = search ? search.value.trim() : '';
      var list = q ? all.filter(function (p) { return hay(p).indexOf(q) !== -1; }) : all;
      if (limit > 0) list = list.slice(0, limit);

      wrap.innerHTML = list.length
        ? list.map(function (p) {
            return personCard(p, {
              subtitle: p.title,
              chips: p.interests,
              rows: [
                ['المؤهلات', p.qualifications],
                ['التدريبات', p.training],
                ['الدور', p.role],
                ['الدوائر', p.circles]
              ]
            });
          }).join('')
        : '<p class="empty">' + (q
            ? 'لا توجد أخصائية مطابقة لبحثك.'
            : 'سيتم عرض الأخصائيات المشاركات قريبًا.') + '</p>';

      if (countEl) {
        countEl.textContent = list.length ? 'عدد الأخصائيات: ' + list.length : '';
      }
      observeNew(wrap);
    }

    if (search) search.addEventListener('input', draw);
    draw();
  }

  /* ---------- 4) فريق الإشراف والإدارة ---------- */
  function inSection(member, key) {
    var s = member.section;
    if (!s) return false;
    return Array.isArray(s) ? s.indexOf(key) !== -1 : s === key;
  }

  function renderTeam() {
    $$('[data-team]').forEach(function (wrap) {
      var key = wrap.getAttribute('data-team');
      var limit = parseInt(wrap.getAttribute('data-limit') || '0', 10);
      var list = (DATA.team || []).filter(function (m) {
        return isActive(m) && (key === 'all' || inSection(m, key));
      });
      if (limit > 0) list = list.slice(0, limit);

      // قسم بلا أعضاء يُخفى بالكامل بدل أن يظهر للزائرة فارغًا.
      // يعود للظهور تلقائيًا بمجرد إضافة عضوة إلى هذا القسم.
      var sec = wrap.closest ? wrap.closest('section') : null;
      if (sec) sec.hidden = !list.length;

      wrap.innerHTML = list.length
        ? list.map(function (m) {
            return personCard(m, {
              subtitle: m.role,
              chips: m.duties,
              rows: [
                ['الصفة', m.titleText],
                ['المؤهلات', m.qualifications]
              ]
            });
          }).join('')
        : '<p class="empty">لا توجد بيانات معروضة في هذا القسم حاليًا.</p>';
      observeNew(wrap);
    });
  }

  /* ---------- 5) مجالات التطوع ---------- */
  function renderVolunteering() {
    var wrap = $('#volunteerGrid');
    if (!wrap) return;
    var list = DATA.volunteering || [];
    wrap.innerHTML = list.map(function (v) {
      return '<article class="card" data-rv><h3>' + esc(v.title) + '</h3><p>' + esc(v.text) + '</p></article>';
    }).join('');
    observeNew(wrap);
  }

  /* ---------- 6) ظهور العناصر مع التمرير ---------- */
  var io = null;
  if (!reduce && 'IntersectionObserver' in window) {
    io = new IntersectionObserver(function (entries) {
      entries.forEach(function (e) {
        if (e.isIntersecting) { e.target.classList.add('seen'); io.unobserve(e.target); }
      });
    }, { rootMargin: '0px 0px -10% 0px', threshold: .12 });
  }

  function observeNew(root) {
    var items = $$('[data-rv]', root);
    items.forEach(function (el, i) {
      el.style.setProperty('--d', (i % 6 * 0.04).toFixed(2) + 's');
      if (io) io.observe(el); else el.classList.add('seen');
    });
  }

  /* ---------- 7) الهيدر والقائمة وزر الأعلى ---------- */
  function chrome() {
    var hdr = $('.hdr');
    var nav = $('#nav');
    var burger = $('#burger');

    if (burger && nav) {
      burger.addEventListener('click', function () {
        var open = nav.classList.toggle('open');
        burger.setAttribute('aria-expanded', String(open));
        burger.textContent = open ? '\u00d7' : '\u2630';
      });
      $$('a', nav).forEach(function (a) {
        a.addEventListener('click', function () {
          nav.classList.remove('open');
          burger.setAttribute('aria-expanded', 'false');
          burger.textContent = '\u2630';
        });
      });
    }

    var y = $('#year');
    if (y) y.textContent = new Date().getFullYear();

    // تعليم الصفحة الحالية في القائمة
    var here = location.pathname.split('/').pop() || 'index.html';
    $$('#nav a').forEach(function (a) {
      var href = a.getAttribute('href') || '';
      if (href === here) a.classList.add('here');
    });

    var bar = document.createElement('div');
    bar.className = 'progress';
    bar.innerHTML = '<i></i>';
    document.body.appendChild(bar);
    var fill = $('i', bar);

    var up = document.createElement('button');
    up.className = 'up';
    up.type = 'button';
    up.setAttribute('aria-label', 'العودة لأعلى الصفحة');
    up.textContent = '\u2191';
    document.body.appendChild(up);
    up.addEventListener('click', function () {
      window.scrollTo({ top: 0, behavior: reduce ? 'auto' : 'smooth' });
    });

    var ticking = false;
    function onScroll() {
      var yy = window.scrollY;
      var max = document.documentElement.scrollHeight - window.innerHeight;
      if (hdr) hdr.classList.toggle('small', yy > 24);
      up.classList.toggle('on', yy > 500);
      fill.style.width = max > 0 ? ((yy / max) * 100).toFixed(2) + '%' : '0%';
      ticking = false;
    }
    window.addEventListener('scroll', function () {
      if (!ticking) { ticking = true; requestAnimationFrame(onScroll); }
    }, { passive: true });
    onScroll();

    document.addEventListener('keydown', function (e) {
      if (e.key === 'Escape' && nav) {
        nav.classList.remove('open');
        if (burger) { burger.setAttribute('aria-expanded', 'false'); burger.textContent = '\u2630'; }
      }
    });
  }

  /* ---------- التشغيل ---------- */
  function init() {
    applyLinks();
    renderCircles();
    renderVolunteering();
    chrome();
    observeNew(document);

    // الأشخاص يُرسمون بعد وصولهم من البوابة، لا قبله.
    //
    // ولو رُسموا أولاً ثم أُعيد الرسم، لَلَمَحت الزائرة قائمةً ثم
    // قائمةً أخرى. وأسوأ من الوميض أن يكون المعروض لحظتها اسمًا
    // حُذف من البوابة.
    var ready = window.WANAS_LIVE;
    var draw = function () { renderSpecialists(); renderTeam(); };
    if (ready && ready.then) { ready.then(draw, draw); } else { draw(); }
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
})();
