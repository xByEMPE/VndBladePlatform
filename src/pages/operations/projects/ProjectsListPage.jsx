import React, { useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { FolderKanban, Plus } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import { supabase } from '@/lib/supabase';
import { usePermissions } from '@/contexts/PermissionsContext';
import { getProjectsRepository } from '@/data/repositories/projectsRepository';
import ListTemplate from '@/components/templates/ListTemplate';
import FilterBar from '@/components/ui/FilterBar';
import Pill from '@/components/ui/Pill';
import OfflineBanner from '@/components/feedback/OfflineBanner';
import { BTN_PRIMARY } from '@/lib/classes';
import ProjectGroup from './ProjectGroup';
import { LINE_LOCK, OWN_ROLES, ROLE_BANNERS } from './projectView';

const LINES = ['Todas', 'Palas', 'Mantenimiento'];
const DEBOUNCE_MS = 300;

/**
 * Lista de Proyectos (Operaciones): grupos Activos → Planeados → Concluidos con datos reales de la base. La línea es
 * fija para planners y supervisor; el comercial solo ve Planeados; reparador/auxiliar, solo sus proyectos; sin
 * `projects:write` se marca «Solo lectura» y no hay «Nuevo proyecto».
 */
const ProjectsListPage = () => {
  useTranslation();
  const { effectiveRoleKey, can } = usePermissions();
  const lock = LINE_LOCK[effectiveRoleKey];
  const own = OWN_ROLES.includes(effectiveRoleKey);
  const canWrite = can('projects:write');

  const [searchInput, setSearchInput] = useState('');
  const [search, setSearch] = useState('');
  const [chosenLine, setChosenLine] = useState('Todas');
  const [collapsed, setCollapsed] = useState({});
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(25);
  const [summary, setSummary] = useState(null);
  // undefined = todavía consultando el correo del usuario (solo importa para reparador/auxiliar)
  const [ownerEmail, setOwnerEmail] = useState(undefined);

  const line = lock || chosenLine;

  useEffect(() => {
    const id = setTimeout(() => {
      setSearch(searchInput.trim());
      setPage(1);
    }, DEBOUNCE_MS);
    return () => clearTimeout(id);
  }, [searchInput]);

  useEffect(() => {
    let cancelled = false;
    getProjectsRepository()
      .countProjects()
      .then((s) => !cancelled && setSummary(s))
      .catch(() => {});
    return () => {
      cancelled = true;
    };
  }, []);

  useEffect(() => {
    if (!own) return undefined;
    let cancelled = false;
    supabase.auth
      .getUser()
      .then(({ data }) => !cancelled && setOwnerEmail(data?.user?.email ?? ''))
      .catch(() => !cancelled && setOwnerEmail(''));
    return () => {
      cancelled = true;
    };
  }, [own]);

  const groups = effectiveRoleKey === 'comercial' ? ['planeados'] : ['activos', 'planeados', 'concluidos'];
  const banner = ROLE_BANNERS[effectiveRoleKey];
  const subtitle = summary?.total
    ? tx('{{total}} proyectos de {{from}} a {{to}}', { total: summary.total, from: summary.fromYear ?? '—', to: summary.toYear ?? '—' })
    : undefined;

  return (
    <ListTemplate
      header={{
        overline: tx('Operaciones'),
        icon: <FolderKanban />,
        title: tx('Proyectos'),
        subtitle,
        actions: (
          <>
            {!canWrite ? (
              <Pill bordered className="border-line-medium uppercase tracking-wider text-ink-muted">
                {tx('Solo lectura')}
              </Pill>
            ) : null}
            {canWrite ? (
              <Link to="/operaciones/proyectos/nuevo" className={BTN_PRIMARY}>
                <Plus size={16} aria-hidden="true" />
                {tx('Nuevo proyecto')}
              </Link>
            ) : null}
          </>
        ),
      }}
      banner={
        <>
          <OfflineBanner />
          {banner ? (
            <p className="rounded-lg border border-line-subtle bg-surface-card px-4 py-2.5 text-sm text-ink-muted">{tx(banner)}</p>
          ) : null}
        </>
      }
      filters={
        <FilterBar
          search={{ value: searchInput, onChange: setSearchInput, label: tx('Buscar proyecto'), placeholder: tx('Buscar por código, nombre o parque') }}
          segments={[
            {
              label: tx('Línea'),
              value: line,
              onChange: (v) => {
                setChosenLine(v);
                setPage(1);
              },
              options: LINES.map((l) => ({ value: l, label: tx(l), disabled: Boolean(lock) && l !== lock })),
            },
          ]}
        />
      }
    >
      {groups.map((group) => (
        <ProjectGroup
          key={group}
          group={group}
          line={line === 'Todas' ? undefined : line}
          search={search}
          ownerEmail={own ? ownerEmail || undefined : undefined}
          enabled={!own || ownerEmail !== undefined}
          own={own}
          collapsed={Boolean(collapsed[group])}
          onToggle={() => setCollapsed((c) => ({ ...c, [group]: !c[group] }))}
          page={page}
          pageSize={group === 'concluidos' ? pageSize : 100}
          onPage={setPage}
          onPageSize={(n) => {
            setPageSize(n);
            setPage(1);
          }}
        />
      ))}
    </ListTemplate>
  );
};

export default ProjectsListPage;
