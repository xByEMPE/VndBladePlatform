import {
  Zap,
  Factory,
  Users,
  Package,
  UserCog,
  FolderKanban,
  Wrench,
  Truck,
  ClipboardList,
  Gauge,
  Cpu,
  Wind,
} from 'lucide-react';

/**
 * Registros del Centro Administrativo. Cada entrada define una vista de tabla.
 * Los registros sin `source` aún no tienen fuente de datos: sus vistas muestran el estado vacío.
 * @typedef {{ key: string, label: string, type?: 'text' | 'number' | 'date' | 'enum', options?: Record<string, string>, tones?: Record<string, string> }} RegistryColumn
 * Tarjeta (vista por defecto, como Parques Eólicos): `title` y `badge` son claves de columna; `subtitle` muestra un
 * número con icono y su unidad (singular, plural); `fields` son columnas en una rejilla de 2 (span 1 o 2); `compact`
 * reduce la tarjeta a título + campos en línea (catálogos de una sola columna útil, como Servicios).
 * @typedef {{ title: string, badge?: string, compact?: boolean, subtitle?: { key: string, icon: import('lucide-react').LucideIcon, unit: [string, string] }, fields: Array<{ key: string, span?: 1 | 2 }> }} RegistryCard
 * Formulario de alta y edición (fase 2): `fields` son columnas de la tabla (`input`: 'text' por defecto, 'textarea' o 'select',
 * este último con las `options` de la columna); `defaults` son los valores iniciales del alta; `texts` son los textos fijos (español).
 * @typedef {{ texts: { new: string, newHint: string, save: string, edit: string, created: string, updated: string }, defaults?: Record<string, string>, fields: Array<{ key: string, input?: 'text' | 'textarea' | 'select', required?: boolean }> }} RegistryForm
 * @typedef {{ id: string, label: string, description?: string, icon: import('lucide-react').LucideIcon, columns: RegistryColumn[], card?: RegistryCard, form?: RegistryForm, source?: RegistrySource }} AdminRegistry
 */

const DEFAULT_COLUMNS = [
  { key: 'name', label: 'Nombre' },
  { key: 'status', label: 'Estado' },
  { key: 'updated_at', label: 'Actualizado' },
];

/**
 * Fuente de datos de solo lectura de un registro (fase 1). `select` es el select de PostgREST (admite embeds como
 * `manufacturer_models(count)`); `map` aplana cada fila a las claves de `columns` (así la búsqueda y el orden de la
 * plantilla trabajan sobre valores simples). Sin `source`, el registro sigue en estado vacío.
 * Tipos de columna: 'text' (por defecto), 'number', 'date' y 'enum' (con `options`: valor -> etiqueta en español).
 * @typedef {{ table: string, select: string, order: string, map?: (row: any) => Record<string, unknown> }} RegistrySource
 */

/** Categorías de `materials.category` (CHECK de la base) y su etiqueta en español. */
const MATERIAL_CATEGORIES = Object.freeze({ consumable: 'Consumible', tool: 'Herramienta', substance: 'Sustancia' });

/** Color de la píldora de cada categoría (estados de lib/status: no se inventan colores nuevos). */
const MATERIAL_TONES = Object.freeze({ consumable: 'planning', tool: 'progress', substance: 'review' });

/** @type {ReadonlyArray<AdminRegistry>} */
export const ADMIN_REGISTRIES = Object.freeze([
  { id: 'pe', label: 'Parques Eólicos', icon: Zap, columns: DEFAULT_COLUMNS },
  {
    id: 'fabricantes',
    label: 'Fabricantes',
    icon: Factory,
    description: 'Consulta los fabricantes de aerogeneradores y cuántos modelos tiene cada uno.',
    columns: [
      { key: 'name', label: 'Nombre' },
      { key: 'location', label: 'Ubicación' },
      { key: 'contact', label: 'Contacto' },
      { key: 'models_count', label: 'Modelos', type: 'number' },
    ],
    card: {
      title: 'name',
      subtitle: { key: 'models_count', icon: Wind, unit: ['modelo', 'modelos'] },
      fields: [{ key: 'location', span: 2 }, { key: 'contact', span: 2 }],
    },
    form: {
      texts: {
        new: 'Nuevo fabricante', newHint: 'Da de alta un fabricante de aerogeneradores.', save: 'Guardar fabricante',
        edit: 'Editar fabricante', created: 'Fabricante creado', updated: 'Fabricante actualizado',
      },
      fields: [{ key: 'name', required: true }, { key: 'location' }, { key: 'contact', input: 'textarea' }],
    },
    source: {
      table: 'manufacturers',
      select: 'id, name, location, contact, manufacturer_models(count)',
      order: 'name',
      map: ({ manufacturer_models, ...row }) => ({ ...row, models_count: manufacturer_models?.[0]?.count ?? 0 }),
    },
  },
  { id: 'componentes', label: 'Componentes', icon: Cpu, columns: DEFAULT_COLUMNS },
  { id: 'cliente', label: 'Cliente', icon: Users, columns: DEFAULT_COLUMNS },
  {
    id: 'materiales',
    label: 'Materiales',
    icon: Package,
    description: 'Consulta el catálogo de consumibles, herramientas y sustancias para reparación.',
    columns: [
      { key: 'category', label: 'Categoría', type: 'enum', options: MATERIAL_CATEGORIES, tones: MATERIAL_TONES },
      { key: 'name', label: 'Nombre' },
      { key: 'description', label: 'Descripción' },
      { key: 'brands', label: 'Marcas' },
    ],
    card: { title: 'name', badge: 'category', fields: [{ key: 'description', span: 2 }, { key: 'brands', span: 2 }] },
    form: {
      texts: {
        new: 'Nuevo material', newHint: 'Da de alta un consumible, herramienta o sustancia.', save: 'Guardar material',
        edit: 'Editar material', created: 'Material creado', updated: 'Material actualizado',
      },
      defaults: { category: 'consumable' },
      fields: [
        { key: 'category', input: 'select', required: true },
        { key: 'name', required: true },
        { key: 'description', input: 'textarea' },
        { key: 'brands' },
      ],
    },
    source: { table: 'materials', select: 'id, category, name, description, brands', order: 'name' },
  },
  { id: 'rh', label: 'Recursos Humanos', icon: UserCog, columns: DEFAULT_COLUMNS },
  { id: 'proyectos', label: 'Proyectos (ID. Proyecto)', icon: FolderKanban, columns: DEFAULT_COLUMNS },
  {
    id: 'servicios',
    label: 'Servicios',
    icon: Wrench,
    description: 'Consulta el catálogo de servicios que ofrece la operación.',
    columns: [
      { key: 'name', label: 'Nombre' },
      { key: 'updated_at', label: 'Actualizado', type: 'date' },
    ],
    card: { title: 'name', compact: true, fields: [{ key: 'updated_at' }] },
    form: {
      texts: {
        new: 'Nuevo servicio', newHint: 'Da de alta un servicio del catálogo.', save: 'Guardar servicio',
        edit: 'Editar servicio', created: 'Servicio creado', updated: 'Servicio actualizado',
      },
      fields: [{ key: 'name', required: true }],
    },
    source: { table: 'services', select: 'id, name, updated_at', order: 'name' },
  },
  { id: 'vehiculos', label: 'Vehículos', icon: Truck, columns: DEFAULT_COLUMNS },
  { id: 'procedimientos', label: 'Procedimientos', icon: ClipboardList, columns: DEFAULT_COLUMNS },
  { id: 'indicadores', label: 'Indicadores', icon: Gauge, columns: DEFAULT_COLUMNS },
]);

/** @param {string} id @returns {AdminRegistry | undefined} */
export const findAdminRegistry = (id) => ADMIN_REGISTRIES.find((r) => r.id === id);

/**
 * Registros que el usuario puede ver, en el orden del menú. `allowedIds` viene de la base (my_registry_access):
 * aquí no se decide quién ve qué, solo se ordena y se descartan ids que la app no conoce.
 * @param {ReadonlyArray<string>} allowedIds
 * @returns {AdminRegistry[]}
 */
export const getVisibleRegistries = (allowedIds) => ADMIN_REGISTRIES.filter((r) => allowedIds?.includes(r.id));

/** Primer registro permitido (donde se aterriza al perder acceso a otro), o null si no tiene ninguno. */
export const getLandingRegistry = (allowedIds) => getVisibleRegistries(allowedIds)[0] ?? null;
