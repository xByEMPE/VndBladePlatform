// Cola local de reportes de problema: si crear el ticket falla (sin red, base caída), el reporte se guarda en este
// equipo y se reenvía después. Nunca lanza: sin localStorage simplemente no hay cola.

export const PROBLEM_QUEUE_KEY = 'vnd-problem-reports';

const read = () => {
  try {
    const list = JSON.parse(localStorage.getItem(PROBLEM_QUEUE_KEY) || '[]');
    return Array.isArray(list) ? list.filter((r) => r && typeof r.message === 'string') : [];
  } catch {
    return [];
  }
};

const write = (list) => {
  try {
    localStorage.setItem(PROBLEM_QUEUE_KEY, JSON.stringify(list));
    return true;
  } catch {
    return false;
  }
};

/** Agrega un reporte a la cola; devuelve false si no se pudo guardar. */
export const queueProblemReport = (report) => write([...read(), report]);

let flushing = false;

/**
 * Reenvía los reportes guardados con `send({ message, route, role })`. Los que fallan se conservan; los enviados
 * salen de la cola. Una sola ejecución a la vez. Devuelve cuántos se enviaron.
 */
export const flushProblemReports = async (send) => {
  if (flushing) return 0;
  const pending = read();
  if (pending.length === 0) return 0;
  flushing = true;
  try {
    const failed = [];
    let sent = 0;
    for (const report of pending) {
      try {
        await send({ message: report.message, route: report.route ?? null, role: report.role ?? null });
        sent += 1;
      } catch {
        failed.push(report);
      }
    }
    write(failed);
    return sent;
  } finally {
    flushing = false;
  }
};
