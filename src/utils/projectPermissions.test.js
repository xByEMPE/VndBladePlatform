import { describe, it, expect, vi } from 'vitest';

vi.mock('@/lib/supabase', () => ({ supabase: {} }));
vi.mock('@/utils/people', () => ({ fetchPeopleByIds: vi.fn() }));

const { canCreateProject, canEditProject, canDeleteProject } = await import('./projectPermissions');

describe('proyectos de inspección: crear, editar y borrar por permiso (per_09, RN-INS-01)', () => {
  it('con «Inspecciones · Crear y editar» se puede; sin él, no (ya no cuenta el rol grueso)', () => {
    const conPermiso = vi.fn((p) => p === 'inspections:write');
    const soloConsulta = vi.fn((p) => p === 'inspections:read');
    for (const fn of [canCreateProject, canEditProject, canDeleteProject]) {
      expect(fn(conPermiso)).toBe(true);
      expect(fn(soloConsulta)).toBe(false);
    }
    expect(conPermiso).toHaveBeenCalledWith('inspections:write');
  });
});
