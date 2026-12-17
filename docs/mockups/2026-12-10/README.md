# Mockups I0–I3 · 10 dic 2026

Referencia visual aprobada para el front-end por rol. Son archivos de un lienzo de diseño (HTML con plantillas `{{…}}`, `<sc-for>`, `<sc-if>` y una clase `Component` con `renderVals()`): **no se copian al código**, se leen para replicar estructura, textos, estados y comportamiento con los componentes y tokens VINDGROUP del repo.

| Archivo | Pantalla | Plantilla del spec |
|---|---|---|
| `SideNav.dc.html` | Menú por hubs y permisos por rol (matriz `A` en el script) | — |
| `Main.dc.html` | Proyectos · lista (5 estados por tweak `estado`) | `ListTemplate` |
| `ProjectWizard.dc.html` | Nuevo proyecto · 4 pasos con autosave | `WizardTemplate` |
| `ProjectDetail.dc.html` | Detalle con ciclo de vida, pestañas y panel lateral | `DetailTemplate` |
| `Panel.dc.html` | Mi panel por rol (tweaks `lunes`, `variosRoles`, `propuestas`) | `DashboardTemplate` / `ReviewQueueTemplate` / `TreeBrowserTemplate` |
| `Header.dc.html` | **Solo referencia: NO se implementa** (el header actual no se toca) | — |

Los datos son de ejemplo: van a `src/data/fixtures/`.
