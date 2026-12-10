import React from 'react';
import { describe, it, expect, vi } from 'vitest';
import { render, screen, fireEvent, within } from '@testing-library/react';
import '@/i18n/i18n';
import CollaboratorsByPositionSection from './CollaboratorsByPositionSection';

vi.mock('@/lib/masterDev', () => ({ isMasterDevEmail: (e) => e === 'master@vindgroup.com' }));

const ROWS = [
  { id: 'c1', name: 'ANA TÉCNICA', email: 'ana@vindgroup.com', position: 'TECNICO DE MANTENIMIENTO', company: 'VND GROUP', roleKey: 'repairer' },
  { id: 'c2', name: 'BETO CALIDAD', email: 'beto@vindgroup.com', position: 'COORDINADOR DE CALIDAD', company: 'VND GROUP', roleKey: 'quality' },
  { id: 'c3', name: 'CARLOS HSE', email: null, position: 'RESPONSABLE DE HSE', company: 'VND GROUP', roleKey: 'hse' },
  { id: 'c4', name: 'DIEGO MASTER', email: 'master@vindgroup.com', position: 'COORDINADOR DE PALAS', company: 'VND GROUP', roleKey: 'coord_palas' },
];
const ACCOUNTS = [
  { id: 'u1', email: 'ANA@vindgroup.com', role: 'technician', kind: 'staff' },
  { id: 'u2', email: 'master@vindgroup.com', role: 'dev', kind: 'staff' },
  { id: 'u3', email: 'beto@vindgroup.com', role: 'client', kind: 'client' }, // un cliente con ese correo NO cuenta como cuenta de personal
];
const renderIt = (props = {}) => render(<CollaboratorsByPositionSection accounts={ACCOUNTS} load={() => Promise.resolve(ROWS)} {...props} />);
const rowOf = async (name) => (await screen.findByText(name)).closest('tr');

describe('CollaboratorsByPositionSection', () => {
  it('lista a los colaboradores con su puesto, empresa y rol por puesto (nombres nuevos de rol)', async () => {
    renderIt();
    const row = await rowOf('ANA TÉCNICA');
    expect(within(row).getByText('TECNICO DE MANTENIMIENTO')).toBeInTheDocument();
    expect(row.querySelectorAll('td')[2]).toHaveTextContent('Técnico'); // columna «Rol por puesto» (la cuenta también dice Técnico)
    expect((await rowOf('BETO CALIDAD')).textContent).toContain('Calidad');
  });

  it('cruza por correo de trabajo (sin distinguir mayúsculas): con cuenta muestra su rol actual; sin correo o sin cuenta, «Sin cuenta»', async () => {
    renderIt();
    expect(within(await rowOf('ANA TÉCNICA')).getByText(/Con cuenta/)).toHaveTextContent('Técnico');
    expect(within(await rowOf('BETO CALIDAD')).getByText('Sin cuenta')).toBeInTheDocument(); // su correo solo existe como cliente
    expect(within(await rowOf('CARLOS HSE')).getByText('Sin cuenta')).toBeInTheDocument();
  });

  it('la cuenta del Master Dev se llama «DEV master»', async () => {
    renderIt();
    expect(within(await rowOf('DIEGO MASTER')).getByText(/Con cuenta/)).toHaveTextContent('DEV master');
  });

  it('el resumen cuenta colaboradores y cuántos tienen cuenta', async () => {
    renderIt();
    expect(await screen.findByText('4 colaboradores · 2 con cuenta')).toBeInTheDocument();
  });

  it('filtra por rol, por cuenta y por texto', async () => {
    renderIt();
    await screen.findByText('ANA TÉCNICA');
    fireEvent.change(screen.getByLabelText('Rol por puesto'), { target: { value: 'quality' } });
    expect(screen.queryByText('ANA TÉCNICA')).toBeNull();
    expect(screen.getByText('BETO CALIDAD')).toBeInTheDocument();
    fireEvent.change(screen.getByLabelText('Rol por puesto'), { target: { value: 'all' } });
    fireEvent.change(screen.getByLabelText('Cuenta'), { target: { value: 'with' } });
    expect(screen.getAllByRole('row')).toHaveLength(3); // encabezado + 2
    fireEvent.change(screen.getByLabelText('Cuenta'), { target: { value: 'all' } });
    fireEvent.change(screen.getByRole('searchbox'), { target: { value: 'hse' } });
    expect(screen.getByText('CARLOS HSE')).toBeInTheDocument();
    expect(screen.queryByText('ANA TÉCNICA')).toBeNull();
  });

  it('sin coincidencias muestra un mensaje', async () => {
    renderIt();
    await screen.findByText('ANA TÉCNICA');
    fireEvent.change(screen.getByRole('searchbox'), { target: { value: 'zzz' } });
    expect(screen.getByText('Ningún colaborador coincide con los filtros.')).toBeInTheDocument();
  });

  it('si la carga falla avisa con un alert', async () => {
    renderIt({ load: () => Promise.reject(new Error('permission denied')) });
    expect(await screen.findByRole('alert')).toHaveTextContent('No se pudieron cargar los colaboradores.');
  });
});
