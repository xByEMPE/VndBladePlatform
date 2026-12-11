import React, { useState, useEffect } from 'react';
import { useNavigate } from 'react-router-dom';
import { motion } from 'framer-motion';
import { useTranslation } from 'react-i18next';
import { tx } from '@/i18n/tx';
import LanguageSwitcher from './LanguageSwitcher';
import ThemeToggle from './ThemeToggle';
import NotificationBell from './NotificationBell';
import { useTheme } from '@/contexts/ThemeContext';
import UserProfile from '@/components/layout/UserProfile';
import { getCurrentUserRole, getCurrentSubRole } from '@/utils/userManagement';
import { getRoleLabelWithSubRole } from '@/lib/roleLabel';
import { ROLE_LABELS, roleCategoryFor } from '@/lib/permissions/catalog';
import { useOptionalPermissions } from '@/contexts/PermissionsContext';
import { ALERT_DESTRUCTIVE } from '@/lib/classes';
import {
  AlertDialog,
  AlertDialogAction,
  AlertDialogCancel,
  AlertDialogContent,
  AlertDialogDescription,
  AlertDialogFooter,
  AlertDialogHeader,
  AlertDialogTitle,
} from '@/components/ui/alert-dialog';

const Header = ({ user, onLogout, showMenuToggle = false, menuCollapsed = false, onToggleMenu }) => {
    const navigate = useNavigate();
    const { t } = useTranslation('common');
    const { theme, toggleTheme } = useTheme();
    const [showLogoutDialog, setShowLogoutDialog] = useState(false);
    const [userRole, setUserRole] = useState(null);
    const [userSubRole, setUserSubRole] = useState(null);

    const handleLogout = () => {
        onLogout();
        navigate('/login');
    };

    const handleLogoutClick = () => {
        setShowLogoutDialog(true);
    };

    // «GERENCIA · RH» para management con sub-rol; el resto de roles, solo su etiqueta.
    // HSE y Calidad no son administrativos: se muestran con su propio rol y no ven «Gestión de usuarios».
    const perms = useOptionalPermissions();
    const fineKey = perms?.effectiveRoleKey;
    const isLimitedStaff = fineKey === 'hse' || fineKey === 'quality';
    // Con rol fino: «CATEGORÍA · ROL» (administrativos y gerencia/RH); el resto, solo su rol.
    const fineName = fineKey && ROLE_LABELS[fineKey] ? String(tx(ROLE_LABELS[fineKey])).toUpperCase() : null;
    const categoryText = roleCategoryFor(fineKey);
    const category = categoryText ? tx(categoryText) : null;
    const roleLabel = fineName
      ? category ? `${String(category).toUpperCase()} · ${fineName}` : fineName
      : getRoleLabelWithSubRole(userRole, userSubRole);

    useEffect(() => {
        const fetchUserRole = async () => {
            if (user) {
                try {
                    const role = await getCurrentUserRole();
                    setUserRole(role);
                    // El sub-rol solo existe para management: al resto no se le consulta.
                    setUserSubRole(role === 'management' ? await getCurrentSubRole() : null);
                } catch (error) {
                    console.error('Error fetching user role:', error);
                }
            }
        };

        fetchUserRole();
    }, [user]);

    return (
        <>
            <motion.header
                initial={{ opacity: 0 }}
                animate={{ opacity: 1 }}
                transition={{ duration: 0.2, ease: 'easeOut' }}
                className="sticky top-0 z-40 border-b border-line-subtle bg-surface-panel"
            >
                <div className="w-full flex items-center justify-between h-16 pl-4 sm:pl-6 lg:pl-8 pr-2 sm:pr-3">
                    <div className="flex items-center gap-4">
                    {/* El logo abre y cierra el menú lateral; el acceso al inicio vive en «Panel principal» del menú.
                        Sin menú (p. ej. recuperación de contraseña) conserva su función de volver al inicio. */}
                    <div
                        role="button"
                        tabIndex={0}
                        className="flex items-center gap-3 cursor-pointer rounded-lg focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-brand/60"
                        onClick={() => (showMenuToggle ? onToggleMenu?.() : navigate('/'))}
                        onKeyDown={(e) => {
                            if (e.key === 'Enter' || e.key === ' ') {
                                e.preventDefault();
                                if (showMenuToggle) onToggleMenu?.();
                                else navigate('/');
                            }
                        }}
                        aria-expanded={showMenuToggle ? !menuCollapsed : undefined}
                        aria-label={
                            showMenuToggle ? (menuCollapsed ? tx('Abrir menú') : tx('Cerrar menú')) : tx('Ir al inicio')
                        }
                        title={showMenuToggle ? (menuCollapsed ? tx('Abrir menú') : tx('Cerrar menú')) : undefined}
                    >
                        <img src="/icons/ia.png" alt="" className="w-16 h-16"/>
                        <span className="text-2xl font-bold text-ink hidden sm:block">VINDGROUP</span>
                    </div>
                    </div>

                    <div className="flex items-center gap-3 sm:gap-4">
                        {/* Preferencias (idioma, modo claro/oscuro) | cuenta. La función del tema se conecta por aparte. */}
                        <LanguageSwitcher compact />
                        <ThemeToggle mode={theme} onToggle={toggleTheme} />
                        {user ? <NotificationBell /> : null}
                        <div aria-hidden="true" className="h-5 w-px bg-line-subtle" />
                        <UserProfile
                            email={user?.email || 'admin@vindgroup.com'}
                            role={roleLabel}
                            isDev={String(userRole || '').trim().toLowerCase() === 'dev'}
                            canConfigure={(fineKey ? fineKey === 'hr_admin' : true) && ['management', 'dev'].includes(String(userRole || '').trim().toLowerCase())}
                            onLogout={handleLogoutClick}
                        />

                        <div className="flex items-center border-l border-line-subtle pl-3 sm:pl-4">
                            <img
                                src="/icons/Logo_Bancos.png"
                                alt="Bancos Logo"
                                className="logo-adaptive h-16 max-h-16 object-contain opacity-80 hover:opacity-100 transition-opacity"
                            />
                        </div>
                    </div>
                </div>
            </motion.header>

            <AlertDialog open={showLogoutDialog} onOpenChange={setShowLogoutDialog}>
                <AlertDialogContent>
                    <AlertDialogHeader>
                        <AlertDialogTitle>{t('navigation.logoutConfirm')}</AlertDialogTitle>
                        <AlertDialogDescription>
                            {t('navigation.logoutConfirmDescription')}
                        </AlertDialogDescription>
                    </AlertDialogHeader>
                    <AlertDialogFooter>
                        <AlertDialogCancel onClick={() => setShowLogoutDialog(false)}>
                            {t('common.cancel')}
                        </AlertDialogCancel>
                        <AlertDialogAction 
                            onClick={() => {
                                setShowLogoutDialog(false);
                                handleLogout();
                            }}
                            className={ALERT_DESTRUCTIVE}
                        >
                            {t('navigation.logout')}
                        </AlertDialogAction>
                    </AlertDialogFooter>
                </AlertDialogContent>
            </AlertDialog>
        </>
    );
};

export default Header;