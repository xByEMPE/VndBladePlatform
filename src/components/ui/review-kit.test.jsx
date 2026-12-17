import React from 'react';
import { describe, it, expect, vi } from 'vitest';
import { render, screen, fireEvent } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import '@/i18n/i18n';
import AttentionQueue from './AttentionQueue';
import ApprovalBar from './ApprovalBar';
import RejectReasonDialog from './RejectReasonDialog';

const wrap = (ui) => render(<MemoryRouter>{ui}</MemoryRouter>);

describe('AttentionQueue', () => {
  const items = [
    { id: 'a', title: 'PE-0821-26 · Equipo Palas 2', subtitle: 'Falta el diario de ayer', age: 'hoy', priority: 'high', action: { label: 'Abrir', to: '/operaciones/proyectos' } },
    { id: 'b', title: 'PE-0818-26', action: { label: 'Revisar', onClick: vi.fn() } },
  ];

  it('muestra título, conteo y cada elemento con su antigüedad', () => {
    wrap(<AttentionQueue title="Diarios pendientes" items={items} />);
    expect(screen.getByRole('heading', { name: /Diarios pendientes/ })).toHaveTextContent('2');
    expect(screen.getByText('PE-0821-26 · Equipo Palas 2')).toBeInTheDocument();
    expect(screen.getByText('hoy')).toBeInTheDocument();
  });

  it('prioridad alta incluye texto accesible (no solo color)', () => {
    wrap(<AttentionQueue title="Pendientes" items={items} />);
    expect(screen.getByText('Prioridad alta')).toBeInTheDocument();
  });

  it('la acción con `to` es un enlace y la de onClick un botón que se dispara', () => {
    wrap(<AttentionQueue title="Pendientes" items={items} />);
    expect(screen.getByRole('link', { name: 'Abrir' })).toHaveAttribute('href', '/operaciones/proyectos');
    fireEvent.click(screen.getByRole('button', { name: 'Revisar' }));
    expect(items[1].action.onClick).toHaveBeenCalled();
  });

  it('vacío muestra empty', () => {
    wrap(<AttentionQueue title="Pendientes" items={[]} empty={<p>Nada pendiente</p>} />);
    expect(screen.getByText('Nada pendiente')).toBeInTheDocument();
  });
});

describe('ApprovalBar', () => {
  it('Aprobar y Rechazar llaman a sus callbacks', () => {
    const onApprove = vi.fn();
    const onReject = vi.fn();
    render(<ApprovalBar onApprove={onApprove} onReject={onReject} />);
    fireEvent.click(screen.getByRole('button', { name: 'Aprobar' }));
    fireEvent.click(screen.getByRole('button', { name: 'Rechazar' }));
    expect(onApprove).toHaveBeenCalledTimes(1);
    expect(onReject).toHaveBeenCalledTimes(1);
  });

  it('disabled deshabilita ambos', () => {
    render(<ApprovalBar onApprove={() => {}} onReject={() => {}} disabled />);
    expect(screen.getByRole('button', { name: 'Aprobar' })).toBeDisabled();
    expect(screen.getByRole('button', { name: 'Rechazar' })).toBeDisabled();
  });
});

describe('RejectReasonDialog', () => {
  const open = (onConfirm = vi.fn(), onOpenChange = vi.fn()) => {
    render(<RejectReasonDialog open onOpenChange={onOpenChange} onConfirm={onConfirm} />);
    return { onConfirm, onOpenChange };
  };

  it('motivo vacío no confirma y avisa por role=alert', () => {
    const { onConfirm } = open();
    fireEvent.click(screen.getByRole('button', { name: 'Rechazar' }));
    expect(screen.getByRole('alert')).toHaveTextContent(/motivo/i);
    expect(onConfirm).not.toHaveBeenCalled();
  });

  it('motivo de 4 caracteres no confirma', () => {
    const { onConfirm } = open();
    fireEvent.change(screen.getByRole('textbox'), { target: { value: 'nada' } });
    fireEvent.click(screen.getByRole('button', { name: 'Rechazar' }));
    expect(onConfirm).not.toHaveBeenCalled();
  });

  it('confirma con el motivo recortado y cierra', () => {
    const { onConfirm, onOpenChange } = open();
    fireEvent.change(screen.getByRole('textbox'), { target: { value: '  Falta evidencia del cliente  ' } });
    fireEvent.click(screen.getByRole('button', { name: 'Rechazar' }));
    expect(onConfirm).toHaveBeenCalledWith('Falta evidencia del cliente');
    expect(onOpenChange).toHaveBeenCalledWith(false);
  });

  it('el error se limpia al escribir', () => {
    open();
    fireEvent.click(screen.getByRole('button', { name: 'Rechazar' }));
    fireEvent.change(screen.getByRole('textbox'), { target: { value: 'otro motivo' } });
    expect(screen.queryByRole('alert')).toBeNull();
  });
});
