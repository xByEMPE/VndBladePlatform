import { tx } from "@/i18n/tx";
import React, { useState, useEffect } from "react";
import { Helmet } from "react-helmet";
import { useTranslation } from "react-i18next";
import { MotionConfig } from "framer-motion";
import { Users, Shield, Terminal, Wrench, User } from "lucide-react";
import { supabase } from "@/lib/supabase";
import { toast } from "@/components/ui/use-toast";
import { isMasterDevEmail } from "@/lib/masterDev";
import LoadingSpinner from "@/components/LoadingSpinner";
import PageHeader from "@/components/layout/PageHeader";
import BentoCard from "@/components/ui/BentoCard";
import KpiGrid from "@/components/ui/KpiGrid";
import KpiMetric from "@/components/ui/KpiMetric";
import Reveal from "@/components/ui/Reveal";
import UsersSection from "@/pages/admin/UsersSection";
import ChangeEmailDialog from "@/pages/admin/ChangeEmailDialog";
import { ICON_BLUE } from "@/pages/admin/adminStyles";
// import UserManagement from '@/components/UserManagement';

const AdminPage = () => {
  const { t } = useTranslation("common");
  const [users, setUsers] = useState([]);
  const [loading, setLoading] = useState(true);
  const [currentUserId, setCurrentUserId] = useState(null);
  const [emailTarget, setEmailTarget] = useState(null); // usuario al que se le cambia el correo (diálogo abierto)
  const [currentUserEmail, setCurrentUserEmail] = useState("");
  const isMaster = isMasterDevEmail(currentUserEmail);
  // Gerencia gestiona usuarios como un dev que no es el Master, con una excepción: no toca cuentas dev.
  // La base también lo exige.
  const currentRole = users.find((u) => u.id === currentUserId)?.role;
  const callerIsDev = isMaster || currentRole === "dev";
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

      // Cargar usuarios
      const { data: usersData, error: usersError } = await supabase
        .from("user_profiles")
        .select("*")
        .order("created_at", { ascending: false });

      if (usersError) throw usersError;

      setUsers(usersData || []);

      // Calcular estadísticas: total y cuántos usuarios hay de cada rol
      const roleCounts = { dev: 0, management: 0, technician: 0, client: 0 };
      (usersData || []).forEach((u) => {
        if (u.role in roleCounts) roleCounts[u.role] += 1;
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

  const updateUserRole = async (userId, newRole, newSubRole = null) => {
    // Reglas del Master Dev (la BD las vuelve a validar):
    // solo él asigna 'dev', su fila está protegida y los demás no cambian su propio rol.
    const target = users.find((u) => u.id === userId);
    if (!callerIsDev && target?.role === "dev") return; // gerencia no toca cuentas dev
    if (!isMaster && (userId === currentUserId || newRole === "dev" || isMasterDevEmail(target?.email))) return;
    try {
      // Rol y sub-rol viajan juntos: la base exige sub_role para 'management' y lo prohíbe para el resto.
      const subRole = newRole === "management" ? newSubRole : null;
      const { error } = await supabase.rpc("update_user_role", {
        target_user_id: userId,
        new_role: newRole,
        new_sub_role: subRole,
      });

      if (error) throw error;

      // La fila cambia al momento; la recarga silenciosa confirma con lo que guardó la base.
      setUsers((prev) => prev.map((u) => (u.id === userId ? { ...u, role: newRole, sub_role: subRole } : u)));
      toast({
        title: t("messages.success"),
        description: t("admin.messages.roleUpdated", { role: t(`roles.${newRole}`, newRole) }),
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

  const filteredUsers = users.filter((user) => {
    const matchesSearch =
      user.email.toLowerCase().includes(searchTerm.toLowerCase()) ||
      user.full_name?.toLowerCase().includes(searchTerm.toLowerCase());
    const matchesRole = filterRole === "all" || user.role === filterRole;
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
              title={t("admin.title", "Panel de Administración")}
              description={t("admin.subtitle", "Gestiona usuarios, proyectos y configuración del sistema")}
            />
          </Reveal>

          {/* Estadísticas */}
          <Reveal delay={0.05}>
            <BentoCard as="section" flat aria-label={t("admin.title", "Panel de Administración")}>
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
              onRoleChange={updateUserRole}
            />
          </Reveal>

        </div>
      </div>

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
