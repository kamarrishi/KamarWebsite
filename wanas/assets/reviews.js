/* =========================================================
   قسم الآراء — مبادرة وَنَس
   يقرأ الآراء من جدول Google عام، ويعرضها، ويضيف رأيًا جديدًا
   عبر نموذج Google. لا يوجد سيرفر خاص بالموقع.
   كل نص يأتي من الجدول يُعرض كنص فقط، فلا يمكن أن يُدخل كود إلى الصفحة.
   ========================================================= */
(() => {
  const CFG = window.REVIEWS_CONFIG || {};
  const grid = document.getElementById('reviewsGrid');
  if (!grid || !CFG.sheetId) return;

  const statusEl = document.getElementById('reviewsStatus');
  const countEl = document.getElementById('reviewsCount');
  const openBtn = document.getElementById('reviewOpen');
  const dialog = document.getElementById('reviewDialog');
  const dialogBody = document.getElementById('reviewDialogBody');
  const form = document.getElementById('reviewForm');
  const errEl = document.getElementById('reviewError');
  const submitBtn = document.getElementById('reviewSubmit');
  const cancelBtn = document.getElementById('reviewCancel');
  const nameInput = document.getElementById('reviewName');
  const textInput = document.getElementById('reviewText');
  const charsEl = document.getElementById('reviewChars');
  /* الاقتراحات تصل إلى الجدول ولا تُعرض على الموقع إطلاقًا */
  const suggestInput = document.getElementById('reviewSuggest');

  /* تطبيع نص الخدمة: يحذف المحارف الخفية ويوحّد المسافات،
     حتى لا يختلف «مبادرة ونس» عن «مبادرة  ونس» بمسافة زائدة */
  const norm = (v) =>
    String(v == null ? '' : v)
      .replace(/[\u200b-\u200f\u202a-\u202e\u2066-\u2069\ufeff]/g, '')
      .replace(/\s+/g, ' ')
      .trim();

  /* كل موقع يعرض آراءه فقط:
     allow    = قيم عمود «نوع الخدمة» المقبولة في هذا الموقع
     blankAs  = القيمة التي تُحسب للصفوف التي لم يُحدَّد نوع خدمتها */
  const filterCfg = CFG.filter || {};
  const allowList =
    Array.isArray(filterCfg.allow) && filterCfg.allow.length
      ? filterCfg.allow.map(norm)
      : null;
  const blankAs = norm(filterCfg.blankAs || '');

  const MAX_CHARS = 800;
  const MIN_CHARS = 5;
  let refreshTimer = null;
  let lastRows = null;

  const setStatus = (msg) => {
    if (!statusEl) return;
    statusEl.textContent = msg || '';
    statusEl.hidden = !msg;
  };

  /* ---------- قراءة جدول Google ---------- */

  /* gviz يعيد JSON داخل غلاف، والتواريخ فيه غير مُقتبسة، فنحوّلها أولًا */
  const parseGviz = (raw) => {
    const start = raw.indexOf('{');
    const end = raw.lastIndexOf('}');
    if (start < 0 || end < 0) throw new Error('bad payload');
    let body = raw.slice(start, end + 1);
    const toIso = (y, mo, d) => {
      const p = (n) => String(n).padStart(2, '0');
      return y + '-' + p(Number(mo) + 1) + '-' + p(d);
    };
    /* الشكل الأول: تاريخ داخل نص مُقتبس "Date(2026,11,20)" */
    body = body.replace(
      /"Date\((\d+),(\d+),(\d+)(?:,(\d+),(\d+),(\d+))?\)"/g,
      (m, y, mo, d) => JSON.stringify(toIso(y, mo, d))
    );
    /* الشكل الثاني: تاريخ غير مُقتبس Date(2026,11,20) */
    body = body.replace(
      /(?<!")Date\((\d+),(\d+),(\d+)(?:,(\d+),(\d+),(\d+))?\)/g,
      (m, y, mo, d) => JSON.stringify(toIso(y, mo, d))
    );
    return JSON.parse(body);
  };

  const cellText = (c) => {
    if (!c || c.v === null || c.v === undefined) return '';
    const raw = String(c.v);
    if (/^Date\(/.test(raw)) {
      const m = /^Date\((\d+),(\d+),(\d+)/.exec(raw);
      if (m) {
        const p = (n) => String(n).padStart(2, '0');
        return m[1] + '-' + p(Number(m[2]) + 1) + '-' + p(m[3]);
      }
      if (c.f) return String(c.f).trim();
    }
    return raw.replace(/\u0000/g, '').trim();
  };

  const findCol = (labels, needles, fallback) => {
    for (let i = 0; i < labels.length; i++) {
      const l = labels[i].toLowerCase();
      for (let n = 0; n < needles.length; n++) {
        if (l.indexOf(needles[n]) > -1) return i;
      }
    }
    return fallback;
  };

  const prettyDate = (iso) => {
    if (!iso) return '';
    const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(iso);
    if (!m) return iso;
    const d = new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3]));
    if (isNaN(d.getTime())) return iso;
    try {
      return d.toLocaleDateString('ar-EG', {
        day: 'numeric',
        month: 'long',
        year: 'numeric'
      });
    } catch (e) {
      return iso;
    }
  };

  const buildCard = (row) => {
    const card = document.createElement('article');
    card.className = 'review-card';

    const mark = document.createElement('span');
    mark.className = 'review-mark';
    mark.setAttribute('aria-hidden', 'true');
    mark.textContent = '”';

    const text = document.createElement('p');
    text.className = 'review-text';
    text.textContent =
      row.text.length > 900 ? row.text.slice(0, 900).trim() + '…' : row.text;

    const foot = document.createElement('div');
    foot.className = 'review-foot';

    const name = document.createElement('span');
    name.className = 'review-name';
    name.textContent = row.name || 'زائرة';
    foot.appendChild(name);

    if (row.date) {
      const date = document.createElement('time');
      date.className = 'review-date';
      date.textContent = prettyDate(row.date);
      foot.appendChild(date);
    }

    card.appendChild(mark);
    card.appendChild(text);
    card.appendChild(foot);
    return card;
  };

  const render = (table) => {
    const labels = (table.cols || []).map((c) => (c.label || '').trim());
    const cols = CFG.columns || {};
    const idx = {
      date: findCol(labels, [(cols.date || 'التاريخ').toLowerCase(), 'تاريخ', 'date'], 0),
      name: findCol(labels, [(cols.name || 'الاسم').toLowerCase(), 'اسم', 'name'], 1),
      text: findCol(labels, [(cols.text || 'الرأي').toLowerCase(), 'رأي', 'راي', 'تعليق', 'review', 'comment'], 3),
      service: findCol(labels, [(cols.service || 'نوع الخدمة').toLowerCase(), 'خدمة', 'service'], -1)
    };

    const rows = (table.rows || [])
      .map((r) => {
        const c = r.c || [];
        return {
          date: cellText(c[idx.date]),
          name: cellText(c[idx.name]),
          text: cellText(c[idx.text]),
          service: idx.service > -1 ? cellText(c[idx.service]) : ''
        };
      })
      .filter((row) => row.text.length > 1)
      /* الفصل بين المواقع: لا يظهر هنا إلا الآراء التي تخص هذا الموقع */
      .filter((row) => {
        if (!allowList) return true;
        return allowList.indexOf(norm(row.service) || blankAs) > -1;
      });

    /* الأحدث أولًا: الصفوف تُضاف في آخر الجدول، ثم نرتّب بالتاريخ إن وُجد */
    rows.reverse();
    if (rows.some((r) => /^\d{4}-\d{2}-\d{2}/.test(r.date))) {
      rows.sort((a, b) => String(b.date).localeCompare(String(a.date)));
    }

    const signature = JSON.stringify(rows);
    if (signature === lastRows) return;
    lastRows = signature;

    grid.textContent = '';

    if (!rows.length) {
      const empty = document.createElement('p');
      empty.className = 'reviews-empty';
      empty.textContent = CFG.emptyText || 'لا توجد آراء بعد.';
      grid.appendChild(empty);
      if (countEl) countEl.textContent = '';
      setStatus('');
      return;
    }

    const shown = rows.slice(0, CFG.maxReviews || 60);
    shown.forEach((row, i) => {
      const card = buildCard(row);
      grid.appendChild(card);
      window.setTimeout(() => card.classList.add('is-in'), 40 + i * 55);
    });

    if (countEl) {
      const n = rows.length.toLocaleString('ar-EG');
      countEl.textContent = rows.length === 1 ? 'رأي واحد' : 'عدد الآراء: ' + n;
    }
    setStatus('');
  };

  const load = () => {
    setStatus('جارٍ تحميل الآراء…');

    const attempt = (withSheet) => {
      const base =
        'https://docs.google.com/spreadsheets/d/' +
        encodeURIComponent(CFG.sheetId) +
        '/gviz/tq';
      const q = ['tqx=out:json', 'headers=1'];
      if (withSheet && CFG.sheetName) {
        q.push('sheet=' + encodeURIComponent(CFG.sheetName));
      }
      q.push('_=' + Date.now());
      return fetch(base + '?' + q.join('&'), { cache: 'no-store' })
        .then((res) => {
          if (!res.ok) throw new Error('http ' + res.status);
          return res.text();
        })
        .then((raw) => {
          const data = parseGviz(raw);
          if (!data || !data.table || data.status === 'error') {
            throw new Error('no table');
          }
          return data.table;
        });
    };

    return attempt(true)
      .catch(() => (CFG.sheetName ? attempt(false) : Promise.reject(new Error('fail'))))
      .then((table) => render(table))
      .catch(() => {
        if (!lastRows) {
          grid.textContent = '';
          const box = document.createElement('p');
          box.className = 'reviews-empty';
          box.textContent =
            'تعذّر تحميل الآراء الآن. حدّثي الصفحة للمحاولة مرة أخرى.';
          grid.appendChild(box);
        }
        setStatus('');
      });
  };

  /* تحديث تلقائي: تظهر الآراء الجديدة دون أن تفعل شيئًا */
  const startTimer = () => {
    const secs = Number(CFG.refreshSeconds) || 60;
    if (secs < 15) return;
    window.clearInterval(refreshTimer);
    refreshTimer = window.setInterval(() => {
      if (!document.hidden) load();
    }, secs * 1000);
  };

  document.addEventListener('visibilitychange', () => {
    if (!document.hidden) load();
  });

  /* ---------- إضافة رأي ---------- */
  const formCfg = CFG.form;
  const canSubmit = !!(formCfg && formCfg.id && formCfg.fields && formCfg.fields.text);

  if (!canSubmit && openBtn) {
    openBtn.hidden = true;
  }

  if (openBtn && dialog && typeof dialog.showModal === 'function' && canSubmit) {
    openBtn.addEventListener('click', () => {
      if (errEl) errEl.textContent = '';
      dialog.showModal();
      window.setTimeout(() => textInput && textInput.focus(), 80);
    });
  }

  if (cancelBtn && dialog) {
    cancelBtn.addEventListener('click', () => dialog.close());
  }

  if (dialog) {
    dialog.addEventListener('click', (e) => {
      if (e.target === dialog) dialog.close();
    });
  }

  if (textInput && charsEl) {
    textInput.addEventListener('input', () => {
      charsEl.textContent = String(textInput.value.length);
    });
  }

  const showDone = () => {
    if (!dialogBody) return;
    dialogBody.textContent = '';
    const wrap = document.createElement('div');
    wrap.className = 'review-done';

    const mark = document.createElement('div');
    mark.className = 'review-done-mark';
    mark.setAttribute('aria-hidden', 'true');
    mark.textContent = '✓';

    const msg = document.createElement('p');
    msg.textContent = 'وصل رأيك، شكرًا لكِ. سيظهر في الصفحة بعد لحظات.';

    const close = document.createElement('button');
    close.type = 'button';
    close.className = 'btn btn-fill';
    close.textContent = 'إغلاق';
    close.addEventListener('click', () => dialog.close());

    wrap.appendChild(mark);
    wrap.appendChild(msg);
    wrap.appendChild(close);
    dialogBody.appendChild(wrap);

    window.setTimeout(load, 6000);
    window.setTimeout(load, 20000);
  };

  if (form) {
    form.addEventListener('submit', (e) => {
      e.preventDefault();
      if (errEl) errEl.textContent = '';

      const honeypot = form.querySelector('[name="website"]');
      if (honeypot && honeypot.value) return;

      const name = nameInput ? nameInput.value.trim() : '';
      const text = textInput ? textInput.value.trim() : '';

      if (text.length < MIN_CHARS) {
        if (errEl) errEl.textContent = 'اكتبي رأيك أولًا (٥ أحرف على الأقل).';
        if (textInput) textInput.focus();
        return;
      }
      if (text.length > MAX_CHARS) {
        if (errEl) errEl.textContent = 'الرأي أطول من المسموح.';
        return;
      }

      const body = new URLSearchParams();
      body.append('fvv', '1');
      body.append('pageHistory', '0');
      body.append('draftResponse', '[]');
      if (formCfg.fields.name) {
        body.append(formCfg.fields.name, name || formCfg.nameFallback || 'زائر');
      }
      if (formCfg.extra) {
        Object.keys(formCfg.extra).forEach((k) => {
          if (formCfg.extra[k] !== null && formCfg.extra[k] !== undefined) {
            body.append(k, String(formCfg.extra[k]));
          }
        });
      }
      body.append(formCfg.fields.text, text);

      /* الاقتراحات: اختيارية على الموقع، لكنها إلزامية في النموذج،
         فتُرسل بعلامة بديلة إذا تركتها الزائرة فارغة.
         لا تُعرض على الموقع أبدًا، تصل إلى الجدول فقط. */
      if (formCfg.fields.suggest) {
        const suggest = suggestInput ? suggestInput.value.trim() : '';
        body.append(
          formCfg.fields.suggest,
          suggest || formCfg.suggestFallback || '—'
        );
      }

      if (submitBtn) submitBtn.disabled = true;

      fetch('https://docs.google.com/forms/d/e/' + formCfg.id + '/formResponse', {
        method: 'POST',
        mode: 'no-cors',
        body: body
      })
        .then(() => {
          showDone();
        })
        .catch(() => {
          if (submitBtn) submitBtn.disabled = false;
          if (errEl) {
            errEl.textContent =
              'تعذّر الإرسال. تأكدي من اتصالك بالإنترنت وحاولي مرة أخرى.';
          }
        });
    });
  }

  load();
  startTimer();
})();
