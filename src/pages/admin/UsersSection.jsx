import { tx, dateLocale } from "@/i18n/tx";
import React from "react";
import { useTranslation } from "react-i18next";
import { Label } from "@/components/ui/label";
import { Users, Lock, Trash2, Mail } from "lucide-react";
import { BTN_ICON_DANGER, BTN_ICON_INFO } from "@/lib/classes";
import { ROLE_KEYS, ROLE_LABELS } from "@/lib/permissions/catalog";
import { grantableRoles } from "@/lib/permissions/grantable";
import BentoCard from "@/components/ui/BentoCard";
import EmptyState from "@/components/ui/EmptyState";
import Overline from "@/components/ui/Overline";
import SearchField from "@/components/ui/SearchField";
import RoleChip from "@/components/ui/RoleChip";
import { chipKindFor } from "@/lib/roleLabel";
import { isMasterDevEmail } from "@/lib/masterDev";
import RoleMenu from "./RoleMenu";
import { TH } from "./adminStyles";

// Color del chip de cada rol de la plataforma: DEV, técnico o gerencia (todo lo demás).

/**
 * Gestión de usuarios: filtros + tabla con cambio de rol (activar/desactivar cuentas ya no existe).
 * Presentacional: la carga de datos y las mutaciones viven en AdminPage.
 *
 * El rol es el de la plataforma (DEV master, DEV, Técnico, HSE, Planner…): se elige en el menú de cada fila. Solo el DEV
 * master asigna «Desarrollador»; nadie asigna «Master Dev» ni toca la cuenta del Master; gerencia no toca cuentas dev y nadie
 * (salvo el Master) cambia su propio rol (la base también lo exige).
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
  // Rol de la plataforma de una cuenta: el rol fino del personal («Master Dev», «Técnico», «HSE»…) o «client».
  const keyOf = (user) => (user.role === "client" ? "client" : user.role_key);
  const keyLabel = (key) => (key === "client" ? tx("Cliente") : tx(ROLE_LABELS[key] ?? key ?? "—"));
  // Color del chip: la familia de rol a la que se parece (DEV, técnico, cliente o gerencia)
  const chipFor = (key) => chipKindFor(key, "management");
  // Filtro: todos + todos los roles de la plataforma (filtrar no es asignar)
  const filterOptions = [
    { value: "all", label: t("admin.userManagement.allRoles") },
    ...ROLE_KEYS.map((key) => ({ value: key, label: keyLabel(key), role: chipFor(key) })),
  ];
  // Cambiar rol solo existe DENTRO del personal interno (staff_members): los clientes viven en user_profiles
  // y no se convierten en personal (ni al revés) desde aquí; la base también lo exige.
  const roleOptions = grantableRoles(isMaster).map((key) => ({ value: key, label: keyLabel(key), role: chipFor(key) }));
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
              currentLabel={filterRole === "all" ? t("admin.userManagement.allRoles") : keyLabel(filterRole)}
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
                // La cuenta del Master Dev nunca cambia de rol (ni él mismo): es el «Master Dev».
                const protectedRow = isMasterDevEmail(user.email);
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
                    {roleLocked ? (
                      // Solo lectura: chip con el rol de la plataforma + candado (tooltip con el motivo)
                      <span className="inline-flex items-center gap-1.5" title={lockReason}>
                        <RoleChip role={chipFor(keyOf(user))} label={keyLabel(keyOf(user))} />
                        <Lock className="h-3 w-3 text-ink-muted" aria-hidden="true" />
                      </span>
                    ) : (
                      // Editable: chip con menú propio con los roles de la plataforma. «Desarrollador» solo lo da el DEV master.
                      <RoleMenu
                        value={keyOf(user)}
                        chipRole={chipFor(keyOf(user))}
                        currentLabel={keyLabel(keyOf(user))}
                        ariaLabel={`${t("admin.userManagement.table.role")}: ${user.email}`}
                        options={roleOptions}
                        onChange={(next) => onRoleChange(user.id, next)}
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
