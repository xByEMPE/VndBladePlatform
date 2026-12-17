import React, { useState } from 'react';
import { describe, it, expect, vi, beforeEach } from 'vitest';
import { render, screen, fireEvent, within, waitFor } from '@testing-library/react';
import '@/i18n/i18n';
import AccessOptions from './AccessOptions';
import { grantableRoles } from '@/lib/permissions/grantable';

const mocks = vi.hoisted(() => ({ realRoleKey: 'ti_lead', map: { p1: 'hse', p2: 'repairer' } }));
vi.mock('@/lib/supabase', () => ({ supabase: {} }));
vi.mock('@/contexts/PermissionsContext', () => ({ usePermissions: () => ({ realRoleKey: mocks.realRoleKey }) }));
vi.mock('@/data/repositories/collaboratorRolesRepository', () => ({
  getCollaboratorRolesRepository: () => ({ listPositionRoleMap: async () => mocks.map }),
}));

// Controlador mínimo: guarda el valor como lo hace el formulario (dentro de `values.__access`)
const Host = ({ positionId, email = 'ana@vindgroup.com', initial }) => {
  const [value, setValue] = useState(initial);
  return (
    <>
      <AccessOptions value={value} onChange={setValue} positionId={positionId} email={email} />
      <output data-testid="value">{JSON.stringify(value ?? null)}</output>
    </>
  );
};
const stored = () => JSON.parse(screen.getByTestId('value').textContent);

beforeEach(() => { mocks.realRoleKey = 'ti_lead'; });

describe('grantableRoles', () => {
  it('nunca ofrece cliente ni DEV master; «Desarrollador» solo al DEV master', () => {
    expect(grantableRoles(true)).toContain('ti_dev');
    expect(grantableRoles(false)).not.toContain('ti_dev');
    for (const isMaster of [true, false]) {
      expect(grantableRoles(isMaster)).not.toContain('client');
      expect(grantableRoles(isMaster)).not.toContain('ti_lead');
    }
    expect(grantableRoles(false)).toEqual(expect.arrayContaining(['hse', 'repairer', 'planner_palas', 'hr_admin']));
  });
});

describe('AccessOptions', () => {
  it('no aparece para quien no es Recursos Humanos, DEV master ni DEV (supervisor, calidad, HSE, técnico…)', () => {
    for (const role of ['supervisor', 'quality', 'hse', 'repairer', 'client', null]) {
      mocks.realRoleKey = role;
      const { unmount } = render(<Host />);
      expect(screen.queryByText('Crear acceso al sistema'), String(role)).toBeNull();
      unmount();
    }
  });

  it('Recursos Humanos sí lo ve y puede dar cualquier rol por puesto, pero no «Desarrollador»', () => {
    mocks.realRoleKey = 'hr_admin';
    render(<Host initial={{ enabled: true, roleKey: '', touched: false }} />);
    const names = within(screen.getByLabelText(/Rol en la plataforma/)).getAllByRole('option').map((o) => o.textContent);
    expect(names).toContain('Calidad');
    expect(names).toContain('Técnico');
    expect(names).not.toContain('Desarrollador');
    expect(names).not.toContain('Master Dev');
  });

  it('para un DEV aparece desmarcado y sin selector de rol', () => {
    mocks.realRoleKey = 'ti_dev';
    render(<Host />);
    expect(screen.getByRole('checkbox', { name: /Crear acceso al sistema/ })).not.toBeChecked();
    expect(screen.queryByLabelText(/Rol en la plataforma/)).toBeNull();
  });

  it('al marcarla propone el rol del puesto y lo sigue mientras no se elija a mano', async () => {
    const { rerender } = render(<Host positionId="p1" />);
    fireEvent.click(screen.getByRole('checkbox', { name: /Crear acceso al sistema/ }));
    await waitFor(() => expect(screen.getByLabelText(/Rol en la plataforma/)).toHaveValue('hse'));
    expect(stored()).toMatchObject({ enabled: true, roleKey: 'hse', touched: false });
    rerender(<Host positionId="p2" />); // cambia el puesto: el rol propuesto lo sigue
    await waitFor(() => expect(screen.getByLabelText(/Rol en la plataforma/)).toHaveValue('repairer'));
  });

  it('una elección manual manda sobre el puesto', async () => {
    render(<Host positionId="p1" />);
    fireEvent.click(screen.getByRole('checkbox', { name: /Crear acceso al sistema/ }));
    await waitFor(() => expect(screen.getByLabelText(/Rol en la plataforma/)).toHaveValue('hse'));
    fireEvent.change(screen.getByLabelText(/Rol en la plataforma/), { target: { value: 'comercial' } });
    expect(stored()).toMatchObject({ roleKey: 'comercial', touched: true });
    await new Promise((r) => setTimeout(r, 30));
    expect(screen.getByLabelText(/Rol en la plataforma/)).toHaveValue('comercial');
  });

  it('sin puesto con rol, el selector queda en «Elige un rol»', async () => {
    render(<Host positionId="sin-rol" />);
    fireEvent.click(screen.getByRole('checkbox', { name: /Crear acceso al sistema/ }));
    expect(await screen.findByLabelText(/Rol en la plataforma/)).toHaveValue('');
  });

  it('un DEV (no master) no ve «Desarrollador» entre los roles; el master sí; nadie ve «Master Dev» ni «Cliente»', async () => {
    mocks.realRoleKey = 'ti_dev';
    const { unmount } = render(<Host initial={{ enabled: true, roleKey: '', touched: false }} />);
    let names = within(screen.getByLabelText(/Rol en la plataforma/)).getAllByRole('option').map((o) => o.textContent);
    expect(names).not.toContain('Desarrollador');
    unmount();
    mocks.realRoleKey = 'ti_lead';
    render(<Host initial={{ enabled: true, roleKey: '', touched: false }} />);
    names = within(screen.getByLabelText(/Rol en la plataforma/)).getAllByRole('option').map((o) => o.textContent);
    expect(names).toContain('Desarrollador');
    expect(names).not.toContain('Master Dev');
    expect(names).not.toContain('Cliente');
  });

  it('avisa si falta el correo de trabajo', () => {
    render(<Host email="  " initial={{ enabled: true, roleKey: 'hse', touched: true }} />);
    expect(screen.getByText(/Captura el correo de trabajo/)).toBeInTheDocument();
  });
});
