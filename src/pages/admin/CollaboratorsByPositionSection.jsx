import React, { useEffect, useMemo, useState } from "react";
import { useTranslation } from "react-i18next";
import { UserCheck } from "lucide-react";
import { tx } from "@/i18n/tx";
import { ROLE_LABELS } from "@/lib/permissions/catalog";
import { BTN_SECONDARY, INPUT } from "@/lib/classes";
import { cn } from "@/lib/utils";
import BentoCard from "@/components/ui/BentoCard";
import EmptyState from "@/components/ui/EmptyState";
import Overline from "@/components/ui/Overline";
import RoleChip from "@/components/ui/RoleChip";
import { chipKindFor } from "@/lib/roleLabel";
import SearchField from "@/components/ui/SearchField";
import { Label } from "@/components/ui/label";
import { TH } from "./adminStyles";

// Color del chip: el de la familia de rol de la base a la que se parece (técnico / gerencia).
const chipRole = (roleKey) => chipKindFor(roleKey, "management");


/**
 * Colaboradores activos SIN cuenta con el rol que les toca por su puesto (tabla `job_position_roles`); quien ya tiene cuenta
 * (se cruza por el correo de trabajo con las cuentas de personal que recibe `accounts`) se gestiona en «Usuarios registrados».
 * Con `onCreateAccess` (RH, DEV master y DEV) cada colaborador sin cuenta y con correo de trabajo trae «Crear acceso»: la
 * cuenta nace con el rol de su puesto y luego el rol se cambia en «Usuarios registrados».
 */
const CollaboratorsByPositionSection = ({ accounts = [], load, onCreateAccess }) => {
  useTranslation(); // re-renderiza al cambiar de idioma
  const [busyId, setBusyId] = useState(null);
  const createFor = async (row) => {
    setBusyId(row.id);
    try {
      await onCreateAccess(row);
    } finally {
      setBusyId(null);
    }
  };
  const [state, setState] = useState({ status: "loading", rows: [] });
  const [search, setSearch] = useState("");
  const [roleFilter, setRoleFilter] = useState("all");

  useEffect(() => {
    let cancelled = false;
    const run = load ?? (() => import("@/data/repositories/collaboratorRolesRepository").then((m) => m.getCollaboratorRolesRepository().listMappedCollaborators()));
    run()
      .then((rows) => !cancelled && setState({ status: "ready", rows }))
      .catch(() => !cancelled && setState({ status: "error", rows: [] }));
    return () => {
      cancelled = true;
    };
  }, [load]);

  const accountByEmail = useMemo(() => {
    const map = new Map();
    accounts.filter((a) => a.kind !== "client" && a.email).forEach((a) => map.set(String(a.email).trim().toLowerCase(), a));
    return map;
  }, [accounts]);

  const rows = useMemo(
    () => state.rows.map((r) => ({ ...r, account: r.email ? accountByEmail.get(r.email) ?? null : null })),
    [state.rows, accountByEmail],
  );

  // Solo los que aún NO tienen cuenta: quien ya la tiene se gestiona en «Usuarios registrados»
  const pending = useMemo(() => rows.filter((r) => !r.account), [rows]);
  const roleKeys = useMemo(() => [...new Set(pending.map((r) => r.roleKey))], [pending]);
  const needle = search.trim().toLowerCase();
  const visible = pending.filter(
    (r) =>
      (roleFilter === "all" || r.roleKey === roleFilter) &&
      (!needle || [r.name, r.email, r.position].some((v) => String(v ?? "").toLowerCase().includes(needle))),
  );

  return (
    <BentoCard as="section" flat aria-labelledby="collab-title">
      <div className="flex flex-wrap items-center justify-between gap-2 border-b border-line-subtle px-5 py-4">
        <Overline as="h2" id="collab-title" className="flex items-center gap-2 text-ink">
          <UserCheck size={14} className="text-info" aria-hidden="true" />
          {tx("Colaboradores por puesto")}
        </Overline>
        {state.status === "ready" ? (
          <p className="text-xs text-ink-muted">
            {tx("{{n}} colaboradores sin cuenta", { n: pending.length })}
          </p>
        ) : null}
      </div>

      <div className="p-4 sm:p-5">
        {state.status === "ready" && state.rows.length === 0 ? (
          <EmptyState>{tx("Aún no hay colaboradores con rol por puesto.")}</EmptyState>
        ) : state.status === "ready" && pending.length === 0 ? (
          <EmptyState>{tx("Todos los colaboradores con rol por puesto ya tienen cuenta.")}</EmptyState>
        ) : (
        <>
        <div className="mb-5 grid grid-cols-1 items-end gap-3 sm:grid-cols-[1fr_220px]">
          <SearchField value={search} onChange={setSearch} label={tx("Buscar colaborador")} placeholder={tx("Buscar por nombre, correo o puesto")} />
          <div>
            <Label htmlFor="collab-role" className="mb-1 block text-xs text-ink-muted">{tx("Rol por puesto")}</Label>
            <select id="collab-role" value={roleFilter} onChange={(e) => setRoleFilter(e.target.value)} className={INPUT}>
              <option value="all">{tx("Todos los roles")}</option>
              {roleKeys.map((k) => (
                <option key={k} value={k}>{tx(ROLE_LABELS[k] ?? k)}</option>
              ))}
            </select>
          </div>
        </div>

        {state.status === "error" ? (
          <p role="alert" className="rounded-lg border border-error-border bg-error-bg px-3 py-2 text-sm text-error-text">
            {tx("No se pudieron cargar los colaboradores.")}
          </p>
        ) : state.status === "loading" ? (
          <p role="status" className="py-6 text-center text-sm text-ink-muted">{tx("Cargando")}</p>
        ) : (
          <div className="overflow-x-auto">
            <table className="min-w-full">
              <thead>
                <tr className="border-b border-line-subtle">
                  <th scope="col" className={`${TH} min-w-[18rem]`}>{tx("Colaborador")}</th>
                  <th scope="col" className={TH}>{tx("Puesto")}</th>
                  <th scope="col" className={TH}>{tx("Rol por puesto")}</th>
                  <th scope="col" className={TH}>{tx("Acceso")}</th>
                </tr>
              </thead>
              <tbody>
                {visible.map((r) => (
                  <tr key={r.id} className="border-b border-line-subtle last:border-0 hover:bg-surface-card/50">
                    <td className="px-4 py-3">
                      <div className="text-sm font-medium text-ink">{r.name}</div>
                      <div className="break-all text-xs text-ink-muted">{r.email ?? "—"}</div>
                    </td>
                    <td className="px-4 py-3 text-sm text-ink">
                      {r.position ?? "—"}
                      {r.company ? <span className="block text-xs text-ink-muted">{r.company}</span> : null}
                    </td>
                    <td className="whitespace-nowrap px-4 py-3">
                      <RoleChip role={chipRole(r.roleKey)} label={tx(ROLE_LABELS[r.roleKey] ?? r.roleKey)} />
                    </td>
                    <td className="whitespace-nowrap px-4 py-3 text-sm">
                      <span className="inline-flex items-center gap-3">
                        <span className="text-ink-muted">{tx("Sin cuenta")}</span>
                        {onCreateAccess && r.email ? (
                          <button
                            type="button"
                            disabled={busyId === r.id}
                            onClick={() => createFor(r)}
                            aria-label={`${tx("Crear acceso")}: ${r.name}`}
                            className={cn(BTN_SECONDARY, "!h-8 px-3 text-xs")}
                          >
                            {busyId === r.id ? tx("Creando…") : tx("Crear acceso")}
                          </button>
                        ) : null}
                        {onCreateAccess && !r.email ? <span className="text-xs text-status-alert">{tx("Falta el correo de trabajo")}</span> : null}
                      </span>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
            {visible.length === 0 ? <EmptyState>{tx("Ningún colaborador coincide con los filtros.")}</EmptyState> : null}
          </div>
        )}
        </>
        )}
      </div>
    </BentoCard>
  );
};

export default CollaboratorsByPositionSection;
