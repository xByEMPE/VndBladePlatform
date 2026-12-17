import { tx } from "@/i18n/tx";
import { useTranslation } from "react-i18next";
import React, { useCallback, useEffect, useMemo, useState } from "react";
import { Helmet } from "react-helmet";
import { motion, AnimatePresence, MotionConfig } from "framer-motion";
import { Plus, ChevronDown, Wind, MapPin, Save, RotateCcw, Pencil, X, List, Map as MapIcon, ExternalLink } from "lucide-react";
import { supabase } from "@/lib/supabase";
import { toast } from "@/components/ui/use-toast";
import { fetchWindFarms } from "./shared/data";
import PageHeader from "@/components/layout/PageHeader";
import BentoCard from "@/components/ui/BentoCard";
import EmptyState from "@/components/ui/EmptyState";
import Reveal from "@/components/ui/Reveal";
import SearchField from "@/components/ui/SearchField";
import LoadingSpinner from "@/components/LoadingSpinner";
import WindFarmsMap from "@/components/windFarms/WindFarmsMap";
import { googleMapsUrl, formatCoords, formatMw, placeLabel, filterFarms } from "@/components/windFarms/windFarmFormat";
import {
  EMPTY_FORM, LEGACY, NEW_MANUFACTURER, OPERATIONAL_STATUS, farmToForm, formToDb, modelsOf, totalCapacityMw,
} from "@/components/windFarms/windFarmForm";
import StatusPill from "@/components/ui/StatusPill";
import {
  OVERLINE,
  FOCUS,
  INPUT,
  BTN_PRIMARY,
  BTN_SECONDARY,
  FADE,
} from "@/components/projects/formKit";
import { FormSection, TextField, SelectField, InfoItem, Field } from "@/components/projects/formKit";
import { suggestCountries } from "@/lib/countries";

// Campo de país: escribe y sugiere de la lista (teclado: flechas, Enter, Escape)
const CountryField = ({ id, label, value, onChange }) => {
  const [open, setOpen] = useState(false);
  const [active, setActive] = useState(0);
  const options = suggestCountries(value, 8);
  const listId = `${id}-list`;
  const showList = open && options.length > 0;
  const pick = (country) => {
    onChange(country);
    setOpen(false);
  };
  const onKeyDown = (e) => {
    if (!showList) {
      if (e.key === "ArrowDown") setOpen(true);
      return;
    }
    if (e.key === "ArrowDown") {
      e.preventDefault();
      setActive((i) => Math.min(i + 1, options.length - 1));
    } else if (e.key === "ArrowUp") {
      e.preventDefault();
      setActive((i) => Math.max(i - 1, 0));
    } else if (e.key === "Enter") {
      e.preventDefault();
      pick(options[active]);
    } else if (e.key === "Escape") {
      setOpen(false);
    }
  };
  return (
    <Field id={id} label={label}>
      <div className="relative">
        <input
          id={id}
          type="text"
          role="combobox"
          autoComplete="off"
          aria-autocomplete="list"
          aria-expanded={showList}
          aria-controls={listId}
          value={value ?? ""}
          onChange={(e) => {
            onChange(e.target.value);
            setActive(0);
            setOpen(true);
          }}
          onFocus={() => setOpen(true)}
          onBlur={() => setOpen(false)}
          onKeyDown={onKeyDown}
          className={INPUT}
        />
        {showList && (
          <ul
            id={listId}
            role="listbox"
            className="absolute z-20 mt-1 max-h-60 w-full overflow-y-auto rounded-md border border-line-medium bg-surface-panel py-1 shadow-lg"
          >
            {options.map((c, i) => (
              <li
                key={c}
                role="option"
                aria-selected={i === active}
                onMouseDown={(e) => {
                  e.preventDefault();
                  pick(c);
                }}
                onMouseEnter={() => setActive(i)}
                className={`cursor-pointer px-3 py-2 text-sm ${i === active ? "bg-brand/10 text-brand" : "text-ink"}`}
              >
                {c}
              </li>
            ))}
          </ul>
        )}
      </div>
    </Field>
  );
};

const COMPONENT_OPTIONS = [
  { key: "blades", label: "Palas" },
  { key: "lv", label: "LV" },
  { key: "inspections", label: "Inspecciones" },
]; // etiquetas en español: se traducen al pintar con tx(label)

const validateForm = (v) => {
  if (!v.name.trim()) return tx("Escribe el nombre del parque.");
  const hasLat = v.latitude !== "";
  const hasLon = v.longitude !== "";
  if (hasLat !== hasLon) return tx("Latitud y longitud deben capturarse juntas.");
  return null;
};

// Tarjeta de un parque existente
const WindFarmCard = ({ farm, onEdit }) => {
  const hasCoords = farm.lat != null && farm.lon != null;
  return (
    <li className="flex">
      <BentoCard className="flex w-full flex-col">
        <div className="flex items-start justify-between gap-3 border-b border-line-subtle px-4 py-3.5">
          <div className="min-w-0">
            <h3 className="truncate text-base font-semibold text-ink">{farm.name}</h3>
            <p className="mt-0.5 flex items-center gap-1.5 truncate text-sm text-ink-muted">
              <Wind size={14} className="shrink-0 text-status-progress" aria-hidden="true" />
              {farm.manufacturer || tx("Fabricante sin definir")}
            </p>
          </div>
          {OPERATIONAL_STATUS[farm.operational_status] && (
            <StatusPill
              status={farm.operational_status === "operacion" ? "done" : "cancelled"}
              label={tx(OPERATIONAL_STATUS[farm.operational_status])}
              className="shrink-0"
            />
          )}
        </div>

        <dl className="grid flex-1 grid-cols-2 gap-x-4 gap-y-3 px-4 py-4">
          <InfoItem label={tx("WTGs")}>
            <span className="tabular-nums">{farm.turbine_count ?? "—"}</span>
            {farm.wtg_model ? <span className="text-ink-muted"> · {farm.wtg_model}</span> : null}
          </InfoItem>
          <InfoItem label={tx("Capacidad total")}>
            <span className="tabular-nums">{formatMw(farm.total_capacity_mw)}</span>
          </InfoItem>
          <InfoItem label={tx("Cap. por WTG")}>
            <span className="tabular-nums">{formatMw(farm.wtg_capacity_mw)}</span>
          </InfoItem>
          <InfoItem label={tx("Construcción")}>
            <span className="tabular-nums">{farm.construction_year ?? tx("Sin dato")}</span>
          </InfoItem>
          <InfoItem label={tx("Desarrollador")}>
            <span title={farm.developer || undefined}>{farm.developer || "—"}</span>
          </InfoItem>
          <InfoItem label={tx("Esquema de mercado")}>
            <span title={farm.market_scheme || undefined}>{farm.market_scheme || "—"}</span>
          </InfoItem>

          <div className="col-span-2 flex min-w-0 items-end justify-between gap-3 border-t border-line-subtle pt-3">
            <div className="min-w-0">
              <span className={OVERLINE}>{tx("Ubicación")}</span>
              <p className="mt-0.5 flex min-w-0 items-center gap-1.5 truncate text-sm text-ink">
                <MapPin size={14} className="shrink-0 text-ink-muted" aria-hidden="true" />
                <span className="truncate">{placeLabel(farm)}</span>
              </p>
            </div>
            {hasCoords ? (
              <a
                href={googleMapsUrl(farm.lat, farm.lon)}
                target="_blank"
                rel="noopener noreferrer"
                className={`inline-flex shrink-0 items-center gap-1 rounded-sm text-xs tabular-nums text-brand underline-offset-2 hover:underline ${FOCUS}`}
              >
                {formatCoords(farm.lat, farm.lon)}
                <ExternalLink size={12} aria-hidden="true" />
                <span className="sr-only">{tx("(abre Google Maps)")}</span>
              </a>
            ) : (
              <span className="shrink-0 text-xs text-ink-muted">{tx("Sin coordenadas")}</span>
            )}
          </div>
        </dl>

        <div className="border-t border-line-subtle p-3">
          <button type="button" onClick={() => onEdit(farm)} className={`${BTN_SECONDARY} w-full`}>
            <Pencil size={15} aria-hidden="true" />
            {tx("Editar parque")}
          </button>
        </div>
      </BentoCard>
    </li>
  );
};

// Campos del parque (alta y edición comparten el mismo formulario)
const WindFarmFields = ({ idPrefix, values, onChange, manufacturers, states = [], suggestions = {} }) => {
  const id = (name) => `${idPrefix}-${name}`;
  const set = (key) => (v) => onChange(key, v);
  const isNewManufacturer = values.manufacturer_id === NEW_MANUFACTURER;
  const totalMw = totalCapacityMw(values.wtg_count, values.wtg_capacity_mw);
  const models = modelsOf(manufacturers, values.manufacturer_id);
  const modelsDisabled = !values.manufacturer_id || isNewManufacturer || values.manufacturer_id === LEGACY;

  // Al cambiar de fabricante el modelo deja de ser válido: se limpia (salvo que se conserve el mismo fabricante)
  const onManufacturer = (value) => {
    onChange("manufacturer_id", value);
    if (value !== values.manufacturer_id) onChange("wtg_model_id", "");
  };
  // Al elegir un modelo con capacidad registrada, rellena la capacidad por WTG (se puede corregir a mano)
  const onModel = (value) => {
    onChange("wtg_model_id", value);
    const capacity = models.find((m) => m.id === value)?.capacity_mw;
    if (capacity != null) onChange("wtg_capacity_mw", String(capacity));
  };

  const toggleComponent = (key) =>
    onChange(
      "components",
      values.components.includes(key) ? values.components.filter((k) => k !== key) : [...values.components, key],
    );

  return (
    <>
      <FormSection step={1} title={tx("Datos generales")} description={tx("Identificación y ubicación del parque.")}>
        <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-3">
          <TextField id={id("name")} label={tx("Nombre del parque")} required value={values.name} onChange={set("name")} placeholder={tx("Ej. La Mesa")} />
          <TextField id={id("city")} label={tx("Ciudad")} value={values.city} onChange={set("city")} />
          {/* Estado del catálogo (mx_states): de ahí sale la zona Norte o Sur */}
          <SelectField id={id("state")} label={tx("Estado")} value={values.state_code} onChange={set("state_code")}>
            <option value="">{tx("Seleccione un estado")}</option>
            {states.map((s) => (
              <option key={s.code} value={s.code}>{s.name}</option>
            ))}
          </SelectField>
          <TextField id={id("developer")} label={tx("Desarrollador")} value={values.developer} onChange={set("developer")} list={suggestions.developer?.length ? id("developer-list") : undefined} />
          <TextField id={id("scheme")} label={tx("Esquema de mercado")} value={values.market_scheme} onChange={set("market_scheme")} list={suggestions.market_scheme?.length ? id("scheme-list") : undefined} />
          <TextField id={id("lat")} label={tx("Latitud")} type="number" step="any" value={values.latitude} onChange={set("latitude")} placeholder="25.79685" />
          <TextField id={id("lon")} label={tx("Longitud")} type="number" step="any" value={values.longitude} onChange={set("longitude")} placeholder="-98.23314" />
        </div>
        {/* Sugerencias: los valores que ya usan otros parques (evita variantes por error de captura) */}
        {suggestions.developer?.length > 0 && (
          <datalist id={id("developer-list")}>{suggestions.developer.map((v) => <option key={v} value={v} />)}</datalist>
        )}
        {suggestions.market_scheme?.length > 0 && (
          <datalist id={id("scheme-list")}>{suggestions.market_scheme.map((v) => <option key={v} value={v} />)}</datalist>
        )}
      </FormSection>

      <FormSection step={2} title={tx("Dirección fiscal")} description={tx("Domicilio fiscal del parque.")}>
        <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-4">
          <TextField id={id("rfc")} label={tx("RFC")} value={values.rfc} onChange={set("rfc")} placeholder={tx("Ej. LM013089K14")} hint={tx("Pendiente en base de datos")} />
          <TextField id={id("street")} label={tx("Calle / colonia")} value={values.fiscal_street} onChange={set("fiscal_street")} className="sm:col-span-2" />
          <TextField id={id("cp")} label={tx("Código postal")} value={values.fiscal_postal_code} onChange={set("fiscal_postal_code")} />
          <CountryField id={id("country")} label={tx("País")} value={values.fiscal_country} onChange={set("fiscal_country")} />
          <p className="text-[11px] text-ink-muted sm:col-span-2 lg:col-span-4">{tx("Pendiente en base de datos: estos campos aún no se guardan.")}</p>
        </div>
      </FormSection>

      <FormSection step={3} title={tx("Fabricante y aerogeneradores")} description={tx("Fabricante del catálogo o uno nuevo, y el modelo de WTG.")}>
        <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-3">
          <SelectField id={id("manufacturer")} label={tx("Fabricante")} value={values.manufacturer_id} onChange={onManufacturer}>
            <option value="">{tx("Seleccione un fabricante")}</option>
            {values.manufacturer_id === LEGACY && (
              <option value={LEGACY}>{values.legacy_manufacturer} {tx("(sin enlazar al catálogo)")}</option>
            )}
            {manufacturers.map((m) => (
              <option key={m.id} value={m.id}>{m.name}</option>
            ))}
            <option value={NEW_MANUFACTURER}>{tx("+ Crear nuevo fabricante")}</option>
          </SelectField>
          <SelectField
            id={id("model")}
            label={tx("Modelo WTG")}
            value={values.wtg_model_id}
            onChange={onModel}
            disabled={modelsDisabled && values.wtg_model_id !== LEGACY}
          >
            <option value="">{tx("Seleccione un modelo")}</option>
            {values.wtg_model_id === LEGACY && <option value={LEGACY}>{values.legacy_model} {tx("(sin enlazar al catálogo)")}</option>}
            {models.map((m) => (
              <option key={m.id} value={m.id}>{m.model}</option>
            ))}
          </SelectField>
          <TextField id={id("count")} label={tx("Cantidad de WTGs")} type="number" min="0" value={values.wtg_count} onChange={set("wtg_count")} placeholder="100" />
          <TextField id={id("cap")} label={tx("Capacidad por WTG (MW)")} type="number" min="0" step="any" value={values.wtg_capacity_mw} onChange={set("wtg_capacity_mw")} placeholder="2" />
          <div className="min-w-0">
            <span className="mb-1.5 block text-xs font-medium text-ink">{tx("Capacidad total (MW)")}</span>
            <p className="flex h-11 items-center rounded-md border border-line-subtle px-3 text-sm tabular-nums text-ink sm:h-10">
              {totalMw !== null ? `${totalMw} MW` : tx("Se calcula automáticamente")}
            </p>
          </div>
          <TextField id={id("cod")} label={tx("Fecha de construcción")} type="date" value={values.construction_date} onChange={set("construction_date")} />
          <SelectField id={id("status")} label={tx("Estado operativo")} value={values.operational_status} onChange={set("operational_status")}>
            <option value="">{tx("Sin definir")}</option>
            {Object.entries(OPERATIONAL_STATUS).map(([value, label]) => (
              <option key={value} value={value}>{tx(label)}</option>
            ))}
          </SelectField>
        </div>
        {values.manufacturer_id && !modelsDisabled && models.length === 0 && (
          <p className="mt-2 text-[11px] text-ink-muted">{tx("Este fabricante aún no tiene modelos registrados.")}</p>
        )}

        {isNewManufacturer && (
          <fieldset className="mt-4 grid grid-cols-1 gap-4 rounded-md border border-line-subtle p-3 sm:grid-cols-3">
            <legend className="px-1 text-[11px] font-semibold uppercase tracking-widest text-ink-muted">{tx("Nuevo fabricante")}</legend>
            <TextField id={id("new-mfr-name")} label={tx("Nombre")} required value={values.new_manufacturer_name} onChange={set("new_manufacturer_name")} />
            <TextField id={id("new-mfr-loc")} label={tx("Ubicación")} value={values.new_manufacturer_location} onChange={set("new_manufacturer_location")} />
            <TextField id={id("new-mfr-contact")} label={tx("Contacto")} value={values.new_manufacturer_contact} onChange={set("new_manufacturer_contact")} />
          </fieldset>
        )}
      </FormSection>

      <FormSection step={4} title={tx("Componentes")} description={tx("Alcances vinculados al parque. Opcional.")}>
        <div className="flex flex-wrap gap-2">
          {COMPONENT_OPTIONS.map((c) => {
            const active = values.components.includes(c.key);
            return (
              <button
                key={c.key}
                type="button"
                aria-pressed={active}
                onClick={() => toggleComponent(c.key)}
                className={`rounded-md border px-3 py-1.5 text-sm transition-colors ${FOCUS} ${
                  active ? "border-brand/40 bg-brand/10 text-brand" : "border-line-subtle bg-surface-card text-ink hover:border-line-medium"
                }`}
              >
                {tx(c.label)}
              </button>
            );
          })}
        </div>
      </FormSection>
    </>
  );
};

const WindFarmsPage = () => {
  useTranslation(); // re-renderiza al cambiar de idioma (tx lee el idioma activo)
  const [farms, setFarms] = useState([]);
  const [manufacturers, setManufacturers] = useState([]);
  const [states, setStates] = useState([]);
  const [loading, setLoading] = useState(true);
  const [createOpen, setCreateOpen] = useState(false);
  const [createForm, setCreateForm] = useState(EMPTY_FORM);
  const [editing, setEditing] = useState(null); // parque en edición
  const [editForm, setEditForm] = useState(EMPTY_FORM);
  const [saving, setSaving] = useState(false);
  const [search, setSearch] = useState("");
  const [view, setView] = useState("list"); // "list" | "map"

  const loadFarms = useCallback(async () => {
    const { data, error } = await fetchWindFarms();
    if (error) throw error;
    setFarms(data || []);
  }, []);

  useEffect(() => {
    let active = true;
    const load = async () => {
      try {
        const { data: mfrData, error: mfrError } = await supabase
          .from("manufacturers")
          .select("id, name, manufacturer_models(id, model, capacity_mw)")
          .order("name")
          .order("model", { referencedTable: "manufacturer_models" });
        if (mfrError) throw mfrError;
        const { data: stateData, error: stateError } = await supabase.from("mx_states").select("code, name").order("name");
        if (stateError) throw stateError;
        await loadFarms();
        if (active) {
          setManufacturers(mfrData || []);
          setStates(stateData || []);
        }
      } catch (error) {
        console.error("Error cargando parques:", error);
        toast({ title: tx("Error al cargar parques"), description: error.message, variant: "destructive" });
      } finally {
        if (active) setLoading(false);
      }
    };
    load();
    return () => {
      active = false;
    };
  }, [loadFarms]);

  // Alta: vista previa, todavía no escribe en la base
  const handleCreate = (e) => {
    e.preventDefault();
    const problem = validateForm(createForm);
    if (problem) {
      toast({ title: tx("Revisa el formulario"), description: problem, variant: "destructive" });
      return;
    }
    toast({
      title: tx("Vista previa"),
      description: tx("Guardar parques nuevos estará disponible cuando la base de datos tenga los campos nuevos."),
    });
  };

  const openEdit = (farm) => {
    setEditing(farm);
    setEditForm(farmToForm(farm, manufacturers));
  };

  const closeEdit = useCallback(() => {
    setEditing(null);
    setEditForm(EMPTY_FORM);
  }, []);

  // Escape cierra la hoja de edición
  useEffect(() => {
    if (!editing) return undefined;
    const onKeyDown = (e) => {
      if (e.key === "Escape") closeEdit();
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [editing, closeEdit]);

  const handleSaveEdit = async (e) => {
    e.preventDefault();
    if (!editing) return;
    const problem = validateForm(editForm);
    if (problem) {
      toast({ title: tx("Revisa el formulario"), description: problem, variant: "destructive" });
      return;
    }
    setSaving(true);
    try {
      const { data: saved, error } = await supabase.from("wind_farms").update(formToDb(editForm, manufacturers)).eq("id", editing.id).select("id");
      if (error) throw error;
      if (!saved || saved.length === 0) throw new Error(tx("No tienes permiso para modificar este registro."));
      await loadFarms();
      toast({ title: tx("Parque actualizado"), description: editForm.name });
      closeEdit();
    } catch (error) {
      console.error("Error guardando parque:", error);
      toast({ title: tx("No se pudo guardar"), description: tx("Intenta de nuevo o avisa al administrador."), variant: "destructive" });
    } finally {
      setSaving(false);
    }
  };

  // Con coordenadas van al mapa (filtro solo por nombre); sin coordenadas se quedan en la lista.
  // Valores ya usados por otros parques (desarrollador, esquema de mercado): sugerencias del formulario
  const suggestions = useMemo(() => {
    const distinct = (key) => [...new Set(farms.map((f) => f[key]).filter(Boolean))].sort((a, b) => a.localeCompare(b, "es", { sensitivity: "base" }));
    return { developer: distinct("developer"), market_scheme: distinct("market_scheme") };
  }, [farms]);
  const located = useMemo(() => farms.filter((f) => f.lat != null && f.lon != null), [farms]);
  const pending = useMemo(() => farms.filter((f) => f.lat == null || f.lon == null), [farms]);
  // Lista y mapa buscan solo por nombre.
  const visibleFarms = useMemo(() => filterFarms(pending, search, ["name"]), [pending, search]);
  const mapFarms = useMemo(() => filterFarms(located, search, ["name"]), [located, search]);

  // Quién entra lo decide el RegistryGuard del registro «pe» (my_registry_access, la misma regla que la RLS).
  return (
    <>
      <MotionConfig reducedMotion="user">
        <Helmet>
          <title>{tx("Gestión de Parques Eólicos")} - VINDGROUP</title>
          <meta name="description" content={tx("Alta y consulta de parques eólicos, fabricantes y aerogeneradores.")} />
        </Helmet>

        <div className="min-h-[calc(100vh-4rem)] w-full bg-background p-4 text-ink sm:p-8">
          <div className="mx-auto max-w-7xl space-y-6">
            <Reveal>
              <PageHeader
                icon={<Wind size={24} />}
                overline={tx("Gestión de activos eólicos")}
                title={tx("Gestión de Parques Eólicos")}
                description={tx("Registra y consulta los parques eólicos, sus fabricantes y sus aerogeneradores.")}
              />
            </Reveal>

            {/* Creación de parque */}
            <BentoCard
              as={motion.section}
              flat
              initial={{ opacity: 0, y: 6 }}
              animate={{ opacity: 1, y: 0 }}
              transition={{ ...FADE, delay: 0.05 }}
              aria-labelledby="create-wf-title"
            >
              <button
                type="button"
                onClick={() => setCreateOpen((o) => !o)}
                aria-expanded={createOpen}
                aria-controls="create-wind-farm-panel"
                className={`flex w-full items-center justify-between gap-3 px-4 py-4 text-left sm:px-5 ${FOCUS} focus-visible:ring-inset focus-visible:ring-offset-0`}
              >
                <span className="flex min-w-0 items-center gap-3">
                  <span aria-hidden="true" className="flex h-10 w-10 shrink-0 items-center justify-center rounded-md border border-brand/30 bg-brand/10 text-brand">
                    <Plus size={20} />
                  </span>
                  <span className="min-w-0">
                    <span id="create-wf-title" className="block text-base font-semibold text-ink">{tx("Nuevo Parque Eólico")}</span>
                    <span className="block text-xs text-ink-muted">{tx("Da de alta un parque, su fabricante y sus aerogeneradores.")}</span>
                  </span>
                </span>
                <ChevronDown size={20} aria-hidden="true" className={`shrink-0 text-ink-muted transition-transform ${createOpen ? "rotate-180" : ""}`} />
              </button>

              {createOpen && (
                <form id="create-wind-farm-panel" onSubmit={handleCreate} className="space-y-4 border-t border-line-subtle p-4 sm:p-5">
                  <WindFarmFields
                    idPrefix="create"
                    values={createForm}
                    manufacturers={manufacturers}
                    states={states}
                    suggestions={suggestions}
                    onChange={(key, value) => setCreateForm((prev) => ({ ...prev, [key]: value }))}
                  />
                  <div className="flex flex-col-reverse gap-3 border-t border-line-subtle pt-4 sm:flex-row sm:justify-end">
                    <button type="button" onClick={() => setCreateForm(EMPTY_FORM)} className={BTN_SECONDARY}>
                      <RotateCcw size={15} aria-hidden="true" />
                      {tx("Limpiar formulario")}
                    </button>
                    <button type="submit" className={`${BTN_PRIMARY} sm:min-w-[220px]`}>
                      <Save size={16} aria-hidden="true" />
                      {tx("Guardar parque eólico")}
                    </button>
                  </div>
                </form>
              )}
            </BentoCard>

            {/* Parques existentes: lista o mapa, con la misma búsqueda */}
            <BentoCard
              as={motion.section}
              flat
              initial={{ opacity: 0, y: 6 }}
              animate={{ opacity: 1, y: 0 }}
              transition={{ ...FADE, delay: 0.1 }}
              aria-labelledby="existing-wf-title"
            >
              <div className="space-y-3 border-b border-line-subtle px-4 py-4 sm:px-5">
                <div className="flex flex-wrap items-center justify-between gap-3">
                  <div className="min-w-0">
                    <h2 id="existing-wf-title" className={OVERLINE}>
                      {tx("Parques existentes")}
                    </h2>
                    <p className="mt-1 text-xs tabular-nums text-ink-muted">
                      {view === "map"
                        ? `${located.length} / ${farms.length} ${tx("parques con coordenadas")}`
                        : `${pending.length} / ${farms.length} ${tx("parques sin coordenadas")}`}
                    </p>
                  </div>
                  <div role="group" aria-label={tx("Vista")} className="inline-flex rounded-md border border-line-subtle p-0.5">
                    {[
                      { key: "list", label: tx("Lista"), icon: List },
                      { key: "map", label: tx("Mapa"), icon: MapIcon },
                    ].map((opt) => (
                      <button
                        key={opt.key}
                        type="button"
                        aria-pressed={view === opt.key}
                        onClick={() => setView(opt.key)}
                        className={`inline-flex items-center gap-1.5 rounded-sm px-3 py-1.5 text-xs font-medium transition-colors ${FOCUS} ${
                          view === opt.key ? "bg-brand/10 text-brand" : "text-ink-muted hover:text-ink"
                        }`}
                      >
                        <opt.icon size={14} aria-hidden="true" />
                        {opt.label}
                      </button>
                    ))}
                  </div>
                </div>

                <SearchField
                  value={search}
                  onChange={setSearch}
                  label={tx("Buscar parque")}
                  placeholder={tx("Buscar por nombre")}
                />
              </div>

              <div className="p-4 sm:p-5">
                {loading ? (
                  <div className="flex items-center justify-center py-12">
                    <LoadingSpinner size="md" text={tx("Cargando...")} />
                  </div>
                ) : farms.length === 0 ? (
                  <EmptyState>{tx("Aún no hay parques eólicos registrados.")}</EmptyState>
                ) : view === "map" ? (
                  <WindFarmsMap farms={mapFarms} onEdit={openEdit} />
                ) : pending.length === 0 ? (
                  <EmptyState>{tx("Todos los parques tienen ubicación y están en el mapa.")}</EmptyState>
                ) : visibleFarms.length === 0 ? (
                  <EmptyState>{tx("Ningún parque coincide con la búsqueda")}</EmptyState>
                ) : (
                  <ul className="grid grid-cols-1 gap-4 md:grid-cols-2 xl:grid-cols-3">
                    {visibleFarms.map((farm) => (
                      <WindFarmCard key={farm.id} farm={farm} onEdit={openEdit} />
                    ))}
                  </ul>
                )}
              </div>
            </BentoCard>
          </div>
        </div>

        {/* Hoja de edición */}
        <AnimatePresence>
          {editing && (
            <motion.div
              initial={{ opacity: 0 }}
              animate={{ opacity: 1 }}
              exit={{ opacity: 0 }}
              transition={FADE}
              className="fixed inset-0 z-50 flex items-stretch justify-center bg-surface-base/70 sm:items-center sm:p-4"
              onClick={closeEdit}
            >
              <motion.div
                role="dialog"
                aria-modal="true"
                aria-labelledby="edit-wf-title"
                initial={{ opacity: 0, y: 12 }}
                animate={{ opacity: 1, y: 0 }}
                exit={{ opacity: 0, y: 12 }}
                transition={FADE}
                className="flex h-full w-full flex-col overflow-hidden bg-surface-panel sm:h-auto sm:max-h-[92vh] sm:max-w-4xl sm:rounded-md sm:border sm:border-line-subtle"
                onClick={(e) => e.stopPropagation()}
              >
                <div className="flex shrink-0 items-start justify-between gap-4 border-b border-line-subtle px-4 py-4 sm:px-6">
                  <div className="flex min-w-0 items-start gap-3">
                    <span aria-hidden="true" className="flex h-10 w-10 shrink-0 items-center justify-center rounded-md border border-brand/30 bg-brand/10 text-brand">
                      <Pencil size={18} />
                    </span>
                    <div className="min-w-0">
                      <p className={OVERLINE}>{tx("Editar parque")}</p>
                      <h2 id="edit-wf-title" className="truncate text-lg font-semibold text-ink sm:text-xl">{editing.name}</h2>
                    </div>
                  </div>
                  <button
                    type="button"
                    onClick={closeEdit}
                    aria-label={tx("Cerrar")}
                    className={`flex h-10 w-10 shrink-0 items-center justify-center rounded-md border border-line-subtle text-ink-muted transition-colors hover:border-line-medium hover:text-ink ${FOCUS}`}
                  >
                    <X size={18} aria-hidden="true" />
                  </button>
                </div>

                <form id="edit-wind-farm-form" onSubmit={handleSaveEdit} className="flex-1 space-y-4 overflow-y-auto p-4 sm:p-6">
                  <WindFarmFields
                    idPrefix="edit"
                    values={editForm}
                    manufacturers={manufacturers}
                    states={states}
                    suggestions={suggestions}
                    onChange={(key, value) => setEditForm((prev) => ({ ...prev, [key]: value }))}
                  />
                </form>

                <div className="flex shrink-0 flex-col-reverse gap-3 border-t border-line-subtle bg-surface-panel px-4 py-3 sm:flex-row sm:justify-end sm:px-6">
                  <button type="button" onClick={closeEdit} className={BTN_SECONDARY}>
                    {tx("Cancelar")}
                  </button>
                  <button type="submit" form="edit-wind-farm-form" disabled={saving} className={`${BTN_PRIMARY} sm:min-w-[180px]`}>
                    <Save size={16} aria-hidden="true" />
                    {saving ? tx("Guardando...") : tx("Guardar cambios")}
                  </button>
                </div>
              </motion.div>
            </motion.div>
          )}
        </AnimatePresence>
      </MotionConfig>
    </>
  );
};

export default WindFarmsPage;
