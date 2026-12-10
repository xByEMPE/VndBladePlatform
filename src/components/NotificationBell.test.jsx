import React from 'react';
import { describe, it, expect, vi, beforeEach } from 'vitest';
import { render, screen, fireEvent, waitFor, within } from '@testing-library/react';
import { MemoryRouter, useLocation } from 'react-router-dom';
import '@/i18n/i18n';
import NotificationBell from './NotificationBell';

const mocks = vi.hoisted(() => ({ repo: { list: vi.fn(), unreadCount: vi.fn(), markRead: vi.fn(), markAllRead: vi.fn() } }));
vi.mock('@/data/repositories/notificationsRepository', () => ({ getNotificationsRepository: () => mocks.repo }));

const ago = (ms) => new Date(Date.now() - ms).toISOString();
const note = (over = {}) => ({
  id: 'n1', kind: 'ticket', title: 'Nuevo ticket: No abre el menú', body: 'ana@vindgroup.com reportó un problema.',
  link: '/ti/tickets/t1', createdAt: ago(2 * 3_600_000), readAt: null, ...over,
});
const Where = () => <p data-testid="where">{useLocation().pathname}</p>;
const renderBell = () => render(<MemoryRouter><NotificationBell /><Where /></MemoryRouter>);
const bell = () => screen.getByRole('button', { name: /^Notificaciones/ });

beforeEach(() => {
  mocks.repo.list.mockReset().mockResolvedValue([note(), note({ id: 'n2', title: 'Tu ticket cambió de estado', readAt: ago(1000), link: null })]);
  mocks.repo.unreadCount.mockReset().mockResolvedValue(1);
  mocks.repo.markRead.mockReset().mockResolvedValue();
  mocks.repo.markAllRead.mockReset().mockResolvedValue(1);
});

describe('NotificationBell', () => {
  it('muestra el contador de no leídas y lo anuncia en su nombre accesible', async () => {
    renderBell();
    expect(await screen.findByRole('button', { name: 'Notificaciones: 1 sin leer' })).toBeInTheDocument();
    expect(screen.getByText('1')).toBeInTheDocument();
  });

  it('sin avisos sin leer no hay contador', async () => {
    mocks.repo.unreadCount.mockResolvedValue(0);
    renderBell();
    await waitFor(() => expect(mocks.repo.unreadCount).toHaveBeenCalled());
    expect(bell()).toHaveAccessibleName('Notificaciones');
    expect(screen.queryByText('0')).toBeNull();
  });

  it('muestra 9+ cuando hay más de nueve', async () => {
    mocks.repo.unreadCount.mockResolvedValue(14);
    renderBell();
    expect(await screen.findByText('9+')).toBeInTheDocument();
  });

  it('al abrir lista los avisos con título, texto y antigüedad; los sin leer lo dicen con texto', async () => {
    renderBell();
    fireEvent.click(await screen.findByRole('button', { name: /sin leer/ }));
    const list = await screen.findByRole('list', { name: 'Notificaciones' });
    const first = within(list).getByText('Nuevo ticket: No abre el menú').closest('li');
    expect(first).toHaveTextContent('ana@vindgroup.com reportó un problema.');
    expect(first).toHaveTextContent('Sin leer');
    expect(first).toHaveTextContent(/hace 2 h/);
    expect(within(list).getByText('Tu ticket cambió de estado').closest('li')).not.toHaveTextContent('Sin leer');
  });

  it('abrir un aviso lo marca leído, baja el contador y navega a su enlace', async () => {
    renderBell();
    fireEvent.click(await screen.findByRole('button', { name: /sin leer/ }));
    fireEvent.click(await screen.findByText('Nuevo ticket: No abre el menú'));
    await waitFor(() => expect(mocks.repo.markRead).toHaveBeenCalledWith('n1'));
    expect(screen.getByTestId('where')).toHaveTextContent('/ti/tickets/t1');
    await waitFor(() => expect(bell()).toHaveAccessibleName('Notificaciones'));
  });

  it('un aviso ya leído y sin enlace no vuelve a marcar ni navega', async () => {
    renderBell();
    fireEvent.click(await screen.findByRole('button', { name: /sin leer/ }));
    fireEvent.click(await screen.findByText('Tu ticket cambió de estado'));
    expect(mocks.repo.markRead).not.toHaveBeenCalled();
    expect(screen.getByTestId('where')).toHaveTextContent('/');
  });

  it('«Marcar todo como leído» llama al repo y deja el contador en cero', async () => {
    renderBell();
    fireEvent.click(await screen.findByRole('button', { name: /sin leer/ }));
    fireEvent.click(await screen.findByRole('button', { name: 'Marcar todo como leído' }));
    await waitFor(() => expect(mocks.repo.markAllRead).toHaveBeenCalledTimes(1));
    await waitFor(() => expect(bell()).toHaveAccessibleName('Notificaciones'));
    expect(screen.getByRole('button', { name: 'Marcar todo como leído' })).toBeDisabled();
  });

  it('sin notificaciones dice «No tienes notificaciones.»', async () => {
    mocks.repo.list.mockResolvedValue([]);
    mocks.repo.unreadCount.mockResolvedValue(0);
    renderBell();
    fireEvent.click(await screen.findByRole('button', { name: 'Notificaciones' }));
    expect(await screen.findByText('No tienes notificaciones.')).toBeInTheDocument();
  });

  it('si falla la consulta muestra un aviso con Reintentar que vuelve a pedir', async () => {
    mocks.repo.list.mockRejectedValueOnce(new Error('permission denied'));
    renderBell();
    fireEvent.click(await screen.findByRole('button', { name: 'Notificaciones' }));
    expect(await screen.findByRole('alert')).toHaveTextContent('No se pudieron cargar las notificaciones.');
    fireEvent.click(screen.getByRole('button', { name: 'Reintentar' }));
    expect(await screen.findByText('Nuevo ticket: No abre el menú')).toBeInTheDocument();
  });
});
