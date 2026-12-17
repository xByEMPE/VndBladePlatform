// @vitest-environment node
import { describe, it, expect, vi } from 'vitest';
import { createHandler, buildEmail } from '../../supabase/functions/send-notification-emails/handler.js';

const NOW = new Date('2026-12-17T15:00:00.000Z');
const hoursAgo = (h) => new Date(NOW.getTime() - h * 3600 * 1000).toISOString();

const A = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'; // personal activo
const B = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'; // cliente activo
const C = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc'; // personal dado de baja
const D = 'dddddddd-dddd-4ddd-8ddd-dddddddddddd'; // personal con correo inválido

const ENV = {
  SUPABASE_URL: 'https://proj.supabase.co',
  SUPABASE_SERVICE_ROLE_KEY: 'service',
  SMTP_USERNAME: 'avisos@vnd.example',
  SMTP_PASSWORD: 'x',
  PORTAL_URL: 'https://portal.example.com/',
};

const seed = () => ({
  notifications: [
    { id: 'n1', user_id: A, title: 'Constancia por vencer', body: 'Vence en 10 días', link: '/rh/capacitaciones', created_at: hoursAgo(3), read_at: null, emailed_at: null },
    { id: 'n2', user_id: A, title: 'Póliza por vencer <b>PRB</b>', body: 'Línea 1\nLínea 2', link: '/documentacion/vehiculos', created_at: hoursAgo(2), read_at: null, emailed_at: null },
    { id: 'n3', user_id: B, title: 'Tu ticket cambió de estado', body: null, link: null, created_at: hoursAgo(1), read_at: null, emailed_at: null },
    { id: 'n4', user_id: A, title: 'Ya leído', body: null, link: null, created_at: hoursAgo(1), read_at: hoursAgo(0.5), emailed_at: null },
    { id: 'n5', user_id: A, title: 'Viejo', body: null, link: null, created_at: hoursAgo(72), read_at: null, emailed_at: null },
    { id: 'n6', user_id: A, title: 'Ya enviado', body: null, link: null, created_at: hoursAgo(1), read_at: null, emailed_at: hoursAgo(0.9) },
    { id: 'n7', user_id: C, title: 'Para alguien de baja', body: null, link: null, created_at: hoursAgo(1), read_at: null, emailed_at: null },
    { id: 'n8', user_id: D, title: 'Correo raro', body: null, link: null, created_at: hoursAgo(1), read_at: null, emailed_at: null },
  ],
  staff_members: [
    { user_id: A, email: 'a@vnd.example', is_active: true },
    { user_id: C, email: 'c@vnd.example', is_active: false },
    { user_id: D, email: 'd@vnd.example\nBcc: x@y.z', is_active: true },
  ],
  user_profiles: [
    { id: B, email: 'b@cliente.example', is_active: true },
    { id: C, email: 'c@vnd.example', is_active: false },
  ],
});

const matches = (row, filters) =>
  filters.every(([op, col, val]) => {
    if (op === 'is') return (row[col] ?? null) === val;
    if (op === 'eq') return row[col] === val;
    if (op === 'in') return val.includes(row[col]);
    if (op === 'gte') return row[col] >= val;
    return true;
  });

// Base simulada en memoria con la parte del query builder de supabase-js que usa la función.
const fakeDb = (tables, { fail = {}, beforeUpdate } = {}) => {
  const calls = [];
  const from = (table) => {
    const q = { table, op: 'select', filters: [], returning: false };
    const run = () => {
      calls.push(q);
      if (fail[`${table}:${q.op}`]) return { data: null, error: { message: 'falla simulada' } };
      const rows = tables[table].filter((r) => matches(r, q.filters));
      if (q.op === 'update') {
        beforeUpdate?.(q, tables);
        const hit = tables[table].filter((r) => matches(r, q.filters));
        for (const r of hit) Object.assign(r, q.payload);
        return { data: q.returning ? hit.map((r) => ({ id: r.id })) : null, error: null };
      }
      let out = [...rows];
      if (q.order) out.sort((x, y) => (x[q.order] < y[q.order] ? -1 : 1));
      if (q.limit) out = out.slice(0, q.limit);
      return { data: out, error: null };
    };
    const filter = (op) => (c, v) => {
      q.filters.push([op, c, v]);
      return b;
    };
    const b = {
      select() {
        if (q.op === 'update') q.returning = true;
        return b;
      },
      update(payload) {
        q.op = 'update';
        q.payload = payload;
        return b;
      },
      is: filter('is'),
      eq: filter('eq'),
      in: filter('in'),
      gte: filter('gte'),
      order(c) {
        q.order = c;
        return b;
      },
      limit(n) {
        q.limit = n;
        return b;
      },
      then: (res, rej) => Promise.resolve(run()).then(res, rej),
    };
    return b;
  };
  return { from, calls };
};

const setup = ({ env = ENV, tables = seed(), dbOptions, sendImpl } = {}) => {
  const db = fakeDb(tables, dbOptions);
  const sent = [];
  const mailer = {
    send: vi.fn(async (m) => {
      if (sendImpl) await sendImpl(m);
      sent.push(m);
    }),
    close: vi.fn(async () => {}),
  };
  const createClient = vi.fn(() => db);
  const createMailer = vi.fn(() => mailer);
  const log = { error: vi.fn() };
  const handler = createHandler({ env, createClient, createMailer, now: () => NOW, log });
  return { handler, tables, db, sent, mailer, createClient, createMailer, log };
};

const req = (body, { method = 'POST', token = 'service' } = {}) =>
  new Request('https://proj.supabase.co/functions/v1/send-notification-emails', {
    method,
    headers: { 'Content-Type': 'application/json', ...(token ? { Authorization: `Bearer ${token}` } : {}) },
    body: method === 'POST' && body !== undefined ? (typeof body === 'string' ? body : JSON.stringify(body)) : undefined,
  });

const emailed = (tables) => tables.notifications.filter((n) => n.emailed_at === NOW.toISOString()).map((n) => n.id).sort();

describe('send-notification-emails: acceso', () => {
  it('solo acepta POST', async () => {
    const { handler, createClient } = setup();
    expect((await handler(req(undefined, { method: 'GET' }))).status).toBe(405);
    expect(createClient).not.toHaveBeenCalled();
  });

  it('sin token o con el JWT de una cuenta responde 401 sin consultar nada', async () => {
    const { handler, createClient, mailer } = setup();
    expect((await handler(req({}, { token: null }))).status).toBe(401);
    expect((await handler(req({}, { token: 'eyJ.jwt.de-una-cuenta' }))).status).toBe(401);
    expect(createClient).not.toHaveBeenCalled();
    expect(mailer.send).not.toHaveBeenCalled();
  });

  it('sin las variables de Supabase responde 500', async () => {
    const { handler, log } = setup({ env: { ...ENV, SUPABASE_SERVICE_ROLE_KEY: '' } });
    expect((await handler(req({}))).status).toBe(500);
    expect(log.error).toHaveBeenCalled();
  });

  it('sin los secretos SMTP no aparta ni envía nada', async () => {
    const { handler, tables, createClient } = setup({ env: { ...ENV, SMTP_PASSWORD: '' } });
    expect((await handler(req({}))).status).toBe(500);
    expect(createClient).not.toHaveBeenCalled();
    expect(emailed(tables)).toEqual([]);
  });

  it('cuerpo que no es JSON responde 422; sin cuerpo funciona', async () => {
    expect((await setup().handler(req('{no-json'))).status).toBe(422);
    expect((await setup().handler(req(undefined))).status).toBe(200);
  });
});

describe('send-notification-emails: envío', () => {
  it('manda un correo por persona con sus avisos sin leer recientes y marca emailed_at', async () => {
    const { handler, tables, sent, mailer } = setup();
    const res = await handler(req({}));
    expect(res.status).toBe(200);
    expect(await res.json()).toEqual({ ok: true, pending: 5, emails: 2, sent: 3, failed: 0, skipped_no_email: 2 });

    expect(sent.map((m) => m.to).sort()).toEqual(['a@vnd.example', 'b@cliente.example']);
    expect(sent.every((m) => m.from === 'avisos@vnd.example')).toBe(true);
    expect(emailed(tables)).toEqual(['n1', 'n2', 'n3']);
    // leído, viejo, ya enviado, de baja y correo inválido: sin cambio
    const untouched = Object.fromEntries(tables.notifications.map((n) => [n.id, n.emailed_at]));
    expect(untouched.n4).toBeNull();
    expect(untouched.n5).toBeNull();
    expect(untouched.n6).toBe(hoursAgo(0.9));
    expect(untouched.n7).toBeNull();
    expect(untouched.n8).toBeNull();
    expect(mailer.close).toHaveBeenCalledTimes(1);
  });

  it('dry_run solo cuenta: no aparta, no envía ni abre SMTP', async () => {
    const { handler, tables, createMailer } = setup();
    const res = await handler(req({ dry_run: true }));
    expect(await res.json()).toEqual({ ok: true, dry_run: true, pending: 5, emails: 2, would_send: 3, skipped_no_email: 2 });
    expect(createMailer).not.toHaveBeenCalled();
    expect(emailed(tables)).toEqual([]);
  });

  it('si falla el envío de una persona devuelve sus avisos a pendientes y sigue con las demás', async () => {
    const { handler, tables, log } = setup({
      sendImpl: async (m) => {
        if (m.to === 'a@vnd.example') throw new Error('550 buzón lleno');
      },
    });
    const res = await handler(req({}));
    expect(res.status).toBe(200);
    expect(await res.json()).toMatchObject({ ok: false, emails: 1, sent: 1, failed: 2 });
    expect(emailed(tables)).toEqual(['n3']);
    expect(tables.notifications.find((n) => n.id === 'n1').emailed_at).toBeNull();
    // el log no lleva la dirección de correo
    expect(JSON.stringify(log.error.mock.calls)).not.toContain('a@vnd.example');
  });

  it('si fallan todos los envíos responde 502', async () => {
    const { handler, tables } = setup({ sendImpl: async () => { throw new Error('SMTP caído'); } });
    const res = await handler(req({}));
    expect(res.status).toBe(502);
    expect(await res.json()).toMatchObject({ sent: 0, failed: 3 });
    expect(emailed(tables)).toEqual([]);
  });

  it('no repite lo que otra ejecución apartó entre la lectura y el envío', async () => {
    const { handler, sent } = setup({
      dbOptions: {
        beforeUpdate: (q, tables) => {
          if (q.payload.emailed_at) tables.notifications.find((n) => n.id === 'n1').emailed_at = hoursAgo(0.01);
        },
      },
    });
    const res = await handler(req({}));
    expect(await res.json()).toMatchObject({ emails: 2, sent: 2 });
    const correoA = sent.find((m) => m.to === 'a@vnd.example');
    expect(correoA.text).not.toContain('Constancia por vencer');
    expect(correoA.text).toContain('Póliza por vencer');
  });

  it('respeta EMAIL_BATCH_LIMIT y EMAIL_MAX_AGE_HOURS', async () => {
    const { handler, db } = setup({ env: { ...ENV, EMAIL_BATCH_LIMIT: '2', EMAIL_MAX_AGE_HOURS: '96' } });
    const res = await handler(req({ dry_run: true }));
    expect(await res.json()).toMatchObject({ pending: 2 });
    const lectura = db.calls.find((q) => q.table === 'notifications' && q.op === 'select');
    expect(lectura.limit).toBe(2);
    expect(lectura.filters).toContainEqual(['gte', 'created_at', hoursAgo(96)]);
  });

  it('si no puede leer los avisos responde 500 sin abrir SMTP', async () => {
    const { handler, createMailer } = setup({ dbOptions: { fail: { 'notifications:select': true } } });
    expect((await handler(req({}))).status).toBe(500);
    expect(createMailer).not.toHaveBeenCalled();
  });
});

describe('send-notification-emails: contenido del correo', () => {
  const items = [
    { title: 'Póliza <b>PRB</b>', body: 'Línea 1\nLínea 2', link: '/documentacion/vehiculos' },
    { title: 'Otro', body: null, link: null },
  ];

  it('escapa HTML, conserva saltos de línea y arma ligas absolutas al portal', () => {
    const { subject, html, text } = buildEmail(items, 'https://portal.example.com');
    expect(subject).toBe('Portal VND: tienes 2 avisos nuevos');
    expect(html).toContain('Póliza &lt;b&gt;PRB&lt;/b&gt;');
    expect(html).not.toContain('<b>PRB</b>');
    expect(html).toContain('Línea 1<br>Línea 2');
    expect(html).toContain('href="https://portal.example.com/documentacion/vehiculos"');
    expect(text).toContain('https://portal.example.com/documentacion/vehiculos');
  });

  it('un solo aviso va en el asunto, en una línea; sin PORTAL_URL no hay liga', () => {
    const { subject, html } = buildEmail([{ title: 'Aviso\r\nBcc: x@y.z', body: null, link: '/x' }], '');
    expect(subject).toBe('Portal VND: Aviso Bcc: x@y.z');
    expect(subject).not.toMatch(/[\r\n]/);
    expect(html).not.toContain('href=');
  });
});
