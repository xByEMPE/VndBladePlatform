import React from 'react';
import { describe, it, expect, vi, beforeEach } from 'vitest';
import { render, screen, fireEvent } from '@testing-library/react';
import '@/i18n/i18n';
import RolePreviewSwitcher from './RolePreviewSwitcher';
import ViewAsBar from './ViewAsBar';

const mocks = vi.hoisted(() => ({ ctx: {} }));
vi.mock('@/contexts/PermissionsContext', () => ({ usePermissions: () => mocks.ctx }));

beforeEach(() => {
  mocks.ctx = { canPreview: true, previewRoleKey: null, startPreview: vi.fn(), stopPreview: vi.fn() };
});

describe('RolePreviewSwitcher', () => {
  it('visible solo para ti_lead/ti_dev (canPreview)', () => {
    const { unmount } = render(<RolePreviewSwitcher />);
    expect(screen.getByRole('combobox', { name: /Ver como rol/ })).toBeInTheDocument();
    unmount();
    mocks.ctx = { ...mocks.ctx, canPreview: false };
    render(<RolePreviewSwitcher />);
    expect(screen.queryByRole('combobox')).toBeNull();
  });

  it('ofrece "Mi rol real" y los 14 roles', () => {
    render(<RolePreviewSwitcher />);
    expect(screen.getAllByRole('option')).toHaveLength(15);
  });

  it('elegir un rol inicia la vista previa; elegir "Mi rol real" la termina', () => {
    render(<RolePreviewSwitcher />);
    fireEvent.change(screen.getByRole('combobox'), { target: { value: 'planner_palas' } });
    expect(mocks.ctx.startPreview).toHaveBeenCalledWith('planner_palas');
    fireEvent.change(screen.getByRole('combobox'), { target: { value: '' } });
    expect(mocks.ctx.stopPreview).toHaveBeenCalled();
  });
});

describe('ViewAsBar', () => {
  it('sin vista previa no se muestra', () => {
    const { container } = render(<ViewAsBar />);
    expect(container).toBeEmptyDOMElement();
  });

  it('con vista previa muestra el rol y Salir la termina', () => {
    mocks.ctx = { ...mocks.ctx, previewRoleKey: 'planner_palas' };
    render(<ViewAsBar />);
    expect(screen.getByRole('status')).toHaveTextContent('Viendo como:');
    expect(screen.getByRole('status')).toHaveTextContent('Planner palas');
    fireEvent.click(screen.getByRole('button', { name: 'Salir' }));
    expect(mocks.ctx.stopPreview).toHaveBeenCalled();
  });
});
