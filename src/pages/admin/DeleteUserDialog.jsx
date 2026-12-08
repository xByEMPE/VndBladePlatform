import { tx } from "@/i18n/tx";
import React, { useState, useEffect, useRef } from "react";
import { useTranslation } from "react-i18next";
import { X, Trash2, AlertTriangle } from "lucide-react";
import { BTN_DANGER, BTN_SECONDARY, INPUT } from "@/lib/classes";

/**
 * Eliminar una cuenta con DOBLE confirmación:
 *  1) Aviso: a quién se elimina y qué se borra. «Sí, continuar».
 *  2) Hay que escribir el correo exacto de la persona para habilitar «Eliminar definitivamente».
 * Presentacional: `onConfirm()` lo resuelve la página y devuelve "" si salió bien o el mensaje de error.
 *
 * @param {{
 *   user: { id: string, email: string, full_name?: string, role?: string },
 *   onClose: () => void,
 *   onConfirm: () => Promise<string>,
 * }} props
 */
const DeleteUserDialog = ({ user, onClose, onConfirm }) => {
  useTranslation(); // re-renderiza al cambiar de idioma
  const [step, setStep] = useState(1);
  const [typed, setTyped] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const confirmField = useRef(null);
  const who = user.full_name?.trim() || user.email;
  const matches = typed.trim().toLowerCase() === String(user.email || "").toLowerCase();

  useEffect(() => {
    if (step === 2) confirmField.current?.focus();
  }, [step]);

  useEffect(() => {
    const onKey = (e) => {
      if (e.key === "Escape" && !busy) onClose();
    };
    document.addEventListener("keydown", onKey);
    return () => document.removeEventListener("keydown", onKey);
  }, [busy, onClose]);

  const handleDelete = async (e) => {
    e.preventDefault();
    if (!matches) return;
    setError("");
    try {
      setBusy(true);
      const failure = await onConfirm();
      if (failure) setError(failure);
    } finally {
      setBusy(false);
    }
  };

  return (
    <div
      className="fixed inset-0 z-50 flex items-center justify-center bg-black/70 p-4 backdrop-blur-xs"
      onClick={() => !busy && onClose()}
    >
      <div
        role="alertdialog"
        aria-modal="true"
        aria-labelledby="delete-user-title"
        aria-describedby="delete-user-desc"
        className="flex max-h-[90vh] w-full max-w-lg flex-col overflow-y-auto rounded-xl border border-line-strong bg-surface-panel shadow-2xl"
        onClick={(e) => e.stopPropagation()}
      >
        <div className="flex items-start justify-between gap-4 border-b border-line-subtle px-5 py-4">
          <div>
            <h3 id="delete-user-title" className="flex items-center gap-2 text-base font-semibold text-ink">
              <Trash2 className="h-4 w-4 text-error-text" aria-hidden="true" />
              {tx("Eliminar usuario")}
            </h3>
            <p className="mt-0.5 text-xs text-ink-muted">
              {step === 1 ? tx("Paso 1 de 2") : tx("Paso 2 de 2")}
            </p>
          </div>
          <button
            type="button"
            onClick={onClose}
            disabled={busy}
            aria-label={tx("Cerrar")}
            className="rounded-lg p-1.5 text-ink-muted transition-colors hover:bg-surface-card hover:text-ink disabled:opacity-50"
          >
            <X className="h-5 w-5" />
          </button>
        </div>

        {step === 1 ? (
          <div className="flex flex-col gap-4 p-5">
            <p id="delete-user-desc" className="text-sm text-ink">
              {tx("¿Eliminar la cuenta de {{who}}?", { who })}
            </p>
            <p className="break-all font-mono text-xs text-ink-muted">{user.email}</p>
            <p
              role="status"
              className="flex items-start gap-2 rounded-lg border border-error-border bg-error-bg px-3 py-2 text-xs text-error-text"
            >
              <AlertTriangle className="mt-0.5 h-4 w-4 shrink-0" aria-hidden="true" />
              {tx(
                "Se borran su cuenta de acceso, su ficha y sus asignaciones a proyectos. La bitácora conserva el registro. Esta acción no se puede deshacer.",
              )}
            </p>
            <div className="flex justify-end gap-2">
              <button type="button" onClick={onClose} className={BTN_SECONDARY}>
                {tx("Cancelar")}
              </button>
              <button type="button" onClick={() => setStep(2)} className={BTN_DANGER}>
                {tx("Sí, continuar")}
              </button>
            </div>
          </div>
        ) : (
          <form onSubmit={handleDelete} noValidate className="flex flex-col gap-4 p-5">
            <p id="delete-user-desc" className="text-sm text-ink">
              {tx("Para confirmar, escribe el correo de la persona:")}
            </p>
            <p className="break-all font-mono text-xs text-ink-muted">{user.email}</p>
            <div>
              <label htmlFor="delete-user-confirm" className="mb-1 block text-xs text-ink-muted">
                {tx("Correo de confirmación")}
              </label>
              <input
                id="delete-user-confirm"
                ref={confirmField}
                type="email"
                value={typed}
                onChange={(e) => setTyped(e.target.value)}
                autoComplete="off"
                className={INPUT}
              />
            </div>

            {error && (
              <p role="alert" className="rounded-lg border border-error-border bg-error-bg px-3 py-2 text-xs text-error-text">
                {error}
              </p>
            )}

            <div className="flex justify-end gap-2">
              <button type="button" onClick={() => setStep(1)} disabled={busy} className={BTN_SECONDARY}>
                {tx("Volver")}
              </button>
              <button type="submit" disabled={!matches || busy} className={BTN_DANGER}>
                {busy ? tx("Eliminando...") : tx("Eliminar definitivamente")}
              </button>
            </div>
          </form>
        )}
      </div>
    </div>
  );
};

export default DeleteUserDialog;
