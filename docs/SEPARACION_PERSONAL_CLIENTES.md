# Separación de personal interno y clientes

Propuesta para revisión · 3 de diciembre de 2026 · Estado: **aplicado y probado solo en Docker local** (la nube no se
ha tocado).

## 1. Qué se pidió

- `user_profiles` debe guardar **solo clientes**. Los clientes entran por invitación de Supabase Authentication.
- El **personal interno** (dev, gerencia y técnicos) debe estar **aparte**. No entra por invitación: nosotros le
  creamos la cuenta y después cambia su contraseña desde su Perfil.
- Solo **dev y gerencia** pueden ver la sección donde se gestionan y registran usuarios.

## 2. Cómo estaba antes

Todos vivían en `user_profiles`, clientes y personal mezclados, distinguidos solo por la columna `role`. Todas las
reglas de seguridad (RLS) leían el rol desde ahí.

`project_access` ya existía, pero **no es una tabla de personas**. Es la tabla que une personas con proyectos:
«esta persona puede ver este proyecto».

## 3. Cómo queda

```
auth.users        → CUENTA para iniciar sesión (correo + contraseña). La administra Supabase.
   │
   ├── user_profiles   → FICHA del CLIENTE        (nombre, correo, rol = client)
   │
   └── staff_members   → FICHA del PERSONAL       (nombre, correo, rol, sub-rol, estado)   ← tabla nueva

projects          → los PROYECTOS
project_access    → VÍNCULO persona ↔ proyecto   (una fila por persona y por proyecto)
```

```mermaid
erDiagram
  AUTH_USERS ||--o| USER_PROFILES : "cliente"
  AUTH_USERS ||--o| STAFF_MEMBERS : "personal interno"
  AUTH_USERS ||--o{ PROJECT_ACCESS : "asignado a"
  PROJECTS   ||--o{ PROJECT_ACCESS : "tiene asignados"
```

Una persona es **cliente o personal, nunca las dos cosas**. La base lo impide con un trigger, y `user_profiles` tiene
un CHECK que solo admite el rol `client`.

| Tabla | Para qué sirve | Una fila por… |
|---|---|---|
| `auth.users` | Iniciar sesión | cuenta |
| `user_profiles` | Datos del cliente | cliente |
| `staff_members` | Datos y rol del personal interno | persona del personal |
| `project_access` | Qué proyectos ve cada quien | persona **y** proyecto |

## 4. Por qué una tabla nueva y no guardar al personal en `project_access`

Se evaluó y no conviene, por cómo está construida `project_access`:

1. **Alguien sin proyecto no cabe.** Su clave es `(project_id, user_id)` y `project_id` es obligatorio. Un técnico
   recién contratado, sin proyecto todavía, no tendría dónde registrarse.
2. **Los datos se repetirían.** Un técnico en 3 proyectos serían 3 filas, cada una con su nombre, correo y rol. Al
   cambiarle el rol habría que tocar las 3, y si una queda distinta no se sabe cuál manda.
3. **Se borraría gente sin querer.** Los triggers de `projects` crean y borran filas de `project_access` cuando
   cambia el equipo del proyecto (`staff_list`). Quitar a un técnico de su último proyecto borraría también su
   ficha, y perdería el acceso a la plataforma.
4. **Los clientes también están ahí.** Hoy un cliente ve sus proyectos porque tiene fila en `project_access`, así
   que esa tabla no sería «solo personal».

Con `staff_members`, cada persona tiene **una sola ficha**, y `project_access` se queda con su función original:
asignar proyectos. **No hay datos repetidos**, porque `project_access` no guarda nombre ni correo, solo `user_id` y
`project_id`.

## 5. Cómo funciona cada caso

**Alta de un cliente.** Se invita desde Supabase Authentication. Al crearse la cuenta, la base genera su ficha en
`user_profiles` con rol `client`. El rol nunca se toma de los datos que manda el propio usuario al registrarse, así
que nadie puede darse rol `dev` a sí mismo.

**Alta de personal interno.** En *Gestión de Usuarios → Registrar Usuario* (solo dev y gerencia) se capturan
nombre, correo, rol, sub-rol (obligatorio para Gerencia) y una contraseña inicial. En un solo paso se crean:
1. La **cuenta** en `auth.users`, con la que la persona ya puede iniciar sesión.
2. La **ficha** en `staff_members`, que le da su rol.

La persona cambia su contraseña desde su Perfil.

**Iniciar sesión.** Se valida contra `auth.users`. El rol se busca primero en `staff_members` y, si no está ahí, en
`user_profiles`.

**Qué proyectos ve cada quien.**

| Rol | Proyectos |
|---|---|
| Dev y gerencia | Todos |
| Técnico | Solo los asignados en `project_access`, y puede editarlos |
| Cliente | Solo los asignados en `project_access`, en solo lectura |

**Cómo se llena `project_access`.** Nadie la llena a mano. Se actualiza sola desde el proyecto: al agregar a
alguien al equipo (`staff_list`) se crea su fila y al quitarlo se borra. También se crea cuando su correo aparece
como responsable del parque, líder técnico o revisor.

**El rol se edita en la ficha, no en `project_access`.** El personal cambia de rol en Gestión de Usuarios
(`staff_members`). El rol de un cliente no se cambia desde ahí. `project_access` tiene una columna `role`, pero es
solo una copia del momento de la asignación: ninguna regla de seguridad la usa, y la aplicación ya no la lee.

## 6. Reglas que se conservan

- Solo el Master Dev puede asignar o registrar el rol `dev`, y su cuenta está protegida.
- Gerencia no modifica cuentas dev, y nadie cambia su propio rol.
- Gerencia siempre lleva sub-rol (Administrativo, RH o Calidad), y ese sub-rol decide qué registros del Centro
  Administrativo ve.
- No existe activar o desactivar cuentas desde la aplicación.

**Eliminar usuarios** (agregado el 3 de diciembre). Solo el **Master Dev** y la **gerencia con sub-rol RH** ven el
botón *Eliminar*.
- Nadie se elimina a sí mismo y la cuenta del Master Dev no se puede eliminar.
- RH no elimina cuentas dev; el Master sí. Aplica tanto a personal como a clientes.
- La acción pide **dos confirmaciones**: primero un aviso, y después hay que escribir el correo exacto de la persona.
- Se borra la cuenta completa con su ficha, sus asignaciones y sus sesiones, y se la quita del equipo de sus
  proyectos.
- La bitácora conserva el registro y quién lo eliminó.

## 7. Qué se cambió

**Base de datos (solo Docker).** Los borradores están en `supabase/proposals/`:

| Archivo | Contenido |
|---|---|
| `staff_01_split_staff_members.sql` | Crea `staff_members` y mueve al personal fuera de `user_profiles`. `project_access` pasa a apuntar a `auth.users`. Adapta `handle_new_user` y las funciones de seguridad (`is_admin`, `is_dev`, `is_staff`, `get_current_user_role`, permisos de proyectos, auditoría, `update_user_role`). |
| `staff_02_fix_single_identity.sql` | Corrige un error del trigger que impide estar en las dos tablas. |
| `staff_03_register_staff_member_docker.sql` | Alta directa de personal con contraseña inicial. **Solo para Docker** (ver §8). |
| `staff_04_delete_user_account.sql` | Eliminar cuentas (Master Dev y RH). Incluye la verificación de permisos `admin_delete_user_precheck`, que también usará la nube, y el trigger que quita a la persona del equipo de sus proyectos. La función `delete_user_account` es **solo para Docker** (ver §8). |

**Aplicación.**
- El menú del perfil muestra *Gestión de Usuarios* (antes *Configuración*), solo para dev y gerencia.
- Botón *Registrar Usuario* con su formulario.
- La tabla de usuarios no permite cambiar el rol de un cliente.
- Toda lectura de rol, nombre y correo sale de `staff_members` o `user_profiles`.

**Pruebas.** Todos los casos se probaron con usuarios reales y la seguridad de la base activa, en transacciones que
se revierten para no dejar datos:
- Qué puede hacer dev, gerencia, técnico y cliente.
- Un alta con invitación y un registro que intenta darse rol `dev`.
- Correo repetido, contraseña débil y gerencia sin sub-rol.

Eliminar usuarios se probó con los mismos 8 casos de permisos.

En la aplicación pasan 862 de 863 pruebas automáticas; la que falla es de otro cambio en curso y pasa sola. El build
se compila bien.

## 8. Qué falta para llevarlo a la nube

1. **Convertir `staff_01` y `staff_02` en una migración oficial** y repetir las pruebas en el proyecto de pruebas.
2. **Crear la Edge Function `admin-create-staff-user`.** En la nube las cuentas las crea Supabase; insertarlas a mano
   en `auth.users`, como hace `staff_03` en Docker, no es seguro allí. La función usaría la llave de servicio y
   llamaría a `auth.admin.createUser`, con el rol en `app_metadata`. La base ya convierte eso en la ficha de
   `staff_members`. La aplicación ya llama a esa función, así que no hay que tocar el frontend.
3. **Crear la Edge Function `admin-delete-user`.** Llamaría a `admin_delete_user_precheck` con la sesión de quien
   elimina y después a `auth.admin.deleteUser`. Las cascadas y el trigger de proyectos hacen el resto.
4. **Corregir el equipo (`staff_list`) de dos proyectos.** Se detectó en la copia de Docker:
   - **«DEMO»** cita a un usuario que ya no existe.
   - **«INSPECCION PALAS OAXACA 4»** tiene a un cliente dentro del equipo.

   Desde la separación, el equipo de un proyecto solo admite personal interno. Mientras no se corrijan, no se puede
   editar el equipo de esos proyectos, ni eliminar a una persona que forme parte de él. Hay que revisar lo mismo en la
   nube antes de migrar, y decidir si al cliente se le quita del equipo o se le da acceso a ese proyecto de otra forma.
5. **Decisiones pendientes:**
   - **Clientes y `project_access`.** Hoy los clientes ven sus proyectos por esa tabla. Se recomienda dejarlo así;
     la alternativa es darles acceso por su empresa.
   - **Columna `project_access.role`.** Sobra. Se puede eliminar más adelante.
   - **`staff_invitations`.** Quedó sin uso al cambiar a alta directa. Se puede retirar.
