/* =====================================================================
   مبادرة وَنَس — محرك الموقع
   يقرأ البيانات من data/content.js ويعرضها في الصفحات.
   لا تحتاجين تعديل هذا الملف لتحديث المحتوى.
   ===================================================================== */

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
    var art = c.image
      ? '<img src="images/' + esc(c.image) + '" alt="">'
      : '<span>' + esc(firstLetter(c.name)) + '</span>';

    var rows = '';
    function row(label, value) {
      if (!value) return '';
      return '<div><span>' + label + '</span><b>' + esc(value) + '</b></div>';
    }
    rows += row('الموضوع', c.topic);
    rows += row('الفئة', c.group);
    rows += row('الفئة العمرية', c.ages);
    rows += row('المشرفة', c.supervisor);
    rows += row('طبيعة اللقاءات', c.format);

    return '' +
      '<article class="circle-card" data-rv>' +
        '<div class="circle-top">' + art + '</div>' +
        '<div class="circle-body">' +
          (paused ? '<span class="tag paused">متوقفة مؤقتًا</span>' : '<span class="tag">دائرة نشطة</span>') +
          '<h3>' + esc(c.name) + '</h3>' +
          '<p>' + esc(c.description) + '</p>' +
          (rows ? '<div class="meta">' + rows + '</div>' : '') +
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
    function fill(select, key) {
      if (!select) return;
      var seen = {};
      all.forEach(function (c) { if (c[key]) seen[c[key]] = 1; });
      Object.keys(seen).sort().forEach(function (v) {
        var o = document.createElement('option');
        o.value = v; o.textContent = v;
        select.appendChild(o);
      });
    }
    fill(fTopic, 'topic');
    fill(fGroup, 'group');

    function draw() {
      var q = search ? search.value.trim() : '';
      var list = all.filter(function (c) {
        if (onlyActive && !isActive(c)) return false;
        if (fStatus && fStatus.value === 'active' && !isActive(c)) return false;
        if (fTopic && fTopic.value && c.topic !== fTopic.value) return false;
        if (fGroup && fGroup.value && c.group !== fGroup.value) return false;
        if (q && String(c.name || '').indexOf(q) === -1) return false;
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
  function personCard(p, opts) {
    opts = opts || {};
    var photo = p.photo
      ? '<img src="images/' + esc(p.photo) + '" alt="">'
      : esc(firstLetter(p.name));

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
          '<div class="avatar">' + photo + '</div>' +
          '<div><h3>' + esc(p.name) + '</h3><span>' + esc(opts.subtitle || '') + '</span></div>' +
        '</div>' +
        (p.bio ? '<p>' + esc(p.bio) + '</p>' : '') +
        chips +
        (dl ? '<div class="dl">' + dl + '</div>' : '') +
      '</article>';
  }

  function renderSpecialists() {
    var wrap = $('#specialistsGrid');
    if (!wrap) return;
    var limit = parseInt(wrap.getAttribute('data-limit') || '0', 10);
    var list = (DATA.specialists || []).filter(isActive);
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
      : '<p class="empty">سيتم عرض الأخصائيات المشاركات قريبًا.</p>';
    observeNew(wrap);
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

      wrap.innerHTML = list.length
        ? list.map(function (m) {
            return personCard(m, {
              subtitle: m.role,
              chips: m.duties,
              rows: [['الصفة', m.titleText]]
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
      el.style.setProperty('--d', (i % 6 * 0.08).toFixed(2) + 's');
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
    renderSpecialists();
    renderTeam();
    renderVolunteering();
    chrome();
    observeNew(document);
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
})();
