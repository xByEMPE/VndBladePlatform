import React from 'react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import Pill from '@/components/ui/Pill';
import { cn } from '@/lib/utils';

const LINES = Object.freeze({
  Palas: { label: 'Palas', short: 'Palas', cls: 'text-info bg-info/10 border-info/30' },
  Mantenimiento: { label: 'Mantenimiento', short: 'Mtto', cls: 'text-brand bg-brand/10 border-brand/30' },
});

/**
 * Línea de servicio (Palas / Mantenimiento) como píldora con texto: nunca depende solo del color.
 * `short` abrevia Mantenimiento a «Mtto» (con el nombre completo en `title`). Una línea desconocida no se pinta.
 * @param {{ line?: 'Palas'|'Mantenimiento'|null, short?: boolean, className?: string }} props
 */
const ServiceLineBadge = ({ line, short = false, className }) => {
  useTranslation();
  const def = LINES[line];
  if (!def) return null;
  return (
    <Pill bordered title={tx(def.label)} className={cn(def.cls, className)}>
      {tx(short ? def.short : def.label)}
    </Pill>
  );
};

export default ServiceLineBadge;
