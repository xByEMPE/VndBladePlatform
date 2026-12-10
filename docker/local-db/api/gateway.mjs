// Gateway LOCAL (solo desarrollo): imita la parte de Supabase que usa la app, sin salir de tu máquina.
//   /rest/v1/*  -> PostgREST (misma base local, con RLS real según el JWT)
//   /auth/v1/*  -> login mínimo (password / refresh_token / user / logout) firmado con un secreto LOCAL de juguete
//   /functions/v1/admin-create-staff-user -> alta de personal (RPC local register_staff_member)
//   /functions/v1/admin-delete-user       -> eliminar cuenta (RPC local delete_user_account)
// No es GoTrue: no valida contra auth.users ni envía correos. Solo acepta usuarios que existan en public.user_profiles
// y la contraseña LOCAL_DEV_PASSWORD. Escucha únicamente en 127.0.0.1 (ver docker-compose.yml).
import http from 'node:http';
import { createHmac, timingSafeEqual } from 'node:crypto';

const SECRET = process.env.JWT_SECRET;
const POSTGREST = new URL(process.env.POSTGREST_URL || 'http://postgrest:3000');
const PASSWORD = process.env.LOCAL_DEV_PASSWORD || 'local-dev';
const PORT = Number(process.env.PORT || 54341);
const TTL = 12 * 3600;
if (!SECRET || SECRET.length < 32) throw new Error('JWT_SECRET (>= 32 caracteres) es obligatorio');

const b64 = (o) => Buffer.from(typeof o === 'string' ? o : JSON.stringify(o)).toString('base64url');
const sign = (payload) => {
  const head = `${b64({ alg: 'HS256', typ: 'JWT' })}.${b64(payload)}`;
  return `${head}.${createHmac('sha256', SECRET).update(head).digest('base64url')}`;
};
const verify = (token) => {
  const [h, p, s] = String(token || '').split('.');
  if (!h || !p || !s) return null;
  const good = createHmac('sha256', SECRET).update(`${h}.${p}`).digest();
  const given = Buffer.from(s, 'base64url');
  if (good.length !== given.length || !timingSafeEqual(good, given)) return null;
  const payload = JSON.parse(Buffer.from(p, 'base64url').toString());
  return payload.exp && payload.exp < Date.now() / 1000 ? null : payload;
};

if (process.argv.includes('--print-anon-key')) {
  console.log(sign({ iss: 'local-dev', role: 'anon', exp: 4102444800 })); // 2100-01-01
  process.exit(0);
}
const SERVICE = sign({ iss: 'local-dev', role: 'service_role', exp: 4102444800 });

const send = (res, status, body, extra = {}) => {
  res.writeHead(status, { 'content-type': 'application/json', ...extra });
  res.end(body === undefined ? undefined : JSON.stringify(body));
};
const readBody = (req) => new Promise((resolve) => {
  const chunks = [];
  req.on('data', (c) => chunks.push(c));
  req.on('end', () => {
    const raw = Buffer.concat(chunks).toString();
    const ctype = req.headers['content-type'] || '';
    try { resolve(ctype.includes('json') ? JSON.parse(raw || '{}') : Object.fromEntries(new URLSearchParams(raw))); } catch { resolve({}); }
  });
});

// Clientes viven en user_profiles; el personal (dev/management/technician) en staff_members (columna user_id).
const lookup = async (table, filter, select) => {
  const r = await fetch(`${POSTGREST.origin}/${table}?${filter}&select=${select}&limit=1`, {
    headers: { apikey: SERVICE, authorization: `Bearer ${SERVICE}` },
  });
  const rows = r.ok ? await r.json() : [];
  return rows[0] && rows[0].is_active !== false ? rows[0] : null;
};
const findProfile = async (filter) => {
  const client = await lookup('user_profiles', filter, 'id,email,full_name,role,is_active,created_at');
  if (client) return client;
  const staff = await lookup('staff_members', filter.replace(/^id=/, 'user_id='), 'user_id,email,full_name,role,is_active,created_at');
  return staff ? { ...staff, id: staff.user_id } : null;
};
const userObject = (p) => ({
  id: p.id, aud: 'authenticated', role: 'authenticated', email: p.email, email_confirmed_at: p.created_at,
  app_metadata: { provider: 'email', providers: ['email'] }, user_metadata: { full_name: p.full_name ?? null },
  created_at: p.created_at, updated_at: p.created_at,
});
const session = (p) => {
  const now = Math.floor(Date.now() / 1000);
  const claims = { iss: 'local-dev', aud: 'authenticated', role: 'authenticated', sub: p.id, email: p.email, iat: now };
  return {
    access_token: sign({ ...claims, exp: now + TTL }), token_type: 'bearer', expires_in: TTL, expires_at: now + TTL,
    refresh_token: sign({ ...claims, typ: 'refresh', exp: now + 30 * 86400 }), user: userObject(p),
  };
};

const auth = async (req, res, path, url) => {
  if (path === '/auth/v1/settings') return send(res, 200, { external: { email: true }, disable_signup: true, mailer_autoconfirm: true });
  if (path === '/auth/v1/logout') return send(res, 204);
  if (path === '/auth/v1/user' && req.method === 'GET') {
    const claims = verify((req.headers.authorization || '').replace(/^Bearer /i, ''));
    const p = claims?.sub && (await findProfile(`id=eq.${encodeURIComponent(claims.sub)}`));
    return p ? send(res, 200, userObject(p)) : send(res, 401, { code: 401, msg: 'invalid JWT' });
  }
  if (path === '/auth/v1/token' && req.method === 'POST') {
    const body = await readBody(req);
    const grant = url.searchParams.get('grant_type');
    let profile = null;
    if (grant === 'password') {
      if (body.password === PASSWORD && body.email) profile = await findProfile(`email=ilike.${encodeURIComponent(String(body.email))}`);
    } else if (grant === 'refresh_token') {
      const claims = verify(body.refresh_token);
      if (claims?.typ === 'refresh') profile = await findProfile(`id=eq.${encodeURIComponent(claims.sub)}`);
    }
    return profile ? send(res, 200, session(profile))
      : send(res, 400, { error: 'invalid_grant', error_description: 'Invalid login credentials' });
  }
  return send(res, 404, { code: 404, msg: 'not implemented in local gateway' });
};

// /functions/v1/admin-create-staff-user: imita la Edge Function de la nube (que usará auth.admin.createUser).
// Aquí se delega en la RPC local register_staff_member con el JWT de QUIEN REGISTRA (no el service role), así la
// base valida permisos como siempre. Respuesta con la forma de una Edge Function: 200 { user_id } | 4xx { error }.
// /functions/v1/admin-delete-user: imita la Edge Function de la nube (precheck + auth.admin.deleteUser); aquí
// delega en la RPC local delete_user_account, también con el JWT de quien elimina.
const STATUS_BY_CODE = { 42501: 403, 23505: 409, 22023: 400, P0002: 404 };
const LOCAL_FUNCTIONS = {
  '/functions/v1/admin-create-staff-user': {
    // Con `role_key` (rol fino de la plataforma) se usa register_staff_with_key; sin él, el alta de siempre (rol + sub-rol).
    rpc: (b) => (b.role_key ? 'register_staff_with_key' : 'register_staff_member'),
    args: (b) => b.role_key
      ? { p_email: b.email ?? null, p_full_name: b.full_name ?? null, p_role_key: b.role_key, p_password: b.password ?? null }
      : {
          p_email: b.email ?? null,
          p_full_name: b.full_name ?? null,
          p_role: b.role ?? null,
          p_sub_role: b.sub_role ?? null,
          p_password: b.password ?? null,
        },
    ok: (data) => ({ user_id: data }),
    fail: 'No se pudo registrar al usuario',
  },
  '/functions/v1/admin-delete-user': {
    rpc: 'delete_user_account',
    args: (b) => ({ p_target: b.target_user_id ?? null }),
    ok: (data) => ({ ok: true, ...data }),
    fail: 'No se pudo eliminar al usuario',
  },
};
const functions = async (req, res, path) => {
  const fn = LOCAL_FUNCTIONS[path];
  if (!fn || req.method !== 'POST') return send(res, 404, { error: 'función no disponible en el gateway local' });
  const caller = (req.headers.authorization || '').replace(/^Bearer /i, '');
  if (!verify(caller)) return send(res, 401, { error: 'Sesión no válida' });
  const body = await readBody(req);
  const rpc = typeof fn.rpc === 'function' ? fn.rpc(body) : fn.rpc;
  const r = await fetch(`${POSTGREST.origin}/rpc/${rpc}`, {
    method: 'POST',
    headers: { apikey: req.headers.apikey || '', authorization: `Bearer ${caller}`, 'content-type': 'application/json' },
    body: JSON.stringify(fn.args(body)),
  });
  const data = await r.json().catch(() => null);
  if (r.ok) return send(res, 200, fn.ok(data));
  return send(res, STATUS_BY_CODE[data?.code] ?? 400, { error: data?.message || fn.fail });
};

const CORS = {
  'access-control-allow-origin': '*',
  'access-control-allow-methods': 'GET,POST,PUT,PATCH,DELETE,OPTIONS',
  'access-control-allow-headers': 'apikey,authorization,content-type,x-client-info,prefer,range,accept-profile,content-profile,x-supabase-api-version',
  'access-control-expose-headers': 'content-range,content-type',
};

http.createServer(async (req, res) => {
  for (const [k, v] of Object.entries(CORS)) res.setHeader(k, v);
  if (req.method === 'OPTIONS') return send(res, 204);
  const url = new URL(req.url, 'http://gateway');
  try {
    if (url.pathname.startsWith('/auth/v1/')) return await auth(req, res, url.pathname, url);
    if (url.pathname.startsWith('/functions/v1/')) return await functions(req, res, url.pathname);
    if (url.pathname.startsWith('/rest/v1/')) {
      const upstream = http.request({
        host: POSTGREST.hostname, port: POSTGREST.port, method: req.method,
        path: url.pathname.replace('/rest/v1', '') + url.search,
        headers: { ...req.headers, host: POSTGREST.host },
      }, (up) => { res.writeHead(up.statusCode, up.headers); up.pipe(res); });
      upstream.on('error', () => send(res, 502, { message: 'PostgREST no responde' }));
      return req.pipe(upstream);
    }
    return send(res, 404, { message: 'ruta no soportada por el gateway local' });
  } catch {
    return send(res, 500, { message: 'error interno del gateway local' });
  }
}).listen(PORT, '0.0.0.0', () => console.log(`gateway local escuchando en :${PORT}`));
