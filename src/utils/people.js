// src/utils/people.js
// Personas de la plataforma repartidas en dos tablas: el personal interno (dev, management + sub_role, technician)
// vive en `staff_members` (llave `user_id`) y los clientes en `user_profiles` (llave `id`). Aquí se unen con la
// misma forma ({ id, email, full_name, role, sub_role, is_active, created_at, kind }) para que las pantallas no
// tengan que saber de dónde sale cada fila. La RLS de cada tabla decide qué filas llegan.
import { supabase } from '@/lib/supabase'

const STAFF_COLUMNS = 'user_id, email, full_name, role, sub_role, job_title, is_active, created_at, updated_at'
const CLIENT_COLUMNS = 'id, email, full_name, role, sub_role, job_title, is_active, created_at, updated_at'

export const PERSON_KIND = { STAFF: 'staff', CLIENT: 'client' }

/** Fila de staff_members → persona (renombra user_id a id). */
export const staffToPerson = ({ user_id, ...rest }) => ({ ...rest, id: user_id, kind: PERSON_KIND.STAFF })

/** Fila de user_profiles → persona. */
export const clientToPerson = (row) => ({ ...row, kind: PERSON_KIND.CLIENT })

const byNewest = (a, b) => String(b.created_at || '').localeCompare(String(a.created_at || ''))

/**
 * Personal y clientes visibles para el usuario actual, del más reciente al más antiguo. El rol fino del personal
 * (`role_key`) sale de `user_roles` (un rol por cuenta, RN-PER-02); la RLS deja leer el propio o, a gerencia y TI, todos.
 * Lanza el error de cualquiera de las consultas (la pantalla decide cómo avisar).
 * @returns {Promise<Array<object>>}
 */
export const fetchAllPeople = async () => {
  const [staffRes, clientRes, rolesRes] = await Promise.all([
    supabase.from('staff_members').select(STAFF_COLUMNS),
    supabase.from('user_profiles').select(CLIENT_COLUMNS),
    supabase.from('user_roles').select('user_id, role_key'),
  ])
  if (staffRes.error) throw staffRes.error
  if (clientRes.error) throw clientRes.error
  if (rolesRes.error) throw rolesRes.error
  const roleOf = new Map((rolesRes.data || []).map((r) => [r.user_id, r.role_key]))
  const staff = (staffRes.data || []).map((s) => ({ ...staffToPerson(s), role_key: roleOf.get(s.user_id) ?? null }))
  return [...staff, ...(clientRes.data || []).map(clientToPerson)].sort(byNewest)
}

/**
 * Personas por id (personal o cliente) en un Map id → { id, full_name, email, role, sub_role, kind }.
 * Es la única fuente del rol: project_access solo dice QUIÉN ve QUÉ proyecto; su columna `role` es una copia
 * del momento de la asignación y no se usa.
 * Tolerante: si una de las dos consultas falla, devuelve lo que sí pudo leer.
 * @param {ReadonlyArray<string>} ids
 * @returns {Promise<Map<string, object>>}
 */
export const fetchPeopleByIds = async (ids) => {
  const people = new Map()
  const unique = [...new Set((ids || []).filter(Boolean))]
  if (unique.length === 0) return people
  const [staffRes, clientRes] = await Promise.all([
    supabase.from('staff_members').select('user_id, full_name, email, role, sub_role').in('user_id', unique),
    supabase.from('user_profiles').select('id, full_name, email, role, sub_role').in('id', unique),
  ])
  ;(clientRes.data || []).forEach((c) => people.set(c.id, clientToPerson(c)))
  ;(staffRes.data || []).forEach((s) => people.set(s.user_id, staffToPerson(s)))
  return people
}

/**
 * La persona del usuario indicado (normalmente el actual): primero personal, si no, cliente; null si no existe.
 * @param {string} userId
 */
export const fetchPerson = async (userId) => {
  if (!userId) return null
  const staff = await supabase.from('staff_members').select(STAFF_COLUMNS).eq('user_id', userId).maybeSingle()
  if (staff.error) throw staff.error
  if (staff.data) return staffToPerson(staff.data)

  const client = await supabase.from('user_profiles').select(CLIENT_COLUMNS).eq('id', userId).maybeSingle()
  if (client.error) throw client.error
  return client.data ? clientToPerson(client.data) : null
}
