import React from 'react';
import { describe, it, expect, vi } from 'vitest';
import { render, screen, within, fireEvent } from '@testing-library/react';
import '@/i18n/i18n';
import { canAccessPath } from '@/lib/utils';
import UsersSection from './UsersSection';

const mk = (id, email, role, is_active = true, sub_role = null) => ({ id, email, full_name: id, role, sub_role, is_active, created_at: '2026-01-15T12:00:00Z' });
const users = [
  mk('me', 'me@x.com', 'management', true, 'administrative'),
  mk('adm2', 'adm2@x.com', 'management', true, 'hr'),
  mk('tec', 'tec@x.com', 'technician'),
  mk('cli', 'cli@x.com', 'client'),
  mk('dev2', 'dev2@x.com', 'dev'),
  mk('master', 'enrique.hernandez@bo.vindgroup.com.mx', 'dev'),
];
const baseProps = {
  users, searchTerm: '', onSearchChange: () => {}, filterRole: 'all', onFilterRoleChange: () => {},
  currentUserId: 'me', isMaster: false, onRoleChange: vi.fn(), onChangeEmail: vi.fn(),
};
const row = (email) => screen.getByText(email).closest('tr');
const GERENCIA = /Gerencia|Management/;

describe('Configuración: gerencia gestiona como un dev no Master, sin tocar cuentas dev', () => {
  it('gerencia: cambia el rol del personal (technician) pero NO el de un cliente; correo solo de client', () => {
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

  it('gerencia: en otra cuenta de gerencia cambia el sub-rol (guarda rol + sub-rol) y también el rol', () => {
    const onRoleChange = vi.fn();
    render(<UsersSection {...baseProps} onRoleChange={onRoleChange} callerIsDev={false} />);
    const combos = within(row('adm2@x.com')).getAllByRole('combobox');
    expect(combos).toHaveLength(1); // un solo chip: muestra el sub-rol y su menú trae sub-roles y roles
    expect(combos[0]).toHaveTextContent(/^(RH|HR)$/);
    fireEvent.click(combos[0]);
    fireEvent.click(screen.getByRole('option', { name: /Calidad|Quality/ }));
    expect(onRoleChange).toHaveBeenCalledWith('adm2', 'management', 'quality');
    fireEvent.click(within(row('adm2@x.com')).getByRole('combobox'));
    fireEvent.click(screen.getByRole('option', { name: /Técnico|Technician/ }));
    expect(onRoleChange).toHaveBeenCalledWith('adm2', 'technician', null);
  });

  it('gerencia: asigna «Gerencia» a un técnico en dos pasos (sub-rol obligatorio)', () => {
    const onRoleChange = vi.fn();
    render(<UsersSection {...baseProps} onRoleChange={onRoleChange} callerIsDev={false} />);
    fireEvent.click(within(row('tec@x.com')).getByRole('combobox'));
    fireEvent.click(screen.getByRole('option', { name: GERENCIA }));
    expect(onRoleChange).not.toHaveBeenCalled();
    fireEvent.click(within(row('tec@x.com')).getByRole('combobox', { name: /Sub-rol/ }));
    fireEvent.click(screen.getByRole('option', { name: /RH|HR/ }));
    fireEvent.click(within(row('tec@x.com')).getByRole('button', { name: 'Guardar' }));
    expect(onRoleChange).toHaveBeenCalledWith('tec', 'management', 'hr');
  });

  it('gerencia: las cuentas dev (y el Master) no se tocan: sin menú de rol', () => {
    render(<UsersSection {...baseProps} callerIsDev={false} />);
    for (const email of ['dev2@x.com', 'enrique.hernandez@bo.vindgroup.com.mx']) {
      expect(within(row(email)).queryByRole('combobox')).toBeNull();
    }
    expect(row('dev2@x.com').querySelector('[title="Solo un dev puede modificar cuentas dev"]')).not.toBeNull();
  });

  it('gerencia: su propia fila no cambia de rol ni de sub-rol', () => {
    render(<UsersSection {...baseProps} callerIsDev={false} />);
    expect(within(row('me@x.com')).queryByRole('combobox')).toBeNull();
    expect(row('me@x.com').querySelector('[title="No puedes cambiar tu propio rol"]')).not.toBeNull();
  });

  it('dev no Master: sigue pudiendo cambiar el rol de otra cuenta dev (sin cambios)', () => {
    render(<UsersSection {...baseProps} currentUserId="devme" callerIsDev />);
    expect(within(row('dev2@x.com')).getByRole('combobox')).toBeInTheDocument();
  });

  it('gerencia ofrece solo Gerencia y Técnico: nunca "Desarrollador" ni "Cliente"', () => {
    render(<UsersSection {...baseProps} callerIsDev={false} />);
    fireEvent.click(within(row('tec@x.com')).getByRole('combobox'));
    const labels = screen.getAllByRole('option').map((o) => o.textContent);
    expect(labels).toHaveLength(2);
    expect(labels.some((l) => /Cliente|Client/.test(l))).toBe(false);
    expect(labels.some((l) => GERENCIA.test(l))).toBe(true);
    expect(labels.some((l) => /Desarrollador|Developer/.test(l))).toBe(false);
  });

  it('dev no Master tampoco ve "Desarrollador" (solo el Master lo asigna)', () => {
    render(<UsersSection {...baseProps} currentUserId="devme" callerIsDev />);
    fireEvent.click(within(row('tec@x.com')).getByRole('combobox'));
    const labels = screen.getAllByRole('option').map((o) => o.textContent);
    expect(labels.some((l) => /Desarrollador|Developer/.test(l))).toBe(false);
  });
});

describe('Asignar «Gerencia»: dos pasos, sub-rol obligatorio, un solo guardado', () => {
  const asDev = (onRoleChange) =>
    render(<UsersSection {...baseProps} onRoleChange={onRoleChange} currentUserId="devme" callerIsDev />);
  const chooseGerencia = (email) => {
    fireEvent.click(within(row(email)).getByRole('combobox'));
    fireEvent.click(screen.getByRole('option', { name: GERENCIA }));
  };

  it('elegir Gerencia NO guarda: pide el sub-rol y Guardar queda deshabilitado con su motivo', () => {
    const onRoleChange = vi.fn();
    asDev(onRoleChange);
    chooseGerencia('tec@x.com');
    expect(onRoleChange).not.toHaveBeenCalled();
    const save = within(row('tec@x.com')).getByRole('button', { name: /Guardar|Save/ });
    expect(save).toBeDisabled();
    expect(save).toHaveAttribute('aria-describedby');
    const hint = document.getElementById(save.getAttribute('aria-describedby'));
    expect(hint).toHaveTextContent(/Selecciona un sub-rol para continuar|Select a sub-role to continue/);
    // sin preselección: el selector muestra el texto de ayuda, no un sub-rol
    expect(within(row('tec@x.com')).getByRole('combobox')).toHaveTextContent(/Selecciona un sub-rol|Select a sub-role/);
  });

  it('con sub-rol elegido, Guardar envía rol y sub-rol juntos en una sola llamada', () => {
    const onRoleChange = vi.fn();
    asDev(onRoleChange);
    chooseGerencia('tec@x.com');
    fireEvent.click(within(row('tec@x.com')).getByRole('combobox'));
    expect(screen.getAllByRole('option').map((o) => o.textContent.trim())).toEqual(
      expect.arrayContaining([expect.stringMatching(/Administrativo|Administrative/), expect.stringMatching(/^(RH|HR)$/), expect.stringMatching(/Calidad|Quality/)]),
    );
    fireEvent.click(screen.getByRole('option', { name: /Calidad|Quality/ }));
    const save = within(row('tec@x.com')).getByRole('button', { name: /Guardar|Save/ });
    expect(save).toBeEnabled();
    fireEvent.click(save);
    expect(onRoleChange).toHaveBeenCalledTimes(1);
    expect(onRoleChange).toHaveBeenCalledWith('tec', 'management', 'quality');
    // el paso 2 se cierra
    expect(within(row('tec@x.com')).queryByRole('button', { name: /Guardar|Save/ })).toBeNull();
  });

  it('Cancelar descarta el paso 2 sin guardar nada', () => {
    const onRoleChange = vi.fn();
    asDev(onRoleChange);
    chooseGerencia('tec@x.com');
    fireEvent.click(within(row('tec@x.com')).getByRole('button', { name: /Cancelar|Cancel/ }));
    expect(onRoleChange).not.toHaveBeenCalled();
    expect(within(row('tec@x.com')).queryByRole('button', { name: /Guardar|Save/ })).toBeNull();
    expect(within(row('tec@x.com')).getByRole('combobox')).toBeInTheDocument();
  });

  it('un rol que no es Gerencia se guarda de inmediato y sin sub-rol', () => {
    const onRoleChange = vi.fn();
    asDev(onRoleChange);
    fireEvent.click(within(row('adm2@x.com')).getByRole('combobox'));
    fireEvent.click(screen.getByRole('option', { name: /Técnico|Technician/ }));
    expect(onRoleChange).toHaveBeenCalledWith('adm2', 'technician', null);
  });

  it('dev: en una cuenta de gerencia el chip único muestra el sub-rol y cambiarlo guarda rol + sub-rol', () => {
    const onRoleChange = vi.fn();
    asDev(onRoleChange);
    const combos = within(row('adm2@x.com')).getAllByRole('combobox');
    expect(combos).toHaveLength(1);
    fireEvent.click(combos[0]);
    // el menú lista los sub-roles por su nombre (sin prefijo «Gerencia ·») y los demás roles
    const labels = screen.getAllByRole('option').map((o) => o.textContent.trim());
    expect(labels).toEqual(
      expect.arrayContaining([expect.stringMatching(/^(Calidad|Quality)$/), expect.stringMatching(/Técnico|Technician/)]),
    );
    expect(labels.some((l) => /·/.test(l))).toBe(false);
    fireEvent.click(screen.getByRole('option', { name: /Calidad|Quality/ }));
    expect(onRoleChange).toHaveBeenCalledWith('adm2', 'management', 'quality');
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

describe('rutas de Configuración por rol', () => {
  it('management y dev entran a /settings; technician y client no; la Auditoría sigue solo para dev', () => {
    expect(canAccessPath('management', '/settings')).toBe(true);
    expect(canAccessPath('dev', '/settings')).toBe(true);
    expect(canAccessPath('technician', '/settings')).toBe(false);
    expect(canAccessPath('client', '/settings')).toBe(false);
    expect(canAccessPath('management', '/dev/auditoria')).toBe(false);
    expect(canAccessPath('dev', '/dev/auditoria')).toBe(true);
  });
});
