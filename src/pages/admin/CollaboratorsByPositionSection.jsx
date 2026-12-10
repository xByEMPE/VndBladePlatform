import React, { useEffect, useMemo, useState } from "react";
import { useTranslation } from "react-i18next";
import { UserCheck } from "lucide-react";
import { tx } from "@/i18n/tx";
import { ROLE_LABELS } from "@/lib/permissions/catalog";
import { getSubRoleName } from "@/lib/roleLabel";
import { INPUT } from "@/lib/classes";
import BentoCard from "@/components/ui/BentoCard";
import EmptyState from "@/components/ui/EmptyState";
import Overline from "@/components/ui/Overline";
import RoleChip from "@/components/ui/RoleChip";
import SearchField from "@/components/ui/SearchField";
import { Label } from "@/components/ui/label";
import { isMasterDevEmail } from "@/lib/masterDev";
import { TH } from "./adminStyles";

// Color del chip: el de la familia de rol de la base a la que se parece (técnico / gerencia).
const CHIP_BY_KEY = { repairer: "technician", auxiliar: "technician" };
const chipRole = (roleKey) => CHIP_BY_KEY[roleKey] ?? "management";

/** Cómo se llama hoy la cuenta de una persona (el rol que guarda la base): «DEV master», «DEV», sub-rol de gerencia, técnico… */
export const accountRoleLabel = (account) => {
  if (!account) return "";
  if (account.role === "dev") return isMasterDevEmail(account.email) ? tx("DEV master") : tx("DEV");
  if (account.role === "management") return account.sub_role ? getSubRoleName(account.sub_role) : tx("Gerencia");
  if (account.role === "technician") return tx("Técnico");
  return tx("Cliente");
};

/**
 * Colaboradores activos con el rol que les toca por su puesto (tabla `job_position_roles`), y si ya tienen cuenta
 * (se cruza por el correo de trabajo con las cuentas de personal que recibe `accounts`). Solo lectura: el rol por
 * puesto es el objetivo; la cuenta conserva el rol que hoy guarda la base hasta que se alinee.
 */
const CollaboratorsByPositionSection = ({ accounts = [], load }) => {
  useTranslation(); // re-renderiza al cambiar de idioma
  const [state, setState] = useState({ status: "loading", rows: [] });
  const [search, setSearch] = useState("");
  const [roleFilter, setRoleFilter] = useState("all");
  const [accountFilter, setAccountFilter] = useState("all");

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

  const roleKeys = useMemo(() => [...new Set(state.rows.map((r) => r.roleKey))], [state.rows]);
  const needle = search.trim().toLowerCase();
  const visible = rows.filter(
    (r) =>
      (roleFilter === "all" || r.roleKey === roleFilter) &&
      (accountFilter === "all" || (accountFilter === "with" ? r.account : !r.account)) &&
      (!needle || [r.name, r.email, r.position].some((v) => String(v ?? "").toLowerCase().includes(needle))),
  );
  const withAccount = rows.filter((r) => r.account).length;

  return (
    <BentoCard as="section" flat aria-labelledby="collab-title">
      <div className="flex flex-wrap items-center justify-between gap-2 border-b border-line-subtle px-5 py-4">
        <Overline as="h2" id="collab-title" className="flex items-center gap-2 text-ink">
          <UserCheck size={14} className="text-info" aria-hidden="true" />
          {tx("Colaboradores por puesto")}
        </Overline>
        {state.status === "ready" ? (
          <p className="text-xs text-ink-muted">
            {tx("{{total}} colaboradores · {{con}} con cuenta", { total: rows.length, con: withAccount })}
          </p>
        ) : null}
      </div>

      <div className="p-4 sm:p-5">
        {state.status === "ready" && state.rows.length === 0 ? (
          <EmptyState>{tx("Aún no hay colaboradores con rol por puesto.")}</EmptyState>
        ) : (
        <>
        <div className="mb-5 grid grid-cols-1 items-end gap-3 sm:grid-cols-[1fr_220px_180px]">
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
          <div>
            <Label htmlFor="collab-account" className="mb-1 block text-xs text-ink-muted">{tx("Cuenta")}</Label>
            <select id="collab-account" value={accountFilter} onChange={(e) => setAccountFilter(e.target.value)} className={INPUT}>
              <option value="all">{tx("Todas")}</option>
              <option value="with">{tx("Con cuenta")}</option>
              <option value="without">{tx("Sin cuenta")}</option>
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
                  <th scope="col" className={TH}>{tx("Cuenta")}</th>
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
                      {r.account ? (
                        <span className="text-ink">{tx("Con cuenta")} · <span className="text-ink-muted">{accountRoleLabel(r.account)}</span></span>
                      ) : (
                        <span className="text-ink-muted">{tx("Sin cuenta")}</span>
                      )}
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
