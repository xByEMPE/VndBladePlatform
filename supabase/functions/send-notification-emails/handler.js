// Lógica de la Edge Function `send-notification-emails`: manda por correo los avisos de la campana
// (public.notifications) que aún no se han enviado y llena `emailed_at` (respaldo por correo, Ops RF4.6 y HSE RF1.1).
//
// Sin dependencias de Deno (el cliente de Supabase y el de correo llegan inyectados) para poder probarla con vitest.
//
// Reglas:
//   - Solo la llama el servidor (pg_cron + pg_net con la service_role). Ninguna cuenta del portal puede dispararla.
//   - Solo avisos SIN LEER y de las últimas EMAIL_MAX_AGE_HOURS horas (48 por omisión): si ya se vio en la campana el
//     correo sobra, y al activar el envío no se manda lo atrasado.
//   - Un correo por persona con todos sus avisos pendientes, al correo de su ficha ACTIVA (staff_members para el personal,
//     user_profiles para clientes). Sin ficha activa o sin correo válido: no se envía ni se marca.
//   - Aparta las filas (emailed_at = ahora) ANTES de enviar y solo las que sigan sin marcar; si el envío falla las devuelve
//     a NULL para el siguiente intento. Dos ejecuciones encimadas no mandan el mismo aviso dos veces.
//   - En la base, private.guard_notification_email impide que una cuenta del portal escriba emailed_at.

const EMAIL_RE = /^[^@\s]+@[^@\s]+\.[^@\s]+$/;
const DEFAULT_LIMIT = 200;
const DEFAULT_MAX_AGE_HOURS = 48;

const oneLine = (s, max = 200) => String(s ?? '').replace(/[\r\n]+/g, ' ').trim().slice(0, max);
const escapeHtml = (s) =>
  String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);

const intFromEnv = (value, min, max, fallback) => {
  const n = Number.parseInt(String(value ?? ''), 10);
  return Number.isFinite(n) && n >= min && n <= max ? n : fallback;
};

// Comparación en tiempo constante (no filtra la clave por tiempos de respuesta)
const safeEqual = (a, b) => {
  const enc = new TextEncoder();
  const x = enc.encode(a);
  const y = enc.encode(b);
  let diff = x.length ^ y.length;
  for (let i = 0; i < Math.max(x.length, y.length); i++) diff |= (x[i] ?? 0) ^ (y[i] ?? 0);
  return diff === 0;
};

const absoluteLink = (portalUrl, link) => (portalUrl && typeof link === 'string' && link.startsWith('/') ? portalUrl + link : null);

/** Arma el correo de una persona con sus avisos (asunto, HTML y texto plano). */
export const buildEmail = (items, portalUrl) => {
  const subject =
    items.length === 1 ? `Portal VND: ${oneLine(items[0].title, 150)}` : `Portal VND: tienes ${items.length} avisos nuevos`;

  const htmlItems = items
    .map((n) => {
      const href = absoluteLink(portalUrl, n.link);
      return `<div style="border-left:4px solid #eab308;background:#f3f4f6;padding:12px 16px;margin:12px 0;border-radius:6px;">
<p style="color:#1f2937;margin:0 0 6px;font-weight:bold;">${escapeHtml(n.title)}</p>
${n.body ? `<p style="color:#4b5563;margin:0 0 6px;line-height:1.5;">${escapeHtml(n.body).replace(/\r?\n/g, '<br>')}</p>` : ''}
${href ? `<a href="${escapeHtml(href)}" style="color:#b45309;">Abrir en el portal</a>` : ''}
</div>`;
    })
    .join('\n');

  const html = `<!DOCTYPE html><html><head><meta charset="utf-8"></head>
<body style="font-family:Arial,sans-serif;background:#f5f5f5;margin:0;padding:20px;">
<div style="max-width:600px;margin:0 auto;background:#fff;border-radius:10px;overflow:hidden;">
<div style="background:#0f1829;padding:28px 30px;text-align:center;">
<div style="color:#eab308;font-size:22px;font-weight:bold;">VIND REPORT PLATFORM</div>
<div style="color:#9ca3af;font-size:14px;">${items.length === 1 ? 'Tienes un aviso nuevo' : `Tienes ${items.length} avisos nuevos`}</div></div>
<div style="padding:24px 30px;">${htmlItems}</div>
<div style="background:#f8f9fa;padding:16px 30px;text-align:center;font-size:12px;color:#6b7280;">
<p>Este correo repite los avisos de la campana del portal. Si ya los viste ahí, no tienes que hacer nada.</p>
<p>vnd-blade-platform.com.mx</p></div></div></body></html>`;

  const text = [
    ...items.map((n) => {
      const href = absoluteLink(portalUrl, n.link);
      return [`• ${oneLine(n.title)}`, n.body ? `  ${oneLine(n.body, 1000)}` : null, href ? `  ${href}` : null]
        .filter(Boolean)
        .join('\n');
    }),
    '',
    'Este correo repite los avisos de la campana del portal. Si ya los viste ahí, no tienes que hacer nada.',
  ].join('\n');

  return { subject, html, text };
};

/**
 * @param {{
 *   env: Record<string, string|undefined>,
 *   createClient: (url: string, key: string, options?: object) => any,
 *   createMailer: (env: Record<string, string|undefined>) => {
 *     send: (m: { from: string, to: string, subject: string, html: string, text: string }) => Promise<unknown>,
 *     close: () => Promise<unknown> | unknown,
 *   },
 *   now?: () => Date,
 *   log?: { error: (...a: any[]) => void },
 * }} deps
 */
export const createHandler = ({ env, createClient, createMailer, now = () => new Date(), log = console }) => {
  const json = (body, status) => new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });

  return async (req) => {
    if (req.method !== 'POST') return json({ error: 'Method not allowed' }, 405);

    const url = env.SUPABASE_URL;
    const serviceKey = env.SUPABASE_SERVICE_ROLE_KEY;
    if (!url || !serviceKey) {
      log.error('[send-notification-emails] faltan SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY');
      return json({ error: 'Internal error' }, 500);
    }

    // 1) Solo el servidor: la service_role, nunca el JWT de una cuenta
    const token = (req.headers.get('Authorization') ?? '').replace(/^Bearer\s+/i, '').trim();
    if (!token || !safeEqual(token, serviceKey)) return json({ error: 'Unauthorized' }, 401);

    // 2) Cuerpo opcional: { "dry_run": true } solo cuenta lo que mandaría
    let body = {};
    try {
      const raw = await req.text();
      body = raw.trim() ? JSON.parse(raw) : {};
    } catch {
      return json({ error: 'Cuerpo JSON invalido' }, 422);
    }
    const dryRun = body?.dry_run === true;

    const from = oneLine(env.SMTP_FROM || env.SMTP_USERNAME, 254);
    if (!dryRun && (!env.SMTP_USERNAME || !env.SMTP_PASSWORD || !EMAIL_RE.test(from))) {
      log.error('[send-notification-emails] faltan los secretos SMTP_USERNAME / SMTP_PASSWORD (o SMTP_FROM no es un correo)');
      return json({ error: 'Internal error' }, 500);
    }

    const limit = intFromEnv(env.EMAIL_BATCH_LIMIT, 1, 500, DEFAULT_LIMIT);
    const maxAgeHours = intFromEnv(env.EMAIL_MAX_AGE_HOURS, 1, 720, DEFAULT_MAX_AGE_HOURS);
    const portalUrl = /^https?:\/\/[^\s]+$/.test(env.PORTAL_URL ?? '') ? env.PORTAL_URL.replace(/\/+$/, '') : '';
    const since = new Date(now().getTime() - maxAgeHours * 3600 * 1000).toISOString();

    const db = createClient(url, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });

    // 3) Avisos pendientes
    const { data: pending, error: pendingError } = await db
      .from('notifications')
      .select('id, user_id, title, body, link, created_at')
      .is('emailed_at', null)
      .is('read_at', null)
      .gte('created_at', since)
      .order('created_at', { ascending: true })
      .limit(limit);
    if (pendingError) {
      log.error('[send-notification-emails] no se pudieron leer los avisos:', pendingError);
      return json({ error: 'Internal error' }, 500);
    }
    const rows = pending ?? [];
    if (rows.length === 0) return json({ ok: true, pending: 0, emails: 0, sent: 0, failed: 0, skipped_no_email: 0 }, 200);

    // 4) Correo de cada persona: ficha activa del personal y, si no es personal, del cliente
    const userIds = [...new Set(rows.map((r) => r.user_id))];
    const emailByUser = new Map();
    const { data: staff, error: staffError } = await db
      .from('staff_members')
      .select('user_id, email')
      .in('user_id', userIds)
      .eq('is_active', true);
    if (staffError) {
      log.error('[send-notification-emails] no se pudo leer el personal:', staffError);
      return json({ error: 'Internal error' }, 500);
    }
    for (const s of staff ?? []) emailByUser.set(s.user_id, s.email);

    const rest = userIds.filter((id) => !emailByUser.has(id));
    if (rest.length) {
      const { data: clients, error: clientsError } = await db
        .from('user_profiles')
        .select('id, email')
        .in('id', rest)
        .eq('is_active', true);
      if (clientsError) {
        log.error('[send-notification-emails] no se pudieron leer las cuentas de cliente:', clientsError);
        return json({ error: 'Internal error' }, 500);
      }
      for (const c of clients ?? []) emailByUser.set(c.id, c.email);
    }

    const byUser = new Map();
    let skippedNoEmail = 0;
    for (const r of rows) {
      const to = String(emailByUser.get(r.user_id) ?? '').trim();
      if (to.length > 254 || !EMAIL_RE.test(to)) {
        skippedNoEmail++;
        continue;
      }
      if (!byUser.has(r.user_id)) byUser.set(r.user_id, { to, items: [] });
      byUser.get(r.user_id).items.push(r);
    }

    if (dryRun) {
      return json(
        {
          ok: true,
          dry_run: true,
          pending: rows.length,
          emails: byUser.size,
          would_send: rows.length - skippedNoEmail,
          skipped_no_email: skippedNoEmail,
        },
        200,
      );
    }

    // 5) Apartar, enviar y, si falla, devolver
    let emails = 0;
    let sent = 0;
    let failed = 0;
    if (byUser.size === 0) return json({ ok: true, pending: rows.length, emails, sent, failed, skipped_no_email: skippedNoEmail }, 200);

    const mailer = createMailer(env);
    try {
      for (const { to, items } of byUser.values()) {
        const ids = items.map((n) => n.id);
        const { data: claimed, error: claimError } = await db
          .from('notifications')
          .update({ emailed_at: now().toISOString() })
          .in('id', ids)
          .is('emailed_at', null)
          .select('id');
        if (claimError) {
          log.error('[send-notification-emails] no se pudieron apartar los avisos:', claimError);
          failed += ids.length;
          continue;
        }
        const claimedIds = new Set((claimed ?? []).map((c) => c.id));
        const mine = items.filter((n) => claimedIds.has(n.id));
        if (mine.length === 0) continue; // otra ejecución ya los mandó

        try {
          await mailer.send({ from, to, ...buildEmail(mine, portalUrl) });
          emails++;
          sent += mine.length;
        } catch (err) {
          // El detalle va al log sin la dirección de correo
          log.error('[send-notification-emails] fallo el envio:', oneLine(err?.message ?? err));
          failed += mine.length;
          const { error: revertError } = await db
            .from('notifications')
            .update({ emailed_at: null })
            .in('id', [...claimedIds]);
          if (revertError) log.error('[send-notification-emails] no se pudieron devolver los avisos:', revertError);
        }
      }
    } finally {
      try {
        await mailer.close();
      } catch (err) {
        log.error('[send-notification-emails] no se pudo cerrar la conexion SMTP:', oneLine(err?.message ?? err));
      }
    }

    const result = { ok: failed === 0, pending: rows.length, emails, sent, failed, skipped_no_email: skippedNoEmail };
    return json(result, failed > 0 && sent === 0 ? 502 : 200);
  };
};
