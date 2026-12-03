import { tx } from "@/i18n/tx";
import React, { useState, useEffect, useRef } from "react";
import { useTranslation } from "react-i18next";
import { UserPlus, ChevronDown } from "lucide-react";
import { BTN_PRIMARY, BTN_SECONDARY, INPUT } from "@/lib/classes";
import { SUB_ROLE_VALUES, getSubRoleName } from "@/lib/roleLabel";
import { FOCUS } from "@/components/projects/formKit";
import BentoCard from "@/components/ui/BentoCard";
import RoleMenu from "./RoleMenu";

export const STAFF_ROLES = ["dev", "management", "technician"];
const EMAIL_RE = /^[^@\s]+@[^@\s]+\.[^@\s]+$/;
// Misma regla que la base (register_staff_member) y que InvitePage.
export const isStrongPassword = (p) =>
  p.length >= 8 && /[A-Z]/.test(p) && /[a-z]/.test(p) && /[^A-Za-z0-9]/.test(p);
// Literales fijos para que tx() los encuentre (la guardia de idiomas no admite claves dinámicas).
export const staffRoleLabel = (role) =>
  ({ dev: tx("Desarrollador"), management: tx("Gerencia"), technician: tx("Técnico") })[role] ?? role;

/**
 * Validación del alta de personal. Devuelve el primer mensaje de error o "" si todo está bien.
 * @param {{ fullName: string, email: string, role: string, subRole: string|null, password?: string, confirmPassword?: string }} values
 */
export const validateStaffForm = ({ fullName, email, role, subRole, password = "", confirmPassword = "" }) => {
  const name = fullName.trim();
  if (name.length < 2 || name.length > 120) return tx("Escribe el nombre completo (2 a 120 caracteres).");
  const mail = email.trim();
  if (mail.length > 254 || !EMAIL_RE.test(mail)) return tx("Escribe un correo válido.");
  if (!STAFF_ROLES.includes(role)) return tx("Elige un rol.");
  if (role === "management" && !SUB_ROLE_VALUES.includes(subRole)) return tx("Gerencia requiere un sub-rol.");
  if (!isStrongPassword(password)) {
    return tx("La contraseña inicial debe tener al menos 8 caracteres, una mayúscula, una minúscula y un carácter especial.");
  }
  if (password !== confirmPassword) return tx("Las contraseñas no coinciden.");
  return "";
};

const EMPTY = { fullName: "", email: "", role: "", subRole: null, password: "", confirmPassword: "" };

/**
 * «Registrar Usuario» como tarjeta plegable (mismo patrón que «Nuevo Proyecto» en ProjectsPage):
 * cabecera con ícono dorado, título, descripción y chevron; al abrirla se despliega el formulario de alta de
 * personal interno (Nombre, Correo, Rol + sub-rol si es Gerencia y contraseña inicial).
 * Presentacional: `onSubmit(values)` lo resuelve la página y devuelve "" si salió bien (la tarjeta se limpia y se
 * pliega) o el mensaje de error a mostrar.
 *
 * @param {{
 *   allowDev: boolean,
 *   onSubmit: (values: { fullName: string, email: string, role: string, subRole: string|null, password: string }) => Promise<string>,
 * }} props
 */
const RegisterStaffPanel = ({ allowDev, onSubmit }) => {
  useTranslation(); // re-renderiza al cambiar de idioma
  const [open, setOpen] = useState(false);
  const [form, setForm] = useState(EMPTY);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const firstField = useRef(null);
  const set = (key) => (value) => setForm((f) => ({ ...f, [key]: value }));

  useEffect(() => {
    if (open) firstField.current?.focus();
  }, [open]);

  const roleOptions = STAFF_ROLES.filter((r) => r !== "dev" || allowDev).map((value) => ({
    value,
    label: staffRoleLabel(value),
  }));
  const subRoleOptions = SUB_ROLE_VALUES.map((value) => ({ value, label: getSubRoleName(value) }));

  const handleRole = (next) => setForm((f) => ({ ...f, role: next, subRole: next === "management" ? f.subRole : null }));

  const reset = () => {
    setForm(EMPTY);
    setError("");
  };

  const handleCancel = () => {
    reset();
    setOpen(false);
  };

  const handleSubmit = async (e) => {
    e.preventDefault();
    const { confirmPassword, ...rest } = form;
    const values = { ...rest, subRole: rest.role === "management" ? rest.subRole : null };
    const message = validateStaffForm({ ...values, confirmPassword });
    if (message) return setError(message);
    setError("");
    try {
      setBusy(true);
      const failure = await onSubmit(values);
      if (failure) setError(failure);
      else handleCancel(); // éxito: limpia la contraseña de la memoria del formulario y pliega
    } finally {
      setBusy(false);
    }
  };

  return (
    <BentoCard as="section" flat aria-labelledby="register-staff-title">
      <button
        type="button"
        onClick={() => setOpen((o) => !o)}
        aria-expanded={open}
        aria-controls="register-staff-panel"
        className={`flex w-full items-center justify-between gap-3 px-4 py-4 text-left sm:px-5 ${FOCUS} focus-visible:ring-inset focus-visible:ring-offset-0`}
      >
        <span className="flex min-w-0 items-center gap-3">
          <span
            aria-hidden="true"
            className="flex h-10 w-10 shrink-0 items-center justify-center rounded-md border border-brand/30 bg-brand/10 text-brand"
          >
            <UserPlus size={20} />
          </span>
          <span className="min-w-0">
            <span id="register-staff-title" className="block text-base font-semibold text-ink">
              {tx("Registrar Usuario")}
            </span>
            <span className="block text-xs text-ink-muted">
              {tx("Da de alta al personal interno con su rol y una contraseña inicial.")}
            </span>
          </span>
        </span>
        <ChevronDown
          size={20}
          aria-hidden="true"
          className={`shrink-0 text-ink-muted transition-transform ${open ? "rotate-180" : ""}`}
        />
      </button>

      {open && (
        <form
          id="register-staff-panel"
          onSubmit={handleSubmit}
          noValidate
          className="space-y-4 border-t border-line-subtle p-4 sm:p-5"
        >
          <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
            <div>
              <label htmlFor="staff-name" className="mb-1 block text-xs text-ink-muted">
                {tx("Nombre")}
              </label>
              <input
                id="staff-name"
                ref={firstField}
                type="text"
                value={form.fullName}
                onChange={(e) => set("fullName")(e.target.value)}
                maxLength={120}
                autoComplete="off"
                className={INPUT}
              />
            </div>
            <div>
              <label htmlFor="staff-email" className="mb-1 block text-xs text-ink-muted">
                {tx("Correo")}
              </label>
              <input
                id="staff-email"
                type="email"
                value={form.email}
                onChange={(e) => set("email")(e.target.value)}
                maxLength={254}
                autoComplete="off"
                className={INPUT}
              />
            </div>
            <div>
              <span className="mb-1 block text-xs text-ink-muted">{tx("Rol")}</span>
              <RoleMenu
                id="staff-role"
                value={form.role}
                currentLabel={form.role ? staffRoleLabel(form.role) : tx("Selecciona un rol")}
                ariaLabel={tx("Rol")}
                options={roleOptions}
                onChange={handleRole}
                className="h-10 w-full justify-between rounded-md px-3 text-sm"
              />
            </div>
            {form.role === "management" && (
              <div>
                <span className="mb-1 block text-xs text-ink-muted">{tx("Sub-rol")}</span>
                <RoleMenu
                  id="staff-subrole"
                  value={form.subRole ?? ""}
                  currentLabel={form.subRole ? getSubRoleName(form.subRole) : tx("Selecciona un sub-rol")}
                  ariaLabel={tx("Sub-rol")}
                  options={subRoleOptions}
                  onChange={set("subRole")}
                  className="h-10 w-full justify-between rounded-md px-3 text-sm"
                />
              </div>
            )}
          </div>

          {/* Contraseñas en su propia fila: no se recorren cuando aparece u oculta el sub-rol */}
          <div className="grid grid-cols-1 gap-3 sm:grid-cols-2">
            <div>
              <label htmlFor="staff-password" className="mb-1 block text-xs text-ink-muted">
                {tx("Contraseña inicial")}
              </label>
              <input
                id="staff-password"
                type="password"
                value={form.password}
                onChange={(e) => set("password")(e.target.value)}
                autoComplete="new-password"
                className={INPUT}
              />
            </div>
            <div>
              <label htmlFor="staff-password-confirm" className="mb-1 block text-xs text-ink-muted">
                {tx("Confirmar contraseña")}
              </label>
              <input
                id="staff-password-confirm"
                type="password"
                value={form.confirmPassword}
                onChange={(e) => set("confirmPassword")(e.target.value)}
                autoComplete="new-password"
                className={INPUT}
              />
            </div>
          </div>

          <p className="text-xs text-ink-muted">
            {tx(
              "La cuenta queda activa al registrarla. Comparte la contraseña inicial con la persona; podrá cambiarla desde su Perfil.",
            )}
          </p>

          {error && (
            <p role="alert" className="rounded-lg border border-error-border bg-error-bg px-3 py-2 text-xs text-error-text">
              {error}
            </p>
          )}

          <div className="flex justify-end gap-2">
            <button type="button" onClick={handleCancel} disabled={busy} className={BTN_SECONDARY}>
              {tx("Cancelar")}
            </button>
            <button type="submit" disabled={busy} className={BTN_PRIMARY}>
              {busy ? tx("Guardando...") : tx("Registrar")}
            </button>
          </div>
        </form>
      )}
    </BentoCard>
  );
};

export default RegisterStaffPanel;
