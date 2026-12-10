import React from 'react';
import { describe, it, expect, vi } from 'vitest';
import { render, screen, fireEvent } from '@testing-library/react';
import '@/i18n/i18n';
import ListTemplate from './ListTemplate';
import DetailTemplate from './DetailTemplate';
import WizardTemplate from './WizardTemplate';
import DashboardTemplate from './DashboardTemplate';
import ReviewQueueTemplate from './ReviewQueueTemplate';
import TreeBrowserTemplate from './TreeBrowserTemplate';

describe('ListTemplate', () => {
  it('renderiza encabezado, banner, filtros y contenido', () => {
    render(
      <ListTemplate header={{ title: 'Proyectos', actions: <button>Nuevo</button> }} banner={<p>aviso</p>} filters={<p>filtros</p>}>
        <p>tabla</p>
      </ListTemplate>,
    );
    expect(screen.getByRole('heading', { level: 1, name: 'Proyectos' })).toBeInTheDocument();
    ['Nuevo', 'aviso', 'filtros', 'tabla'].forEach((t) => expect(screen.getByText(t)).toBeInTheDocument());
  });
});

describe('DetailTemplate', () => {
  const tabs = [{ id: 'info', label: 'Información' }, { id: 'diarios', label: 'Reportes diarios', badge: '2' }];
  const setup = (onTab = () => {}) =>
    render(
      <DetailTemplate header={<h1>PE-0821-26</h1>} stepper={<p>stepper</p>} tabs={tabs} activeTab="info" onTab={onTab} aside={<p>lateral</p>}>
        <p>contenido de info</p>
      </DetailTemplate>,
    );

  it('renderiza encabezado, stepper, panel lateral y el contenido de la pestaña activa', () => {
    setup();
    ['PE-0821-26', 'stepper', 'lateral', 'contenido de info'].forEach((t) => expect(screen.getByText(t)).toBeInTheDocument());
  });

  it('las pestañas son un tablist con la activa seleccionada y badge', () => {
    setup();
    expect(screen.getByRole('tab', { name: /Información/ })).toHaveAttribute('aria-selected', 'true');
    expect(screen.getByRole('tab', { name: /Reportes diarios/ })).toHaveTextContent('2');
  });

  it('cambiar de pestaña llama onTab (clic y flecha derecha)', () => {
    const onTab = vi.fn();
    setup(onTab);
    const info = screen.getByRole('tab', { name: /Información/ });
    info.focus();
    fireEvent.keyDown(info, { key: 'ArrowRight' });
    fireEvent.mouseDown(screen.getByRole('tab', { name: /Reportes diarios/ }));
    expect(onTab).toHaveBeenCalledWith('diarios');
  });
});

describe('WizardTemplate', () => {
  const steps = [{ id: 's1', label: 'Servicio y línea' }, { id: 's2', label: 'Ubicación' }, { id: 's3', label: 'Fechas' }];
  const setup = (over = {}) =>
    render(
      <WizardTemplate
        steps={steps} current="s1" onStep={() => {}} onBack={() => {}} onNext={() => {}}
        summary={<p>resumen</p>} autosave={<p>guardado</p>} {...over}
      >
        <p>paso uno</p>
      </WizardTemplate>,
    );

  it('marca el paso actual con aria-current y muestra resumen y autoguardado', () => {
    setup();
    expect(screen.getByRole('button', { name: /Servicio y línea/ })).toHaveAttribute('aria-current', 'step');
    expect(screen.getByRole('button', { name: /Ubicación/ })).not.toHaveAttribute('aria-current');
    ['paso uno', 'resumen', 'guardado'].forEach((t) => expect(screen.getByText(t)).toBeInTheDocument());
  });

  it('Atrás está deshabilitado en el primer paso y Siguiente llama onNext', () => {
    const onNext = vi.fn();
    setup({ onNext });
    expect(screen.getByRole('button', { name: 'Atrás' })).toBeDisabled();
    fireEvent.click(screen.getByRole('button', { name: 'Siguiente' }));
    expect(onNext).toHaveBeenCalledTimes(1);
  });

  it('en el último paso el botón usa nextLabel y Atrás se habilita', () => {
    setup({ current: 's3', nextLabel: 'Enviar' });
    expect(screen.getByRole('button', { name: 'Atrás' })).toBeEnabled();
    expect(screen.getByRole('button', { name: 'Enviar' })).toBeInTheDocument();
  });
});

describe('DashboardTemplate', () => {
  it('"Requiere tu atención" precede al seguimiento en el DOM', () => {
    render(
      <DashboardTemplate header={{ title: 'Mi panel' }} attention={<p>cola</p>}>
        <p>seguimiento</p>
      </DashboardTemplate>,
    );
    const region = screen.getByRole('region', { name: /Requiere tu atención/ });
    expect(region).toHaveTextContent('cola');
    expect(region.compareDocumentPosition(screen.getByText('seguimiento')) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
  });

  it('sin atención no pinta la región', () => {
    render(<DashboardTemplate header={{ title: 'Mi panel' }}><p>seguimiento</p></DashboardTemplate>);
    expect(screen.queryByRole('region', { name: /Requiere tu atención/ })).toBeNull();
  });
});

describe('ReviewQueueTemplate', () => {
  it('lista a la izquierda, vista previa y acciones a la derecha', () => {
    render(<ReviewQueueTemplate queue={<p>cola</p>} preview={<p>vista previa</p>} actions={<button>Aprobar</button>} />);
    ['cola', 'vista previa', 'Aprobar'].forEach((t) => expect(screen.getByText(t)).toBeInTheDocument());
  });

  it('sin selección muestra el aviso vacío de la vista previa', () => {
    render(<ReviewQueueTemplate queue={<p>cola</p>} preview={null} empty="Elige un elemento" />);
    expect(screen.getByText('Elige un elemento')).toBeInTheDocument();
  });
});

describe('TreeBrowserTemplate', () => {
  it('muestra árbol, migas con aria-current y contenido', () => {
    render(
      <TreeBrowserTemplate tree={<p>arbol</p>} breadcrumbs={['Cliente', '2026', 'WTG-07']}>
        <p>nodo</p>
      </TreeBrowserTemplate>,
    );
    expect(screen.getByText('arbol')).toBeInTheDocument();
    expect(screen.getByRole('navigation', { name: /Ruta/ })).toHaveTextContent('Cliente');
    expect(screen.getByText('WTG-07')).toHaveAttribute('aria-current', 'page');
    expect(screen.getByText('nodo')).toBeInTheDocument();
  });
});
