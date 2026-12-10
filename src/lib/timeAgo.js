import { tx } from '@/i18n/tx';

/** Antigüedad corta de una fecha ISO: «hace un momento», «hace 5 h», «hace 3 d». Fecha inválida → ''. */
export const ageLabel = (iso, now = new Date()) => {
  const then = new Date(iso).getTime();
  if (!Number.isFinite(then)) return '';
  const hours = Math.floor((now.getTime() - then) / 3_600_000);
  if (hours < 1) return tx('hace un momento');
  if (hours < 24) return tx('hace {{n}} h', { n: hours });
  return tx('hace {{n}} d', { n: Math.floor(hours / 24) });
};
