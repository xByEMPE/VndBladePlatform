// src/utils/userManagement.js
// Rol fino, permisos y registros del usuario actual: todo lo decide la base (user_roles, role_permissions y la matriz de
// registros), la misma regla que usa la RLS. El front solo lo lee para decidir qué mostrar.
import { supabase } from '../lib/supabase'

// Registros del Centro Administrativo que el usuario actual puede ver y editar. Única fuente de verdad: la matriz
// vive en la base (RPC my_registry_access, la misma regla que usa la RLS). Falla cerrado: ante cualquier error,
// sin registros.
export const getMyRegistryAccess = async () => {
  try {
    const { data, error } = await supabase.rpc('my_registry_access')
    if (error) throw error
    return Array.isArray(data) ? data : []
  } catch (error) {
    console.error('Error fetching registry access:', error)
    return []
  }
}

// Rol fino de la plataforma del usuario actual (ti_lead, ti_dev, hse, repairer… o 'client'), leído de user_roles.
// null si la cuenta no tiene rol (o la sesión aún no está lista). Lanza si la consulta falla: quien lo pide decide
// (el contexto de permisos reintenta y, al final, deja la cuenta sin rol).
export const getCurrentRoleKey = async () => {
  const { data, error } = await supabase.rpc('get_current_role_key')
  if (error) throw error
  return data ?? null
}

// Códigos con los que PostgREST avisa que la función no existe en esa base (PGRST202 en v12; 42883 en Postgres).
const MISSING_FUNCTION = ['PGRST202', '42883']

// Permisos «módulo:acción» del usuario actual, leídos de la base (my_permissions(): user_roles × role_permissions, la
// misma regla que usa la RLS; §1.4 paso 2). Devuelve null si esa base no tiene la función; cualquier otro error se
// lanza. En los dos casos quien lo pide deja la cuenta sin permisos (falla cerrado).
export const getMyPermissions = async () => {
  const { data, error } = await supabase.rpc('my_permissions')
  if (error) {
    if (MISSING_FUNCTION.includes(error.code)) return null
    throw error
  }
  return Array.isArray(data) ? data : []
}

// Callbacks que se ejecutan cuando el rol cambia (el contexto de permisos vuelve a pedir rol, permisos y registros)
let roleChangeCallbacks = []

// Registra un callback para cuando el rol cambia; devuelve la función para darse de baja
export const onRoleChange = (callback) => {
  roleChangeCallbacks.push(callback)

  return () => {
    roleChangeCallbacks = roleChangeCallbacks.filter(cb => cb !== callback)
  }
}

// Avisa a todos los suscritos que el rol pudo cambiar (p. ej. con la sesión ya lista tras iniciar sesión)
export const notifyRoleChange = async () => {
  roleChangeCallbacks.forEach(callback => {
    try {
      callback()
    } catch (error) {
      console.error('Error in role change callback:', error)
    }
  })
}

// Fuerza la actualización del rol en toda la aplicación (también disponible desde la consola para depurar)
export const refreshUserRole = () => notifyRoleChange()

if (typeof window !== 'undefined') {
  window.refreshUserRole = refreshUserRole
}
