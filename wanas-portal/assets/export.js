// =====================================================================
// وَنَس | التصدير — Excel و PDF
// =====================================================================
//
// ## لماذا PDF بالطباعة لا بمكتبة
//
// المكتبات الشائعة (jsPDF و pdf-lib وأمثالهما) تبني الصفحةَ بنفسها، ولا
// تَعرف العربية: تَكتب الحروفَ منفصلةً بلا وَصل، وتعكس ترتيب الكلمات مع
// الأرقام، وتحتاج إلى تضمين خطٍّ عربي كامل (مئاتُ الكيلوبايتات) ثم إلى
// تنفيذ خوارزمية Bidi و shaping يدويًا. والنتيجةُ في أحسن الأحوال نصٌّ
// مقروءٌ بصعوبة، وفي أسوئها «ا ل ت ق ا ر ي ر» مقلوبة.
//
// والمتصفّح يملك المحرّكَ الذي يفعل ذلك كلَّه صحيحًا — هو نفسه الذي يعرض
// هذه الصفحة — ومعه «حفظ بصيغة PDF» في مربّع الطباعة. فالتصديرُ هنا
// يبني **صفحةَ طباعة** مُنسَّقة ويستدعي الطباعة.
//
// والمقابل: نقرةٌ إضافية من المستخدمة (اختيار «حفظ بصيغة PDF»). وهذا
// أصدق من ملفٍّ يخرج فوريًّا بعربيةٍ مكسورة. وقد كُتب ذلك في الواجهة
// صراحةً حتى لا تتوقّع تنزيلًا مباشرًا.
//
// ## Excel
//
// SheetJS من esm.sh، بلا خطوة بناء. يُستورَد عند أول تصديرٍ فقط
// (import ديناميكي)، فلا يُحمَّل على من لا تُصدِّر.

import { sb } from './supabase.js';
import { esc, fmtDate, fmtDateTime } from './ui.js';

const XLSX_URL = 'https://esm.sh/xlsx@0.18.5';

/* ------------------------------------------------------------------
   أدوات
   ------------------------------------------------------------------ */

const stamp = () => new Date().toISOString().slice(0, 10);

const safe = (s) => String(s ?? '')
  .replace(/[\\/:*?"<>|]/g, '-')
  .replace(/\s+/g, ' ')
  .trim()
  .slice(0, 80);

/** يُسجَّل التصدير في سجل العمليات. لا يُوقف الفشلُ التصديرَ نفسه:
 *  حرمانُ المستخدمة من ملفها لأن السطر لم يُكتب عقوبةٌ في غير محلها.
 *  لكنه يُكتب في الطرفية حتى لا يَضيع بصمت. */
async function logExport(what, format, rows, from, to) {
  try {
    const { error } = await sb.rpc('log_export', {
      p_what: what, p_format: format,
      p_rows: rows ?? null, p_from: from ?? null, p_to: to ?? null,
    });
    if (error) console.warn('تعذّر تسجيل التصدير:', error.message);
  } catch (e) {
    console.warn('تعذّر تسجيل التصدير:', e);
  }
}

/* ------------------------------------------------------------------
   Excel
   ------------------------------------------------------------------
   sheets: [{ name, columns:[{key,label,width?}], rows:[{...}] }]
   أو الشكل المختصر: [{ name, head:[...], body:[[...]] }] */

export async function toXlsx(sheets, { filename, what, from, to } = {}) {
  const XLSX = await import(/* @vite-ignore */ XLSX_URL);
  const wb = XLSX.utils.book_new();
  let total = 0;

  for (const s of sheets) {
    let aoa;
    if (s.columns) {
      aoa = [s.columns.map((c) => c.label)];
      for (const r of s.rows) aoa.push(s.columns.map((c) => r[c.key] ?? ''));
      total += s.rows.length;
    } else {
      aoa = [s.head, ...s.body];
      total += s.body.length;
    }

    const ws = XLSX.utils.aoa_to_sheet(aoa);

    // عرضُ الأعمدة: من المُعطى، وإلا من أطول قيمة — فلا تُقرأ الأعمدة
    // العربية مبتورةً عند الفتح
    ws['!cols'] = (s.columns
      ? s.columns.map((c, i) => ({ wch: c.width ?? colWidth(aoa, i) }))
      : aoa[0].map((_, i) => ({ wch: colWidth(aoa, i) })));

    // اتجاه الورقة من اليمين لليسار
    ws['!views'] = [{ RTL: true }];

    XLSX.utils.book_append_sheet(wb, ws, safe(s.name).slice(0, 31) || 'ورقة');
  }

  wb.Workbook = { ...(wb.Workbook ?? {}), Views: [{ RTL: true }] };

  const name = `${safe(filename ?? what ?? 'وَنَس')} — ${stamp()}.xlsx`;
  XLSX.writeFile(wb, name);
  await logExport(what ?? filename ?? 'بيانات', 'xlsx', total, from, to);
  return { rows: total, filename: name };
}

function colWidth(aoa, i) {
  let w = 10;
  for (const row of aoa) {
    const v = String(row[i] ?? '');
    if (v.length > w) w = v.length;
  }
  return Math.min(w + 3, 60);
}

/* ------------------------------------------------------------------
   PDF — عبر الطباعة
   ------------------------------------------------------------------ */

const PRINT_CSS = `
  @page { size: A4; margin: 14mm 12mm 16mm }
  #wanas-print, #wanas-print * { visibility: visible !important }
  #wanas-print {
    position: absolute; inset-inline: 0; top: 0;
    font-family: Cairo, system-ui, sans-serif;
    color: #2c2118; background: #fff; direction: rtl; padding: 0;
  }
  #wanas-print .ph { border-bottom: 2px solid #4a3728; padding-bottom: 9px;
                     margin-bottom: 16px; display: flex; align-items: flex-end;
                     justify-content: space-between; gap: 14px }
  #wanas-print .ph b { font-size: 17pt; color: #4a3728 }
  #wanas-print .ph span { font-size: 9pt; color: #6b5240 }
  #wanas-print h2 { font-size: 13pt; margin: 18px 0 7px; color: #4a3728;
                    break-after: avoid }
  #wanas-print table { width: 100%; border-collapse: collapse; font-size: 9pt;
                       margin-bottom: 13px }
  #wanas-print thead { display: table-header-group }
  #wanas-print th { background: #ece0d0; color: #4a3728; font-weight: 600;
                    text-align: right; padding: 6px 7px;
                    border: 1px solid #ddcbb5 }
  #wanas-print td { padding: 5px 7px; border: 1px solid #e8dcc9;
                    vertical-align: top }
  #wanas-print tr { break-inside: avoid }
  #wanas-print tbody tr:nth-child(even) td { background: #faf6f0 }
  #wanas-print .kv { display: flex; flex-wrap: wrap; gap: 7px 22px;
                     font-size: 10pt; margin-bottom: 7px }
  #wanas-print .kv i { font-style: normal; color: #6b5240 }
  #wanas-print .pf { margin-top: 20px; padding-top: 8px;
                     border-top: 1px solid #ddcbb5; font-size: 8.5pt;
                     color: #8c6f57 }
  body > *:not(#wanas-print) { visibility: hidden !important }
`;

/**
 * يبني صفحةَ طباعة ويفتح مربّع الطباعة. تختار المستخدمة «حفظ بصيغة PDF».
 * sections: [{ title?, kv?: [[label,value]], columns?, rows?, head?, body? }]
 */
export async function toPdf({ title, subtitle, sections, what, from, to }) {
  document.getElementById('wanas-print')?.remove();
  document.getElementById('wanas-print-css')?.remove();

  const style = document.createElement('style');
  style.id = 'wanas-print-css';
  style.media = 'print';
  style.textContent = PRINT_CSS;
  document.head.append(style);

  let total = 0;
  const parts = [];

  for (const s of sections ?? []) {
    if (s.title) parts.push(`<h2>${esc(s.title)}</h2>`);

    if (s.kv?.length) {
      parts.push(`<div class="kv">${s.kv
        .map(([k, v]) => `<span><i>${esc(k)}:</i> ${esc(v)}</span>`)
        .join('')}</div>`);
    }

    const head = s.columns ? s.columns.map((c) => c.label) : s.head;
    const body = s.columns
      ? (s.rows ?? []).map((r) => s.columns.map((c) => r[c.key] ?? ''))
      : (s.body ?? []);

    if (head?.length) {
      total += body.length;
      parts.push(`
        <table>
          <thead><tr>${head.map((h) => `<th>${esc(h)}</th>`).join('')}</tr></thead>
          <tbody>${body.length
            ? body.map((r) => `<tr>${r.map((c) => `<td>${esc(c)}</td>`).join('')}</tr>`).join('')
            : `<tr><td colspan="${head.length}">لا بيانات</td></tr>`}</tbody>
        </table>`);
    }

    if (s.text) parts.push(`<div class="kv"><span>${esc(s.text)}</span></div>`);
  }

  const box = document.createElement('div');
  box.id = 'wanas-print';
  box.innerHTML = `
    <div class="ph">
      <b>وَنَس | ${esc(title ?? 'تقرير')}</b>
      <span>${esc(subtitle ?? '')}</span>
    </div>
    ${parts.join('')}
    <div class="pf">
      وثيقة إدارية داخلية — بوابة إدارة وَنَس · أُخرجت في
      ${esc(fmtDateTime(new Date().toISOString()))}
      · لا تتضمّن أي بيانات شخصية للمشاركات.
    </div>`;
  document.body.append(box);

  await logExport(what ?? title ?? 'تقرير', 'pdf', total, from, to);

  // مهلةٌ قصيرة ليُطبَّق النمطُ وتُرسَم الصفحة قبل فتح المربّع
  await new Promise((r) => setTimeout(r, 80));
  window.print();

  // والتنظيف بعد إغلاق المربّع: onafterprint لا يُطلَق في كل متصفّح،
  // فالمهلةُ احتياطٌ لا بديل — ولو بقيت العقدةُ فهي مخفيّةٌ على الشاشة.
  const clean = () => { box.remove(); style.remove(); };
  window.addEventListener('afterprint', clean, { once: true });
  setTimeout(clean, 60000);

  return { rows: total };
}

/* ------------------------------------------------------------------
   CSV — خفيفٌ لمن أرادته
   ------------------------------------------------------------------ */

export async function toCsv(columns, rows, { filename, what, from, to } = {}) {
  const q = (v) => {
    const s = String(v ?? '');
    return /[",\n\r;]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
  };
  const lines = [columns.map((c) => q(c.label)).join(',')];
  for (const r of rows) lines.push(columns.map((c) => q(r[c.key])).join(','));

  // BOM: بدونه تفتح Excel العربيةَ محارفَ مشوّهة
  const blob = new Blob(['\uFEFF' + lines.join('\r\n')],
    { type: 'text/csv;charset=utf-8' });
  const a = document.createElement('a');
  a.href = URL.createObjectURL(blob);
  a.download = `${safe(filename ?? what ?? 'وَنَس')} — ${stamp()}.csv`;
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 2000);

  await logExport(what ?? filename ?? 'بيانات', 'csv', rows.length, from, to);
  return { rows: rows.length };
}

export { fmtDate, fmtDateTime };
