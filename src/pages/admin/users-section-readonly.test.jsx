import React from 'react';
import { describe, it, expect, vi } from 'vitest';
import { render, screen, within, fireEvent } from '@testing-library/react';
import '@/i18n/i18n';
import UsersSection from './UsersSection';

// Cada cuenta solo trae su rol fino (role_key de user_roles; el cliente, 'client'): ya no hay rol grueso ni sub-rol
const mk = (id, email, role_key) => ({ id, email, full_name: id, role_key, is_active: true, created_at: '2026-01-15T12:00:00Z' });
const users = [
  mk('me', 'me@x.com', 'supervisor'),
  mk('adm2', 'adm2@x.com', 'hr_admin'),
  mk('tec', 'tec@x.com', 'repairer'),
  mk('cli', 'cli@x.com', 'client'),
  mk('dev2', 'dev2@x.com', 'ti_dev'),
  mk('master', 'enrique.hernandez@bo.vindgroup.com.mx', 'ti_lead'),
];
const baseProps = {
  users, searchTerm: '', onSearchChange: () => {}, filterRole: 'all', onFilterRoleChange: () => {},
  currentUserId: 'me', isMaster: false, onRoleChange: vi.fn(), onChangeEmail: vi.fn(),
};
const row = (email) => screen.getByText(email).closest('tr');
const optionNames = () => screen.getAllByRole('option').map((o) => o.textContent.trim());

describe('Configuración: gerencia gestiona como un dev no Master, sin tocar cuentas dev', () => {
  it('gerencia: cambia el rol del personal (técnico) pero NO el de un cliente; correo solo de client', () => {
    render(<UsersSection {...baseProps} callerIsDev={false} />);
    expect(within(row('tec@x.com')).getByRole('combobox')).toBeInTheDocument();
    // Los clientes viven en user_profiles: su rol no se cambia aquí (chip de solo lectura con motivo).
    expect(within(row('cli@x.com')).queryByRole('combobox')).toBeNull();
    expect(
      row('cli@x.com').querySelector('[title="Los clientes se gestionan desde Authentication: su rol no se cambia aquí"]'),
    ).not.toBeNull();
    expect(within(row('cli@x.com')).getByRole('button', { name: 'Cambiar correo' })).toBeInTheDocument();
    expect(within(row('tec@x.com')).queryByRole('button', { name: 'Cambiar correo' })).toBeNull();
  });

  it('cada cuenta muestra su rol de la plataforma (no el rol de acceso): Técnico, Recursos Humanos, Supervisor…', () => {
    render(<UsersSection {...baseProps} currentUserId="devme" callerIsDev />);
    expect(within(row('tec@x.com')).getByRole('combobox')).toHaveTextContent('Técnico');
    expect(within(row('adm2@x.com')).getByRole('combobox')).toHaveTextContent('Recursos Humanos');
    expect(within(row('me@x.com')).getByRole('combobox')).toHaveTextContent('Supervisor');
    expect(row('cli@x.com')).toHaveTextContent('Cliente');
  });

  it('gerencia: cambiar el rol de otra cuenta de gerencia es un solo paso (sin sub-rol aparte)', () => {
    const onRoleChange = vi.fn();
    render(<UsersSection {...baseProps} onRoleChange={onRoleChange} callerIsDev={false} />);
    expect(within(row('adm2@x.com')).getAllByRole('combobox')).toHaveLength(1);
    fireEvent.click(within(row('adm2@x.com')).getByRole('combobox'));
    fireEvent.click(screen.getByRole('option', { name: 'Calidad' }));
    expect(onRoleChange).toHaveBeenCalledTimes(1);
    expect(onRoleChange).toHaveBeenCalledWith('adm2', 'quality');
    expect(within(row('adm2@x.com')).queryByRole('button', { name: /Guardar|Save/ })).toBeNull();
  });

  it('un técnico pasa a cualquier rol por puesto directamente (Planner palas, HSE…)', () => {
    const onRoleChange = vi.fn();
    render(<UsersSection {...baseProps} onRoleChange={onRoleChange} callerIsDev={false} />);
    fireEvent.click(within(row('tec@x.com')).getByRole('combobox'));
    fireEvent.click(screen.getByRole('option', { name: 'Planner palas' }));
    expect(onRoleChange).toHaveBeenCalledWith('tec', 'planner_palas');
  });

  it('gerencia: las cuentas dev (y el Master) no se tocan: sin menú de rol', () => {
    render(<UsersSection {...baseProps} callerIsDev={false} />);
    for (const email of ['dev2@x.com', 'enrique.hernandez@bo.vindgroup.com.mx']) {
      expect(within(row(email)).queryByRole('combobox')).toBeNull();
    }
    expect(row('dev2@x.com').querySelector('[title="Solo un dev puede modificar cuentas dev"]')).not.toBeNull();
  });

  it('gerencia: su propia fila no cambia de rol', () => {
    render(<UsersSection {...baseProps} callerIsDev={false} />);
    expect(within(row('me@x.com')).queryByRole('combobox')).toBeNull();
    expect(row('me@x.com').querySelector('[title="No puedes cambiar tu propio rol"]')).not.toBeNull();
  });

  it('dev no Master: sigue pudiendo cambiar el rol de otra cuenta dev', () => {
    render(<UsersSection {...baseProps} currentUserId="devme" callerIsDev />);
    expect(within(row('dev2@x.com')).getByRole('combobox')).toBeInTheDocument();
  });

  it('el menú ofrece los roles por puesto: nunca «Master Dev», «Desarrollador» ni «Cliente» a quien no es el Master', () => {
    render(<UsersSection {...baseProps} callerIsDev={false} />);
    fireEvent.click(within(row('tec@x.com')).getByRole('combobox'));
    const labels = optionNames();
    expect(labels).toHaveLength(14);
    expect(labels).toEqual(expect.arrayContaining(['Técnico', 'Auxiliar de reparación de palas', 'Supervisor', 'Planner palas', 'Planner mantenimiento', 'Coordinador palas', 'Gestor comercial', 'Gestor documental', 'Calidad', 'HSE', 'Recursos Humanos',
      'Dirección general', 'Almacén', 'Auxiliar de seguridad']));
    for (const no of ['Master Dev', 'Desarrollador', 'Cliente']) expect(labels).not.toContain(no);
  });

  it('un dev que no es Master tampoco ve «Desarrollador» (solo el Master lo asigna)', () => {
    render(<UsersSection {...baseProps} currentUserId="devme" callerIsDev />);
    fireEvent.click(within(row('tec@x.com')).getByRole('combobox'));
    expect(optionNames()).not.toContain('Desarrollador');
  });

  it('el Master sí ve «Desarrollador», pero nunca «Master Dev»', () => {
    render(<UsersSection {...baseProps} currentUserId="master" isMaster callerIsDev />);
    fireEvent.click(within(row('tec@x.com')).getByRole('combobox'));
    expect(optionNames()).toContain('Desarrollador');
    expect(optionNames()).not.toContain('Master Dev');
  });
});

describe('Cuenta del DEV master', () => {
  it('se llama «Master Dev» y nadie cambia su rol, ni él mismo', () => {
    const { unmount } = render(<UsersSection {...baseProps} currentUserId="devme" callerIsDev />);
    expect(row('enrique.hernandez@bo.vindgroup.com.mx')).toHaveTextContent('Master Dev');
    expect(within(row('enrique.hernandez@bo.vindgroup.com.mx')).queryByRole('combobox')).toBeNull();
    unmount();
    render(<UsersSection {...baseProps} currentUserId="master" isMaster callerIsDev />);
    expect(within(row('enrique.hernandez@bo.vindgroup.com.mx')).queryByRole('combobox')).toBeNull();
  });

  it('las demás cuentas dev se llaman «Desarrollador»', () => {
    render(<UsersSection {...baseProps} currentUserId="devme" callerIsDev />);
    expect(within(row('dev2@x.com')).getByRole('combobox')).toHaveTextContent(/^Desarrollador$/);
  });
});

describe('Eliminar: solo Master Dev y RH', () => {
  const del = (email) => within(row(email)).queryByRole('button', { name: new RegExp(`Eliminar: ${email}`) });

  it('sin permiso (dev no Master, gerencia que no es RH): no aparece el botón en ninguna fila', () => {
    render(<UsersSection {...baseProps} currentUserId="devme" callerIsDev />);
    expect(screen.queryAllByRole('button', { name: /^Eliminar/ })).toHaveLength(0);
  });

  it('RH: elimina técnicos, gerencia y clientes, pero no su propia cuenta, ni cuentas dev, ni al Master', () => {
    const onDelete = vi.fn();
    render(<UsersSection {...baseProps} callerIsDev={false} canDelete onDelete={onDelete} />);
    for (const email of ['adm2@x.com', 'tec@x.com', 'cli@x.com']) expect(del(email)).toBeInTheDocument();
    for (const email of ['me@x.com', 'dev2@x.com', 'enrique.hernandez@bo.vindgroup.com.mx']) expect(del(email)).toBeNull();
    fireEvent.click(del('tec@x.com'));
    expect(onDelete).toHaveBeenCalledWith(expect.objectContaining({ id: 'tec', email: 'tec@x.com' }));
  });

  it('Master Dev: también elimina cuentas dev, pero nunca la suya', () => {
    render(<UsersSection {...baseProps} currentUserId="master" isMaster canDelete onDelete={vi.fn()} />);
    expect(del('dev2@x.com')).toBeInTheDocument();
    expect(del('enrique.hernandez@bo.vindgroup.com.mx')).toBeNull();
  });
});

describe('filas por rol fino', () => {
  it('una cuenta del personal que la base marca como cliente se trata como cliente (correo sí, rol no)', () => {
    render(<UsersSection {...baseProps} users={[...users, mk('ex', 'ex@x.com', 'client')]} callerIsDev />);
    expect(within(row('ex@x.com')).queryByRole('combobox')).toBeNull();
    expect(within(row('ex@x.com')).getByRole('button', { name: 'Cambiar correo' })).toBeInTheDocument();
  });

  it('una cuenta de personal sin rol (role_key null) muestra «—» y se le puede asignar uno', () => {
    render(<UsersSection {...baseProps} users={[...users, mk('nuevo', 'nuevo@x.com', null)]} callerIsDev />);
    expect(within(row('nuevo@x.com')).getByRole('combobox')).toHaveTextContent('—');
  });
});
