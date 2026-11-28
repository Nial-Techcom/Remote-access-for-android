import js from '@eslint/js';
import tseslint from 'typescript-eslint';
import security from 'eslint-plugin-security';

export default tseslint.config(
  { ignores: ['dist/**', 'node_modules/**'] },
  js.configs.recommended,
  ...tseslint.configs.recommended,
  security.configs.recommended,
  {
    rules: {
      // Les identifiants viennent de schemas zod ; les acces dynamiques sont revus a la main dans l'audit.
      'security/detect-object-injection': 'off',
      '@typescript-eslint/no-explicit-any': 'off',
      // Revue manuelle (audit v0.1.0, annexe A) : les 16 occurrences portent sur des chemins issus de la
      // configuration de l'administrateur (DATA_DIR, fichiers de secrets), jamais sur une entree utilisateur.
      'security/detect-non-literal-fs-filename': 'off',
    },
  },
);
