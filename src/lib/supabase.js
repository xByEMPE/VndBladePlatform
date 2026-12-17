// src/lib/supabase.js
import { createClient } from '@supabase/supabase-js'

// Para Vite, usar import.meta.env directamente
const supabaseUrl = import.meta.env.VITE_SUPABASE_URL || 'https://placeholder.supabase.co'
const supabaseAnonKey = import.meta.env.VITE_SUPABASE_ANON_KEY || 'placeholder-key'

// false cuando el build se hizo sin VITE_SUPABASE_URL / VITE_SUPABASE_ANON_KEY (los valores de arriba son solo respaldo)
export const isSupabaseConfigured =
  Boolean(import.meta.env.VITE_SUPABASE_URL) && Boolean(import.meta.env.VITE_SUPABASE_ANON_KEY)
if (!isSupabaseConfigured) {
  console.error('[Supabase] Faltan VITE_SUPABASE_URL / VITE_SUPABASE_ANON_KEY en el build: el login y las consultas fallarán.')
}

export const supabase = createClient(supabaseUrl, supabaseAnonKey, {
  auth: {
    persistSession: true,
    autoRefreshToken: true,
    detectSessionInUrl: false
  }
})

// Función helper para subir archivos
export const uploadFile = async (file, path) => {
  try {
    const { data, error } = await supabase.storage
      .from('images') 
      .upload(path, file, {
        cacheControl: '15552000',
        upsert: false
      })

    if (error) {
      throw error
    }

    return data
  } catch (error) {
    console.error('Error uploading file:', error)
    throw error
  }
}

// Función para subir múltiples archivos con progreso
export const uploadMultipleFiles = async (files, onProgress = () => {}) => {
  const results = []
  let completed = 0

  for (const { file, path } of files) {
    try {
      const result = await uploadFile(file, path)
      results.push({ success: true, path, result })
      completed++
      onProgress(Math.round((completed / files.length) * 100))
    } catch (error) {
      results.push({ success: false, path, error: error.message })
      completed++
      onProgress(Math.round((completed / files.length) * 100))
    }
  }

  return results
}

// Si la sesión guardada es de un usuario que ya no existe (token inválido/stale), cierra la sesión y recarga para
// limpiar el estado. Devuelve true cuando lo hizo.
export const signOutIfUserGone = async () => {
  try {
    const { error } = await supabase.auth.getUser()
    if (error?.code !== 'user_not_found') return false
    console.warn('Stale session detected, signing out...', error)
    await supabase.auth.signOut()
    window.location.reload()
    return true
  } catch (err) {
    console.error('Error checking the session user:', err)
    return false
  }
}