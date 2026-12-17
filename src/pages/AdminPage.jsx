import { tx } from "@/i18n/tx";
import React, { useState, useEffect } from "react";
import { Helmet } from "react-helmet";
import { useTranslation } from "react-i18next";
import { MotionConfig } from "framer-motion";
import { Users, Shield, Terminal, Wrench, User } from "lucide-react";
import DeleteUserDialog from "@/pages/admin/DeleteUserDialog";
import { supabase } from "@/lib/supabase";
import { fetchAllPeople } from "@/utils/people";
import { useOptionalPermissions } from "@/contexts/PermissionsContext";
import { toast } from "@/components/ui/use-toast";
import { isMasterDevEmail } from "@/lib/masterDev";
import { ROLE_LABELS, TI_ROLE_KEYS } from "@/lib/permissions/catalog";
import { createStaffAccess } from "@/lib/createStaffAccess";
import TempPasswordDialog from "@/components/admin/TempPasswordDialog";
import LoadingSpinner from "@/components/LoadingSpinner";
import PageHeader from "@/components/layout/PageHeader";
import BentoCard from "@/components/ui/BentoCard";
import KpiGrid from "@/components/ui/KpiGrid";
import KpiMetric from "@/components/ui/KpiMetric";
import Reveal from "@/components/ui/Reveal";
import UsersSection from "@/pages/admin/UsersSection";
import CollaboratorsByPositionSection from "@/pages/admin/CollaboratorsByPositionSection";
import ChangeEmailDialog from "@/pages/admin/ChangeEmailDialog";
import { ICON_BLUE } from "@/pages/admin/adminStyles";
// import UserManagement from '@/components/UserManagement';

// Tarjeta de estadísticas de cada rol fino: TI → «Desarrolladores», técnicos de campo → «Técnicos», cliente →
// «Clientes» y el resto del personal → «Gerencia». Sin rol no cuenta en ninguna (sí en el total).
const FIELD_TECH_KEYS = Object.freeze(["repairer", "auxiliar"]);
const statsGroupOf = (roleKey) => {
  if (!roleKey) return null;
  if (TI_ROLE_KEYS.includes(roleKey)) return "dev";
  if (roleKey === "client") return "client";
  if (FIELD_TECH_KEYS.includes(roleKey)) return "technician";
  return "management";
};

const AdminPage = () => {
  const { t } = useTranslation("common");
  const [users, setUsers] = useState([]);
  const [loading, setLoading] = useState(true);
  const [currentUserId, setCurrentUserId] = useState(null);
  const [emailTarget, setEmailTarget] = useState(null); // usuario al que se le cambia el correo (diálogo abierto)
  const [deleteTarget, setDeleteTarget] = useState(null); // usuario a eliminar (doble confirmación abierta)
  const [currentUserEmail, setCurrentUserEmail] = useState("");
  const isMaster = isMasterDevEmail(currentUserEmail);
  // Permisos de usuarios (per_05; la base los vuelve a validar): eliminar es de RH y el Master Dev (RN-CTA-08);
  // dar acceso, de RH y TI (RN-CTA-03).
  const perms = useOptionalPermissions();
  // Quien no es de TI (p. ej. RH) gestiona usuarios como un dev que no es el Master, con una excepción: no toca cuentas
  // de TI. Quien llama es de TI si su rol fino lo es (la base también lo exige).
  const callerIsDev = isMaster || TI_ROLE_KEYS.includes(perms?.realRoleKey);
  const canDelete = isMaster || Boolean(perms?.can?.("users:delete"));
  const [issued, setIssued] = useState(null); // acceso recién creado (contraseña temporal, se muestra una sola vez)
  const [searchTerm, setSearchTerm] = useState("");
  const [filterRole, setFilterRole] = useState("all");
  const [stats, setStats] = useState({
    totalUsers: 0,
    roleCounts: { dev: 0, management: 0, technician: 0, client: 0 },
  });

  useEffect(() => {
    loadAdminData();
    supabase.auth.getUser().then(({ data }) => {
      setCurrentUserId(data?.user?.id ?? null);
      setCurrentUserEmail(data?.user?.email ?? "");
    });
  }, []);

  // silent = recarga en segundo plano (tras cambiar un rol o un correo): la tabla sigue montada en vez de
  // cambiarse por el spinner, así no se pierden el scroll, el foco ni el menú abierto.
  const loadAdminData = async ({ silent = false } = {}) => {
    try {
      if (!silent) setLoading(true);

      // Cargar usuarios: personal (staff_members) + clientes (user_profiles), del más reciente al más antiguo.
      const usersData = await fetchAllPeople();

      setUsers(usersData);

      // Calcular estadísticas: total y cuántos usuarios hay de cada grupo de rol fino
      const roleCounts = { dev: 0, management: 0, technician: 0, client: 0 };
      (usersData || []).forEach((u) => {
        const group = statsGroupOf(u.role_key);
        if (group) roleCounts[group] += 1;
      });

      setStats({
        totalUsers: usersData?.length || 0,
        roleCounts,
      });
    } catch (error) {
      console.error("Error loading admin data:", error);
      toast({
        title: t("messages.error"),
        description: t("admin.messages.loadError"),
        variant: "destructive",
      });
    } finally {
      if (!silent) setLoading(false);
    }
  };

  // Cambia el rol de la plataforma de una cuenta de personal (DEV master, DEV, Técnico, HSE…). La base valida quién puede
  // (set_user_role_key).
  const assignRoleKey = async (userId, newRoleKey) => {
    // Reglas del Master Dev (la BD las vuelve a validar):
    // solo él asigna «Desarrollador», su fila está protegida y los demás no cambian su propio rol.
    const target = users.find((u) => u.id === userId);
    if (!callerIsDev && TI_ROLE_KEYS.includes(target?.role_key)) return; // quien no es de TI no toca cuentas de TI
    if (isMasterDevEmail(target?.email)) return;
    if (!isMaster && (userId === currentUserId || newRoleKey === "ti_dev")) return;
    try {
      const { error } = await supabase.rpc("set_user_role_key", {
        target_user_id: userId,
        new_role_key: newRoleKey,
      });

      if (error) throw error;

      // La fila cambia al momento; la recarga silenciosa confirma con lo que guardó la base.
      setUsers((prev) => prev.map((u) => (u.id === userId ? { ...u, role_key: newRoleKey } : u)));
      toast({
        title: t("messages.success"),
        description: t("admin.messages.roleUpdated", { role: tx(ROLE_LABELS[newRoleKey] ?? newRoleKey) }),
        variant: "default",
      });

      loadAdminData({ silent: true });
    } catch (error) {
      console.error("Error updating user role:", error);
      toast({
        title: t("messages.error"),
        description: error.message || t("admin.messages.roleUpdateError"),
        variant: "destructive",
      });
    }
  };

  // Las cuentas nuevas ya no se registran a mano aquí: nacen desde el alta del colaborador o con «Crear acceso» en
  // «Colaboradores por puesto» (contraseña temporal y rol por puesto).

  // Mensaje legible del cuerpo de una Edge Function (o de su equivalente local en Docker).
  const functionErrorMessage = async (error) => {
    try {
      return (await error?.context?.json?.())?.error || "";
    } catch {
      return "";
    }
  };

  // Eliminar la cuenta completa (ficha, accesos y sesiones se van en cascada; la bitácora la conserva).
  // Devuelve "" si salió bien o el mensaje a mostrar dentro del diálogo.
  const deleteUser = async () => {
    const target = deleteTarget;
    const { error } = await supabase.functions.invoke("admin-delete-user", {
      body: { target_user_id: target.id },
    });
    if (error) return (await functionErrorMessage(error)) || tx("No se pudo completar la operación.");
    setDeleteTarget(null);
    toast({ title: tx("Usuario eliminado"), description: target.full_name?.trim() || target.email });
    await loadAdminData({ silent: true });
    return "";
  };

  // Dar acceso a un colaborador que aún no tiene cuenta (RH y TI): rol por puesto y contraseña temporal.
  const canCreateAccess = isMaster || Boolean(perms?.can?.("users:create"));
  const createAccessFor = async (row) => {
    const res = await createStaffAccess({ name: row.name, email: row.email, roleKey: row.roleKey });
    if (!res.ok) {
      toast({
        title: tx("No se pudo crear el acceso"),
        description: res.message || tx("Intenta de nuevo o avisa al administrador."),
        variant: "destructive",
      });
      return;
    }
    setIssued(res.access);
    await loadAdminData({ silent: true }); // la cuenta nueva aparece de inmediato en «Usuarios registrados»
  };

  const filteredUsers = users.filter((user) => {
    const matchesSearch =
      user.email.toLowerCase().includes(searchTerm.toLowerCase()) ||
      user.full_name?.toLowerCase().includes(searchTerm.toLowerCase());
    const matchesRole = filterRole === "all" || user.role_key === filterRole;
    return matchesSearch && matchesRole;
  });

  if (loading) {
    return (
      <div className="flex min-h-[calc(100vh-4rem)] items-center justify-center bg-background">
        <LoadingSpinner size="lg" text={t("admin.loading")} />
      </div>
    );
  }

  return (
    <MotionConfig reducedMotion="user">
      <Helmet>
        <title>{t("admin.title")} - VINDGROUP</title>
      </Helmet>

      <div className="min-h-[calc(100vh-4rem)] w-full bg-background p-4 text-ink sm:p-8">
        <div className="mx-auto max-w-7xl space-y-6">
          {/* Encabezado */}
          <Reveal>
            <PageHeader
              icon={<Shield size={24} />}
              overline={tx("Gestión de activos eólicos")}
              title={t("admin.title", "Gestión de Usuarios")}
              description={t("admin.subtitle", "Gestiona el personal interno y los clientes de la plataforma")}
            />
          </Reveal>

          {/* Estadísticas */}
          <Reveal delay={0.05}>
            <BentoCard as="section" flat aria-label={t("admin.title", "Gestión de Usuarios")}>
              <KpiGrid className="lg:grid-cols-5">
                <KpiMetric className="p-5" label={t("admin.stats.totalUsers")} value={stats.totalUsers} icon={<Users size={18} />} iconClassName={ICON_BLUE} />
                <KpiMetric
                  className="p-5"
                  label={t("admin.stats.developers")}
                  value={stats.roleCounts.dev}
                  icon={<Terminal size={18} />}
                  iconClassName="text-ink-muted"
                />
                <KpiMetric
                  className="p-5"
                  label={t("admin.stats.management")}
                  value={stats.roleCounts.management}
                  icon={<Shield size={18} />}
                  iconClassName="text-brand"
                />
                <KpiMetric
                  className="p-5"
                  label={t("admin.stats.technicians")}
                  value={stats.roleCounts.technician}
                  icon={<Wrench size={18} />}
                  iconClassName="text-info"
                />
                <KpiMetric
                  className="p-5"
                  label={t("admin.stats.clients")}
                  value={stats.roleCounts.client}
                  icon={<User size={18} />}
                  iconClassName="text-status-done"
                />
              </KpiGrid>
            </BentoCard>
          </Reveal>

          {/* Gestión de Usuarios */}
          <Reveal delay={0.1}>
            <UsersSection
              users={filteredUsers}
              searchTerm={searchTerm}
              onSearchChange={setSearchTerm}
              filterRole={filterRole}
              onFilterRoleChange={setFilterRole}
              currentUserId={currentUserId}
              onChangeEmail={setEmailTarget}
              isMaster={isMaster}
              callerIsDev={callerIsDev}
              onRoleChange={assignRoleKey}
              canDelete={canDelete}
              onDelete={setDeleteTarget}
            />
          </Reveal>

          {/* Colaboradores activos con el rol que les toca por su puesto, y si ya tienen cuenta */}
          <Reveal delay={0.12}>
            <CollaboratorsByPositionSection accounts={users} onCreateAccess={canCreateAccess ? createAccessFor : undefined} />
          </Reveal>

        </div>
      </div>

      <TempPasswordDialog access={issued} onClose={() => setIssued(null)} />

      {deleteTarget && (
        <DeleteUserDialog user={deleteTarget} onClose={() => setDeleteTarget(null)} onConfirm={deleteUser} />
      )}

      {emailTarget && (
        <ChangeEmailDialog
          user={emailTarget}
          onClose={() => setEmailTarget(null)}
          onDone={() => loadAdminData({ silent: true })} // recarga la tabla con el correo nuevo
        />
      )}
    </MotionConfig>
  );
};

export default AdminPage;
