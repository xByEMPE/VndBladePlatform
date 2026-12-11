// Etiquetas y colores de severidad y estado de los tickets (el color nunca va solo: siempre hay texto).
export const SEVERITIES = Object.freeze(['baja', 'media', 'alta', 'urgente']);
export const STATUSES = Object.freeze(['abierto', 'en_proceso', 'esperando_usuario', 'resuelto', 'cerrado']);

export const SEVERITY_LABEL = Object.freeze({ baja: 'Baja', media: 'Media', alta: 'Alta', urgente: 'Urgente' });
// Vista de TI
export const STATUS_LABEL = Object.freeze({
  abierto: 'Abierto', en_proceso: 'En proceso', esperando_usuario: 'Esperando al usuario', resuelto: 'Resuelto', cerrado: 'Cerrado',
});
// Vista de quien reportó (Portal de soporte)
export const USER_STATUS_LABEL = Object.freeze({
  abierto: 'Recibido', en_proceso: 'En revisión', esperando_usuario: 'Esperando tu respuesta', resuelto: 'Resuelto', cerrado: 'Cerrado',
});

// Estado visual de StatusPill por severidad y por estado.
export const SEVERITY_PILL = Object.freeze({ baja: 'pending', media: 'planning', alta: 'review', urgente: 'cancelled' });
export const STATUS_PILL = Object.freeze({ abierto: 'alert', en_proceso: 'progress', esperando_usuario: 'review', resuelto: 'done', cerrado: 'pending' });

// Pasos del progreso que ve el usuario: Recibido → En revisión → Resuelto (con «Esperando tu respuesta» como pausa en el paso 2).
export const PROGRESS_STEPS = Object.freeze(['abierto', 'en_proceso', 'resuelto']);
export const progressIndex = (status) => ({ abierto: 0, en_proceso: 1, esperando_usuario: 1, resuelto: 2, cerrado: 2 })[status] ?? 0;

