import React, { useMemo, useState } from 'react';
import { Link, useLocation, useNavigate } from 'react-router-dom';
import { ArrowLeft, LifeBuoy } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import { toast } from '@/components/ui/use-toast';
import { usePermissions } from '@/contexts/PermissionsContext';
import { getTicketsRepository, folioLabel } from '@/data/repositories/ticketsRepository';
import { readFileAsAttachment } from '@/lib/ticketFiles';
import PageHeader from '@/components/layout/PageHeader';
import BentoCard from '@/components/ui/BentoCard';
import OfflineBanner from '@/components/feedback/OfflineBanner';
import AttachmentPicker from '@/components/support/AttachmentPicker';
import { Field } from '@/components/projects/formKit';
import { BTN_PRIMARY, BTN_SECONDARY, FOCUS_RING, INPUT } from '@/lib/classes';
import { cn } from '@/lib/utils';
import { getVisibleHubs } from '@/config/navigation';
import { useRolePermissions } from '@/hooks/useRolePermissions';
import { areaForRoute, buildAreaOptions } from '@/lib/supportAreas';
import { USERS_PERMISSIONS } from '@/lib/permissions/catalog';

const TITLE_MAX = 200;
const DESCRIPTION_MAX = 5000;

/**
 * Formulario del Portal de soporte (`/soporte/nuevo`): título, qué pasó, en qué parte del sistema ocurrió y archivos adjuntos.
 * Si se llega desde otra pantalla (`state.from`), propone esa parte del sistema y guarda la ruta para TI.
 */
const SupportNewTicketPage = () => {
  useTranslation();
  const navigate = useNavigate();
  const location = useLocation();
  const { effectiveRoleKey, permissions, legacyRole, can } = usePermissions();
  const { registries, registriesLoading } = useRolePermissions();
  const from = typeof location.state?.from === 'string' ? location.state.from : null;

  const [title, setTitle] = useState('');
  const [description, setDescription] = useState('');
  // Solo las partes del sistema que este rol ve en su menú (más las comunes a todos)
  const options = useMemo(
    () =>
      buildAreaOptions(
        getVisibleHubs({ permissions, legacyRole, roleKey: effectiveRoleKey, registryIds: registriesLoading ? [] : registries }),
        // «Gestión de usuarios» solo para quien la puede abrir (RH y TI, RN-PER-04)
        { canManageUsers: can(USERS_PERMISSIONS), translate: tx },
      ),
    [permissions, legacyRole, effectiveRoleKey, registries, registriesLoading, can],
  );
  const [area, setArea] = useState(() => (from ? areaForRoute(from, options) : ''));
  const [files, setFiles] = useState([]);
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);

  const submit = async (e) => {
    e.preventDefault();
    if (busy) return;
    if (title.trim().length < 3) return setError(tx('Escribe un título de al menos 3 caracteres.'));
    if (description.trim().length < 3) return setError(tx('Cuéntanos qué pasó.'));
    if (!area) return setError(tx('Elige en qué parte del sistema ocurrió.'));
    setError('');
    setBusy(true);
    try {
      const attachments = await Promise.all(files.map(readFileAsAttachment));
      const res = await getTicketsRepository().createTicket({
        title, description, module: area, route: from, role: effectiveRoleKey, attachments,
      });
      toast({ title: tx('Recibimos tu reporte'), description: tx('Tu folio es {{folio}}.', { folio: folioLabel(res.folio) }) });
      if (res.attachmentError) {
        toast({
          title: tx('Tu reporte se creó, pero no se pudieron adjuntar los archivos'),
          description: tx('Ábrelo y vuelve a adjuntarlos en una respuesta.'),
          variant: 'destructive',
        });
      }
      navigate(`/soporte/${res.id}`, { replace: true });
    } catch (err) {
      setError(err?.message || tx('No se pudo enviar el reporte. Intenta de nuevo.'));
      setBusy(false);
    }
  };

  return (
    <div className="flex flex-col gap-5 p-4 sm:p-6 lg:p-8">
      <OfflineBanner />
      <Link to="/soporte" className={cn('inline-flex items-center gap-1.5 text-sm text-ink-muted hover:text-ink', FOCUS_RING)}>
        <ArrowLeft size={14} aria-hidden="true" />
        {tx('Volver al Portal de soporte')}
      </Link>
      <PageHeader
        overline={tx('Soporte')}
        icon={<LifeBuoy />}
        title={tx('Reportar un problema')}
        subtitle={tx('Cuéntanos lo básico; TI te responderá aquí mismo.')}
      />
      <BentoCard flat className="max-w-3xl p-5">
        <form onSubmit={submit} noValidate className="flex flex-col gap-4">
          <Field id="support-title" label={tx('Título')} required hint={tx('Resume el problema en una línea.')}>
            <input
              id="support-title"
              type="text"
              value={title}
              maxLength={TITLE_MAX}
              onChange={(e) => setTitle(e.target.value)}
              required
              className={INPUT}
            />
          </Field>
          <Field id="support-area" label={tx('¿En qué parte del sistema ocurrió?')} required>
            <select id="support-area" value={area} onChange={(e) => setArea(e.target.value)} required className={INPUT}>
              <option value="">{tx('Elige una opción')}</option>
              {options.top.map((o) => (
                <option key={o.value} value={o.value}>
                  {o.label}
                </option>
              ))}
              {options.groups.map((g) => (
                <optgroup key={g.label} label={g.label}>
                  {g.items.map((o) => (
                    <option key={o.value} value={o.value}>
                      {o.label}
                    </option>
                  ))}
                </optgroup>
              ))}
              {options.bottom.map((o) => (
                <option key={o.value} value={o.value}>
                  {o.label}
                </option>
              ))}
            </select>
          </Field>
          <Field id="support-description" label={tx('¿Qué pasó?')} required hint={tx('Qué intentabas hacer, qué esperabas y qué ocurrió.')}>
            <textarea
              id="support-description"
              rows={6}
              value={description}
              maxLength={DESCRIPTION_MAX}
              onChange={(e) => setDescription(e.target.value)}
              required
              className={cn(INPUT, 'h-auto min-h-[9rem] py-2')}
            />
          </Field>
          <div className="flex flex-col gap-1.5">
            <span className="text-sm font-medium text-ink">{tx('Capturas o archivos')}</span>
            <AttachmentPicker files={files} onChange={setFiles} disabled={busy} id="support-files" />
          </div>
          {error ? (
            <p role="alert" className="rounded-lg border border-error-border bg-error-bg px-3 py-2 text-sm text-error-text">
              {error}
            </p>
          ) : null}
          <div className="flex flex-col-reverse gap-3 border-t border-line-subtle pt-4 sm:flex-row sm:justify-end">
            <Link to="/soporte" className={BTN_SECONDARY}>
              {tx('Cancelar')}
            </Link>
            <button type="submit" disabled={busy} className={BTN_PRIMARY}>
              {busy ? tx('Enviando…') : tx('Enviar reporte')}
            </button>
          </div>
        </form>
      </BentoCard>
    </div>
  );
};

export default SupportNewTicketPage;
