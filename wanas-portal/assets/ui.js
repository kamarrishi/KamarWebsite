// =====================================================================
// وَنَس | مكوّنات الواجهة المشتركة
// =====================================================================

import { sb } from './supabase.js';
import { profile, permissions, can, canAny, signOut, ROOT } from './auth.js';

/* ---------------------------------------------------------------
   أدوات صغيرة
   --------------------------------------------------------------- */

export const $  = (sel, root = document) => root.querySelector(sel);
export const $$ = (sel, root = document) => [...root.querySelectorAll(sel)];

/** تهريب النص قبل إدراجه في HTML — لا نثق بأي نص من قاعدة البيانات. */
export function esc(v) {
  if (v === null || v === undefined) return '';
  return String(v)
    .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;').replace(/'/g, '&#39;');
}

export function el(tag, attrs = {}, html = '') {
  const n = document.createElement(tag);
  for (const [k, v] of Object.entries(attrs)) {
    if (k === 'class') n.className = v;
    else if (k.startsWith('on') && typeof v === 'function') n.addEventListener(k.slice(2), v);
    else if (v !== null && v !== undefined) n.setAttribute(k, v);
  }
  if (html) n.innerHTML = html;
  return n;
}

const AR_DATE = new Intl.DateTimeFormat('ar-EG', {
  year: 'numeric', month: 'long', day: 'numeric',
});
const AR_DATETIME = new Intl.DateTimeFormat('ar-EG', {
  year: 'numeric', month: 'short', day: 'numeric', hour: '2-digit', minute: '2-digit',
});

export const fmtDate = (d) => (d ? AR_DATE.format(new Date(d)) : '—');
export const fmtDateTime = (d) => (d ? AR_DATETIME.format(new Date(d)) : '—');
export const fmtNum = (n) => new Intl.NumberFormat('ar-EG').format(n ?? 0);

export function fmtSize(bytes) {
  if (!bytes) return '—';
  const u = ['بايت', 'ك.ب', 'م.ب', 'ج.ب'];
  let i = 0, v = bytes;
  while (v >= 1024 && i < u.length - 1) { v /= 1024; i++; }
  return `${v.toFixed(i ? 1 : 0)} ${u[i]}`;
}

export function timeAgo(d) {
  if (!d) return '—';
  const diff = (Date.now() - new Date(d).getTime()) / 1000;
  if (diff < 60) return 'الآن';
  if (diff < 3600) return `قبل ${Math.floor(diff / 60)} دقيقة`;
  if (diff < 86400) return `قبل ${Math.floor(diff / 3600)} ساعة`;
  if (diff < 604800) return `قبل ${Math.floor(diff / 86400)} يوم`;
  return fmtDate(d);
}

export function initials(name) {
  if (!name) return '؟';
  const parts = String(name).trim().split(/\s+/);
  return (parts[0]?.[0] ?? '') + (parts[1]?.[0] ?? '');
}

/* ---------------------------------------------------------------
   الأيقونات
   --------------------------------------------------------------- */

const I = (d, extra = '') =>
  `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7"
        stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${d}${extra}</svg>`;

export const ICONS = {
  dashboard: I('<rect x="3" y="3" width="7" height="9" rx="1.5"/><rect x="14" y="3" width="7" height="5" rx="1.5"/><rect x="14" y="12" width="7" height="9" rx="1.5"/><rect x="3" y="16" width="7" height="5" rx="1.5"/>'),
  departments: I('<path d="M3 21h18M5 21V7l7-4 7 4v14"/><path d="M9 21v-5h6v5"/>'),
  user: I('<circle cx="12" cy="8" r="3.6"/><path d="M5 20c0-3.6 3.1-6 7-6s7 2.4 7 6"/>'),
  team: I('<circle cx="9" cy="8" r="3.2"/><path d="M3 20c0-3.3 2.7-5.5 6-5.5s6 2.2 6 5.5"/><path d="M17 11a2.8 2.8 0 1 0 0-5.6"/><path d="M18 20c0-2.4-1-4.2-2.5-5.2"/>'),
  reports: I('<path d="M14 3H7a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V8z"/><path d="M14 3v5h5"/><path d="M9 13h6M9 17h4"/>'),
  review: I('<path d="M9 11l2.5 2.5L16 9"/><path d="M14 3H7a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V8z"/><path d="M14 3v5h5"/>'),
  files: I('<path d="M4 7a2 2 0 0 1 2-2h3.2a2 2 0 0 1 1.6.8L12 7h6a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2z"/>'),
  folder: I('<path d="M4 7a2 2 0 0 1 2-2h3.2a2 2 0 0 1 1.6.8L12 7h6a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2z"/>'),
  file: I('<path d="M14 3H7a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V8z"/><path d="M14 3v5h5"/>'),
  upload: I('<path d="M12 16V4"/><path d="M8 8l4-4 4 4"/><path d="M4 16v2a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-2"/>'),
  download: I('<path d="M12 4v12"/><path d="M8 12l4 4 4-4"/><path d="M4 16v2a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-2"/>'),
  history: I('<path d="M3.5 12a8.5 8.5 0 1 0 2.6-6.1"/><path d="M3 4v4h4"/><path d="M12 8v4.5l3 1.8"/>'),
  lock: I('<rect x="4.5" y="10.5" width="15" height="10" rx="2"/><path d="M8 10.5V7.5a4 4 0 0 1 8 0v3"/>'),
  schedules: I('<rect x="3" y="4" width="18" height="17" rx="2"/><path d="M3 9h18M8 2v4M16 2v4M8 13h3M13 13h3M8 17h3"/>'),
  circles: I('<circle cx="12" cy="12" r="8.5"/><circle cx="12" cy="12" r="3.5"/>'),
  tasks: I('<path d="M9 5h9M9 12h9M9 19h9"/><path d="M4 5l1.3 1.3L7.5 4"/><path d="M4 12l1.3 1.3L7.5 11"/><path d="M4 19l1.3 1.3L7.5 18"/>'),
  announcements: I('<path d="M3 10v4a1 1 0 0 0 1 1h3l5 4V5L7 9H4a1 1 0 0 0-1 1z"/><path d="M17 8.5a5 5 0 0 1 0 7"/>'),
  meetings: I('<path d="M17 20h4v-2a3 3 0 0 0-3-3"/><path d="M3 20h4v-2a3 3 0 0 1 3-3h4a3 3 0 0 1 3 3v2"/><circle cx="12" cy="8" r="3"/><circle cx="18" cy="8" r="2"/>'),
  bell: I('<path d="M18 9a6 6 0 1 0-12 0c0 5-2 6-2 6h16s-2-1-2-6"/><path d="M10.5 20a2 2 0 0 0 3 0"/>'),
  stats: I('<path d="M4 20V10M10 20V4M16 20v-7M22 20H2"/>'),
  shield: I('<path d="M12 3l8 3v6c0 5-3.5 8-8 9-4.5-1-8-4-8-9V6z"/><path d="M9 12l2 2 4-4"/>'),
  log: I('<path d="M12 8v4l2.5 2.5"/><circle cx="12" cy="12" r="9"/>'),
  settings: I('<circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.6 1.6 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.6 1.6 0 0 0-2.7 1.1V21a2 2 0 1 1-4 0v-.1A1.6 1.6 0 0 0 7.5 19.4l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1A1.6 1.6 0 0 0 3.6 14H3a2 2 0 1 1 0-4h.1A1.6 1.6 0 0 0 4.6 7.5l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1A1.6 1.6 0 0 0 10 3.6V3a2 2 0 1 1 4 0v.1a1.6 1.6 0 0 0 2.5 1.4l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.6 1.6 0 0 0 1.1 2.7H21a2 2 0 1 1 0 4h-.1a1.6 1.6 0 0 0-1.5 1z"/>'),
  search: I('<circle cx="11" cy="11" r="7"/><path d="M20 20l-3.5-3.5"/>'),
  logout: I('<path d="M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4"/><path d="M16 17l5-5-5-5"/><path d="M21 12H9"/>'),
  moon: I('<path d="M21 13A9 9 0 1 1 11 3a7 7 0 0 0 10 10z"/>'),
  sun: I('<circle cx="12" cy="12" r="4.5"/><path d="M12 2v2M12 20v2M2 12h2M20 12h2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M19.1 4.9l-1.4 1.4M6.3 17.7l-1.4 1.4"/>'),
  menu: I('<path d="M4 7h16M4 12h16M4 17h16"/>'),
  plus: I('<path d="M12 5v14M5 12h14"/>'),
  edit: I('<path d="M12 20h9"/><path d="M16.5 3.5a2.1 2.1 0 1 1 3 3L7 19l-4 1 1-4z"/>'),
  trash: I('<path d="M3 6h18M8 6V4h8v2M19 6l-1 14H6L5 6"/><path d="M10 11v6M14 11v6"/>'),
  key: I('<circle cx="7.5" cy="15.5" r="4"/><path d="M10.5 12.5L20 3l1.5 1.5-2 2 1.5 1.5-2.5 2.5-1.5-1.5-2 2"/>'),
  check: I('<path d="M5 12.5l4.5 4.5L19 7"/>'),
  x: I('<path d="M6 6l12 12M18 6L6 18"/>'),
  empty: I('<path d="M4 7a2 2 0 0 1 2-2h3.2a2 2 0 0 1 1.6.8L12 7h6a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2z"/><path d="M8 13h8"/>'),
};

/* ---------------------------------------------------------------
   خريطة الأقسام — مصدر واحد للقائمة الجانبية
   --------------------------------------------------------------- */
// `perms` لرسم القائمة فقط. من يعدّل الشرط من المتصفح يصل إلى صفحة
// فارغة: الاستعلامات نفسها ترجع صفرًا بحكم RLS.

export const NAV = [
  { group: 'المتابعة' },
  { id: 'dashboard',     label: 'لوحة التحكم',        href: 'index.html',               icon: 'dashboard' },
  { id: 'notifications', label: 'الإشعارات',          href: 'notifications/index.html', icon: 'bell' },
  { id: 'profile',       label: 'ملفّي',              href: 'profile.html',             icon: 'user' },

  { group: 'العمل اليومي' },
  { id: 'reports',       label: 'التقارير',           href: 'reports/index.html',       icon: 'reports' },
  { id: 'review',        label: 'مراجعة التقارير',    href: 'reports/review.html',      icon: 'review',  perms: ['reports.review', 'reports.approve'] },
  { id: 'files',         label: 'مكتبة ملفات وَنَس',  href: 'files/index.html',         icon: 'files' },
  { id: 'schedules',     label: 'الجداول والخطط',     href: 'schedules/index.html',     icon: 'schedules' },
  { id: 'tasks',         label: 'المهام والتكليفات',  href: 'tasks/index.html',         icon: 'tasks' },

  { group: 'التنظيم' },
  { id: 'departments',   label: 'إدارات وَنَس',       href: 'departments/index.html',   icon: 'departments' },
  { id: 'team',          label: 'أعضاء الفريق',       href: 'team/index.html',          icon: 'team' },
  { id: 'circles',       label: 'إدارة الدوائر',      href: 'circles/index.html',       icon: 'circles' },
  { id: 'join_requests', label: 'طلبات الانضمام',     href: 'circles/requests.html',    icon: 'plus',    perms: ['join_requests.view'] },

  { group: 'التواصل' },
  { id: 'topics',        label: 'الموضوعات الإدارية', href: 'topics/index.html',       icon: 'announcements', perms: ['topics.use', 'topics.view_all'] },
  { id: 'announcements', label: 'الإعلانات والتعاميم',href: 'announcements/index.html', icon: 'announcements' },
  { id: 'meetings',      label: 'سجل الاجتماعات',     href: 'meetings/index.html',      icon: 'meetings' },

  { group: 'الإدارة', perms: ['stats.view', 'stats.view_all', 'users.manage', 'roles.manage', 'audit.view', 'settings.manage'] },
  { id: 'stats',         label: 'الإحصائيات',         href: 'stats/index.html',         icon: 'stats',    perms: ['stats.view', 'stats.view_all'] },
  { id: 'users',         label: 'إدارة الحسابات',     href: 'admin/users.html',         icon: 'team',     perms: ['users.manage'] },
  { id: 'roles',         label: 'الأدوار والصلاحيات', href: 'admin/roles.html',         icon: 'shield',   perms: ['roles.manage'] },
  { id: 'audit',         label: 'سجل العمليات',       href: 'admin/audit.html',         icon: 'log',      perms: ['audit.view'] },
  { id: 'settings',      label: 'إعدادات النظام',     href: 'admin/settings.html',      icon: 'settings', perms: ['settings.manage'] },
];

/* ---------------------------------------------------------------
   الهيكل
   --------------------------------------------------------------- */

/**
 * ترسم القائمة الجانبية والشريط العلوي.
 * @param {string} active  معرّف القسم الحالي
 * @param {string} title   عنوان الصفحة في الشريط العلوي
 */
export async function renderShell(active, title) {
  applyTheme();

  const p = profile();
  const depth = (location.pathname.split('/app/')[1] ?? '').split('/').length - 1;
  const up = depth > 0 ? '../'.repeat(depth) : '';

  const navHtml = NAV.map((item) => {
    if (item.group) {
      if (item.perms && !canAny(...item.perms)) return '';
      return `<li class="sb-group">${esc(item.group)}</li>`;
    }
    if (item.perms && !canAny(...item.perms)) return '';
    return `
      <li>
        <a class="sb-link${item.id === active ? ' active' : ''}" href="${up}${item.href}">
          ${ICONS[item.icon] ?? ''}
          <span>${esc(item.label)}</span>
          ${item.id === 'notifications' ? '<span class="badge danger" id="navUnread" hidden>0</span>' : ''}
        </a>
      </li>`;
  }).join('');

  const shell = el('div', { class: 'shell', id: 'shell' }, `
    <aside class="sidebar" id="sidebar">
      <div class="sb-brand">
        <img src="${up}../images/logo-mark.png" alt="" onerror="this.style.visibility='hidden'">
        <div>
          <b>وَنَس</b>
          <small>بوابة الإدارة الداخلية</small>
        </div>
      </div>
      <nav class="sb-nav"><ul>${navHtml}</ul></nav>
      <div class="sb-foot">
        <a href="${up}../tour/" style="color:inherit;display:block;margin-bottom:8px">
          جولة: كيف أستخدم البوابة؟
        </a>
        رفيقة النفس في وحدتها
      </div>
    </aside>

    <div class="main">
      <header class="topbar">
        <button class="icon-btn sb-toggle" id="sbToggle" aria-label="القائمة">${ICONS.menu}</button>
        <h1>${esc(title)}</h1>
        <div class="spacer"></div>

        <div class="search-box">
          ${ICONS.search}
          <input class="input" id="globalSearch" type="search"
                 placeholder="بحث في الملفات والتقارير والمهام…" autocomplete="off">
        </div>

        <button class="icon-btn" id="themeBtn" aria-label="تبديل الوضع">${ICONS.moon}</button>

        <a class="icon-btn" href="${up}notifications/index.html" aria-label="الإشعارات" id="bellBtn">
          ${ICONS.bell}<span class="dot" id="bellCount" hidden>0</span>
        </a>

        <div class="who">
          <a href="${up}profile.html" style="display:flex;gap:10px;align-items:center;color:inherit;text-decoration:none"
             title="ملفّي">
            <div class="av">${esc(initials(p?.full_name))}</div>
            <div>
              <b>${esc(p?.full_name ?? '')}</b>
              <small>${esc(p?.role_name ?? '')}</small>
            </div>
          </a>
          <button class="icon-btn" id="logoutBtn" aria-label="تسجيل الخروج" title="تسجيل الخروج">
            ${ICONS.logout}
          </button>
        </div>
      </header>

      <main class="content" id="content"></main>
    </div>
  `);

  document.body.prepend(shell);
  if (!$('#toasts')) document.body.append(el('div', { id: 'toasts' }));

  $('#logoutBtn').addEventListener('click', () => signOut());
  $('#themeBtn').addEventListener('click', toggleTheme);

  const sidebar = $('#sidebar');
  $('#sbToggle').addEventListener('click', () => {
    sidebar.classList.toggle('open');
    shell.classList.toggle('nav-open');
  });
  shell.addEventListener('click', (e) => {
    if (shell.classList.contains('nav-open') && !sidebar.contains(e.target)
        && e.target.id !== 'sbToggle') {
      sidebar.classList.remove('open');
      shell.classList.remove('nav-open');
    }
  });

  $('#globalSearch').addEventListener('keydown', (e) => {
    if (e.key === 'Enter' && e.target.value.trim()) {
      location.href = `${up}search.html?q=${encodeURIComponent(e.target.value.trim())}`;
    }
  });

  refreshUnread();
  setInterval(refreshUnread, 60_000);

  if (p?.must_change_password) {
    showPasswordPrompt();
  }

  return $('#content');
}

async function refreshUnread() {
  const { count, error } = await sb
    .from('notifications')
    .select('id', { count: 'exact', head: true })
    .eq('is_read', false);
  if (error) return;

  for (const id of ['bellCount', 'navUnread']) {
    const n = $(`#${id}`);
    if (!n) continue;
    n.textContent = fmtNum(count ?? 0);
    n.hidden = !count;
  }
}

/* ---------------------------------------------------------------
   الوضع الداكن — تفضيل عرض، يُحفظ محليًا
   --------------------------------------------------------------- */

export function applyTheme() {
  let t = null;
  try { t = localStorage.getItem('wanas-theme'); } catch { /* وضع خاص */ }
  if (!t) t = matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light';
  document.documentElement.dataset.theme = t;
  const btn = $('#themeBtn');
  if (btn) btn.innerHTML = t === 'dark' ? ICONS.sun : ICONS.moon;
}

export function toggleTheme() {
  const next = document.documentElement.dataset.theme === 'dark' ? 'light' : 'dark';
  document.documentElement.dataset.theme = next;
  try { localStorage.setItem('wanas-theme', next); } catch { /* تجاهل */ }
  const btn = $('#themeBtn');
  if (btn) btn.innerHTML = next === 'dark' ? ICONS.sun : ICONS.moon;
}

/* ---------------------------------------------------------------
   التنبيهات والنوافذ
   --------------------------------------------------------------- */

export function toast(msg, kind = '') {
  let box = $('#toasts');
  if (!box) { box = el('div', { id: 'toasts' }); document.body.append(box); }
  const t = el('div', { class: `toast ${kind}`, role: 'status' }, esc(msg));
  box.append(t);
  setTimeout(() => {
    t.style.transition = 'opacity .3s';
    t.style.opacity = '0';
    setTimeout(() => t.remove(), 300);
  }, 3800);
}

/**
 * نافذة منبثقة. ترجع Promise يُحل بقيمة ما ضغطته المستخدمة.
 * @returns {Promise<any>}
 */
export function modal({ title, body, actions = [], wide = false }) {
  return new Promise((resolve) => {
    const dlg = el('dialog', { class: `modal${wide ? ' wide' : ''}` }, `
      <form method="dialog">
        <div class="m-head">
          <h3>${esc(title)}</h3>
          <button class="icon-btn" value="__close" aria-label="إغلاق">${ICONS.x}</button>
        </div>
        <div class="m-body" id="mBody"></div>
        <div class="m-foot" id="mFoot"></div>
      </form>
    `);

    const bodyEl = $('#mBody', dlg);
    if (typeof body === 'string') bodyEl.innerHTML = body;
    else if (body instanceof Node) bodyEl.append(body);

    const foot = $('#mFoot', dlg);
    for (const a of actions) {
      foot.append(el('button', {
        class: `btn ${a.class ?? 'btn-ghost'}`,
        value: a.value,
        type: a.value === '__submit' ? 'submit' : 'submit',
      }, esc(a.label)));
    }

    document.body.append(dlg);
    dlg.addEventListener('close', () => {
      const v = dlg.returnValue;
      dlg.remove();
      resolve(v === '__close' || v === '' ? null : v);
    });
    dlg.showModal();
    const first = $('input, select, textarea', bodyEl);
    if (first) setTimeout(() => first.focus(), 60);
  });
}

export async function confirmDialog(title, message, danger = false) {
  const v = await modal({
    title,
    body: `<p style="line-height:2">${esc(message)}</p>`,
    actions: [
      { label: danger ? 'نعم، نفّذ' : 'تأكيد', value: 'yes', class: danger ? 'btn-danger' : 'btn-primary' },
      { label: 'إلغاء', value: 'no', class: 'btn-ghost' },
    ],
  });
  return v === 'yes';
}

function showPasswordPrompt() {
  toast('كلمة المرور لديك أولية — غيّريها من صفحة حسابك.', 'warn');
}

/* ---------------------------------------------------------------
   الحالات: تحميل، فراغ، خطأ
   --------------------------------------------------------------- */

export function loadingBlock(text = 'جارٍ التحميل…') {
  return `<div class="loading-block"><div class="spinner"></div><span>${esc(text)}</span></div>`;
}

export function emptyBlock(title, note = '') {
  return `
    <div class="empty">
      ${ICONS.empty}
      <b>${esc(title)}</b>
      ${note ? `<p>${esc(note)}</p>` : ''}
    </div>`;
}

/* errorBlock(err) أو errorBlock('عنوان الموضع', err).
   الصيغة الثانية هي التي تنادي بها الصفحات فعلًا، وكانت تُهدَر: الوسيط
   الأول — وهو نصٌّ لا خطأ — يسقط على err، فيُعرَض العنوان في موضع
   الرسالة، وتُرمى الرسالةُ الحقيقية. فتفشل العملية ولا تعرف المستخدمة
   ولا نحن لماذا. والعنوانُ هنا موضعُ العطل، والرسالةُ سببُه: لا يُغني
   أحدهما عن الآخر. */
export function errorBlock(a, b) {
  const [title, err] = b === undefined
    ? ['تعذّر تحميل البيانات', a]
    : [a, b];
  const msg = err?.message ?? (err == null ? '' : String(err));
  return `<div class="alert err"><b>${esc(title)}</b>${esc(msg)}</div>`;
}

/* ---------------------------------------------------------------
   شارات الحالة
   --------------------------------------------------------------- */

export const REPORT_STATUS = {
  draft:          { label: 'مسودة',            cls: 'muted' },
  submitted:      { label: 'تم الإرسال',       cls: 'info' },
  in_review:      { label: 'قيد المراجعة',     cls: 'warn' },
  needs_revision: { label: 'يحتاج إلى تعديل',  cls: 'danger' },
  approved:       { label: 'تمت الموافقة',     cls: 'ok' },
  archived:       { label: 'مؤرشف',            cls: 'muted' },
};

export const TASK_STATUS = {
  new:         { label: 'جديدة',      cls: 'info' },
  in_progress: { label: 'قيد التنفيذ',cls: 'warn' },
  blocked:     { label: 'متوقفة',     cls: 'danger' },
  completed:   { label: 'مكتملة',     cls: 'ok' },
};

export const CIRCLE_STATUS = {
  active:   { label: 'نشطة',   cls: 'ok' },
  paused:   { label: 'متوقفة', cls: 'warn' },
  archived: { label: 'مؤرشفة', cls: 'muted' },
};

export const PRIORITY = {
  low:    { label: 'منخفضة', cls: 'muted' },
  normal: { label: 'عادية',  cls: 'info' },
  high:   { label: 'مرتفعة', cls: 'warn' },
  urgent: { label: 'عاجلة',  cls: 'danger' },
};

export function statusBadge(map, key) {
  const s = map[key] ?? { label: key ?? '—', cls: 'muted' };
  return `<span class="badge ${s.cls}"><span class="dot"></span>${esc(s.label)}</span>`;
}

export { can, canAny, profile, permissions };
