import React from 'react';
import { Tabs, TabsList, TabsTrigger, TabsContent } from '@/components/ui/tabs';
import { cn } from '@/lib/utils';

const TAB_TRIGGER =
  'rounded-none border-b-2 border-transparent bg-transparent px-3 py-2.5 text-sm font-medium text-ink-muted shadow-none data-[state=active]:border-brand data-[state=active]:bg-transparent data-[state=active]:font-semibold data-[state=active]:text-ink data-[state=active]:shadow-none hover:text-ink';

/**
 * Plantilla de detalle: encabezado · stepper · pestañas Radix (flechas del teclado) · panel lateral de metadatos.
 * Solo se pinta el contenido de la pestaña activa (`children`).
 * @param {{
 *   header: React.ReactNode, stepper?: React.ReactNode, tabs: {id:string,label:string,badge?:string}[],
 *   activeTab: string, onTab: (id:string)=>void, aside?: React.ReactNode, className?: string, children?: React.ReactNode
 * }} props
 */
const DetailTemplate = ({ header, stepper, tabs, activeTab, onTab, aside, className, children }) => (
  <div className={cn('flex flex-col gap-5 p-4 sm:p-6 lg:p-8', className)}>
    {header}
    {stepper}
    <div className="grid gap-6 lg:grid-cols-[minmax(0,1fr)_320px]">
      <Tabs value={activeTab} onValueChange={onTab} className="min-w-0">
        <TabsList className="h-auto w-full flex-wrap justify-start gap-1 rounded-none border-b border-line-subtle bg-transparent p-0">
          {tabs.map((t) => (
            <TabsTrigger key={t.id} value={t.id} className={TAB_TRIGGER}>
              {t.label}
              {t.badge ? (
                <span className="ml-2 rounded-full bg-brand/15 px-1.5 text-[11px] font-bold text-brand">{t.badge}</span>
              ) : null}
            </TabsTrigger>
          ))}
        </TabsList>
        <TabsContent value={activeTab} className="mt-5">
          {children}
        </TabsContent>
      </Tabs>
      {aside ? <aside className="min-w-0">{aside}</aside> : null}
    </div>
  </div>
);

export default DetailTemplate;
