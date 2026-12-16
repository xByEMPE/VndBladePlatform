import { supabase } from "@/lib/supabase";

// Catálogos de empresas y parques eólicos (mismo resultado { data, error } de Supabase).

export const fetchCompanies = () => supabase.from("companies").select("*").order("name");

// Incluye metadata (modelos y total de referencia), el conteo real de aerogeneradores (wind_turbines(count)) y el
// nombre del estado del catálogo, aplanado como `state` (la clave queda en `state_code`).
export const fetchWindFarms = () => supabase.from("wind_farms").select("*, ...mx_states(state:name), wind_turbines(count)").order("name");
