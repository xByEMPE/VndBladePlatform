// src/hooks/useRolePermissions.js
import { useState, useEffect, useCallback } from 'react'
import { getCurrentUserRole, getMyRegistryAccess, onRoleChange } from '@/utils/userManagement'
import { canAccessPath, isAdminRole, USER_ROLES } from '@/lib/utils'

const DEV_ROLE = USER_ROLES.DEV || 'dev'

// Solo management y dev pueden tener registros del Centro Administrativo: a los demás no se les consulta.
const rolesWithRegistries = (role) => isAdminRole(role)

export const useRolePermissions = () => {
  const [role, setRole] = useState(null)
  const [loading, setLoading] = useState(true)
  // Ids de registro permitidos (my_registry_access). `registriesLoading` evita que el menú parpadee o que el guard
  // redirija antes de saber la respuesta.
  const [registries, setRegistries] = useState([])
  const [registriesLoading, setRegistriesLoading] = useState(true)

  const loadRegistries = useCallback(async (nextRole) => {
    if (!rolesWithRegistries(nextRole)) {
      setRegistries([])
      setRegistriesLoading(false)
      return
    }
    setRegistriesLoading(true)
    setRegistries(await getMyRegistryAccess())
    setRegistriesLoading(false)
  }, [])

  const fetchRole = useCallback(async () => {
    setLoading(true)
    try {
      const userRole = await getCurrentUserRole()
      setRole(userRole)
      await loadRegistries(userRole)
    } catch (error) {
      console.error('Error fetching user role:', error)
      setRole(USER_ROLES.CLIENT) // Default role
      setRegistries([])
      setRegistriesLoading(false)
    } finally {
      setLoading(false)
    }
  }, [loadRegistries])

  useEffect(() => {
    fetchRole()
  }, [fetchRole])

  // Suscribirse a cambios de rol globales
  useEffect(() => {
    const unsubscribe = onRoleChange((newRole) => {
      setRole(newRole)
      setLoading(false)
      loadRegistries(newRole)
    })

    return unsubscribe
  }, [loadRegistries])

  // Función para refrescar el rol manualmente
  const refreshRole = useCallback(async () => {
    await fetchRole()
  }, [fetchRole])

  const hasPermission = (requiredRole) => {
    if (!role) return false

    const roleHierarchy = {
      [USER_ROLES.CLIENT]: 1,
      [USER_ROLES.TECHNICIAN]: 2,
      [USER_ROLES.MANAGEMENT]: 3,
      [DEV_ROLE]: 4,
    }

    return (roleHierarchy[role] ?? 0) >= (roleHierarchy[requiredRole] ?? 0)
  }

  const canAccess = (path) => {
    return canAccessPath(role, path)
  }

  const canAccessRegistry = (registryId) => registries.includes(registryId)

  const isDev = () => role === DEV_ROLE
  // 'dev' hereda todos los permisos operativos de 'management' (el rol que sustituye al antiguo 'admin')
  const isAdmin = () => isAdminRole(role)
  const isManagement = () => role === USER_ROLES.MANAGEMENT
  const isTechnician = () => role === USER_ROLES.TECHNICIAN
  const isClient = () => role === USER_ROLES.CLIENT

  return {
    role,
    loading,
    registries,
    registriesLoading,
    hasPermission,
    canAccess,
    canAccessRegistry,
    isDev,
    isAdmin,
    isManagement,
    isTechnician,
    isClient,
    refreshRole, // Función para refrescar el rol manualmente
  }
}
