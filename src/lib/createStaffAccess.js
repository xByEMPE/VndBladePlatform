import { supabase } from '@/lib/supabase';
import { generateTempPassword } from '@/lib/tempPassword';

/** Mensaje legible del cuerpo de una Edge Function (o de su equivalente local en Docker). */
const functionErrorMessage = async (error) => {
  try {
    return (await error?.context?.json?.())?.error || '';
  } catch {
    return '';
  }
};

/**
 * Crea la cuenta de acceso de un colaborador: contraseña temporal aleatoria y el rol fino indicado. La base valida quién
 * puede (RH y TI), que el correo no tenga ya cuenta y que el rol sea válido.
 * @param {{ name: string, email: string, roleKey: string }} person
 * @returns {Promise<{ ok: true, access: { name: string, email: string, password: string, roleKey: string } } | { ok: false, message: string }>}
 */
export const createStaffAccess = async ({ name, email, roleKey }) => {
  const mail = String(email ?? '').trim().toLowerCase();
  const password = generateTempPassword();
  try {
    const { error } = await supabase.functions.invoke('admin-create-staff-user', {
      body: { full_name: name, email: mail, role_key: roleKey, password },
    });
    if (error) return { ok: false, message: (await functionErrorMessage(error)) || '' };
    return { ok: true, access: { name, email: mail, password, roleKey } };
  } catch {
    return { ok: false, message: '' };
  }
};
