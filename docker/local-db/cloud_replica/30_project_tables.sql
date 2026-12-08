-- Réplica local de las 5 tablas de proyectos Salvacon que faltaban en Docker (estructura de producción:
-- prod_03_salvacon_structure.sql + prod_04_registry_policies.sql). Solo estructura; los datos se cargan aparte.
BEGIN;

CREATE TABLE IF NOT EXISTS public.project_wind_farms (
  project_id uuid NOT NULL,
  wind_farm_id uuid NOT NULL,
  is_primary boolean DEFAULT false NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT project_wind_farms_pkey PRIMARY KEY (project_id, wind_farm_id),
  CONSTRAINT project_wind_farms_project_id_fkey FOREIGN KEY (project_id) REFERENCES public.projects_backoffice(id) ON DELETE CASCADE,
  CONSTRAINT project_wind_farms_wind_farm_id_fkey FOREIGN KEY (wind_farm_id) REFERENCES public.wind_farms(id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS public.project_turbines (
  project_id uuid NOT NULL,
  turbine_id uuid NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT project_turbines_pkey PRIMARY KEY (project_id, turbine_id),
  CONSTRAINT project_turbines_project_id_fkey FOREIGN KEY (project_id) REFERENCES public.projects_backoffice(id) ON DELETE CASCADE,
  CONSTRAINT project_turbines_turbine_id_fkey FOREIGN KEY (turbine_id) REFERENCES public.wind_turbines(id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS public.project_teams (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  project_id uuid NOT NULL,
  name text NOT NULL,
  sort_order integer,
  is_active boolean DEFAULT true NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  updated_at timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT project_teams_pkey PRIMARY KEY (id),
  CONSTRAINT project_teams_project_id_fkey FOREIGN KEY (project_id) REFERENCES public.projects_backoffice(id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS public.project_technicians (
  project_id uuid NOT NULL,
  collaborator_id uuid NOT NULL,
  team_id uuid,
  is_leader boolean DEFAULT false NOT NULL,
  is_accredited boolean DEFAULT false NOT NULL,
  is_supervisor boolean DEFAULT false NOT NULL,
  start_date date,
  end_date date,
  is_active boolean DEFAULT true NOT NULL,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT project_technicians_pkey PRIMARY KEY (project_id, collaborator_id),
  CONSTRAINT project_technicians_collaborator_id_fkey FOREIGN KEY (collaborator_id) REFERENCES public.collaborators(id) ON DELETE CASCADE,
  CONSTRAINT project_technicians_project_id_fkey FOREIGN KEY (project_id) REFERENCES public.projects_backoffice(id) ON DELETE CASCADE,
  CONSTRAINT project_technicians_team_id_fkey FOREIGN KEY (team_id) REFERENCES public.project_teams(id) ON DELETE SET NULL
);

CREATE TABLE IF NOT EXISTS public.project_role_events (
  id uuid DEFAULT gen_random_uuid() NOT NULL,
  project_id uuid NOT NULL,
  team_id uuid,
  principal_id uuid,
  helper_id uuid,
  principal_substitute_id uuid,
  helper_substitute_id uuid,
  event_at timestamp with time zone,
  event_type text,
  auto_assigned boolean,
  notes text,
  created_at timestamp with time zone DEFAULT now() NOT NULL,
  CONSTRAINT project_role_events_pkey PRIMARY KEY (id),
  CONSTRAINT project_role_events_helper_id_fkey FOREIGN KEY (helper_id) REFERENCES public.collaborators(id) ON DELETE SET NULL,
  CONSTRAINT project_role_events_helper_substitute_id_fkey FOREIGN KEY (helper_substitute_id) REFERENCES public.collaborators(id) ON DELETE SET NULL,
  CONSTRAINT project_role_events_principal_id_fkey FOREIGN KEY (principal_id) REFERENCES public.collaborators(id) ON DELETE SET NULL,
  CONSTRAINT project_role_events_principal_substitute_id_fkey FOREIGN KEY (principal_substitute_id) REFERENCES public.collaborators(id) ON DELETE SET NULL,
  CONSTRAINT project_role_events_project_id_fkey FOREIGN KEY (project_id) REFERENCES public.projects_backoffice(id) ON DELETE CASCADE,
  CONSTRAINT project_role_events_team_id_fkey FOREIGN KEY (team_id) REFERENCES public.project_teams(id) ON DELETE SET NULL
);

CREATE INDEX IF NOT EXISTS project_technicians_collaborator_idx ON public.project_technicians USING btree (collaborator_id);
CREATE INDEX IF NOT EXISTS project_turbines_turbine_idx ON public.project_turbines USING btree (turbine_id);
CREATE INDEX IF NOT EXISTS project_wind_farms_farm_idx ON public.project_wind_farms USING btree (wind_farm_id);

CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.project_role_events FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.project_teams FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.project_technicians FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.project_turbines FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();
CREATE TRIGGER audit_capture_row_changes AFTER INSERT OR DELETE OR UPDATE ON public.project_wind_farms FOR EACH ROW EXECUTE FUNCTION private.audit_row_change();

ALTER TABLE public.project_role_events  ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.project_teams        ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.project_technicians  ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.project_turbines     ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.project_wind_farms   ENABLE ROW LEVEL SECURITY;

CREATE POLICY project_role_events_admin_write ON public.project_role_events FOR ALL
  USING ((SELECT private.can_access_registry('proyectos'))) WITH CHECK ((SELECT private.can_access_registry('proyectos')));
CREATE POLICY project_teams_admin_write ON public.project_teams FOR ALL
  USING ((SELECT private.can_access_registry('proyectos'))) WITH CHECK ((SELECT private.can_access_registry('proyectos')));
CREATE POLICY project_technicians_admin_write ON public.project_technicians FOR ALL
  USING ((SELECT private.can_access_registry('proyectos'))) WITH CHECK ((SELECT private.can_access_registry('proyectos')));
CREATE POLICY project_turbines_admin_write ON public.project_turbines FOR ALL
  USING ((SELECT private.can_access_registry('proyectos'))) WITH CHECK ((SELECT private.can_access_registry('proyectos')));
CREATE POLICY project_wind_farms_admin_write ON public.project_wind_farms FOR ALL
  USING ((SELECT private.can_access_registry('proyectos'))) WITH CHECK ((SELECT private.can_access_registry('proyectos')));

CREATE POLICY project_role_events_select ON public.project_role_events FOR SELECT USING (private.is_staff());
CREATE POLICY project_teams_select ON public.project_teams FOR SELECT USING (private.is_staff());
CREATE POLICY project_technicians_select ON public.project_technicians FOR SELECT USING (private.is_staff());
CREATE POLICY project_turbines_select ON public.project_turbines FOR SELECT USING (private.is_staff());
CREATE POLICY project_wind_farms_select ON public.project_wind_farms FOR SELECT USING (private.is_staff());

REVOKE ALL ON TABLE public.project_role_events, public.project_teams, public.project_technicians,
  public.project_turbines, public.project_wind_farms FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.project_role_events, public.project_teams,
  public.project_technicians, public.project_turbines, public.project_wind_farms TO authenticated;

NOTIFY pgrst, 'reload schema';
COMMIT;
