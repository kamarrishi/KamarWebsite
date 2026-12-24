// =====================================================================
// وَنَس | بوابة الإدارة الداخلية
// Edge Function: admin-users — العمليات الحساسة على الحسابات
// =====================================================================
// لماذا على الخادم: إنشاء الحسابات وإيقافها وإعادة تعيين كلمات المرور
// تحتاج مفتاح service_role. هذا المفتاح لا يوضع في أي ملف واجهة إطلاقًا،
// بل يُخزَّن كسر بيئي في Supabase ولا يغادر الخادم.
//
// كل طلب يمر بثلاث خطوات بالترتيب:
//   1. التحقق من هوية المُرسِلة من توكنها (بالمفتاح العام).
//   2. التحقق من أنها تملك users.manage عبر app.has_perm — من قاعدة
//      البيانات، لا من أي شيء أرسله المتصفح.
//   3. تنفيذ العملية بمفتاح service_role، ثم تسجيلها في audit_log.
//
// النشر:  supabase functions deploy admin-users
// =====================================================================

import { createClient } from 'jsr:@supabase/supabase-js@2';

const SUPABASE_URL = Deno.env.get('SUPABASE_URL')!;
const ANON_KEY = Deno.env.get('SUPABASE_ANON_KEY')!;
const SERVICE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;

// النطاقات المسموح لها باستدعاء الدالة — يُضبط عند النشر
const ALLOWED_ORIGINS = (Deno.env.get('PORTAL_ORIGINS') ?? '')
  .split(',').map((s) => s.trim()).filter(Boolean);

function corsHeaders(origin: string | null): Record<string, string> {
  const allow = origin && ALLOWED_ORIGINS.includes(origin) ? origin : ALLOWED_ORIGINS[0] ?? '';
  return {
    'Access-Control-Allow-Origin': allow,
    // لا بد أن تُذكر هنا **كل** ترويسة ترسلها الواجهة، وإلا رفض المتصفحُ
    // الطلبَ في الـpreflight قبل أن يصل إلى الدالة أصلًا — فلا يُسجَّل خطأ،
    // ولا يرتفع عدّاد الأعطال، والصفحةُ لا تعمل في أي متصفح.
    // و callAdminFn في assets/supabase.js ترسل apikey كذلك.
    'Access-Control-Allow-Headers':
      'authorization, content-type, apikey, x-client-info',
    'Access-Control-Allow-Methods': 'POST, OPTIONS',
    'Vary': 'Origin',
  };
}

function json(body: unknown, status: number, origin: string | null) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders(origin), 'Content-Type': 'application/json; charset=utf-8' },
  });
}

type Action =
  | 'create_user'
  | 'update_user'
  | 'set_active'
  | 'reset_password'
  | 'set_password';

interface Payload {
  action: Action;
  user_id?: string;
  email?: string;
  password?: string;
  full_name?: string;
  position_ar?: string;
  phone?: string;
  role_id?: string;
  department_id?: string | null;
  is_active?: boolean;
}

Deno.serve(async (req) => {
  const origin = req.headers.get('origin');

  if (req.method === 'OPTIONS') {
    return new Response(null, { status: 204, headers: corsHeaders(origin) });
  }
  if (req.method !== 'POST') {
    return json({ error: 'الطريقة غير مدعومة' }, 405, origin);
  }

  const authHeader = req.headers.get('Authorization') ?? '';
  if (!authHeader.startsWith('Bearer ')) {
    return json({ error: 'غير مصرّح' }, 401, origin);
  }

  // --- 1. هوية المُرسِلة ------------------------------------------------
  const asCaller = createClient(SUPABASE_URL, ANON_KEY, {
    global: { headers: { Authorization: authHeader } },
    auth: { persistSession: false },
  });

  const { data: userData, error: userErr } = await asCaller.auth.getUser();
  if (userErr || !userData?.user) {
    return json({ error: 'جلسة غير صالحة' }, 401, origin);
  }
  const callerId = userData.user.id;

  // --- 2. الصلاحية، من قاعدة البيانات ----------------------------------
  const { data: canManage, error: permErr } = await asCaller.rpc('caller_has_perm', {
    perm: 'users.manage',
  });
  if (permErr) {
    return json({ error: 'تعذّر التحقق من الصلاحية', detail: permErr.message }, 500, origin);
  }
  if (canManage !== true) {
    return json({ error: 'لا تملكين صلاحية إدارة الحسابات' }, 403, origin);
  }

  // --- 3. التنفيذ بمفتاح الخدمة ----------------------------------------
  const admin = createClient(SUPABASE_URL, SERVICE_KEY, { auth: { persistSession: false } });

  let body: Payload;
  try {
    body = await req.json();
  } catch {
    return json({ error: 'طلب غير صالح' }, 400, origin);
  }

  // اسمُ الفاعلة يُقرأ مرةً ويُكتب صراحةً.
  //
  // فالدالةُ تكتب في السجل بمفتاح الخدمة، و`auth.uid()` حينئذٍ فارغ،
  // فلا يستطيع محفّزُ 0002 أن يملأ `actor_name`. وكان أولُ سطرٍ كتبته
  // الدالةُ فعلًا: «— | user.deactivate | » — أي أن أحدًا أوقف أحدًا.
  // وسجلٌّ يقول إن شيئًا حدث ولا يقول مَن فعله ليس سجلًّا.
  const { data: actorRow } = await admin
    .from('profiles').select('full_name').eq('id', callerId).maybeSingle();
  const actorName: string | null = actorRow?.full_name ?? null;

  const nameOf = async (id: string | null | undefined): Promise<string> => {
    if (!id) return '';
    const { data } = await admin
      .from('profiles').select('full_name').eq('id', id).maybeSingle();
    return data?.full_name ?? '';
  };

  const log = async (action: string, entityId: string | null, summary: string, details: unknown) => {
    await admin.from('audit_log').insert({
      actor_id: callerId,
      actor_name: actorName,
      action,
      entity_type: 'user',
      entity_id: entityId,
      summary,
      details,
    });
  };

  try {
    switch (body.action) {
      // ----------------------------------------------------------------
      case 'create_user': {
        if (!body.email || !body.full_name) {
          return json({ error: 'البريد والاسم مطلوبان' }, 400, origin);
        }
        // كلمة مرور أولية عشوائية قوية؛ تُجبَر العضوة على تغييرها عند أول دخول
        const initial = body.password ?? generatePassword();

        const { data: created, error } = await admin.auth.admin.createUser({
          email: body.email,
          password: initial,
          email_confirm: true,
          user_metadata: {
            full_name: body.full_name,
            position_ar: body.position_ar ?? null,
            role_id: body.role_id ?? null,
            department_id: body.department_id ?? null,
          },
        });
        if (error) return json({ error: error.message }, 400, origin);

        // المحفّز أنشأ الملف الشخصي؛ نكمل الحقول التي لا تمر بالـ metadata
        // الإدارة والدور يُكتبان هنا صراحةً، لا عبر الـmetadata وحدها.
        //
        // فقد كان الاعتماد على المحفّز في 0002 يلتقطهما من
        // raw_user_meta_data، ثم تبيّن بعد إنشاء أربعة عشر حسابًا أن
        //  يصل فارغًا، فنشأت الحسابات بلا إدارة — وهي
        // في نظامٍ كلُّ صلاحياته مبنيةٌ على الإدارة، حساباتٌ لا ترى شيئًا
        // ولا يصلها إشعار.
        //
        // والكتابةُ هنا لا تُلغي المحفّز، بل تؤكّد عليه: إن نجح فلا ضرر،
        // وإن أخفق كُتبت القيمة على أي حال.
        await admin.from('profiles').update({
          phone: body.phone ?? null,
          role_id: body.role_id ?? undefined,
          department_id: body.department_id ?? null,
          position_ar: body.position_ar ?? null,
          must_change_password: true,
        }).eq('id', created.user!.id);

        await log('user.create', created.user!.id, body.full_name, { email: body.email });

        return json({
          ok: true,
          user_id: created.user!.id,
          // تُعرض مرة واحدة للمسؤولة لتسلّمها للعضوة، ولا تُخزَّن في أي مكان
          initial_password: body.password ? undefined : initial,
        }, 200, origin);
      }

      // ----------------------------------------------------------------
      case 'update_user': {
        if (!body.user_id) return json({ error: 'معرّف المستخدمة مطلوب' }, 400, origin);

        const patch: Record<string, unknown> = {};
        for (const k of ['full_name', 'position_ar', 'phone', 'role_id'] as const) {
          if (body[k] !== undefined) patch[k] = body[k];
        }
        if (body.department_id !== undefined) patch.department_id = body.department_id;

        if (Object.keys(patch).length) {
          const { error } = await admin.from('profiles').update(patch).eq('id', body.user_id);
          if (error) return json({ error: error.message }, 400, origin);
        }
        if (body.email) {
          const { error } = await admin.auth.admin.updateUserById(body.user_id, { email: body.email });
          if (error) return json({ error: error.message }, 400, origin);
          await admin.from('profiles').update({ email: body.email }).eq('id', body.user_id);
        }

        await log('user.update', body.user_id, body.full_name ?? '', patch);
        return json({ ok: true }, 200, origin);
      }

      // ----------------------------------------------------------------
      case 'set_active': {
        if (!body.user_id || typeof body.is_active !== 'boolean') {
          return json({ error: 'معرّف المستخدمة والحالة مطلوبان' }, 400, origin);
        }
        if (body.user_id === callerId && body.is_active === false) {
          return json({ error: 'لا يمكنك إيقاف حسابك' }, 400, origin);
        }

        const { error } = await admin.from('profiles')
          .update({ is_active: body.is_active })
          .eq('id', body.user_id);
        if (error) return json({ error: error.message }, 400, origin);

        // الإيقاف يسري فورًا على البيانات لأن كل سياسة تمر بـ app.is_active().
        // وإبطال الجلسات يمنع حتى تجديد التوكن.
        if (!body.is_active) {
          await admin.auth.admin.signOut(body.user_id, 'global').catch(() => {});
        }

        // ملخّصٌ يُقرأ كجملة، لا مفتاحٌ تقني. فالسجل يُقرأ بعد أشهر،
        // ومن يقرؤه حينها لا يعرف ما يعنيه `user.deactivate`.
        const whom = await nameOf(body.user_id);
        await log(body.is_active ? 'user.activate' : 'user.deactivate',
                  body.user_id,
                  body.is_active ? `أُعيد تفعيل حساب «${whom}»`
                                 : `أُوقف حساب «${whom}»`,
                  { is_active: body.is_active });
        return json({ ok: true }, 200, origin);
      }

      // ----------------------------------------------------------------
      case 'reset_password': {
        if (!body.user_id) return json({ error: 'معرّف المستخدمة مطلوب' }, 400, origin);
        const fresh = generatePassword();

        const { error } = await admin.auth.admin.updateUserById(body.user_id, { password: fresh });
        if (error) return json({ error: error.message }, 400, origin);

        await admin.from('profiles').update({ must_change_password: true }).eq('id', body.user_id);
        await admin.auth.admin.signOut(body.user_id, 'global').catch(() => {});
        // الكلمةُ نفسها لا تُكتب، ولا طولها، ولا أيُّ أثرٍ منها.
        await log('user.reset_password', body.user_id,
                  `أُعيد تعيين كلمة مرور «${await nameOf(body.user_id)}»`, null);

        return json({ ok: true, initial_password: fresh }, 200, origin);
      }

      // ----------------------------------------------------------------
      case 'set_password': {
        if (!body.user_id || !body.password) {
          return json({ error: 'معرّف المستخدمة وكلمة المرور مطلوبان' }, 400, origin);
        }
        if (body.password.length < 10) {
          return json({ error: 'كلمة المرور قصيرة (10 أحرف على الأقل)' }, 400, origin);
        }
        const { error } = await admin.auth.admin.updateUserById(body.user_id, {
          password: body.password,
        });
        if (error) return json({ error: error.message }, 400, origin);

        await admin.from('profiles').update({ must_change_password: true }).eq('id', body.user_id);
        await log('user.set_password', body.user_id,
                  `عُيّنت كلمة مرور لـ«${await nameOf(body.user_id)}»`, null);
        return json({ ok: true }, 200, origin);
      }

      default:
        return json({ error: 'عملية غير معروفة' }, 400, origin);
    }
  } catch (e) {
    return json({ error: 'خطأ غير متوقع', detail: String(e) }, 500, origin);
  }
});

function generatePassword(): string {
  const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789!@#$%';
  const bytes = new Uint8Array(16);
  crypto.getRandomValues(bytes);
  return Array.from(bytes, (b) => chars[b % chars.length]).join('');
}
