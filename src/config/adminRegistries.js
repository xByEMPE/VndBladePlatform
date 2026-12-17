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
  Briefcase,
} from 'lucide-react';

/**
 * Registros del Centro Administrativo. Cada entrada define una vista de tabla.
 * Los registros sin `source` aún no tienen fuente de datos: sus vistas muestran el estado vacío.
 * `searchable: false` excluye la columna de la búsqueda (ids de relación).
 * @typedef {{ key: string, label: string, type?: 'text' | 'number' | 'date' | 'enum' | 'tags', options?: Record<string, string>, tones?: Record<string, string>, searchable?: boolean }} RegistryColumn
 * Tarjeta (vista por defecto, como Parques Eólicos): `title` y `badge` son claves de columna; `subtitle` muestra un
 * número con icono y su unidad (singular, plural); `fields` son columnas en una rejilla de 2 (span 1 o 2); `compact`
 * reduce la tarjeta a título + campos en línea (catálogos de una sola columna útil, como Servicios).
 * `tags` es una columna de tipo 'tags' (lista de valores) que se pinta como chips bajo el título; `hideEmpty` omite los campos sin valor (fichas técnicas con muchos datos opcionales).
 * @typedef {{ title: string, badge?: string, tags?: string, compact?: boolean, hideEmpty?: boolean, subtitle?: { key: string, icon: import('lucide-react').LucideIcon, unit?: [string, string] }, fields: Array<{ key: string, span?: 1 | 2, when?: (row: any) => boolean, related?: Array<{ key: string, label: string }> }> }} RegistryCard
 * Formulario de alta y edición (fase 2): `fields` son columnas de la tabla (`input`: 'text' por defecto, 'textarea', 'select',
 * este último con las `options` de la columna, o 'number' —magnitud > 0—; `wide` ocupa las dos columnas); `defaults` son los
 * valores iniciales del alta; `texts` son los textos fijos (español).
 * @typedef {{ texts: { new: string, newHint: string, save: string, edit: string, created: string, updated: string }, defaults?: Record<string, string>, fields: Array<{ key: string, input?: 'text' | 'textarea' | 'select' | 'number', required?: boolean, wide?: boolean, suggest?: boolean }> }} RegistryForm
 * Hijos de un registro (fase 3): se abren desde la tarjeta del padre en una hoja con mini-tarjetas, alta y edición.
 * `linkColumn` es la columna de la tabla hija que apunta al padre; `title` lleva `{{name}}` (nombre del padre).
 * @typedef {{ openLabel: string, title: string, empty: string, linkColumn: string, source: RegistrySource, columns: RegistryColumn[], card: RegistryCard, form: RegistryForm }} RegistryChildren
 * Secciones (pestañas) de un registro con varias listas (Clientes y «Contactos sin asignar»; RH): cada una es como un registro
 * completo (`source`, `columns`, `card`, `form`, `children`) con su propia búsqueda. `badgeCount` muestra en la pestaña
 * cuántas filas tiene aunque no esté abierta. Un campo de formulario 'relation' elige una fila de otra tabla
 * (`relation`: table, label, order, `empty`, el texto de la opción vacía, y `value`, la columna que se guarda: `id` por
 * omisión, `code` en catálogos con llave de texto). `describe(payload)` del formulario arma el texto de la fila guardada
 * (aviso de guardado y nombre del alta con acceso) cuando no basta con el primer campo.
 * `filters` (claves de columna) añade selectores de filtro a la lista: en una columna 'enum' usan sus opciones y en las demás
 * los valores que haya en las filas.
 * @typedef {{ id: string, label: string, badgeCount?: boolean, filters?: Array<{ key: string }>, columns: RegistryColumn[], card?: RegistryCard, form?: RegistryForm, children?: RegistryChildren, source?: RegistrySource }} RegistrySection
 * @typedef {{ id: string, label: string, description?: string, icon: import('lucide-react').LucideIcon, columns: RegistryColumn[], card?: RegistryCard, form?: RegistryForm, readOnly?: boolean, related?: RegistrySource, children?: RegistryChildren, sections?: RegistrySection[], filters?: Array<{ key: string }>, source?: RegistrySource }} AdminRegistry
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
 * `isNull` limita a las filas con esa columna nula (p. ej. contactos sin cliente); `match` a las filas con esos valores
 * (p. ej. solo materiales activos).
 * @typedef {{ table: string, select: string, order: string | string[], isNull?: string, match?: Record<string, string | number | boolean>, map?: (row: any) => Record<string, unknown> }} RegistrySource
 */

/** Categorías de `materials.category` (CHECK de la base) y su etiqueta en español. */
const MATERIAL_CATEGORIES = Object.freeze({ consumable: 'Consumible', tool: 'Herramienta', substance: 'Sustancia', fabric: 'Tela' });

/** Color de la píldora de cada categoría (estados de lib/status: no se inventan colores nuevos). */
const MATERIAL_TONES = Object.freeze({ consumable: 'planning', tool: 'progress', substance: 'review', fabric: 'pending' });

/** Estado activo/inactivo de clientes y contactos (columna booleana `is_active`): valor -> etiqueta y color de la píldora. */
const ACTIVE_OPTIONS = Object.freeze({ true: 'Activo', false: 'Inactivo' });
const ACTIVE_TONES = Object.freeze({ true: 'done', false: 'cancelled' });

/** Columnas de la lista de modelos de la Pala (Fabricante, Modelo y Longitud). */
const BLADE_MODEL_COLUMNS = Object.freeze([
  { key: 'manufacturer', label: 'Fabricante' },
  { key: 'model', label: 'Modelo' },
  { key: 'length', label: 'Longitud de pala' },
]);

/** El componente «Pala(s)» del catálogo de componentes (el único que lleva Modelo, Longitud y Fabricante). */
const isBladeRow = (row) => /^palas?$/i.test(String(row?.name ?? '').trim());

/**
 * Roles de una empresa (`companies.roles`, CHECK de la base): el catálogo Cliente reúne operadores, fabricantes y demás
 * (no solo a quien se entregó un servicio). Solo lectura por ahora: editarlos (selector múltiple, al menos uno) queda
 * pendiente. «proveedor», de la pizarra, aún no existe como valor en la base.
 */
const COMPANY_ROLES = Object.freeze({ client: 'Cliente', oem: 'Fabricante', developer: 'Desarrollador', group: 'Grupo', test: 'Prueba' });
const COMPANY_ROLE_TONES = Object.freeze({ client: 'progress', oem: 'review', developer: 'planning', group: 'done', test: 'pending' });

/** Partes de texto con valor, unidas con coma (dirección o contacto armados desde sus columnas normalizadas). */
const joinParts = (...parts) => parts.map((s) => String(s ?? '').trim()).filter(Boolean).join(', ');

/** Columnas de dirección ya normalizadas (calle, colonia, ciudad, estado y CP): solo las usa el formulario. */
const ADDRESS_FORM_COLUMNS = [
  { key: 'address_street', label: 'Calle y número', searchable: false },
  { key: 'address_neighborhood', label: 'Colonia', searchable: false },
  { key: 'address_city', label: 'Ciudad', searchable: false },
  { key: 'address_state', label: 'Entidad federativa', searchable: false },
  { key: 'address_postal_code', label: 'Código postal', searchable: false },
];

const CLIENT_COLUMNS = [
  { key: 'name', label: 'Nombre' },
  { key: 'legal_name', label: 'Razón social' },
  { key: 'tax_id', label: 'RFC' },
  { key: 'address', label: 'Dirección' },
  { key: 'contacts_count', label: 'Contactos', type: 'number' },
  { key: 'roles', label: 'Roles', type: 'tags', options: COMPANY_ROLES, tones: COMPANY_ROLE_TONES },
  { key: 'is_active', label: 'Estado', type: 'enum', options: ACTIVE_OPTIONS, tones: ACTIVE_TONES },
  ...ADDRESS_FORM_COLUMNS,
];

const CONTACT_COLUMNS = [
  { key: 'name', label: 'Nombre' },
  { key: 'job_title', label: 'Puesto' },
  { key: 'email', label: 'Correo' },
  { key: 'phone', label: 'Teléfono' },
  { key: 'company_id', label: 'Cliente', searchable: false },
  { key: 'is_active', label: 'Estado', type: 'enum', options: ACTIVE_OPTIONS, tones: ACTIVE_TONES },
];

/**
 * Ficha laboral de un colaborador (rh_05: la tabla guarda solo lo que captura este formulario). Las columnas con
 * `searchable: false` son llaves de relación (solo sirven al formulario).
 */
const COLLABORATOR_COLUMNS = [
  { key: 'full_name', label: 'Nombre' },
  { key: 'position_name', label: 'Puesto' },
  { key: 'position_company', label: 'Empresa' },
  { key: 'manager_name', label: 'Jefe directo' },
  { key: 'department_name', label: 'Departamento' },
  { key: 'work_email', label: 'Correo de trabajo' },
  { key: 'hire_date', label: 'Fecha de ingreso', type: 'date' },
  { key: 'technician_roles_text', label: 'Roles técnicos' },
  { key: 'is_active', label: 'Estado', type: 'enum', options: ACTIVE_OPTIONS, tones: ACTIVE_TONES },
  // solo formulario
  { key: 'first_name', label: 'Nombre(s)' },
  { key: 'last_name', label: 'Apellido paterno' },
  { key: 'second_last_name', label: 'Apellido materno' },
  { key: 'job_position_id', label: 'Puesto', searchable: false },
  { key: 'manager_id', label: 'Jefe directo', searchable: false },
  { key: 'department_code', label: 'Departamento', searchable: false },
];

/** Nombre completo como lo genera la base (collaborators.full_name): nombre(s) y apellidos separados por un espacio. */
const collaboratorName = (p) =>
  [p.first_name, p.last_name, p.second_last_name].map((s) => String(s ?? '').trim()).filter(Boolean).join(' ');

/** Rol de plataforma del puesto Técnico de mantenimiento: solo ahí aplican los roles técnicos (rh_06). */
const TECHNICIAN_POSITION_ROLE_KEY = 'repairer';

/** Roles técnicos del colaborador (tabla hija) como `{ [grupo]: código }` y como texto para la tarjeta («N/A» sin roles). */
const technicianRolesOf = (rows, isTechnicianPosition) => {
  const roles = [...(rows ?? [])].sort((a, b) => (a.role?.sort_order ?? 0) - (b.role?.sort_order ?? 0));
  return {
    technician_role_groups: Object.fromEntries(roles.map((r) => [r.role_group, r.role_code])),
    technician_roles_text: roles.map((r) => r.role?.name).filter(Boolean).join(', ') || (isTechnicianPosition ? 'N/A' : null),
  };
};

const JOB_POSITION_COLUMNS = [
  { key: 'name', label: 'Puesto' },
  { key: 'company', label: 'Empresa' },
  { key: 'collaborators_count', label: 'Colaboradores', type: 'number' },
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
      // solo formulario: contacto y dirección ya normalizados
      { key: 'contact_name', label: 'Nombre del contacto', searchable: false },
      { key: 'contact_email', label: 'Correo del contacto', searchable: false },
      { key: 'contact_phone', label: 'Teléfono del contacto', searchable: false },
      ...ADDRESS_FORM_COLUMNS.filter((c) => c.key !== 'address_neighborhood'),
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
      groups: [
        { title: 'Fabricante', fields: ['name'] },
        { title: 'Contacto', fields: ['contact_name', 'contact_email', 'contact_phone'] },
        { title: 'Dirección', fields: ['address_street', 'address_city', 'address_state', 'address_postal_code'] },
      ],
      fields: [
        { key: 'name', required: true }, { key: 'contact_name' }, { key: 'contact_email', input: 'email' }, { key: 'contact_phone', input: 'tel' },
        { key: 'address_street', wide: true }, { key: 'address_city' }, { key: 'address_state' }, { key: 'address_postal_code' },
      ],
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
      select:
        'id, name, location, contact, contact_name, contact_email, contact_phone, address_street, address_city, address_state, ' +
        'address_postal_code, manufacturer_models(count)',
      order: 'name',
      // Ubicación y contacto se muestran armados con las columnas normalizadas; si no hay, el texto original
      map: ({ manufacturer_models, ...row }) => ({
        ...row,
        location: joinParts(row.address_street, row.address_city, row.address_state, row.address_postal_code) || row.location,
        contact: joinParts(row.contact_name, row.contact_email, row.contact_phone) || row.contact,
        models_count: manufacturer_models?.[0]?.count ?? 0,
      }),
    },
  },
  {
    // Catálogo plano `components` (16 filas, origen Salvacon). Aún no se vincula con parques ni modelos en la base.
    id: 'componentes',
    label: 'Componentes',
    icon: Cpu,
    description: 'Consulta el catálogo de componentes del aerogenerador y su orden.',
    columns: [
      { key: 'name', label: 'Nombre' },
      { key: 'sort_order', label: 'Orden' },
      { key: 'is_active', label: 'Estado', type: 'enum', options: ACTIVE_OPTIONS, tones: ACTIVE_TONES },
      // Solo la «Pala» lo muestra: lista de modelos con su fabricante (ver `related`)
      { key: 'blade_models', label: 'Modelos de aerogenerador', searchable: false },
    ],
    filters: [{ key: 'is_active' }],
    card: {
      title: 'name', badge: 'is_active', compact: true, hideEmpty: true,
      fields: [
        { key: 'sort_order' },
        { key: 'blade_models', when: isBladeRow, span: 2, related: BLADE_MODEL_COLUMNS },
      ],
    },
    // Sin duplicar datos: modelo y fabricante se leen de `manufacturer_models` -> `manufacturers` (FK existentes).
    // La longitud de pala aún no existe en la base (pendiente `manufacturer_models.blade_length_m`): se ve como «—».
    related: {
      table: 'manufacturer_models',
      select: 'id, model, manufacturers(name)',
      order: 'model',
      map: ({ manufacturers, ...m }) => ({ ...m, manufacturer: manufacturers?.name ?? null, length: null }),
    },
    // Solo lectura por ahora: sin `form` no hay alta ni edición, y `readOnly` oculta el botón de alta deshabilitado.
    readOnly: true,
    source: { table: 'components', select: 'id, name, sort_order, is_active', order: ['sort_order', 'name'] },
  },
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
        filters: [{ key: 'is_active' }, { key: 'roles' }],
        card: {
          title: 'name',
          badge: 'is_active',
          tags: 'roles',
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
          groups: [
            { title: 'Datos del cliente', fields: ['name', 'legal_name', 'tax_id', 'is_active'] },
            { title: 'Dirección', fields: ['address_street', 'address_neighborhood', 'address_city', 'address_state', 'address_postal_code'] },
          ],
          fields: [
            { key: 'name', required: true }, { key: 'legal_name' }, { key: 'tax_id' }, { key: 'is_active', input: 'boolean', required: true },
            { key: 'address_street', wide: true }, { key: 'address_neighborhood' }, { key: 'address_city' },
            { key: 'address_state' }, { key: 'address_postal_code' },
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
          select:
            'id, name, legal_name, tax_id, address, address_street, address_neighborhood, address_city, address_state, address_postal_code, ' +
            'is_active, roles, company_contacts(count)',
          order: 'name',
          // La dirección se muestra armada con las columnas normalizadas; si no hay, el texto original de Salvacon
          map: ({ company_contacts, ...row }) => ({
            ...row,
            address: joinParts(row.address_street, row.address_neighborhood, row.address_city, row.address_state, row.address_postal_code) || row.address,
            contacts_count: company_contacts?.[0]?.count ?? 0,
          }),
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
    // alm_03: el catálogo de Almacén es el maestro (RN-ALM-02): código, grupo, unidad y presentación. Solo los activos; los
    // materiales de la app que se ligaron al catálogo o dejaron de ofrecerse quedan con su historia, fuera de la lista.
    columns: [
      { key: 'code', label: 'Código' },
      { key: 'category', label: 'Categoría', type: 'enum', options: MATERIAL_CATEGORIES, tones: MATERIAL_TONES },
      { key: 'name', label: 'Nombre' },
      { key: 'group_name', label: 'Grupo' },
      { key: 'unit_name', label: 'Unidad' },
      { key: 'commercial_presentation', label: 'Presentación comercial' },
      { key: 'description', label: 'Descripción' },
      { key: 'brands', label: 'Marcas' },
      { key: 'group_code', label: 'Grupo', searchable: false },
      { key: 'unit', label: 'Unidad', searchable: false },
    ],
    filters: [{ key: 'category' }, { key: 'group_name' }],
    card: {
      title: 'name', badge: 'category',
      fields: [
        { key: 'code' }, { key: 'unit_name' }, { key: 'group_name', span: 2 }, { key: 'commercial_presentation', span: 2 },
        { key: 'description', span: 2 }, { key: 'brands', span: 2 },
      ],
    },
    form: {
      texts: {
        new: 'Nuevo material', newHint: 'Da de alta un consumible, herramienta o sustancia.', save: 'Guardar material',
        edit: 'Editar material', created: 'Material creado', updated: 'Material actualizado',
      },
      defaults: { category: 'consumable' },
      fields: [
        { key: 'code' },
        { key: 'category', input: 'select', required: true },
        { key: 'name', required: true },
        { key: 'group_code', input: 'relation', relation: { table: 'material_groups', value: 'code', label: 'name', order: 'name', empty: 'Sin grupo' } },
        { key: 'unit', input: 'relation', relation: { table: 'measurement_units', value: 'code', label: 'name', order: 'name', empty: 'Sin unidad' } },
        { key: 'commercial_presentation' },
        { key: 'description', input: 'textarea' },
        { key: 'brands' },
      ],
    },
    source: {
      table: 'materials',
      select: 'id, code, category, name, description, brands, unit, group_code, commercial_presentation, material_groups(name), measurement_units(name)',
      order: 'name',
      match: { is_active: true },
      map: ({ material_groups, measurement_units, ...row }) => ({
        ...row, group_name: material_groups?.name ?? null, unit_name: measurement_units?.name ?? null,
      }),
    },
  },
  {
    id: 'rh',
    label: 'Recursos Humanos',
    icon: UserCog,
    description: 'Consulta la ficha laboral de los colaboradores y el catálogo de puestos.',
    columns: COLLABORATOR_COLUMNS,
    sections: [
      {
        // Solo la ficha LABORAL: los datos personales (CURP, NSS, RFC, salud, contactos de emergencia…) ni se piden a la
        // base ni se muestran hasta que el permiso de RH se ajuste en el backend (select explícito, nunca `*`).
        id: 'colaboradores',
        label: 'Colaboradores',
        columns: COLLABORATOR_COLUMNS,
        filters: [{ key: 'is_active' }, { key: 'position_company' }],
        card: {
          title: 'full_name',
          badge: 'is_active',
          hideEmpty: true,
          subtitle: { key: 'position_name', icon: Briefcase },
          fields: [
            { key: 'position_company' }, { key: 'manager_name', span: 2 },
            { key: 'department_name' }, { key: 'work_email', span: 2 },
            { key: 'hire_date' },
            // solo en el puesto técnico, y siempre visible ahí (muestra «N/A» si no tiene roles)
            { key: 'technician_roles_text', span: 2, when: (row) => row.is_technician_position },
          ],
        },
        form: {
          texts: {
            new: 'Nuevo colaborador', newHint: 'Da de alta la ficha laboral de un colaborador.', save: 'Guardar colaborador',
            edit: 'Editar colaborador', created: 'Colaborador creado', updated: 'Colaborador actualizado',
          },
          defaults: { is_active: 'true' },
          // Alta con acceso al sistema (solo RH, DEV master y DEV): contraseña temporal y rol por puesto
          access: true,
          // full_name lo genera la base con nombre y apellidos (no se envía); `describe` lo arma igual para el aviso y el acceso.
          describe: collaboratorName,
          groups: [
            { title: 'Nombre', fields: ['first_name', 'last_name', 'second_last_name'] },
            { title: 'Puesto y equipo', fields: ['job_position_id', 'manager_id', 'department_code', 'technician_roles'] },
            { title: 'Contrato y contacto', fields: ['hire_date', 'work_email', 'is_active'] },
          ],
          fields: [
            { key: 'first_name', required: true }, { key: 'last_name' }, { key: 'second_last_name' },
            { key: 'job_position_id', input: 'relation', relation: { table: 'job_positions', label: ['name', 'company'], order: 'name', empty: 'Sin puesto' } },
            { key: 'manager_id', input: 'relation', relation: { table: 'collaborators', label: 'full_name', order: 'full_name', empty: 'Sin jefe directo' } },
            { key: 'department_code', input: 'relation', relation: { table: 'departments', value: 'code', label: 'name', order: 'name', empty: 'Sin departamento' } },
            // Roles técnicos (tabla hija; solo con puesto Técnico de mantenimiento): se guardan después del colaborador
            {
              key: 'technician_roles', input: 'technicianRoles', virtual: true, positionKey: 'job_position_id',
              fromRow: (row) => ({ ...(row?.technician_role_groups ?? {}) }),
              save: async (id, value) => {
                const { getTechnicianRolesRepository, selectedRoleCodes } = await import('@/data/repositories/technicianRolesRepository');
                await getTechnicianRolesRepository().replaceCollaboratorRoles(id, selectedRoleCodes(value));
              },
              saveError: 'Colaborador guardado, pero sin roles técnicos',
            },
            { key: 'hire_date', input: 'date' },
            { key: 'work_email', input: 'email' }, { key: 'is_active', input: 'boolean', required: true },
          ],
        },
        source: {
          table: 'collaborators',
          select:
            'id, full_name, first_name, last_name, second_last_name, hire_date, work_email, department_code, ' +
            'is_active, job_position_id, manager_id, ' +
            'job_positions(name, company, job_position_roles(role_key)), department:departments(name), ' +
            'manager:collaborators!manager_id(full_name), ' +
            'technician_roles:collaborator_technician_roles(role_code, role_group, role:technician_roles(name, sort_order))',
          order: 'full_name',
          map: ({ job_positions, department, manager, technician_roles, ...row }) => {
            const isTechnicianPosition = []
              .concat(job_positions?.job_position_roles ?? [])
              .some((r) => r?.role_key === TECHNICIAN_POSITION_ROLE_KEY);
            return {
              ...row,
              position_name: job_positions?.name ?? null,
              position_company: job_positions?.company ?? null,
              department_name: department?.name ?? null,
              manager_name: manager?.full_name ?? null,
              is_technician_position: isTechnicianPosition,
              ...technicianRolesOf(technician_roles, isTechnicianPosition),
            };
          },
        },
      },
      {
        id: 'puestos',
        label: 'Puestos',
        columns: JOB_POSITION_COLUMNS,
        filters: [{ key: 'is_active' }, { key: 'company' }],
        card: {
          title: 'name',
          badge: 'is_active',
          hideEmpty: true,
          subtitle: { key: 'collaborators_count', icon: Users, unit: ['colaborador', 'colaboradores'] },
          fields: [{ key: 'company', span: 2 }],
        },
        form: {
          texts: {
            new: 'Nuevo puesto', newHint: 'Da de alta un puesto del catálogo.', save: 'Guardar puesto',
            edit: 'Editar puesto', created: 'Puesto creado', updated: 'Puesto actualizado',
          },
          defaults: { is_active: 'true' },
          fields: [{ key: 'name', required: true }, { key: 'company' }, { key: 'is_active', input: 'boolean', required: true }],
        },
        source: {
          table: 'job_positions',
          select: 'id, name, company, is_active, collaborators(count)',
          order: 'name',
          map: ({ collaborators, ...row }) => ({ ...row, collaborators_count: collaborators?.[0]?.count ?? 0 }),
        },
      },
    ],
  },
  { id: 'proyectos', label: 'Proyectos', icon: FolderKanban, columns: DEFAULT_COLUMNS },
  {
    id: 'servicios',
    label: 'Servicios',
    icon: Wrench,
    description: 'Consulta el catálogo de servicios que ofrece la operación.',
    columns: [
      { key: 'name', label: 'Nombre' },
      { key: 'category', label: 'Categoría' },
      { key: 'updated_at', label: 'Actualizado', type: 'date' },
    ],
    // Sin «Estado»: la columna `services.is_active` sigue en la base (NOT NULL DEFAULT true), así que las altas la
    // llenan solas y la pantalla ya no la pide, la muestra ni la filtra.
    filters: [{ key: 'category' }],
    card: { title: 'name', compact: true, hideEmpty: true, fields: [{ key: 'category', span: 2 }, { key: 'updated_at' }] },
    form: {
      texts: {
        new: 'Nuevo servicio', newHint: 'Da de alta un servicio del catálogo.', save: 'Guardar servicio',
        edit: 'Editar servicio', created: 'Servicio creado', updated: 'Servicio actualizado',
      },
      fields: [{ key: 'name', required: true }, { key: 'category', suggest: true }],
    },
    source: { table: 'services', select: 'id, name, category, updated_at', order: 'name' },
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
