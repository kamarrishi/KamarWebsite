// =====================================================================
// وَنَس | الجلسة والحراسة
// =====================================================================
// ملحوظة جوهرية: الفحوص هنا لتجربة الاستخدام، لا للحماية. الحماية في
// سياسات RLS داخل قاعدة البيانات. حتى لو عُطِّل هذا الملف بالكامل من
// أدوات المتصفح، فلن يُرجع أي استعلام صفًا خارج صلاحية المستخدمة.
// =====================================================================

import { sb, CONFIG, IS_CONFIGURED } from './supabase.js';

let _session = null;
let _timer = null;

export function getSession() { return _session; }
export function profile()    { return _session?.profile ?? null; }
export function permissions(){ return _session?.permissions ?? []; }
export function myDepartments(){ return _session?.departments ?? []; }

/** هل تملك المستخدمة هذه الصلاحية؟ (لرسم القوائم فقط) */
export function can(perm) {
  return (_session?.permissions ?? []).includes(perm);
}

/** هل تملك أيًّا من هذه الصلاحيات؟ */
export function canAny(...perms) {
  const mine = _session?.permissions ?? [];
  return perms.some((p) => mine.includes(p));
}

function portalRoot() {
  // يعمل سواء كان الموقع في الجذر أو داخل مجلد فرعي
  const m = location.pathname.match(/^(.*?)(?:\/app\/.*|\/index\.html|\/reset\.html|\/)?$/);
  const path = location.pathname;
  const i = path.indexOf('/app/');
  if (i >= 0) return path.slice(0, i);
  return path.replace(/\/(index|reset)\.html$/, '').replace(/\/$/, '');
}

export const ROOT = portalRoot();

export function toLogin(reason) {
  const q = reason ? `?reason=${encodeURIComponent(reason)}` : '';
  location.replace(`${ROOT}/index.html${q}`);
}

/**
 * تُستدعى في أول كل صفحة محمية.
 * ترجع كائن الجلسة، أو تُحوِّل إلى صفحة الدخول.
 */
export async function requireSession() {
  if (!IS_CONFIGURED) {
    document.body.innerHTML = configNotice();
    throw new Error('not-configured');
  }

  const { data: { session } } = await sb.auth.getSession();
  if (!session) { toLogin('login'); throw new Error('no-session'); }

  const { data, error } = await sb.rpc('my_session');
  if (error) { toLogin('error'); throw error; }

  if (!data?.authenticated) { toLogin('login'); throw new Error('no-profile'); }

  if (data.is_active === false) {
    await sb.auth.signOut();
    toLogin('suspended');
    throw new Error('suspended');
  }

  _session = data;
  startHeartbeat();
  watchAuthEvents();
  return data;
}

/**
 * النبضة: تتحقق دوريًا وعند كل عودة للنافذة من أن الحساب ما زال مفعّلًا.
 * فإذا أوقفته الإدارة والبوابة مفتوحة أمام العضوة، خرجت فورًا.
 */
function startHeartbeat() {
  if (_timer) return;

  const check = async () => {
    if (document.hidden) return;
    try {
      const { data, error } = await sb.rpc('session_still_valid');
      if (error) return;              // انقطاع شبكة — لا نطرد المستخدمة
      if (data !== true) {
        await sb.auth.signOut();
        toLogin('suspended');
      }
    } catch { /* تجاهل */ }
  };

  _timer = setInterval(check, CONFIG.SESSION_CHECK_SECONDS * 1000);
  document.addEventListener('visibilitychange', () => { if (!document.hidden) check(); });
  window.addEventListener('focus', check);
}

function watchAuthEvents() {
  sb.auth.onAuthStateChange((event) => {
    if (event === 'SIGNED_OUT') toLogin('login');
  });
}

export async function signIn(email, password) {
  const { data, error } = await sb.auth.signInWithPassword({ email, password });
  if (error) throw error;

  // التحقق من التفعيل قبل الدخول
  const { data: s } = await sb.rpc('my_session');
  if (s?.is_active === false) {
    await sb.auth.signOut();
    const e = new Error('هذا الحساب موقوف. راجعي إدارة المبادرة.');
    e.code = 'suspended';
    throw e;
  }

  await sb.rpc('touch_last_sign_in');
  await sb.rpc('log_action', {
    p_action: 'auth.login',
    p_entity_type: 'user',
    p_entity_id: data.user.id,
    p_summary: data.user.email,
    p_details: null,
  });

  return s;
}

export async function signOut() {
  try {
    await sb.rpc('log_action', { p_action: 'auth.logout', p_entity_type: 'user' });
  } catch { /* لا نمنع الخروج بسبب فشل التسجيل */ }
  if (_timer) { clearInterval(_timer); _timer = null; }
  await sb.auth.signOut();
  toLogin('bye');
}

export async function sendReset(email) {
  const { error } = await sb.auth.resetPasswordForEmail(email, {
    redirectTo: `${location.origin}${ROOT}/reset.html`,
  });
  if (error) throw error;
}

export async function changeOwnPassword(newPassword) {
  const { error } = await sb.auth.updateUser({ password: newPassword });
  if (error) throw error;
  await sb.from('profiles').update({ must_change_password: false }).eq('id', profile().id);
  await sb.rpc('log_action', { p_action: 'auth.password_changed', p_entity_type: 'user' });
}

function configNotice() {
  return `
  <div style="font-family:Cairo,sans-serif;direction:rtl;max-width:620px;margin:12vh auto;
              background:#fdfaf6;border:1px solid #ddcbb5;border-radius:14px;padding:32px;
              color:#4a3728;line-height:2">
    <h2 style="margin:0 0 12px">النظام غير مربوط بقاعدة البيانات بعد</h2>
    <p style="margin:0 0 16px;color:#8c6f57">
      افتحي <code>assets/config.js</code> وضعي رابط مشروع Supabase والمفتاح العام
      (anon)، ثم نفّذي ملفات <code>supabase/migrations</code> بالترتيب.
      التفاصيل في <code>docs/DEPLOY.md</code>.
    </p>
    <p style="margin:0;font-size:13px;color:#a8503f">
      لا تضعي مفتاح <code>service_role</code> في أي ملف هنا.
    </p>
  </div>`;
}
