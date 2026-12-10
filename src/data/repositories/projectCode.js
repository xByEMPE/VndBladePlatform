/**
 * Código de proyecto sugerido `PE-NNNN-AA`: el siguiente número tras el máximo `PE-<n>-<AA>` del año. Es solo una
 * vista previa en el asistente («se asigna al enviar»); los códigos con otro formato o de otro año se ignoran.
 * @param {Array<string|null|undefined>} existingCodes
 * @param {number} year año completo (p. ej. 2026)
 */
export const nextProjectCode = (existingCodes, year) => {
  const yy = String(year % 100).padStart(2, '0');
  const pattern = new RegExp(`^PE-(\\d+)-${yy}$`);
  const max = (existingCodes ?? []).reduce((acc, code) => {
    const match = pattern.exec(String(code ?? ''));
    return match ? Math.max(acc, Number(match[1])) : acc;
  }, 0);
  return `PE-${String(max + 1).padStart(4, '0')}-${yy}`;
};
