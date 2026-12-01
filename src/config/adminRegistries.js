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
 * `hideEmpty` omite los campos sin valor (fichas técnicas con muchos datos opcionales).
 * @typedef {{ title: string, badge?: string, compact?: boolean, hideEmpty?: boolean, subtitle?: { key: string, icon: import('lucide-react').LucideIcon, unit: [string, string] }, fields: Array<{ key: string, span?: 1 | 2 }> }} RegistryCard
 * Formulario de alta y edición (fase 2): `fields` son columnas de la tabla (`input`: 'text' por defecto, 'textarea', 'select',
 * este último con las `options` de la columna, o 'number' —magnitud > 0—; `wide` ocupa las dos columnas); `defaults` son los
 * valores iniciales del alta; `texts` son los textos fijos (español).
 * @typedef {{ texts: { new: string, newHint: string, save: string, edit: string, created: string, updated: string }, defaults?: Record<string, string>, fields: Array<{ key: string, input?: 'text' | 'textarea' | 'select' | 'number', required?: boolean, wide?: boolean }> }} RegistryForm
 * Hijos de un registro (fase 3): se abren desde la tarjeta del padre en una hoja con mini-tarjetas, alta y edición.
 * `linkColumn` es la columna de la tabla hija que apunta al padre; `title` lleva `{{name}}` (nombre del padre).
 * @typedef {{ openLabel: string, title: string, empty: string, linkColumn: string, source: RegistrySource, columns: RegistryColumn[], card: RegistryCard, form: RegistryForm }} RegistryChildren
 * Secciones (pestañas) de un registro con varias listas (Clientes y «Contactos sin asignar»; RH): cada una es como un registro
 * completo (`source`, `columns`, `card`, `form`, `children`) con su propia búsqueda. `badgeCount` muestra en la pestaña
 * cuántas filas tiene aunque no esté abierta. Un campo de formulario 'relation' elige una fila de otra tabla
 * (`relation`: table, label, order y `empty`, el texto de la opción vacía).
 * @typedef {{ id: string, label: string, badgeCount?: boolean, columns: RegistryColumn[], card?: RegistryCard, form?: RegistryForm, children?: RegistryChildren, source?: RegistrySource }} RegistrySection
 * @typedef {{ id: string, label: string, description?: string, icon: import('lucide-react').LucideIcon, columns: RegistryColumn[], card?: RegistryCard, form?: RegistryForm, children?: RegistryChildren, sections?: RegistrySection[], source?: RegistrySource }} AdminRegistry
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
 * `isNull` limita a las filas con esa columna nula (p. ej. contactos sin cliente).
 * @typedef {{ table: string, select: string, order: string, isNull?: string, map?: (row: any) => Record<string, unknown> }} RegistrySource
 */

/** Categorías de `materials.category` (CHECK de la base) y su etiqueta en español. */
const MATERIAL_CATEGORIES = Object.freeze({ consumable: 'Consumible', tool: 'Herramienta', substance: 'Sustancia' });

/** Color de la píldora de cada categoría (estados de lib/status: no se inventan colores nuevos). */
const MATERIAL_TONES = Object.freeze({ consumable: 'planning', tool: 'progress', substance: 'review' });

/** Estado activo/inactivo de clientes y contactos (columna booleana `is_active`): valor -> etiqueta y color de la píldora. */
const ACTIVE_OPTIONS = Object.freeze({ true: 'Activo', false: 'Inactivo' });
const ACTIVE_TONES = Object.freeze({ true: 'done', false: 'cancelled' });

const CLIENT_COLUMNS = [
  { key: 'name', label: 'Nombre' },
  { key: 'legal_name', label: 'Razón social' },
  { key: 'tax_id', label: 'RFC' },
  { key: 'address', label: 'Dirección' },
  { key: 'contacts_count', label: 'Contactos', type: 'number' },
  { key: 'is_active', label: 'Estado', type: 'enum', options: ACTIVE_OPTIONS, tones: ACTIVE_TONES },
];

const CONTACT_COLUMNS = [
  { key: 'name', label: 'Nombre' },
  { key: 'job_title', label: 'Puesto' },
  { key: 'email', label: 'Correo' },
  { key: 'phone', label: 'Teléfono' },
  { key: 'company_id', label: 'Cliente' },
  { key: 'is_active', label: 'Estado', type: 'enum', options: ACTIVE_OPTIONS, tones: ACTIVE_TONES },
];

const CONTACT_CARD = {
  title: 'name',
  badge: 'is_active',
  compact: true,
  hideEmpty: true,
  fields: [{ key: 'job_title', span: 2 }, { key: 'email', span: 2 }, { key: 'phone', span: 2 }],
};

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
    children: {
      openLabel: 'Ver modelos',
      title: 'Modelos de {{name}}',
      empty: 'Este fabricante aún no tiene modelos.',
      linkColumn: 'manufacturer_id',
      source: {
        table: 'manufacturer_models',
        select: 'id, model, platform, type, tower_height_m, capacity_mw, rotor_diameter_m, rated_power_kw, voltage_v, frequency_hz',
        order: 'model',
      },
      columns: [
        { key: 'model', label: 'Modelo' },
        { key: 'platform', label: 'Plataforma' },
        { key: 'type', label: 'Tipo' },
        { key: 'tower_height_m', label: 'Altura de torre (m)', type: 'number' },
        { key: 'rotor_diameter_m', label: 'Diámetro de rotor (m)', type: 'number' },
        { key: 'capacity_mw', label: 'Capacidad (MW)', type: 'number' },
        { key: 'rated_power_kw', label: 'Potencia nominal (kW)', type: 'number' },
        { key: 'voltage_v', label: 'Voltaje (V)', type: 'number' },
        { key: 'frequency_hz', label: 'Frecuencia (Hz)', type: 'number' },
      ],
      card: {
        title: 'model',
        compact: true,
        hideEmpty: true,
        fields: [
          { key: 'platform' }, { key: 'type' }, { key: 'tower_height_m' }, { key: 'rotor_diameter_m' },
          { key: 'capacity_mw' }, { key: 'rated_power_kw' }, { key: 'voltage_v' }, { key: 'frequency_hz' },
        ],
      },
      form: {
        texts: {
          new: 'Agregar modelo', newHint: 'Captura la ficha técnica del modelo.', save: 'Guardar modelo',
          edit: 'Editar modelo', created: 'Modelo creado', updated: 'Modelo actualizado',
        },
        fields: [
          { key: 'model', required: true, wide: true }, { key: 'platform' }, { key: 'type' },
          { key: 'tower_height_m', input: 'number' }, { key: 'rotor_diameter_m', input: 'number' },
          { key: 'capacity_mw', input: 'number' }, { key: 'rated_power_kw', input: 'number' },
          { key: 'voltage_v', input: 'number' }, { key: 'frequency_hz', input: 'number' },
        ],
      },
    },
    source: {
      table: 'manufacturers',
      select: 'id, name, location, contact, manufacturer_models(count)',
      order: 'name',
      map: ({ manufacturer_models, ...row }) => ({ ...row, models_count: manufacturer_models?.[0]?.count ?? 0 }),
    },
  },
  { id: 'componentes', label: 'Componentes', icon: Cpu, columns: DEFAULT_COLUMNS },
  {
    id: 'cliente',
    label: 'Cliente',
    icon: Users,
    description: 'Consulta los clientes y sus contactos, y los contactos que aún no tienen un cliente asignado.',
    columns: CLIENT_COLUMNS,
    sections: [
      {
        id: 'clientes',
        label: 'Clientes',
        columns: CLIENT_COLUMNS,
        card: {
          title: 'name',
          badge: 'is_active',
          hideEmpty: true,
          subtitle: { key: 'contacts_count', icon: Users, unit: ['contacto', 'contactos'] },
          fields: [{ key: 'legal_name', span: 2 }, { key: 'tax_id' }, { key: 'address', span: 2 }],
        },
        form: {
          texts: {
            new: 'Nuevo cliente', newHint: 'Da de alta un cliente.', save: 'Guardar cliente',
            edit: 'Editar cliente', created: 'Cliente creado', updated: 'Cliente actualizado',
          },
          defaults: { is_active: 'true' },
          fields: [
            { key: 'name', required: true }, { key: 'legal_name' }, { key: 'tax_id' },
            { key: 'is_active', input: 'boolean', required: true }, { key: 'address', input: 'textarea' },
          ],
        },
        children: {
          openLabel: 'Ver contactos',
          title: 'Contactos de {{name}}',
          empty: 'Este cliente aún no tiene contactos.',
          linkColumn: 'company_id',
          source: { table: 'company_contacts', select: 'id, name, job_title, email, phone, is_active', order: 'name' },
          columns: CONTACT_COLUMNS,
          card: CONTACT_CARD,
          form: {
            texts: {
              new: 'Agregar contacto', newHint: 'Captura los datos del contacto del cliente.', save: 'Guardar contacto',
              edit: 'Editar contacto', created: 'Contacto creado', updated: 'Contacto actualizado',
            },
            defaults: { is_active: 'true' },
            fields: [
              { key: 'name', required: true }, { key: 'job_title' }, { key: 'email', input: 'email' },
              { key: 'phone', input: 'tel' }, { key: 'is_active', input: 'boolean', required: true },
            ],
          },
        },
        source: {
          table: 'companies',
          select: 'id, name, legal_name, tax_id, address, is_active, company_contacts(count)',
          order: 'name',
          map: ({ company_contacts, ...row }) => ({ ...row, contacts_count: company_contacts?.[0]?.count ?? 0 }),
        },
      },
      {
        // Contactos que Salvacon no ligó a ningún cliente (company_id nulo): aquí no se pierden de vista y se les asigna uno.
        id: 'sin-cliente',
        label: 'Contactos sin asignar',
        badgeCount: true,
        columns: CONTACT_COLUMNS,
        card: CONTACT_CARD,
        form: {
          texts: {
            new: 'Nuevo contacto', newHint: 'Captura un contacto; puedes asignarle un cliente más tarde.', save: 'Guardar contacto',
            edit: 'Editar contacto', created: 'Contacto creado', updated: 'Contacto actualizado',
          },
          defaults: { is_active: 'true' },
          fields: [
            { key: 'name', required: true }, { key: 'job_title' }, { key: 'email', input: 'email' }, { key: 'phone', input: 'tel' },
            { key: 'company_id', input: 'relation', relation: { table: 'companies', label: 'name', order: 'name', empty: 'Sin cliente' } },
            { key: 'is_active', input: 'boolean', required: true },
          ],
        },
        source: {
          table: 'company_contacts',
          select: 'id, name, job_title, email, phone, is_active, company_id',
          order: 'name',
          isNull: 'company_id',
        },
      },
    ],
  },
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
