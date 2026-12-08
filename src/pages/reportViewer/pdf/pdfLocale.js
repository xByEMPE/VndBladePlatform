import { tx } from "@/i18n/tx";

/**
 * Idioma y formato de fechas del PDF.
 * Cada página del PDF recibe `t` (i18n.getFixedT del idioma elegido), que conserva su idioma en `t.lng`.
 * Así las fechas siguen el idioma del reporte y no el de la interfaz.
 */

/** Mensaje que el visor (en el iframe oculto del Portal) envía a la página padre si hubo notas sin traducir. */
export const UNTRANSLATED_NOTES_MESSAGE = "vind:report-pdf-untranslated-notes";

/**
 * Aviso neutro (sin variante de error ni detalle) para cuando hubo notas sin traducir. Lo ven también
 * los clientes, por eso es solo el título: esas notas se muestran en su idioma original.
 */
export const untranslatedNotesToast = () => ({
  title: tx("Algunas notas se muestran en su idioma original"),
});

/** Código de idioma del PDF ("es" | "en") a partir de su función de traducción. */
export const pdfLang = (t) => String(t?.lng || "es").toLowerCase().split("-")[0];

/** Locale de fechas del PDF: "en-US" en inglés, "es-MX" en español. */
export const pdfDateLocale = (t) => (pdfLang(t) === "en" ? "en-US" : "es-MX");

/**
 * ¿La nota debía traducirse y volvió igual que el original? Ocurre cuando el Space de LibreTranslate
 * no responde (las notas se escriben en español, así que solo se traducen si el PDF no es en español).
 * Notas muy cortas o sin letras (cifras, siglas) pueden coincidir en ambos idiomas y no cuentan.
 */
export const isNoteUntranslated = (original, translated, lang) => {
  if (String(lang || "es").toLowerCase().split("-")[0] === "es") return false;
  const norm = (s) => String(s ?? "").trim().toLowerCase().replace(/\s+/g, " ");
  const letters = (String(original ?? "").match(/\p{L}/gu) || []).length;
  return letters >= 4 && norm(original) === norm(translated);
};

/**
 * Fecha dd/mm/aaaa (es) o mm/dd/yyyy (en) en el idioma del PDF.
 * `utc: true` evita que una fecha sin hora se corra de día por la zona horaria.
 */
export const formatPdfDate = (value, t, { utc = false } = {}) =>
  new Date(value).toLocaleDateString(pdfDateLocale(t), {
    ...(utc ? { timeZone: "UTC" } : {}),
    day: "2-digit",
    month: "2-digit",
    year: "numeric",
  });
