import React, { useState, useEffect, useRef } from 'react';
import { Routes, Route, Navigate, useLocation, useNavigate, useParams } from 'react-router-dom';
import { Helmet } from 'react-helmet';
import { Toaster } from '@/components/ui/toaster';
import { supabase, signOutIfUserGone } from '@/lib/supabase';
import { notifyRoleChange } from '@/utils/userManagement';
import { clearImageUrlCache } from '@/lib/storageUrls';
import RegistryGuard from '@/components/RegistryGuard';
import { useTranslation } from 'react-i18next';
import LoginPage from '@/pages/LoginPage';
import InvitePage from '@/pages/InvitePage';
import PasswordResetPage from '@/pages/PasswordResetPage';
import MyPanelPage from '@/pages/panel/MyPanelPage';
import ProjectsPage from '@/pages/ProjectsPage';
import GeneralProgressPage from '@/pages/GeneralProgressPage';
import DataCapturePage from '@/pages/DataCapturePage';
import ReportsPortalPage from '@/pages/ReportsPortalPage';
import ReportEditorPage from '@/pages/ReportEditorPage';
import ReportViewerPage from '@/pages/ReportViewerPage';
import DamageEditorPage from '@/pages/DamageEditorPage';
import DamageEditorPageTest from '@/pages/DamageEditorPageTest';
import ImageViewerPage from '@/pages/ImageViewerPage';
import AdminPage from '@/pages/AdminPage';
import ProfilePage from '@/pages/ProfilePage';
import AuditLogsPage from '@/pages/AuditLogsPage';
import WtgGeneratorPage from '@/pages/WtgGeneratorPage';
import ProjectProgressPage from '@/pages/operations/ProjectProgressPage';
import AdminRegistryPage from '@/pages/admin/AdminRegistryPage';
import AppShell from '@/components/layout/AppShell';
import PermissionGuard from '@/components/auth/PermissionGuard';
import { USERS_PERMISSIONS } from '@/lib/permissions/catalog';
import SectionPlaceholderPage from '@/pages/SectionPlaceholderPage';
import { PermissionsProvider } from '@/contexts/PermissionsContext';
import { APP_ROUTES } from '@/config/appRoutes';

import Header from '@/components/Header';
import LoadingSpinner from '@/components/LoadingSpinner';

// Registro del Centro Administrativo: el guard consulta a la base qué registros puede ver el usuario.
const AdminRegistryRoute = () => {
  const { registryId } = useParams();
  return (
    <RegistryGuard registryId={registryId}>
      <AdminRegistryPage />
    </RegistryGuard>
  );
};

// Con la sesión ya lista, el contexto de permisos vuelve a pedir rol, permisos y registros (si arrancó antes, el menú
// quedaba solo con «Mi panel» hasta recargar). Antes, si la sesión guardada es de un usuario que ya no existe, se cierra.
const refreshRoleWhenSessionReady = () => {
  setTimeout(async () => {
    if (await signOutIfUserGone()) return;
    notifyRoleChange();
  }, 1000);
};

const App = () => {
  const [isAuthenticated, setIsAuthenticated] = useState(false);
  const [user, setUser] = useState(null);
  const [loading, setLoading] = useState(true);
  const [menuCollapsed, setMenuCollapsed] = useState(false);
  const knownUserIdRef = useRef(null);
  const location = useLocation();
  const navigate = useNavigate();
  const { t } = useTranslation('common');

  useEffect(() => {
    const rawHash = window.location.hash || '';
    if (!rawHash) return;
    const hash = rawHash.startsWith('#') ? rawHash.slice(1) : rawHash;
    const params = new URLSearchParams(hash);
    const type = params.get('type');
    const errorParam = params.get('error');
    const isInvite = type === 'invite' || type === 'signup';
    const isRecovery = type === 'recovery';
    const isSupabaseError = !!errorParam;
    
    if ((isInvite || isRecovery || isSupabaseError) && location.pathname !== '/invite') {
      navigate('/invite' + rawHash, { replace: true });
    }
  }, [location.pathname, navigate]);

  useEffect(() => {
    const checkSession = async () => {
      try {
        const { data: { session }, error } = await supabase.auth.getSession();
        
        if (error) {
          console.error('Error obteniendo sesión:', error);
        }
        
        if (session?.user) {
          knownUserIdRef.current = session.user.id;
          setUser(session.user);
          setIsAuthenticated(true);
          refreshRoleWhenSessionReady();
        }
      } catch (error) {
        console.error('Error verificando sesión:', error);
      } finally {
        setLoading(false);
      }
    };

    checkSession();

    const { data: { subscription } } = supabase.auth.onAuthStateChange(
      async (event, session) => {
        if (session?.user) {
          // Mismo usuario que ya conocemos (token renovado o evento repetido): no hay nada que volver a pedir
          if ((event === 'TOKEN_REFRESHED' || event === 'SIGNED_IN') && knownUserIdRef.current === session.user.id) {
            setLoading(false);
            return;
          }
          if (knownUserIdRef.current && knownUserIdRef.current !== session.user.id) clearImageUrlCache();
          knownUserIdRef.current = session.user.id;
          setUser(session.user);
          setIsAuthenticated(true);
          refreshRoleWhenSessionReady();
        } else {
          clearImageUrlCache();
          knownUserIdRef.current = null;
          setUser(null);
          setIsAuthenticated(false);
          setMenuCollapsed(false); // al volver a ingresar, el menú arranca abierto
        }
        
        setLoading(false);
      }
    );

    return () => subscription.unsubscribe();
  }, []);

  const handleLogin = (userData) => {
    // El login solo pasa { email }: si la sesión ya dejó al usuario completo (con id), no se pisa. Sin id, los permisos
    // no se cargaban hasta recargar y el menú quedaba solo con «Mi panel».
    setUser((prev) => (prev?.id ? prev : userData));
    setIsAuthenticated(true);
  };

  const handleLogout = async () => {
    try {
      await supabase.auth.signOut();
      setUser(null);
      setIsAuthenticated(false);
      setMenuCollapsed(false);
    } catch (error) {
      console.error('Error al cerrar sesión:', error);
    }
  };

  if (loading) {
    return (
      <div className="min-h-screen bg-surface-base text-ink flex items-center justify-center">
        <div className="text-center">
          <LoadingSpinner size="lg" />
          <p className="text-ink-muted mt-4">{t('app.verifyingSession')}</p>
          <p className="text-ink-muted text-sm mt-2">{t('app.verifyingSessionDesc')}</p>
        </div>
      </div>
    );
  }

  const showHeader = isAuthenticated && location.pathname !== '/login' && location.pathname !== '/invite';
  // Menú lateral en todas las páginas autenticadas (no en login, invitación ni recuperación de contraseña).
  const showShell = showHeader && location.pathname !== '/password-reset';

  return (
    <PermissionsProvider userId={user?.id ?? null}>
    <div className="min-h-screen bg-surface-base text-ink">
      <Helmet>
        <title>{t('app.title')}</title>
        <meta name="description" content={t('app.portalDescription')} />
        <meta property="og:title" content={t('app.title')} />
        <meta property="og:description" content={t('app.portalDescription')} />
      </Helmet>

      {showHeader && (
        <Header
          user={user}
          onLogout={handleLogout}
          showMenuToggle={showShell}
          menuCollapsed={menuCollapsed}
          onToggleMenu={() => setMenuCollapsed((v) => !v)}
        />
      )}
      <main>
        <AppShell enabled={showShell} collapsed={menuCollapsed}>
        <Routes>
          {/* Rutas públicas */}
          <Route path="/invite" element={<InvitePage />} />
          <Route path="/password-reset" element={<PasswordResetPage />} />
          <Route 
            path="/login" 
            element={!isAuthenticated ? <LoginPage onLogin={handleLogin} /> : <Navigate to="/" />} 
          />
          
          {/* Rutas con sesión iniciada: todas pasan por PermissionGuard (permiso de la base y/o «solo personal»). La RLS
              decide además qué filas ve cada cuenta. */}
          {/* Perfil y Mi panel: cualquier cuenta con sesión */}
          <Route
            path="/profile"
            element={isAuthenticated ? (
              <PermissionGuard>
                <ProfilePage />
              </PermissionGuard>
            ) : <Navigate to="/login" />}
          />
          <Route
            path="/"
            element={isAuthenticated ? (
              <PermissionGuard>
                <MyPanelPage />
              </PermissionGuard>
            ) : <Navigate to="/login" />}
          />

          {/* Rutas operativas */}
          <Route
            path="/avances"
            element={isAuthenticated ? (
              <PermissionGuard permission="projects:read">
                <ProjectProgressPage />
              </PermissionGuard>
            ) : <Navigate to="/login" />}
          />
          <Route
            path="/centro-admin/:registryId"
            element={isAuthenticated ? <AdminRegistryRoute /> : <Navigate to="/login" />}
          />
          <Route
            path="/projects"
            element={isAuthenticated ? (
              <PermissionGuard permission="inspections:read" staff>
                <ProjectsPage />
              </PermissionGuard>
            ) : <Navigate to="/login" />}
          />
          <Route
            path="/progress"
            element={isAuthenticated ? (
              <PermissionGuard>
                <GeneralProgressPage />
              </PermissionGuard>
            ) : <Navigate to="/login" />}
          />
          {/* Captura LPS y editor de reportes: cualquier cuenta de personal (los técnicos asignados trabajan ahí y la base
              filtra lo que ven) */}
          <Route
            path="/capture"
            element={isAuthenticated ? (
              <PermissionGuard staff>
                <DataCapturePage />
              </PermissionGuard>
            ) : <Navigate to="/login" />}
          />
          <Route
            path="/reports-portal"
            element={isAuthenticated ? (
              <PermissionGuard>
                <ReportsPortalPage />
              </PermissionGuard>
            ) : <Navigate to="/login" />}
          />
          <Route
            path="/report-editor/:projectId/:turbineId"
            element={isAuthenticated ? (
              <PermissionGuard staff>
                <ReportEditorPage />
              </PermissionGuard>
            ) : <Navigate to="/login" />}
          />
          <Route
            path="/report-viewer/:projectId/:turbineName"
            element={isAuthenticated ? (
              <PermissionGuard>
                <ReportViewerPage />
              </PermissionGuard>
            ) : <Navigate to="/login" />}
          />
          <Route
            path="/damage-editor"
            element={isAuthenticated ? (
              <PermissionGuard>
                <DamageEditorPage />
              </PermissionGuard>
            ) : <Navigate to="/login" />}
          />
          <Route
            path="/wtg-generator"
            element={isAuthenticated ? (
              <PermissionGuard permission="inspections:write">
                <WtgGeneratorPage />
              </PermissionGuard>
            ) : <Navigate to="/login" />}
          />
          <Route
            path="/image-viewer"
            element={isAuthenticated ? (
              <PermissionGuard>
                <ImageViewerPage />
              </PermissionGuard>
            ) : <Navigate to="/login" />}
          />

          {/* Gestión de Usuarios: quien tenga algún permiso de usuarios (RH y TI, RN-PER-04). Auditoría: «audit:read» (TI) */}
          <Route
            path="/settings"
            element={isAuthenticated ? (
              <PermissionGuard permission={USERS_PERMISSIONS}>
                <AdminPage />
              </PermissionGuard>
            ) : <Navigate to="/login" />}
          />
          <Route
            path="/dev/auditoria"
            element={isAuthenticated ? (
              <PermissionGuard permission="audit:read">
                <AuditLogsPage />
              </PermissionGuard>
            ) : <Navigate to="/login" />}
          />
          {/* Rutas del front-end por rol: protegidas por permiso; «En desarrollo» hasta tener pantalla */}
          {APP_ROUTES.map(({ path, permission, title, description, element }) => (
            <Route
              key={path}
              path={path}
              element={isAuthenticated ? (
                <PermissionGuard permission={permission}>
                  {element ?? <SectionPlaceholderPage title={title} description={description} />}
                </PermissionGuard>
              ) : <Navigate to="/login" />}
            />
          ))}

          {/* Redirección de la ruta legacy /admin hacia /settings (protegida por PermissionGuard) */}
          <Route
            path="/admin"
            element={<Navigate to="/settings" replace />}
          />
          
          {/* Ruta por defecto */}
          <Route path="*" element={<Navigate to={isAuthenticated ? "/" : "/login"} />} />
        </Routes>
        </AppShell>
      </main>
      <Toaster />
    </div>
    </PermissionsProvider>
  );
};

export default App;