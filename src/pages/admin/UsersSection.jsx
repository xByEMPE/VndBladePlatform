import { tx, dateLocale } from "@/i18n/tx";
import React, { useId, useState } from "react";
import { useTranslation } from "react-i18next";
import { Label } from "@/components/ui/label";
import { Users, Lock, Trash2, Mail } from "lucide-react";
import { cn } from "@/lib/utils";
import { BTN_ICON_DANGER, BTN_ICON_INFO, BTN_PRIMARY, BTN_SECONDARY } from "@/lib/classes";
import { SUB_ROLE_VALUES, getSubRoleName } from "@/lib/roleLabel";
import BentoCard from "@/components/ui/BentoCard";
import EmptyState from "@/components/ui/EmptyState";
import Overline from "@/components/ui/Overline";
import SearchField from "@/components/ui/SearchField";
import RoleChip from "@/components/ui/RoleChip";
import { isMasterDevEmail } from "@/lib/masterDev";
import RoleMenu from "./RoleMenu";
import { TH } from "./adminStyles";

// Etiquetas en español de cada rol (la vista no muestra los slugs técnicos dev/admin/…).
const ROLE_ES = { dev: "DEV", management: "Gerencia", technician: "Técnico", client: "Cliente" };

/**
 * Gestión de usuarios: filtros + tabla con cambio de rol (activar/desactivar cuentas ya no existe).
 * Presentacional: la carga de datos y las mutaciones viven en AdminPage.
 *
 * Asignar «Gerencia» es un flujo de dos pasos: elegir el rol NO lo confirma; aparece el selector de sub-rol
 * (obligatorio, sin preselección) y un solo «Guardar» envía rol y sub-rol juntos. Gerencia y dev asignan
 * Gerencia + sub-rol, Técnico y Cliente; solo el Master Dev asigna «Desarrollador». Gerencia no toca cuentas
 * dev y nadie (salvo el Master) cambia su propio rol (la base también lo exige).
 */
const UsersSection = ({
  users,
  searchTerm,
  onSearchChange,
  filterRole,
  onFilterRoleChange,
  currentUserId,
  isMaster,
  onRoleChange,
  onChangeEmail,
  callerIsDev = true, // false = gerencia: asigna gerencia + sub-rol, técnico y cliente, pero no toca cuentas dev
  canDelete = false, // true SOLO para el Master Dev y gerencia RH (la base lo vuelve a validar)
  onDelete, // (user) => abre la doble confirmación
}) => {
  const { t } = useTranslation("common");
  const hintId = useId();
  // Paso 2 de «Gerencia»: usuario al que se le está asignando y sub-rol elegido (null hasta que lo elija).
  const [pending, setPending] = useState(null);
  const roleName = (role) => t(`roles.${role}`, { defaultValue: ROLE_ES[role] ?? role });
  // La cuenta del Master Dev se llama «DEV master»; el resto de cuentas dev, «DEV».
  const userRoleName = (user) => (user.role === "dev" && isMasterDevEmail(user.email) ? tx("DEV master") : roleName(user.role));
  // Filtro: todos + los 4 roles (incluye "Desarrollador": filtrar no es asignar)
  const filterOptions = [
    { value: "all", label: t("admin.userManagement.allRoles") },
    { value: "dev", label: roleName("dev") },
    { value: "management", label: roleName("management") },
    { value: "technician", label: roleName("technician") },
    { value: "client", label: roleName("client") },
  ];
  // Cambiar rol solo existe DENTRO del personal interno (staff_members): los clientes viven en user_profiles
  // y no se convierten en personal (ni al revés) desde aquí; la base también lo exige.
  const roleOptions = [
    ...(isMaster ? [{ value: "dev", label: roleName("dev") }] : []),
    { value: "management", label: roleName("management") },
    { value: "technician", label: roleName("technician") },
  ];
  const subRoleOptions = SUB_ROLE_VALUES.map((value) => ({ value, label: getSubRoleName(value) }));
  const confirmPending = () => {
    if (!pending?.subRole) return;
    onRoleChange(pending.userId, "management", pending.subRole);
    setPending(null);
  };
  return (
    <BentoCard as="section" flat aria-labelledby="users-title">
      <div className="border-b border-line-subtle px-5 py-4">
        <Overline as="h2" id="users-title" className="flex items-center gap-2 text-ink">
          <Users size={14} className="text-info" aria-hidden="true" />
          {t("admin.userManagement.title")}
        </Overline>
      </div>

      <div className="p-4 sm:p-5">
        {/* Filtros */}
        <div className="mb-5 grid grid-cols-1 items-end gap-3 sm:grid-cols-[1fr_220px]">
          <SearchField
            value={searchTerm}
            onChange={onSearchChange}
            label={t("admin.userManagement.searchPlaceholder")}
            placeholder={t("admin.userManagement.searchPlaceholder")}
          />
          <div>
            <Label htmlFor="role-filter" className="mb-1 block text-xs text-ink-muted">
              {t("admin.userManagement.filterByRole")}
            </Label>
            <RoleMenu
              id="role-filter"
              value={filterRole}
              currentLabel={filterRole === "all" ? t("admin.userManagement.allRoles") : roleName(filterRole)}
              ariaLabel={t("admin.userManagement.filterByRole")}
              options={filterOptions}
              onChange={onFilterRoleChange}
              className="h-10 w-full justify-between rounded-md px-3 text-sm"
            />
          </div>
        </div>

        {/* Tabla de usuarios */}
        <div className="overflow-x-auto">
          <table className="min-w-full">
            <thead>
              <tr className="border-b border-line-subtle">
                <th className={`${TH} w-[38%] min-w-[20rem]`}>{t("admin.userManagement.table.user")}</th>
                <th className={TH}>{t("admin.userManagement.table.role")}</th>
                <th className={TH}>{t("admin.userManagement.table.created")}</th>
                <th className={`${TH} text-right`}>{t("admin.userManagement.table.actions")}</th>
              </tr>
            </thead>
            <tbody>
              {users.map((user) => {
                // Fila del Master Dev: solo él puede modificarla. Los demás no cambian su propio rol.
                const protectedRow = isMasterDevEmail(user.email) && !isMaster;
                const isDevRow = user.role === "dev";
                // Gerencia (no dev) tampoco cambia el rol de cuentas dev.
                const devLocked = isDevRow && !callerIsDev;
                const isClientRow = user.role === "client";
                const roleLocked =
                  isClientRow || protectedRow || (user.id === currentUserId && !isMaster) || devLocked;
                const lockReason = isClientRow
                  ? tx("Los clientes se gestionan desde Authentication: su rol no se cambia aquí")
                  : protectedRow
                    ? tx("Usuario protegido: solo el Master Dev puede modificarlo")
                    : devLocked
                      ? tx("Solo un dev puede modificar cuentas dev")
                      : tx("No puedes cambiar tu propio rol");
                return (
                <tr key={user.id} className="group/row border-b border-line-subtle transition-colors last:border-0 hover:bg-surface-card/50">
                  <td className="min-w-[20rem] px-4 py-3.5">
                    <div className="flex flex-col">
                      <div className="break-all text-sm font-medium text-ink">{user.email}</div>
                      {user.full_name && <div className="text-sm text-ink-muted">{user.full_name}</div>}
                    </div>
                  </td>
                  <td className="whitespace-nowrap px-4 py-3.5">
                    {pending?.userId === user.id ? (
                      // Paso 2 de «Gerencia»: sub-rol obligatorio y un solo Guardar (rol + sub-rol juntos)
                      <div className="flex flex-wrap items-center gap-2">
                        <RoleChip role="management" label={roleName("management")} />
                        <RoleMenu
                          value={pending.subRole ?? ""}
                          currentLabel={pending.subRole ? getSubRoleName(pending.subRole) : tx("Selecciona un sub-rol")}
                          ariaLabel={`${tx("Sub-rol")}: ${user.email}`}
                          options={subRoleOptions}
                          onChange={(subRole) => setPending({ userId: user.id, subRole })}
                        />
                        <button
                          type="button"
                          onClick={confirmPending}
                          disabled={!pending.subRole}
                          aria-describedby={pending.subRole ? undefined : hintId}
                          className={cn(BTN_PRIMARY, "h-9 px-3 text-xs sm:h-9")}
                        >
                          {tx("Guardar")}
                        </button>
                        <button
                          type="button"
                          onClick={() => setPending(null)}
                          className={cn(BTN_SECONDARY, "h-9 px-3 text-xs sm:h-9")}
                        >
                          {tx("Cancelar")}
                        </button>
                        {!pending.subRole && (
                          <span id={hintId} className="sr-only">
                            {tx("Selecciona un sub-rol para continuar")}
                          </span>
                        )}
                      </div>
                    ) : roleLocked ? (
                      // Solo lectura: chip en español (+ sub-rol) + candado (tooltip con el motivo)
                      <span className="inline-flex items-center gap-1.5" title={lockReason}>
                        {user.role === "management" && user.sub_role ? (
                          // Gerencia con sub-rol: un solo chip dorado con el sub-rol (el rol se lee por el color)
                          <RoleChip role="management" label={getSubRoleName(user.sub_role)} />
                        ) : (
                          <RoleChip role={user.role} label={userRoleName(user)} />
                        )}
                        <Lock className="h-3 w-3 text-ink-muted" aria-hidden="true" />
                      </span>
                    ) : user.role === "management" && user.sub_role ? (
                      // Gerencia con sub-rol: un solo chip dorado con el sub-rol. Su menú ofrece los sub-roles de
                      // Gerencia (guardan rol + sub-rol de inmediato) y los demás roles (sin sub-rol).
                      <RoleMenu
                        value={`sub:${user.sub_role}`}
                        chipRole="management"
                        currentLabel={getSubRoleName(user.sub_role)}
                        ariaLabel={`${t("admin.userManagement.table.role")}: ${user.email}`}
                        options={[
                          ...SUB_ROLE_VALUES.map((value) => ({
                            value: `sub:${value}`,
                            role: "management",
                            label: getSubRoleName(value),
                          })),
                          ...roleOptions.filter((o) => o.value !== "management"),
                        ]}
                        onChange={(next) =>
                          next.startsWith("sub:")
                            ? onRoleChange(user.id, "management", next.slice(4))
                            : onRoleChange(user.id, next, null)
                        }
                      />
                    ) : (
                      // Editable: chip con menú propio (tema oscuro). 'dev' solo se ofrece al Master Dev;
                      // «Gerencia» abre el paso 2 (sub-rol) en vez de guardar.
                      <RoleMenu
                        value={user.role}
                        currentLabel={userRoleName(user)}
                        ariaLabel={`${t("admin.userManagement.table.role")}: ${user.email}`}
                        options={roleOptions}
                        onChange={(next) =>
                          next === "management"
                            ? setPending({ userId: user.id, subRole: null })
                            : onRoleChange(user.id, next, null)
                        }
                      />
                    )}
                  </td>
                  <td className="whitespace-nowrap px-4 py-3.5 text-sm tabular-nums text-ink-muted">
                    {new Date(user.created_at).toLocaleDateString(dateLocale(), { day: "2-digit", month: "2-digit", year: "numeric" })}
                  </td>
                  <td className="whitespace-nowrap px-4 py-3.5 text-right">
                    <div className="flex items-center justify-end gap-2">
                      {/* Cambiar correo (asistido por dev): SOLO cuentas client. technician, admin y dev
                          gestionan su correo desde /profile (y la base también lo exige). */}
                      {user.role === "client" && (
                        <button
                          type="button"
                          onClick={() => onChangeEmail(user)}
                          aria-label={tx("Cambiar correo")}
                          title={tx("Cambiar correo")}
                          className={BTN_ICON_INFO}
                        >
                          <Mail className="h-4 w-4" aria-hidden="true" />
                        </button>
                      )}
                      {/* Eliminar: solo Master Dev y RH. Nunca la propia cuenta ni la del Master; cuentas dev solo
                          las elimina el Master. */}
                      {canDelete &&
                        user.id !== currentUserId &&
                        !isMasterDevEmail(user.email) &&
                        (!isDevRow || isMaster) && (
                          <button
                            type="button"
                            onClick={() => onDelete?.(user)}
                            aria-label={`${tx("Eliminar")}: ${user.email}`}
                            title={tx("Eliminar")}
                            className={BTN_ICON_DANGER}
                          >
                            <Trash2 className="h-4 w-4" aria-hidden="true" />
                          </button>
                        )}
                    </div>
                  </td>
                </tr>
                );
              })}
            </tbody>
          </table>

          {users.length === 0 && <EmptyState>{t("admin.userManagement.noUsersFound")}</EmptyState>}
        </div>
      </div>
    </BentoCard>
  );
};

export default UsersSection;
