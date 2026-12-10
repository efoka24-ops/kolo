# Contrat du site vitrine Kolo

Site public servi par Laravel à la racine de `https://kolo.trugroup.cm`. Référence visuelle : la maquette du site (page d'accueil « La caisse de ta boutique, dans ton téléphone »), l'identité Kolo et le ton : phrases courtes, tutoiement, chiffres d'abord.

## Pages

| Route | Contenu | Source des données |
| --- | --- | --- |
| `/` | Accueil : accroche, maquette du téléphone, boutons Google Play (iPhone « Bientôt »), « Avec le cahier / Avec Kolo », six fonctions, bloc « Sans réseau ? Aucun problème », « Prêt à vendre en 15 minutes » en 4 étapes, tarifs, questions fréquentes, appel final au téléchargement | Textes FR/EN ; tarifs lus dans `plans` |
| `/tarifs` (ancre `#tarifs`) | Basique, Standard, Premium : prix et limites | Table `plans` (un « [PRIX À DÉFINIR] » n'est jamais publié : le plan est masqué tant que son prix est vide) |
| `/aide` | Questions fréquentes détaillées, guide de démarrage | Textes |
| `/conditions` | Conditions d'utilisation | Texte validé par TRU GROUP |
| `/confidentialite` | Politique de confidentialité : données collectées, export, conservation, aucun usage des données clients sans consentement (constitution IV) | Texte validé ; **URL exigée par Google Play** |
| `/contact` | Formulaire (nom, e-mail, téléphone facultatif, message), protégé contre les robots (champ piège et limite de débit) | Enregistré comme ticket dans le back-office (Opérations · Support) et envoyé par e-mail via `noreply@trugroup.cm` à `tru.partners@trugroup.cm` |
| `/en/...` | Version anglaise des mêmes pages | Langue choisie par l'en-tête du navigateur, modifiable |

## Règles

- Les textes du site suivent la décision « tout par e-mail » : l'étape 2 de « Prêt à vendre en 15 minutes » devient « Ton nom, ton numéro, ton e-mail, et c'est parti. RCCM et NIU peuvent attendre. » (la maquette dit encore « un code par SMS » : il n'y a plus de code à recevoir).
- Le moyen de paiement affiché (« TRU GROUP Money ») suit l'arbitrage A2 ; tant qu'il n'est pas tranché, le site dit « Mobile Money ».
- Pages rendues côté serveur, sans JavaScript obligatoire ; poids de l'accueil < 500 Ko hors images ; images en WebP ; polices Bricolage Grotesque et Instrument Sans hébergées sur le site.
- Balises de partage (titre, description, image) pour WhatsApp et Facebook ; `sitemap.xml` et `robots.txt` (qui exclut `/admin` et `/api`).
- Aucun traceur publicitaire. Une mesure d'audience sans cookie peut être ajoutée plus tard.
