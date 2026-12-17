// src/utils/projectFiltering.js
import { supabase } from '../lib/supabase';
import { fetchPeopleByIds } from './people';

/**
 * Proyectos que la base deja ver al usuario (la RLS decide: el front ya no filtra por rol), del más reciente al más
 * antiguo, con su equipo en el formato `staff` de siempre ({ id, full_name, email, role }).
 * Sin usuario o ante un error devuelve [].
 * @param {Object} user - Usuario actual (de supabase.auth)
 * @returns {Promise<Array>}
 */
export const fetchFilteredProjects = async (user) => {
    try {
        if (!user) {
            console.warn('Cannot fetch projects: missing user');
            return [];
        }

        // Proyectos visibles con quién tiene acceso a cada uno
        const { data: rawProjects, error } = await supabase
            .from('projects')
            .select(`
                *,
                project_access (
                    user_id
                )
            `)
            .order('created_at', { ascending: false });

        if (error) {
            console.error('Error fetching projects:', error);
            return [];
        }

        // Nombre, correo y rol salen de la ficha de la persona (staff_members o user_profiles, y su rol de user_roles),
        // no de project_access.
        const people = await fetchPeopleByIds((rawProjects || []).flatMap(p => (p.project_access || []).map(pa => pa.user_id)));

        // Mapear estructura nueva a formato legacy 'staff' para compatibilidad
        return (rawProjects || []).map(p => ({
            ...p,
            staff: (p.staff_list && Array.isArray(p.staff_list)) ? p.staff_list : (p.project_access?.map(pa => ({
                id: pa.user_id,
                full_name: people.get(pa.user_id)?.full_name,
                email: people.get(pa.user_id)?.email,
                role: people.get(pa.user_id)?.role_key ?? null,
            })) || [])
        }));
    } catch (error) {
        console.error('Error in fetchFilteredProjects:', error);
        return [];
    }
};
