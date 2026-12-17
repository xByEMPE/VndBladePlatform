import React from 'react';
import { describe, it, expect, vi } from 'vitest';
import { render, screen, fireEvent, within, waitFor } from '@testing-library/react';
import '@/i18n/i18n';
import CollaboratorsByPositionSection from './CollaboratorsByPositionSection';

const ROWS = [
  { id: 'c1', name: 'ANA TÉCNICA', email: 'ana@vindgroup.com', position: 'TECNICO DE MANTENIMIENTO', company: 'VND GROUP', roleKey: 'repairer' },
  { id: 'c2', name: 'BETO CALIDAD', email: 'beto@vindgroup.com', position: 'COORDINADOR DE CALIDAD', company: 'VND GROUP', roleKey: 'quality' },
  { id: 'c3', name: 'CARLOS HSE', email: null, position: 'RESPONSABLE DE HSE', company: 'VND GROUP', roleKey: 'hse' },
  { id: 'c4', name: 'DIEGO MASTER', email: 'master@vindgroup.com', position: 'COORDINADOR DE PALAS', company: 'VND GROUP', roleKey: 'coord_palas' },
  { id: 'c5', name: 'ELENA TÉCNICA', email: 'elena@vindgroup.com', position: 'TECNICO DE MANTENIMIENTO', company: 'VND GROUP', roleKey: 'repairer' },
];
const ACCOUNTS = [
  { id: 'u1', email: 'ANA@vindgroup.com', role: 'technician', kind: 'staff' }, // con cuenta (sin distinguir mayúsculas)
  { id: 'u2', email: 'master@vindgroup.com', role: 'dev', kind: 'staff' },
  { id: 'u3', email: 'beto@vindgroup.com', role: 'client', kind: 'client' }, // un cliente con ese correo NO cuenta como cuenta de personal
];
const renderIt = (props = {}) => render(<CollaboratorsByPositionSection accounts={ACCOUNTS} load={() => Promise.resolve(ROWS)} {...props} />);
const rowOf = async (name) => (await screen.findByText(name)).closest('tr');

describe('CollaboratorsByPositionSection', () => {
  it('lista solo a quien NO tiene cuenta, con su puesto, empresa y rol por puesto', async () => {
    renderIt();
    const row = await rowOf('BETO CALIDAD');
    expect(within(row).getByText('COORDINADOR DE CALIDAD')).toBeInTheDocument();
    expect(row.querySelectorAll('td')[2]).toHaveTextContent('Calidad');
    expect(within(await rowOf('ELENA TÉCNICA')).getByText('Sin cuenta')).toBeInTheDocument();
    // quien ya tiene cuenta (cruce por correo de trabajo, sin distinguir mayúsculas) ya no sale
    expect(screen.queryByText('ANA TÉCNICA')).toBeNull();
    expect(screen.queryByText('DIEGO MASTER')).toBeNull();
  });

  it('el correo que solo existe como cliente no cuenta como cuenta de personal; sin correo también sale', async () => {
    renderIt();
    expect(within(await rowOf('BETO CALIDAD')).getByText('Sin cuenta')).toBeInTheDocument();
    expect(within(await rowOf('CARLOS HSE')).getByText('Sin cuenta')).toBeInTheDocument();
  });

  it('el resumen cuenta los colaboradores sin cuenta', async () => {
    renderIt();
    expect(await screen.findByText('3 colaboradores sin cuenta')).toBeInTheDocument();
  });

  it('al crearse la cuenta (llega en `accounts`), el colaborador desaparece de la lista', async () => {
    const { rerender } = renderIt();
    await rowOf('BETO CALIDAD');
    rerender(
      <CollaboratorsByPositionSection
        accounts={[...ACCOUNTS, { id: 'u9', email: 'elena@vindgroup.com', role: 'technician', kind: 'staff' }]}
        load={() => Promise.resolve(ROWS)}
      />,
    );
    await waitFor(() => expect(screen.queryByText('ELENA TÉCNICA')).toBeNull());
    expect(screen.getByText('2 colaboradores sin cuenta')).toBeInTheDocument();
  });

  it('filtra por rol (solo los roles que aún tienen pendientes) y por texto', async () => {
    renderIt();
    await screen.findByText('BETO CALIDAD');
    const options = within(screen.getByLabelText('Rol por puesto')).getAllByRole('option').map((o) => o.textContent);
    expect(options).toEqual(['Todos los roles', 'Calidad', 'HSE', 'Técnico']);
    fireEvent.change(screen.getByLabelText('Rol por puesto'), { target: { value: 'quality' } });
    expect(screen.queryByText('ELENA TÉCNICA')).toBeNull();
    expect(screen.getByText('BETO CALIDAD')).toBeInTheDocument();
    fireEvent.change(screen.getByLabelText('Rol por puesto'), { target: { value: 'all' } });
    fireEvent.change(screen.getByRole('searchbox'), { target: { value: 'hse' } });
    expect(screen.getByText('CARLOS HSE')).toBeInTheDocument();
    expect(screen.queryByText('BETO CALIDAD')).toBeNull();
  });

  it('ya no hay filtro por cuenta (todos están sin cuenta)', async () => {
    renderIt();
    await screen.findByText('BETO CALIDAD');
    expect(screen.queryByLabelText('Cuenta')).toBeNull();
  });

  it('sin coincidencias muestra un mensaje', async () => {
    renderIt();
    await screen.findByText('BETO CALIDAD');
    fireEvent.change(screen.getByRole('searchbox'), { target: { value: 'zzz' } });
    expect(screen.getByText('Ningún colaborador coincide con los filtros.')).toBeInTheDocument();
  });

  it('si todos ya tienen cuenta lo dice, sin tabla ni filtros', async () => {
    renderIt({ accounts: ROWS.map((r, i) => ({ id: `u${i}`, email: r.email ?? 'x@y.z', role: 'technician', kind: 'staff' })), load: () => Promise.resolve(ROWS.filter((r) => r.email)) });
    expect(await screen.findByText('Todos los colaboradores con rol por puesto ya tienen cuenta.')).toBeInTheDocument();
    expect(screen.queryByRole('table')).toBeNull();
  });

  it('con permiso para dar acceso: «Crear acceso» solo con correo; sin correo avisa', async () => {
    renderIt({ onCreateAccess: vi.fn() });
    expect(within(await rowOf('BETO CALIDAD')).getByRole('button', { name: 'Crear acceso: BETO CALIDAD' })).toBeInTheDocument();
    expect(within(await rowOf('CARLOS HSE')).queryByRole('button', { name: /Crear acceso/ })).toBeNull();
    expect(within(await rowOf('CARLOS HSE')).getByText('Falta el correo de trabajo')).toBeInTheDocument();
  });

  it('«Crear acceso» entrega la fila (con su rol por puesto) y se deshabilita mientras trabaja', async () => {
    let finish;
    const onCreateAccess = vi.fn(() => new Promise((r) => { finish = r; }));
    renderIt({ onCreateAccess });
    const button = within(await rowOf('BETO CALIDAD')).getByRole('button', { name: 'Crear acceso: BETO CALIDAD' });
    fireEvent.click(button);
    expect(onCreateAccess).toHaveBeenCalledWith(expect.objectContaining({ id: 'c2', email: 'beto@vindgroup.com', roleKey: 'quality' }));
    await waitFor(() => expect(button).toBeDisabled());
    finish();
    await waitFor(() => expect(button).toBeEnabled());
  });

  it('sin permiso (sin onCreateAccess) no aparece ningún botón ni aviso de acceso', async () => {
    renderIt();
    await rowOf('BETO CALIDAD');
    expect(screen.queryByRole('button', { name: /Crear acceso/ })).toBeNull();
    expect(screen.queryByText('Falta el correo de trabajo')).toBeNull();
  });

  it('si la carga falla avisa con un alert', async () => {
    renderIt({ load: () => Promise.reject(new Error('permission denied')) });
    expect(await screen.findByRole('alert')).toHaveTextContent('No se pudieron cargar los colaboradores.');
  });
});
