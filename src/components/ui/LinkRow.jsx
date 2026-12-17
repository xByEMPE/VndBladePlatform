import React from 'react';
import { useNavigate } from 'react-router-dom';
import { ChevronRight } from 'lucide-react';
import { tx } from '@/i18n/tx';
import { TH } from '@/pages/admin/adminStyles';

/**
 * Fila de tabla que abre `to` al hacer clic en cualquier parte (como las tarjetas de Progreso General): resalta al pasar
 * el cursor y la flechita al final se desliza. El enlace del nombre sigue siendo el acceso para teclado y lectores.
 */
export const LinkRow = ({ to, children }) => {
  const navigate = useNavigate();
  return (
    <tr
      onClick={(e) => {
        if (!e.target.closest('a,button,input,select,textarea')) navigate(to);
      }}
      className="group cursor-pointer border-b border-line-subtle transition-colors duration-150 last:border-0 hover:bg-info/10"
    >
      {children}
      <td className="w-8 px-3 py-3" aria-hidden="true">
        <ChevronRight size={18} className="text-ink-muted transition-transform duration-150 group-hover:translate-x-0.5 group-hover:text-info" />
      </td>
    </tr>
  );
};

/** Encabezado de la columna de la flechita (solo para lectores de pantalla). */
export const LinkRowHead = () => (
  <th scope="col" className={TH}>
    <span className="sr-only">{tx('Abrir')}</span>
  </th>
);
