import React from 'react';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import ListTemplate from '@/components/templates/ListTemplate';
import InDevelopment from '@/components/feedback/InDevelopment';
import OfflineBanner from '@/components/feedback/OfflineBanner';

/** Pantalla de una sección que aún se está desarrollando: encabezado + aviso «En desarrollo» con lo que mostrará. */
const SectionPlaceholderPage = ({ title, description }) => {
  useTranslation();
  return (
    <ListTemplate header={{ title: tx(title) }} banner={<OfflineBanner />}>
      <InDevelopment description={description ? tx(description) : undefined} />
    </ListTemplate>
  );
};

export default SectionPlaceholderPage;
