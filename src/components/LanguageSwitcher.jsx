import React, { useState, useRef, useEffect } from 'react';
import { createPortal } from 'react-dom';
import { motion, AnimatePresence } from 'framer-motion';
import { ChevronDown, Globe } from 'lucide-react';
import { useLanguage } from '@/contexts/LanguageContext';
import { Button } from '@/components/ui/button';

const LanguageSwitcher = ({ compact = false }) => {
  const [isOpen, setIsOpen] = useState(false);
  const [dropdownPosition, setDropdownPosition] = useState({ top: 0, left: 0, right: undefined, width: 0 });
  const buttonRef = useRef(null);
  const { currentLanguage, changeLanguage, languages } = useLanguage();

  const currentLang = languages.find(lang => lang.code === currentLanguage);

  // Calculate dropdown position when opening
  useEffect(() => {
    if (isOpen && buttonRef.current) {
      const rect = buttonRef.current.getBoundingClientRect();
      // Ancho mínimo del menú; si no cabe hacia la derecha (selector pegado al borde, p. ej. en el login),
      // se alinea por el borde derecho del botón en vez de salirse de la pantalla.
      const menuWidth = Math.max(rect.width, 112) + 24;
      const overflowsRight = rect.left + menuWidth > window.innerWidth - 8;
      setDropdownPosition({
        top: rect.bottom + 4, // separación mínima bajo el botón
        left: overflowsRight ? undefined : rect.left,
        right: overflowsRight ? Math.max(8, window.innerWidth - rect.right) : undefined,
        width: rect.width, // mismo ancho que el selector
      });
    }
  }, [isOpen]);

  const dropdownContent = (
    <AnimatePresence>
      {isOpen && (
        <>
          {/* Overlay para cerrar el dropdown */}
          <div
            className="fixed inset-0 z-[99998]"
            onClick={() => setIsOpen(false)}
          />
          
          <motion.div
            initial={{ opacity: 0, y: -10, scale: 0.95 }}
            animate={{ opacity: 1, y: 0, scale: 1 }}
            exit={{ opacity: 0, y: -10, scale: 0.95 }}
            transition={{ duration: 0.15 }}
            style={{
              top: `${dropdownPosition.top}px`,
              ...(dropdownPosition.right !== undefined
                ? { right: `${dropdownPosition.right}px` }
                : { left: `${dropdownPosition.left}px` }),
              minWidth: `${Math.max(dropdownPosition.width, 112)}px`,
            }}
            className="fixed py-1 bg-surface-panel/95 backdrop-blur-lg border border-line-subtle rounded-md shadow-lg z-[99999]"
          >
            {languages.map((language) => (
              <button
                key={language.code}
                onClick={() => {
                  changeLanguage(language.code);
                  setIsOpen(false);
                }}
                className={`w-full whitespace-nowrap px-2.5 py-1.5 text-left text-xs hover:bg-line-subtle transition-colors flex items-center gap-2 ${
                  currentLanguage === language.code
                    ? 'bg-brand/10 text-brand border-l-2 border-brand'
                    : 'text-ink'
                }`}
              >
                <span className="text-sm">{language.flag}</span>
                <span className="font-medium">{language.name}</span>
                {currentLanguage === language.code && (
                  <div className="ml-auto w-2 h-2 bg-brand rounded-full"></div>
                )}
              </button>
            ))}
          </motion.div>
        </>
      )}
    </AnimatePresence>
  );

  return (
    <>
      <div ref={buttonRef} className="relative z-[99999]">
        <Button
          variant="outline"
          size={compact ? "sm" : "default"}
          onClick={() => setIsOpen(!isOpen)}
          aria-label={currentLang?.name}
          title={currentLang?.name}
          className={`bg-surface-panel/70 backdrop-blur-md border-line-subtle hover:bg-line-subtle hover:border-brand/50 text-ink flex items-center transition-all ${
            compact ? 'h-8 gap-1.5 px-2.5' : 'gap-2'
          }`}
        >
          <Globe className={`text-ink ${compact ? 'w-3.5 h-3.5' : 'w-4 h-4'}`} />
          {compact ? (
            // Compacto (encabezado): solo el código del idioma; el nombre completo va en tooltip y en el menú.
            <span className="text-xs font-semibold uppercase">{currentLang?.code}</span>
          ) : (
            <>
              <span className="hidden sm:inline font-medium text-sm">
                {currentLang?.flag} {currentLang?.name}
              </span>
              <span className="sm:hidden text-lg">{currentLang?.flag}</span>
            </>
          )}
          <ChevronDown
            className={`transition-transform duration-200 ${compact ? 'w-3.5 h-3.5' : 'w-4 h-4'} ${isOpen ? 'rotate-180' : ''}`}
          />
        </Button>
      </div>

      {/* Render dropdown in a portal at document.body level */}
      {typeof document !== 'undefined' && createPortal(dropdownContent, document.body)}
    </>
  );
};

export default LanguageSwitcher;

