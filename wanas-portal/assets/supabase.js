// =====================================================================
// وَنَس | تهيئة عميل Supabase
// =====================================================================

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.45.4';
import { CONFIG, IS_CONFIGURED } from './config.js';

if (!IS_CONFIGURED) {
  console.warn(
    '[وَنَس] لم تُضبط بيانات الاتصال بعد. افتحي assets/config.js وضعي رابط ' +
    'المشروع والمفتاح العام.'
  );
}

// قبل الضبط نستخدم عنوانًا صوريًا صالح الصيغة، حتى لا ينهار createClient
// وتظهر للمستخدمة رسالة مفهومة بدل صفحة بيضاء.
const URL_ = IS_CONFIGURED ? CONFIG.SUPABASE_URL : 'https://unconfigured.invalid';
const KEY_ = IS_CONFIGURED ? CONFIG.SUPABASE_ANON_KEY : 'unconfigured';

export const sb = createClient(URL_, KEY_, {
  auth: {
    persistSession: true,
    autoRefreshToken: true,
    detectSessionInUrl: true,
    storageKey: 'wanas-portal-auth',
  },
  global: {
    headers: { 'x-client-info': 'wanas-portal' },
  },
});

export { CONFIG, IS_CONFIGURED };

/** استدعاء Edge Function إدارة الحسابات بتوكن المستخدمة الحالية. */
export async function callAdminFn(payload) {
  const { data: { session } } = await sb.auth.getSession();
  if (!session) throw new Error('انتهت الجلسة. سجّلي الدخول من جديد.');

  const res = await fetch(CONFIG.SUPABASE_URL + CONFIG.ADMIN_FN, {
    method: 'POST',
    headers: {
      'Authorization': `Bearer ${session.access_token}`,
      'Content-Type': 'application/json',
      'apikey': CONFIG.SUPABASE_ANON_KEY,
    },
    body: JSON.stringify(payload),
  });

  let body = null;
  try { body = await res.json(); } catch { /* استجابة بلا جسم */ }

  if (!res.ok) {
    throw new Error(body?.error || `فشل الطلب (${res.status})`);
  }
  return body;
}
