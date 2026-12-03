import React, { useState, useEffect } from 'react';
import { motion } from 'framer-motion';
import { FileDown, Globe, CheckCircle } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { useLanguage } from '@/contexts/LanguageContext';
import { Button } from '@/components/ui/button';
import LoadingSpinner from './LoadingSpinner';
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from '@/components/ui/dialog';

const LanguagePdfDialog = ({ isOpen, onClose, onConfirm, isGenerating }) => {
  const { t } = useTranslation('reports');
  const { languages, currentLanguage } = useLanguage();
  const [selectedLanguage, setSelectedLanguage] = useState(currentLanguage);

  // Cada vez que se abre, parte del idioma activo de la interfaz (puede haber cambiado desde el montaje).
  useEffect(() => {
    if (isOpen) setSelectedLanguage(currentLanguage);
  }, [isOpen, currentLanguage]);

  const handleConfirm = () => {
    onConfirm(selectedLanguage);
  };

  const handleLanguageSelect = (languageCode) => {
    setSelectedLanguage(languageCode);
  };

  return (
    <Dialog open={isOpen} onOpenChange={onClose}>
      <DialogContent className="bg-surface-panel/95 backdrop-blur-lg border-line-subtle text-ink max-w-md">
        <DialogHeader>
          <DialogTitle className="text-brand flex items-center gap-2">
            <FileDown className="w-5 h-5" />
            {t('buttons.exportPdf')}
          </DialogTitle>
          <DialogDescription className="text-ink">
            {t('buttons.selectLanguage')}
          </DialogDescription>
        </DialogHeader>

        <div className="space-y-3 py-4">
          {languages.map((language) => (
            <motion.button
              key={language.code}
              onClick={() => handleLanguageSelect(language.code)}
              whileHover={{ scale: 1.02 }}
              whileTap={{ scale: 0.98 }}
              className={`w-full p-4 rounded-lg border-2 transition-all flex items-center gap-3 ${
                selectedLanguage === language.code
                  ? 'border-brand bg-brand/10 text-brand'
                  : 'border-line-medium bg-surface-card text-ink hover:border-line-medium hover:bg-line-subtle'
              }`}
            >
              <div className="flex items-center gap-3 flex-1">
                <span className="text-2xl">{language.flag}</span>
                <div className="text-left">
                  <div className="font-medium">{language.name}</div>
                  <div className="text-sm opacity-75">{language.code.toUpperCase()}</div>
                </div>
              </div>
              {selectedLanguage === language.code && (
                <CheckCircle className="w-5 h-5 text-brand" />
              )}
            </motion.button>
          ))}
        </div>

        <DialogFooter className="gap-2">
          <Button
            variant="outline"
            onClick={onClose}
            disabled={isGenerating}
            className="bg-surface-card border-line-medium text-ink hover:bg-line-subtle hover:border-line-medium"
          >
            {t('buttons.cancel', 'Cancelar')}
          </Button>
          <Button
            onClick={handleConfirm}
            disabled={isGenerating}
            className="bg-brand hover:bg-brand/90 text-primary-foreground font-medium"
          >
            {isGenerating ? (
              <div className="flex items-center gap-2">
                <LoadingSpinner size="sm" inline />
                {t('buttons.exportingPdf')}
              </div>
            ) : (
              <div className="flex items-center gap-2">
                <FileDown className="w-4 h-4" />
                {t('buttons.exportPdf')}
              </div>
            )}
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
};

export default LanguagePdfDialog;

