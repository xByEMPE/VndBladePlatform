import { ROLE_KEYS } from './catalog';

/** Roles que se pueden dar al crear un acceso o cambiar el rol de una cuenta: todos menos cliente y DEV master; «Desarrollador» solo lo da el DEV master. */
export const grantableRoles = (isMaster) => ROLE_KEYS.filter((k) => k !== 'client' && k !== 'ti_lead' && (k !== 'ti_dev' || isMaster));
