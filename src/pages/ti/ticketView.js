// Etiquetas y colores de severidad y estado de los tickets (el color nunca va solo: siempre hay texto).
export const SEVERITIES = Object.freeze(['baja', 'media', 'alta', 'urgente']);
export const STATUSES = Object.freeze(['abierto', 'en_proceso', 'resuelto', 'cerrado']);

export const SEVERITY_LABEL = Object.freeze({ baja: 'Baja', media: 'Media', alta: 'Alta', urgente: 'Urgente' });
export const STATUS_LABEL = Object.freeze({ abierto: 'Abierto', en_proceso: 'En proceso', resuelto: 'Resuelto', cerrado: 'Cerrado' });

// Estado visual de StatusPill por severidad y por estado.
export const SEVERITY_PILL = Object.freeze({ baja: 'pending', media: 'planning', alta: 'review', urgente: 'cancelled' });
export const STATUS_PILL = Object.freeze({ abierto: 'alert', en_proceso: 'progress', resuelto: 'done', cerrado: 'pending' });
