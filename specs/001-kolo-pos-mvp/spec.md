# Feature Specification: Kolo · caisse mobile, caisse offline-first pour TPE

**Feature Branch**: `001-kolo-pos-mvp`

**Created**: 2026-12-10

**Status**: Draft

**Input**: Cahier de charges fonctionnel DigiCaisse v1.2 (produit renommé **Kolo · caisse mobile**) (TRU GROUP) : application mobile Android puis iOS de point de vente pour les TPE et SOHO du Cameroun (ventes, stock, caisse, clients, crédit, fidélité, rapports), offline-first avec synchronisation automatique, en SaaS à trois paliers (Basique, Standard, Premium) payables en mobile money.

## Clarifications

### Session 2026-12-10

- Q: Par quel moyen les clients paieront-ils en mobile money au lancement ? → A: Par Sungku, la passerelle de paiement de TRU GROUP (affichée « TRU GROUP Money » dans l'application), qui couvre les opérateurs derrière elle.

## Acteurs

| Acteur | Description |
| --- | --- |
| Propriétaire | Crée le compte et le(s) commerce(s), gère les utilisateurs, voit tout. Il est aussi caissier par défaut. |
| Gérant | Gère le catalogue, le stock, les remises, les plafonds de crédit, annule les ventes, consulte les rapports. |
| Caissier | Ouvre et clôt sa session, vend, encaisse, crée des fiches clients, enregistre remboursements et mouvements. |
| Client final | Client du commerce. Paie en espèces, en mobile money ou à crédit ; reçoit son ticket sur WhatsApp. |
| Opérateur Kolo (TRU GROUP) | Supervise la plateforme, reçoit les alertes de fraude, gère les abonnements. |
| Opérateur de paiement | Fournit le paiement mobile money (USSD push) et porte la conformité KYC / AML. |

## Parcours d'ensemble (CDC §4.1, « jour 1 » en 15 minutes)

1. Le commerçant installe l'application, s'inscrit (nom, e-mail, MSISDN, mot de passe) ; un code de confirmation s'affiche à l'écran, il appuie sur « Continuer ».
2. Il crée son commerce (nom, adresse, RCCM, NIU, secteur, régime fiscal, langue).
3. Il arrive sur un tableau de bord vide avec trois actions : « + Produit », « + Caissier », « Ouvrir caisse ».
4. Il ajoute 5 produits, ouvre sa caisse avec un fond de 50 000 FCFA.
5. Il fait sa première vente (riz × 2 = 4 000 FCFA, reçu 5 000, rendu 1 000).
6. Il clôt la caisse : écart 0, rapport affiché.

## Découpage en phases

Le détail (objectif, dépendances, critère de sortie) est dans [phases.md](./phases.md).

| Phase | Objectif | User stories | Priorité |
| --- | --- | --- | --- |
| **Phase 0** | Fondations techniques (base locale, moteur de synchro, journal chaîné, numérotation) | aucune story visible, prérequis de tout le reste | — |
| **Phase 1 — MVP caisse « jour 1 »** | Un commerçant seul vend en espèces, hors ligne, et clôt sa caisse | US1, US2, US3, US4, US5, US6 | P1 |
| **Phase 2 — Équipe et sécurité** | Plusieurs caissiers, PIN, annulation, remises | US7, US8, US9 | P1 |
| **Phase 3 — Stock** | Import CSV, alertes, historique, péremptions | US10, US11, US12 | P2 |
| **Phase 4 — Clients, crédit, fidélité** | Vente à crédit, recouvrement, points | US13, US14, US15 | P2 |
| **Phase 5 — Encaissement étendu** | Mobile money, paiement mixte, imprimante thermique | US16, US17, US18 | P2 |
| **Phase 6 — Rapports** | Top produits, marge brute, exports PDF | US19, US20 | P3 |
| **Phase 7 — Monétisation et supervision** | Paliers d'abonnement, back-office opérateur | US21, US22 | P3 |
| **Phase 8 — iOS** | Parité iOS à T+45 jours | US23 | P3 |

## User Scenarios & Testing *(mandatory)*

### Phase 1 — MVP caisse « jour 1 »

### User Story 1 - Inscription du propriétaire et création du commerce (Priority: P1)

*CDC : US-1.1, US-1.2*

Le commerçant télécharge l'application, saisit son nom, son e-mail, son MSISDN et un mot de passe. Un code de confirmation s'affiche directement à l'écran, pré-rempli par l'application ; il appuie sur « Continuer » puis renseigne son commerce. Il peut vendre immédiatement, même si le RCCM et le NIU ne sont pas encore saisis.

**Why this priority**: sans compte ni commerce, rien d'autre n'est utilisable. L'objectif d'abandon est inférieur à 5 %.

**Independent Test**: un nouveau numéro s'inscrit, crée son commerce sans RCCM ni NIU, et accède au tableau de bord vide en moins de 5 minutes.

**Acceptance Scenarios**:

1. **Given** un e-mail et un numéro jamais inscrits, **When** le commerçant saisit nom, e-mail, MSISDN et mot de passe, **Then** un code de confirmation s'affiche à l'écran, déjà rempli, en moins de 2 s (réseau disponible).
2. **Given** le code affiché, **When** il appuie sur « Continuer », **Then** le compte est créé, le propriétaire est caissier par défaut et l'écran de création du commerce s'ouvre.
3. **Given** l'écran de création du commerce, **When** il saisit seulement le nom, le secteur et la langue, **Then** le commerce est créé au statut « Configuration incomplète », un client « Client Divers » est créé et la caisse peut être ouverte.
4. **Given** un commerce « Configuration incomplète », **When** le propriétaire complète RCCM et NIU, **Then** le statut passe à « Actif ».
5. **Given** un code expiré (plus de 5 minutes à l'écran), **When** il appuie sur « Continuer », **Then** un nouveau code est demandé et affiché sans ressaisir le formulaire.
6. **Given** un e-mail ou un MSISDN déjà inscrit, **When** il tente de s'inscrire, **Then** il est orienté vers « Me connecter » ou « Mot de passe oublié ».

---

### User Story 2 - Catalogue minimal : produits et catégories (Priority: P1)

*CDC : US-2.1, US-2.7, US-2.8*

Le gérant (ou le propriétaire) crée rapidement un produit avec seulement un nom et un prix de vente ; les autres champs sont facultatifs. Il crée des catégories colorées qui structurent la grille de caisse.

**Why this priority**: on ne vend pas sans produit. La saisie rapide conditionne l'adoption.

**Independent Test**: créer 5 produits dont un sans prix d'achat ni photo, les retrouver dans la grille de caisse par catégorie.

**Acceptance Scenarios**:

1. **Given** l'écran Produits, **When** le gérant saisit uniquement nom et prix de vente, **Then** le produit est créé et visible en caisse.
2. **Given** un produit avec unité, prix d'achat, catégorie, photo, code-barres et stock initial, **When** il est enregistré, **Then** tous les champs sont conservés et le stock initial produit un mouvement « Entrée initiale ».
3. **Given** une catégorie « Boissons » de couleur bleue, **When** le caissier ouvre la caisse, **Then** les produits de cette catégorie sont affichés avec cette couleur et filtrables.
4. **Given** un produit sans nom ou avec un prix de vente nul ou négatif, **When** il est enregistré, **Then** l'enregistrement est refusé avec le champ en erreur.
5. **Given** un code-barres déjà attribué dans le commerce, **When** il est saisi sur un autre produit, **Then** l'enregistrement est refusé.

---

### User Story 3 - Vendre en espèces et remettre le ticket (Priority: P1)

*CDC : US-3.1, US-3.4, US-3.7 (WhatsApp)*

Le caissier compose le panier par appui, recherche ou scan, voit le total en temps réel, saisit le montant reçu et lit la monnaie à rendre. Il remet le ticket au client par un lien WhatsApp pré-rempli.

**Why this priority**: c'est le cœur du produit, et le seul parcours qui génère de la valeur dès le premier jour.

**Independent Test**: vendre riz × 2 (4 000 FCFA), saisir 5 000 reçus, lire « Rendu : 1 000 », envoyer le ticket par WhatsApp.

**Acceptance Scenarios**:

1. **Given** une session ouverte, **When** le caissier appuie sur un produit déjà au panier, **Then** sa quantité s'incrémente et le total se met à jour en moins de 200 ms.
2. **Given** un produit avec code-barres, **When** le caissier le scanne, **Then** il est ajouté au panier.
3. **Given** un panier de 15 000 FCFA, **When** le caissier saisit 20 000 reçus, **Then** l'écran affiche « Rendu : 5 000 (1 × 5 000) ».
4. **Given** un montant reçu inférieur au total, **When** le caissier valide, **Then** la validation est refusée et le reste dû est affiché.
5. **Given** une vente validée, **When** le caissier choisit « Ticket WhatsApp » et saisit le MSISDN du client, **Then** WhatsApp s'ouvre avec un reçu pré-rempli (commerce, n° de ticket, articles, montants, mode de paiement, date).
6. **Given** une vente validée, **When** elle est enregistrée, **Then** elle reçoit le numéro de ticket suivant de la série, sans trou, et le stock des produits est décrémenté.
7. **Given** aucune session de caisse ouverte, **When** le caissier tente d'encaisser, **Then** il est invité à ouvrir sa caisse.

---

### User Story 4 - Session de caisse : ouverture, mouvements, clôture avec écart (Priority: P1)

*CDC : US-4.1, US-4.2, US-4.3, US-4.4*

Le caissier ouvre sa caisse avec un fond, enregistre des dépenses et apports avec motif obligatoire, puis clôt en saisissant le montant compté. Le système calcule le théorique et l'écart.

**Why this priority**: la réconciliation quotidienne est la promesse « zéro ambiguïté » du produit, et elle est indissociable de la vente.

**Independent Test**: fond 50 000, vente espèces 4 000, dépense 5 000 (transport), apport 10 000, clôture à 59 000 → écart 0.

**Acceptance Scenarios**:

1. **Given** aucune session ouverte pour ce caissier, **When** il saisit un fond de 50 000, **Then** une session « Ouverte » est créée et toutes ses ventes y sont rattachées.
2. **Given** une session ouverte, **When** il enregistre une dépense de 5 000 sans motif, **Then** l'enregistrement est refusé ; avec le motif « Dépense courante » et un libellé, il est accepté et tracé.
3. **Given** le motif « Autre », **When** aucun texte libre n'est saisi, **Then** l'enregistrement est refusé.
4. **Given** fond 50 000, entrées 10 000, sorties 5 000, ventes espèces 4 000, **When** le caissier saisit 59 000 comptés, **Then** théorique = 59 000, écart = 0, rapport de clôture affiché.
5. **Given** un théorique de 59 000, **When** le caissier saisit 55 000, **Then** l'écart de −4 000 (6,8 %, supérieur à 5 %) exige une confirmation explicite avant clôture.
6. **Given** une session clôturée, **When** quiconque tente de la modifier, **Then** c'est impossible ; le rapport reste consultable et exportable en PDF.

---

### User Story 5 - Fonctionnement hors ligne et synchronisation (Priority: P1)

*CDC : US-7.1, US-7.2, US-7.3*

Sans réseau, le caissier ouvre, vend en espèces ou à crédit, imprime ou prépare ses tickets, clôt. Au retour du réseau, les événements partent seuls. Un indicateur discret affiche le nombre d'événements en attente ; au-delà de 24 h sans synchro, une bannière rouge persistante apparaît.

**Why this priority**: c'est un principe non négociable (constitution I) et un argument commercial clé pour les zones à faible couverture.

**Independent Test**: en mode avion, ouvrir, faire 12 ventes, clôturer ; l'icône affiche 12+ événements en attente ; réactiver le réseau : le compteur revient à 0 et les ventes sont visibles côté serveur.

**Acceptance Scenarios**:

1. **Given** le téléphone en mode avion, **When** le caissier ouvre la caisse, vend en espèces et clôt, **Then** tout fonctionne sans message d'erreur bloquant.
2. **Given** des événements en attente, **When** le réseau revient, **Then** ils sont envoyés en arrière-plan sans action de l'utilisateur et le compteur décroît jusqu'à 0.
3. **Given** une synchro interrompue en cours d'envoi, **When** elle reprend, **Then** aucun événement n'est dupliqué ni perdu côté serveur.
4. **Given** aucune synchro réussie depuis plus de 24 h, **When** l'application est ouverte, **Then** une bannière rouge « Vos données n'ont pas été sauvegardées depuis N jours » est affichée en permanence sans bloquer la caisse.
5. **Given** le mode avion, **When** le caissier choisit le paiement mobile money, **Then** l'option est indisponible avec un message et les espèces ou le crédit sont proposés.

---

### User Story 6 - Tableau de bord du jour (Priority: P1)

*CDC : US-6.1*

L'écran d'accueil affiche le CA du jour, le nombre de ventes, le panier moyen et le top 3 des produits, rafraîchis toutes les 30 s à partir des données locales, avec les filtres Aujourd'hui, Hier, Cette semaine, Ce mois.

**Why this priority**: c'est la première valeur perçue par le propriétaire et l'écran d'arrivée du parcours « jour 1 ».

**Independent Test**: après 3 ventes (4 000, 6 000, 2 000), le tableau de bord affiche CA 12 000, 3 ventes, panier moyen 4 000.

**Acceptance Scenarios**:

1. **Given** un commerce sans produit ni vente, **When** le propriétaire ouvre l'application, **Then** il voit un tableau de bord vide avec « + Produit », « + Caissier », « Ouvrir caisse » et l'invitation « Créez votre premier produit ».
2. **Given** 3 ventes du jour, **When** le tableau de bord est affiché, **Then** CA, nombre de ventes, panier moyen et top 3 sont exacts et hors ligne.
3. **Given** une nouvelle vente, **When** 30 s s'écoulent, **Then** le tableau de bord est à jour sans action.
4. **Given** le filtre « Hier », **When** il est choisi, **Then** les indicateurs portent sur la veille uniquement.
5. **Given** une vente annulée, **When** les indicateurs sont calculés, **Then** elle est exclue du CA et du nombre de ventes.

---

### Phase 2 — Équipe et sécurité

### User Story 7 - Gérants, caissiers, PIN et biométrie (Priority: P1)

*CDC : US-1.4 à US-1.9*

Le propriétaire crée des gérants et des caissiers par nom, MSISDN, rôle et e-mail facultatif. Un code d'activation s'affiche sur le téléphone du propriétaire, qui le donne au gérant ou au caissier sur place ; celui-ci le saisit sur son téléphone, puis définit un PIN de 4 à 6 chiffres lié à ce téléphone. S'il a un e-mail, il reçoit aussi un e-mail de bienvenue (sans code). Le retour en caisse se fait par PIN ou biométrie en 2 à 3 s.

**Why this priority**: dès qu'il y a un employé, la traçabilité par personne est la base de la lutte contre la fraude.

**Independent Test**: créer un caissier, l'activer sur un second téléphone, vérifier qu'il ne voit pas les rapports, tester le verrouillage après 5 PIN erronés.

**Acceptance Scenarios**:

1. **Given** le propriétaire, **When** il crée un caissier avec e-mail, **Then** un code d'activation s'affiche sur le téléphone du propriétaire, le caissier reçoit un e-mail de bienvenue sans code, et définit un PIN de 4 à 6 chiffres à la première connexion.
2. **Given** le propriétaire, **When** il crée un caissier sans e-mail, **Then** un code d'activation valable 15 minutes s'affiche sur le téléphone du propriétaire ; saisi sur le téléphone du caissier, il active le compte et ouvre la définition du PIN.
3. **Given** un caissier connecté, **When** il navigue, **Then** il n'a accès ni aux rapports de marge, ni aux paramètres, ni à la gestion des utilisateurs.
4. **Given** 5 minutes sans interaction, **When** le caissier revient, **Then** l'application demande le PIN ou la biométrie et l'accès est rendu en moins de 3 s.
5. **Given** 5 PIN erronés, **When** une 6e tentative est faite, **Then** le compte est verrouillé 15 minutes sur ce téléphone.
6. **Given** 10 PIN erronés cumulés, **When** la 10e échoue, **Then** le propriétaire reçoit un e-mail d'alerte.
7. **Given** un PIN défini sur le téléphone A, **When** le caissier tente de l'utiliser sur le téléphone B, **Then** il doit refaire l'activation avec un nouveau code affiché sur le téléphone du propriétaire.
8. **Given** un caissier désactivé par le propriétaire, **When** il tente de se connecter, **Then** l'accès est refusé dès la synchronisation suivante.

---

### User Story 8 - Sessions simultanées et survente hors ligne (Priority: P2)

*CDC : US-4.5, US-7.4*

Plusieurs caissiers ouvrent des sessions en parallèle sur des téléphones différents, chacune indépendante. Si deux caissiers hors ligne vendent le même stock limité, le serveur constate la survente à la synchro et alerte le gérant, qui régularise.

**Why this priority**: indispensable dès deux caissiers, mais après le socle mono-caissier.

**Independent Test**: stock = 2 ; deux téléphones en mode avion vendent 2 unités chacun ; à la synchro, stock = −2 et alerte au gérant nommant le caissier B.

**Acceptance Scenarios**:

1. **Given** deux caissiers sur deux téléphones, **When** chacun ouvre sa session, **Then** les deux sessions coexistent et chaque clôture ne porte que sur ses propres opérations.
2. **Given** deux téléphones hors ligne qui vendent, **When** ils se synchronisent, **Then** tous les tickets restent uniques et la numérotation reste sans trou selon la règle retenue (voir FR-034).
3. **Given** stock 2 et deux ventes de 2 hors ligne, **When** la synchro a lieu, **Then** le stock affiche −2 et le gérant reçoit « Produit X en rupture de stock observée, 2 unités vendues hors stock (caissier B). À régulariser. »
4. **Given** l'alerte de survente, **When** le gérant ajoute 2 unités avec le motif « Réception fournisseur », **Then** le stock revient à 0 et l'alerte est close.
5. **Given** un caissier qui a déjà une session ouverte, **When** il tente d'en ouvrir une seconde, **Then** c'est refusé.

---

### User Story 9 - Annulation sécurisée et remises (Priority: P2)

*CDC : US-3.8, US-3.6*

Le gérant (ou un caissier autorisé) annule une vente en saisissant son PIN : la vente passe « Annulée » par écriture inverse, le stock est restauré, l'action est tracée. Le gérant configure une liste de remises en montant que le caissier applique sans autorisation. Un taux d'annulation anormal déclenche une alerte.

**Why this priority**: les erreurs de caisse arrivent dès le premier jour ; l'annulation doit exister avant la montée en charge.

**Independent Test**: vendre, annuler avec le PIN du gérant, vérifier stock restauré, ticket marqué annulé et entrée d'audit.

**Acceptance Scenarios**:

1. **Given** une vente validée, **When** le gérant l'annule avec son PIN et un motif, **Then** la vente passe « Annulée », le stock est restauré et une entrée d'audit est créée ; le ticket d'origine n'est ni supprimé ni renuméroté.
2. **Given** un caissier sans la permission d'annuler, **When** il tente une annulation, **Then** l'action exige le PIN d'un gérant.
3. **Given** une vente payée en mobile money, **When** elle est annulée, **Then** un remboursement est initié auprès de l'opérateur et son statut est suivi (phase 5).
4. **Given** une liste de remises (500, 1 000 FCFA), **When** le caissier applique 1 000 sur un panier de 4 000, **Then** le total devient 3 000 et la remise figure au ticket.
5. **Given** une remise supérieure au total du panier, **When** elle est appliquée, **Then** elle est refusée.
6. **Given** un caissier dont plus de 10 % des ventes du jour sont annulées, **When** le seuil est franchi, **Then** une alerte est émise au gérant et à l'opérateur Kolo.
7. **Given** une session de caisse clôturée, **When** on tente d'annuler une de ses ventes, **Then** l'annulation est enregistrée dans la session courante du gérant, pas dans la session clôturée.

---

### Phase 3 — Stock

### User Story 10 - Import CSV du catalogue (Priority: P2)

*CDC : US-2.4*

Le gérant télécharge un modèle CSV (nom, prix_vente, prix_achat, categorie, unite, stock, code_barres, date_peremption), le remplit et l'importe. Un produit existant (même code-barres) est mis à jour, pas dupliqué.

**Why this priority**: forte réduction du temps de saisie initiale, mais pas bloquant pour vendre.

**Independent Test**: importer un fichier de 50 lignes dont 10 codes-barres existants : 40 créations, 10 mises à jour, rapport d'import affiché.

**Acceptance Scenarios**:

1. **Given** l'écran Produits, **When** le gérant choisit « Télécharger le modèle », **Then** il obtient le CSV avec les 8 colonnes du CDC.
2. **Given** un CSV valide, **When** il est importé, **Then** les produits sont créés et les catégories inexistantes sont créées.
3. **Given** une ligne dont le code-barres existe déjà, **When** elle est importée, **Then** le produit existant est mis à jour et l'écart de stock produit un mouvement « Ajustement import ».
4. **Given** des lignes invalides (prix manquant, date mal formée), **When** le fichier est importé, **Then** les lignes valides sont importées et un rapport liste chaque ligne rejetée avec son motif.
5. **Given** un import qui ferait dépasser la limite de produits du palier, **When** il est lancé, **Then** l'import s'arrête à la limite et indique le palier supérieur.

---

### User Story 11 - Alertes de seuil et historique de stock (Priority: P2)

*CDC : US-2.5, US-2.6*

Chaque produit a un seuil de rupture (5 par défaut). À l'atteinte du seuil : badge dans l'application et notification locale. L'historique liste entrées, sorties, ventes, ajustements avec date et opérateur.

**Why this priority**: « plus jamais de rupture surprise », valeur forte mais après la vente.

**Independent Test**: produit à 6 unités, seuil 5 ; vendre 1 → badge et notification ; consulter l'historique.

**Acceptance Scenarios**:

1. **Given** un produit à 6 unités et un seuil de 5, **When** une vente le fait passer à 5, **Then** un badge et une notification locale signalent la rupture proche.
2. **Given** l'historique d'un produit, **When** il est consulté, **Then** chaque mouvement affiche type, quantité, stock résultant, date, opérateur et référence (ticket, ajustement…).
3. **Given** un ajustement manuel, **When** il est saisi sans motif, **Then** il est refusé.
4. **Given** un produit vendu au poids (kg), **When** on vend 0,5 kg, **Then** le stock décroît de 0,5.

---

### User Story 12 - Gestion des péremptions (Priority: P2)

*CDC : US-2.9*

Pour les catégories alimentaires, la date de péremption est obligatoire. Alertes à J-30, J-7, J-1 et rapport « Produits à écouler ».

**Why this priority**: réduit les pertes par obsolescence pour les épiceries et boulangeries, cœur de cible.

**Independent Test**: créer un produit alimentaire expirant à J+7 : alerte J-7 émise et produit présent dans « Produits à écouler ».

**Acceptance Scenarios**:

1. **Given** une catégorie marquée alimentaire, **When** un produit y est créé sans date de péremption, **Then** l'enregistrement est refusé.
2. **Given** un produit non alimentaire, **When** il est créé sans date, **Then** l'enregistrement est accepté.
3. **Given** un produit expirant dans 30, 7 puis 1 jour, **When** chaque échéance est atteinte, **Then** une alerte est émise une seule fois par échéance.
4. **Given** le rapport « Produits à écouler », **When** il est ouvert, **Then** il liste les produits expirant sous 30 jours, triés par date, avec la quantité en stock.
5. **Given** un produit périmé, **When** il est ajouté au panier, **Then** un avertissement s'affiche [hypothèse : vente non bloquée].

---

### Phase 4 — Clients, crédit et fidélité

### User Story 13 - Fiches clients et vente à crédit (Priority: P2)

*CDC : US-5.1, US-5.2, US-3.5*

Le caissier crée une fiche client (nom obligatoire, MSISDN recommandé). Le gérant fixe un plafond de crédit (0 par défaut, donc pas de crédit). Une vente à crédit n'est acceptée que si l'encours après vente reste inférieur ou égal au plafond.

**Why this priority**: le suivi des dettes clients est un *pain point* majeur du CDC, après le socle de caisse.

**Independent Test**: plafond 50 000, encours 30 000 : vente à crédit de 15 000 acceptée, de 25 000 refusée.

**Acceptance Scenarios**:

1. **Given** un caissier, **When** il crée un client avec un nom seul, **Then** la fiche est créée avec un plafond de 0.
2. **Given** un client au plafond 0, **When** une vente à crédit est tentée, **Then** elle est refusée.
3. **Given** plafond 50 000 et encours 30 000, **When** une vente à crédit de 15 000 est validée, **Then** elle est acceptée, le ticket porte « Vente à crédit, à régler » et l'encours passe à 45 000.
4. **Given** plafond 50 000 et encours 30 000, **When** une vente à crédit de 25 000 est tentée, **Then** elle est refusée avec le disponible (20 000) affiché.
5. **Given** un caissier, **When** il tente de modifier un plafond, **Then** l'action est refusée ; seul le gérant ou le propriétaire peut le faire, et la modification est tracée.
6. **Given** « Client Divers », **When** une vente à crédit lui est attribuée, **Then** elle est refusée.

---

### User Story 14 - Remboursement de crédit et relances WhatsApp (Priority: P2)

*CDC : US-5.3, US-5.4*

Le caissier enregistre un remboursement (espèces ou mobile money). La vue « Clients à relancer » trie par encours décroissant ; « Relancer » ouvre un message WhatsApp pré-rempli que le gérant envoie lui-même.

**Why this priority**: sans recouvrement, le crédit est une perte ; complète US13.

**Independent Test**: encours 45 000 ; remboursement espèces 20 000 → encours 25 000, reçu généré, entrée en caisse ; relance WhatsApp pré-remplie avec 25 000.

**Acceptance Scenarios**:

1. **Given** un encours de 45 000, **When** le caissier enregistre 20 000 en espèces, **Then** l'encours passe à 25 000, un reçu est généré et la session de caisse compte une entrée « Remboursement crédit ».
2. **Given** un encours de 25 000, **When** un remboursement de 30 000 est saisi, **Then** il est refusé (pas de remboursement supérieur à l'encours).
3. **Given** des clients endettés, **When** la vue « Clients à relancer » est ouverte, **Then** ils sont triés par encours décroissant.
4. **Given** un client avec MSISDN, **When** le gérant appuie sur « Relancer », **Then** WhatsApp s'ouvre avec « Bonjour X, vous avez un encours de Y FCFA, pouvez-vous passer rembourser ? ».
5. **Given** un client sans MSISDN, **When** le gérant veut le relancer, **Then** le bouton est désactivé avec l'invitation à saisir un numéro.

---

### User Story 15 - Programme de points de fidélité (Priority: P3)

*CDC : US-5.5, US-5.6*

Un client identifié cumule 1 point par 100 FCFA dépensés (taux configurable par le gérant). Le caissier convertit des points en remise (ex. 100 points = 500 FCFA).

**Why this priority**: fidélisation, utile mais non critique pour la gestion.

**Independent Test**: vente de 4 000 → +40 points ; conversion de 100 points → remise de 500 FCFA et solde décrémenté.

**Acceptance Scenarios**:

1. **Given** un taux de 1 point / 100 FCFA, **When** un client identifié achète pour 4 050 FCFA, **Then** il gagne 40 points (arrondi à l'inférieur).
2. **Given** un client avec 150 points, **When** le caissier convertit 100 points, **Then** une remise de 500 FCFA est appliquée et le solde passe à 50.
3. **Given** un client avec 80 points, **When** une conversion de 100 points est tentée, **Then** elle est refusée.
4. **Given** une vente avec gain de points, **When** elle est annulée, **Then** les points gagnés sont retirés et les points utilisés sont restitués.
5. **Given** « Client Divers », **When** il achète, **Then** aucun point n'est attribué.

---

### Phase 5 — Encaissement étendu

### User Story 16 - Paiement mobile money par USSD push (Priority: P2)

*CDC : US-3.2*

Le caissier saisit le MSISDN du client ; le client reçoit un USSD push, saisit son PIN chez l'opérateur ; la vente est confirmée en moins de 10 s. Si le client n'a pas de compte mobile money, le caissier bascule sur espèces.

**Why this priority**: forte attente du marché, mais dépend d'un contrat et d'une intégration opérateur.

**Independent Test**: panier de 3 000 ; paiement mobile money sur un numéro de test ; confirmation reçue, vente validée, ticket indiquant le mode et la référence de transaction.

**Acceptance Scenarios**:

1. **Given** un panier et le réseau, **When** le caissier lance le paiement sur un MSISDN valide, **Then** le client reçoit l'USSD push et la vente est validée à la confirmation de l'opérateur.
2. **Given** une demande en cours, **When** le client refuse ou que le délai expire, **Then** la vente n'est pas validée et le caissier peut relancer ou basculer sur espèces.
3. **Given** une réponse de l'opérateur reçue après expiration, **When** elle confirme le paiement, **Then** le système rapproche la transaction et signale le cas au caissier (pas de double encaissement).
4. **Given** un MSISDN mal formé, **When** il est saisi, **Then** la demande n'est pas envoyée.
5. **Given** la vente mobile money validée, **When** la caisse est clôturée, **Then** le montant n'entre pas dans le théorique espèces.

---

### User Story 17 - Paiement mixte (Priority: P3)

*CDC : US-3.3*

Un même panier est payé en plusieurs modes, par exemple 7 000 en espèces et 3 000 en mobile money. Le ticket comporte une ligne par mode.

**Why this priority**: confort de caisse, après le paiement mobile money simple.

**Independent Test**: panier de 10 000 payé 7 000 espèces + 3 000 mobile money : deux lignes de paiement au ticket, 7 000 seulement dans le théorique espèces.

**Acceptance Scenarios**:

1. **Given** un panier de 10 000, **When** 7 000 espèces et 3 000 mobile money sont encaissés, **Then** la vente est validée avec deux lignes de paiement.
2. **Given** un paiement mixte dont la part mobile money échoue, **When** l'échec est reçu, **Then** la vente reste en attente et la part espèces n'est pas comptée tant que le solde n'est pas réglé.
3. **Given** un paiement mixte espèces + crédit, **When** le client est identifié et le plafond suffisant, **Then** seule la part crédit augmente l'encours.

---

### User Story 18 - Impression Bluetooth ESC/POS (Priority: P3)

*CDC : US-3.7 (alternative)*

Le caissier appaire une petite imprimante thermique Bluetooth et imprime le ticket, y compris hors ligne.

**Why this priority**: alternative au ticket WhatsApp, utile aux commerces équipés.

**Independent Test**: appairer une imprimante 58 mm, imprimer un ticket hors ligne lisible (FCFA, accents).

**Acceptance Scenarios**:

1. **Given** une imprimante ESC/POS appairée, **When** une vente est validée, **Then** le ticket s'imprime avec les mêmes informations que le ticket WhatsApp.
2. **Given** l'imprimante éteinte, **When** l'impression est lancée, **Then** un message invite à réessayer ou à envoyer le ticket par WhatsApp, sans bloquer la vente.
3. **Given** un ticket déjà imprimé, **When** une réimpression est demandée, **Then** elle porte la mention « DUPLICATA ».

---

### Phase 6 — Rapports

### User Story 19 - Top produits et marge brute (Priority: P3)

*CDC : US-6.2, US-6.3*

Tableau des produits vendus triés par quantité et par CA (top 5 seulement au palier Basique). Rapport de marge brute par produit : (prix de vente − dernier prix d'achat) × quantité vendue.

**Why this priority**: aide à la décision, à forte valeur pour la conversion Standard.

**Independent Test**: produit acheté 100, vendu 120, 50 unités vendues → marge brute 1 000 FCFA.

**Acceptance Scenarios**:

1. **Given** des ventes sur la période, **When** le top produits est ouvert, **Then** il est trié par quantité ou par CA au choix.
2. **Given** le palier Basique, **When** le top produits est ouvert, **Then** seuls les 5 premiers sont affichés avec une invitation au palier supérieur.
3. **Given** prix d'achat 100, prix de vente 120, 50 unités vendues, **When** le rapport de marge est ouvert, **Then** il affiche 1 000 FCFA.
4. **Given** un produit sans prix d'achat, **When** le rapport est calculé, **Then** sa marge est « non calculable » et il est signalé à compléter.
5. **Given** un caissier, **When** il cherche le rapport de marge, **Then** il n'y a pas accès.

---

### User Story 20 - Exports PDF et filtres de période (Priority: P3)

*CDC : US-6.4, US-6.5*

Tout rapport est exportable en PDF et partageable par la feuille de partage du téléphone (WhatsApp, e-mail, Drive). Filtres : jour, semaine, mois, plage personnalisée.

**Why this priority**: « envoyer le rapport au comptable en 3 appuis ».

**Independent Test**: exporter le rapport de clôture et la marge du mois en PDF, les partager sur WhatsApp en 3 appuis.

**Acceptance Scenarios**:

1. **Given** un rapport affiché, **When** l'utilisateur appuie sur « Exporter PDF », **Then** un PDF est généré (en-tête commerce, période, date d'édition) et la feuille de partage s'ouvre.
2. **Given** une plage personnalisée du 1er au 15, **When** elle est appliquée, **Then** le rapport ne contient que cette période.
3. **Given** une plage dont la date de fin précède la date de début, **When** elle est saisie, **Then** elle est refusée.
4. **Given** le mode hors ligne, **When** un PDF est exporté, **Then** il est généré à partir des données locales.

---

### Phase 7 — Monétisation et supervision

### User Story 21 - Paliers d'abonnement et paiement de l'abonnement (Priority: P3)

*CDC : sommaire exécutif (aucune US dédiée dans le CDC, voir cdc-analysis.md)*

Le propriétaire voit son palier et ses limites, passe de Basique à Standard ou Premium et paie son abonnement en mobile money. Les limites (commerces, produits, caissiers, rapports) sont appliquées.

**Why this priority**: indispensable au modèle économique, mais l'acquisition gratuite vient d'abord. [NEEDS CLARIFICATION: le CDC indique trois paliers dont deux payants (sommaire) mais aussi « l'app DigiCaisse est gratuite » (§1.2) ; les paliers payants sont-ils dans le périmètre du MVP, et le palier Standard autorise-t-il plusieurs caissiers ?]

**Independent Test**: au palier Basique, créer le 51e produit : refus avec invitation à passer Standard ; payer 5 000 FCFA en mobile money : le palier passe à Standard et la limite à 500.

**Acceptance Scenarios**:

1. **Given** le palier Basique avec 50 produits, **When** un 51e est créé, **Then** il est refusé avec le palier requis.
2. **Given** un paiement d'abonnement Standard confirmé, **When** il est reçu, **Then** le palier change immédiatement et la date d'échéance est affichée.
3. **Given** un abonnement échu non renouvelé, **When** l'échéance passe, **Then** le commerce revient au palier Basique sans perte de données ; les produits au-delà de 50 restent consultables et vendables [hypothèse] mais aucun nouveau produit n'est créable.
4. **Given** une vente en cours, **When** une limite est atteinte, **Then** la vente n'est jamais bloquée (constitution).

---

### User Story 22 - Back-office opérateur et alertes de fraude (Priority: P3)

*CDC : US-3.6, US-3.8 (alertes à l'opérateur Kolo), §2.2*

L'opérateur TRU GROUP consulte les commerces, leur palier, leur dernière synchro, et reçoit les alertes (taux d'annulation > 10 %, survente, synchro absente).

**Why this priority**: nécessaire pour opérer en SaaS, non visible par le commerçant.

**Independent Test**: provoquer 3 annulations sur 20 ventes : l'alerte apparaît dans le back-office avec le commerce et le caissier.

**Acceptance Scenarios**:

1. **Given** un ratio d'annulation de 15 % sur la journée, **When** il est calculé, **Then** une alerte apparaît dans le back-office.
2. **Given** un agent opérateur, **When** il consulte un commerce, **Then** il voit des indicateurs agrégés mais pas les fiches clients du commerçant.
3. **Given** un commerce sans synchro depuis 7 jours, **When** le back-office est ouvert, **Then** il apparaît dans la liste « À contacter ».

---

### Phase 8 — iOS

### User Story 23 - Parité iOS (Priority: P3)

*CDC : sommaire exécutif (« iOS à T+45 jours après Android »)*

Toutes les stories des phases livrées sur Android sont disponibles sur iOS, Face ID et Touch ID compris, avec le partage PDF par la feuille de partage iOS.

**Why this priority**: élargit le marché après validation Android.

**Independent Test**: dérouler la campagne de non-régression des phases 1 et 2 sur un iPhone.

**Acceptance Scenarios**:

1. **Given** un iPhone, **When** le parcours « jour 1 » est déroulé, **Then** il aboutit en moins de 15 minutes avec les mêmes résultats qu'Android.
2. **Given** un même commerce utilisé sur Android et iOS, **When** les deux synchronisent, **Then** les données sont cohérentes.

---

### Edge Cases

- Deux caissiers hors ligne vendent le dernier article (US8) ; un même client paie sa dette sur deux téléphones hors ligne (encours temporairement négatif, à signaler au gérant).
- Le téléphone change d'heure ou de fuseau : l'ordre des événements repose sur un compteur par téléphone, pas seulement sur l'horloge.
- Le téléphone est perdu ou réinitialisé avant synchro : les événements non synchronisés sont perdus ; la bannière 24 h a pour but de réduire ce risque.
- L'application est désinstallée et réinstallée : le PIN doit être redéfini (lié au téléphone) ; les données synchronisées sont restaurées.
- Rendu de monnaie impossible (le caissier n'a pas la monnaie) : hors périmètre logiciel, l'affichage reste indicatif.
- Une vente est annulée sur une session déjà clôturée (US9, scénario 7).
- Un produit est supprimé alors qu'il figure dans des ventes : la suppression est une désactivation ; l'historique est conservé.
- La confirmation mobile money arrive après que le caissier a basculé sur espèces : double encaissement à signaler et à rembourser (US16).
- Changement de prix pendant qu'un panier est ouvert : le prix au moment de l'ajout au panier fait foi.
- Le CSV est enregistré par Excel en point-virgule et en Windows-1252 : l'import doit détecter le séparateur et l'encodage.

## Requirements *(mandatory)*

### Functional Requirements

**Comptes et accès (US1, US7)**

- **FR-001**: Le système DOIT permettre l'inscription par nom, adresse e-mail (identifiant de connexion, unique), MSISDN camerounais (+237, 9 chiffres) et mot de passe, validée par un code de confirmation à usage unique affiché directement à l'écran et pré-rempli par l'application (l'utilisateur appuie sur « Continuer »), valable 5 minutes. L'e-mail et le MSISDN sont enregistrés « non vérifiés » (décision métier du 2026-12-10). La réinitialisation du mot de passe fait exception : elle se fait par un lien envoyé à l'e-mail du compte, jamais par un code affiché à l'écran.
- **FR-002**: Le système DOIT créer, à la validation de l'inscription, un compte Propriétaire qui est aussi caissier par défaut.
- **FR-003**: Le système DOIT permettre la création d'un commerce avec nom (obligatoire), adresse, RCCM, NIU, secteur, régime fiscal (impôt libératoire, simplifié, réel), langue (FR/EN), et le placer au statut « Configuration incomplète » tant que RCCM ou NIU manquent, sans bloquer la vente.
- **FR-004**: Le système DOIT créer automatiquement un client « Client Divers » par commerce, non supprimable, sans crédit ni points.
- **FR-005**: Le propriétaire DOIT pouvoir créer, désactiver et réactiver des gérants et des caissiers par nom, MSISDN, rôle et e-mail facultatif.
- **FR-006**: Le système DOIT faire définir un PIN de 4 à 6 chiffres lié au téléphone après un code d'activation affiché sur le téléphone du propriétaire (valable 15 minutes, usage unique), et proposer la biométrie du téléphone comme alternative.
- **FR-007**: Le système DOIT redemander PIN ou biométrie après 5 minutes d'inactivité.
- **FR-008**: Le système DOIT verrouiller l'accès 15 minutes après 5 PIN erronés, et notifier le propriétaire après 10 échecs cumulés.
- **FR-009**: Le système DOIT appliquer les droits par rôle (matrice en annexe A) côté téléphone et côté serveur.

**Catalogue et stock (US2, US10, US11, US12)**

- **FR-010**: Le système DOIT permettre de créer un produit avec nom et prix de vente obligatoires ; prix d'achat, catégorie, photo, unité (pièce, kg, g, l, ml, pack de x), code-barres, seuil, date de péremption et stock initial facultatifs.
- **FR-011**: Le système DOIT garantir l'unicité du code-barres dans un commerce.
- **FR-012**: Le système DOIT permettre des catégories avec une couleur et un indicateur « alimentaire ».
- **FR-013**: Le système DOIT fournir un modèle CSV (nom, prix_vente, prix_achat, categorie, unite, stock, code_barres, date_peremption) et un import incrémental qui met à jour par code-barres, crée sinon, et rend un rapport ligne par ligne.
- **FR-014**: Le système DOIT tracer chaque mouvement de stock (entrée, sortie, vente, annulation, ajustement, import) avec type, quantité, stock résultant, opérateur, date et référence.
- **FR-015**: Le système DOIT exiger un motif pour tout ajustement manuel de stock.
- **FR-016**: Le système DOIT alerter (badge et notification locale) quand le stock atteint le seuil (5 par défaut).
- **FR-017**: Le système DOIT exiger une date de péremption pour les produits des catégories alimentaires et émettre une alerte unique à J-30, J-7 et J-1.
- **FR-018**: Le système DOIT fournir le rapport « Produits à écouler » (péremption sous 30 jours).
- **FR-019**: Le système DOIT désactiver (et non supprimer) un produit déjà vendu.

**Ventes et encaissement (US3, US9, US16, US17, US18)**

- **FR-020**: Le système DOIT proposer une grille de produits paginée, filtrable par catégorie, avec recherche par nom et scan de code-barres par la caméra.
- **FR-021**: Le système DOIT incrémenter la quantité d'un produit déjà au panier et recalculer le total en moins de 200 ms.
- **FR-022**: Le système DOIT calculer et afficher la monnaie à rendre et sa décomposition en billets et pièces FCFA.
- **FR-023**: Le système DOIT refuser la validation d'une vente tant que la somme des paiements est inférieure au total.
- **FR-024**: Le système DOIT générer un ticket comportant commerce, NIU s'il est renseigné, n° de ticket, date et heure, caissier, articles, remises, total, ligne(s) de paiement, monnaie rendue et, le cas échéant, la mention « Vente à crédit, à régler ».
- **FR-025**: Le système DOIT permettre l'envoi du ticket par lien WhatsApp pré-rempli (wa.me) et, en option, l'impression Bluetooth ESC/POS avec la mention « DUPLICATA » en cas de réimpression.
- **FR-026**: Le système DOIT permettre au gérant de définir une liste de remises en montant, applicables par le caissier sans autorisation, jamais supérieures au total.
- **FR-027**: Le système DOIT permettre l'annulation d'une vente par un gérant ou un caissier autorisé, avec PIN et motif, par écriture inverse qui restaure le stock, l'encours et les points.
- **FR-028**: Le système DOIT émettre une alerte au gérant et à l'opérateur quand le ratio annulations / ventes d'un caissier dépasse 10 % sur la journée.
- **FR-029**: Le système DOIT permettre le paiement mobile money par USSD push sur le MSISDN du client, ne valider la vente qu'à la confirmation de l'opérateur, et gérer refus, expiration et confirmation tardive sans double encaissement. Le paiement passe par la passerelle Sungku de TRU GROUP (« TRU GROUP Money ») ; Kolo ne parle qu'à Sungku.
- **FR-030**: Le système DOIT permettre le paiement mixte (espèces, mobile money, crédit) avec une ligne par mode au ticket.
- **FR-031**: Le système DOIT initier le remboursement mobile money lors de l'annulation d'une vente payée ainsi, et en suivre le statut.

**Caisse (US4, US8)**

- **FR-032**: Le système DOIT permettre l'ouverture d'une session par caissier et par téléphone avec un fond de démarrage, et refuser une seconde session ouverte pour le même caissier.
- **FR-033**: Le système DOIT permettre les mouvements hors vente (dépense, apport) avec motif obligatoire parmi : Achat fournisseur, Dépense courante, Apport, Remboursement crédit, Autre (texte libre obligatoire).
- **FR-034**: Le système DOIT numéroter les tickets séquentiellement sans trou, y compris avec plusieurs téléphones hors ligne. [NEEDS CLARIFICATION: une série unique par commerce est impossible à garantir hors ligne sur plusieurs téléphones ; une série par téléphone (ex. `C01-000123`) est-elle acceptable au regard de l'exigence fiscale du CDC §1.3 ?]
- **FR-035**: Le système DOIT calculer à la clôture : théorique = fond + entrées espèces − sorties espèces + ventes espèces + remboursements de crédit en espèces ; écart = réel − théorique ; et exiger une confirmation si |écart| > 5 % du théorique.
- **FR-036**: Le système DOIT produire un rapport de clôture imprimable et exportable en PDF, et interdire toute modification d'une session clôturée.
- **FR-037**: Le système DOIT détecter à la synchro les stocks devenus négatifs du fait de ventes hors ligne et alerter le gérant avec produit, quantité et caissier.

**Clients, crédit, fidélité (US13, US14, US15)**

- **FR-038**: Le système DOIT permettre de créer une fiche client (nom obligatoire, MSISDN recommandé) avec plafond de crédit à 0 par défaut, modifiable par gérant ou propriétaire uniquement.
- **FR-039**: Le système DOIT refuser une vente à crédit si l'encours après vente dépasse le plafond, et la refuser pour « Client Divers ».
- **FR-040**: Le système DOIT permettre d'enregistrer un remboursement (espèces ou mobile money) au plus égal à l'encours, avec reçu.
- **FR-041**: Le système DOIT lister les clients à relancer par encours décroissant et ouvrir un message WhatsApp pré-rempli ; l'envoi reste manuel.
- **FR-042**: Le système DOIT attribuer des points aux clients identifiés (1 point / 100 FCFA par défaut, configurable, arrondi à l'inférieur) et permettre de les convertir en remise selon un barème configurable (100 points = 500 FCFA par défaut).

**Rapports (US6, US19, US20)**

- **FR-043**: Le système DOIT afficher sur le tableau de bord, à partir des données locales et toutes les 30 s : CA, nombre de ventes, panier moyen, top 3 produits, avec filtres Aujourd'hui, Hier, Cette semaine, Ce mois ; les ventes annulées sont exclues.
- **FR-044**: Le système DOIT fournir le top produits par quantité et par CA (limité au top 5 au palier Basique).
- **FR-045**: Le système DOIT calculer la marge brute par produit à partir du dernier prix d'achat connu et signaler les produits sans prix d'achat.
- **FR-046**: Le système DOIT exporter tout rapport en PDF et l'ouvrir dans la feuille de partage du téléphone ; filtres jour, semaine, mois, plage personnalisée.

**Offline et synchronisation (US5, US8)**

- **FR-047**: Le système DOIT enregistrer toute écriture métier localement d'abord, et la synchroniser automatiquement en arrière-plan dès le retour du réseau, de façon idempotente (ni doublon ni perte).
- **FR-048**: Le système DOIT afficher le nombre d'événements en attente et la date de la dernière synchro réussie.
- **FR-049**: Le système DOIT afficher une bannière rouge persistante, non bloquante, après 24 h sans synchro réussie.

**Conformité et audit (transverse)**

- **FR-050**: Le système DOIT conserver un journal immuable et chaîné de toutes les écritures (ventes, annulations, paiements, mouvements de caisse et de stock, changements de plafond, de rôle et de prix).
- **FR-051**: Le système DOIT permettre au propriétaire d'exporter l'ensemble de ses données (ventes, tickets, stock, clients, caisse, journal) dans un format ouvert.
- **FR-052**: Le système DOIT isoler strictement les données de chaque commerce.

**Abonnements et supervision (US21, US22)**

- **FR-053**: Le système DOIT appliquer les limites de palier (commerces, produits, caissiers, rapports) sans jamais bloquer une vente en cours, et permettre le paiement de l'abonnement en mobile money.
- **FR-054**: Le système DOIT fournir à l'opérateur un back-office listant commerces, paliers, dernières synchros et alertes, sans accès aux données nominatives des clients des commerçants.

**Notifications (transverse)**

- **FR-055**: Le système DOIT envoyer par e-mail, depuis noreply@trugroup.cm, dans la langue de l'utilisateur : le lien de réinitialisation du mot de passe, la confirmation d'inscription et l'e-mail de bienvenue (sans code), les alertes destinées au propriétaire ou au gérant (PIN bloqués, survente, annulations, synchro absente), les échéances et reçus d'abonnement et les liens d'export. Un e-mail ne contient jamais de mot de passe ni de PIN, et l'échec d'un envoi ne bloque jamais la caisse.
- **FR-055b**: Les utilisateurs sans e-mail ne reçoivent pas de notification sortante tant que le canal SMS n'est pas intégré ; leurs alertes restent visibles dans l'application. Le canal d'envoi DOIT être interchangeable pour ajouter le SMS sans modifier les parcours.

**Site public (transverse)**

- **FR-056**: Le produit DOIT disposer d'un site public sur kolo.trugroup.cm (FR/EN) présentant Kolo, ses fonctions, ses tarifs (identiques à ceux appliqués par le serveur), une aide, les conditions d'utilisation, la politique de confidentialité et un formulaire de contact envoyé par e-mail, avec les liens de téléchargement de l'application. Il est en ligne au plus tard à la première publication de l'application.

### Key Entities

- **Compte / Utilisateur** : personne identifiée par MSISDN ; rôle par commerce (Propriétaire, Gérant, Caissier) ; état actif ou désactivé.
- **Appareil** : téléphone enregistré ; porte le PIN lié, la série de tickets (selon FR-034) et le compteur d'événements.
- **Commerce** : nom, adresse, RCCM, NIU, secteur, régime fiscal, langue, statut (Configuration incomplète, Actif), palier d'abonnement.
- **Catégorie** : nom, couleur, indicateur alimentaire.
- **Produit** : nom, prix de vente, dernier prix d'achat, unité, code-barres, seuil, date de péremption, photo, actif ou inactif.
- **Mouvement de stock** : type, quantité, stock résultant, opérateur, référence.
- **Session de caisse** : caissier, appareil, fond, statut (Ouverte, Clôturée), théorique, réel, écart.
- **Mouvement de caisse** : type (dépense, apport), motif, libellé, montant.
- **Vente / Ticket** : numéro, session, client, lignes, remises, total, statut (Validée, Annulée), lien vers l'annulation.
- **Paiement** : mode (espèces, mobile money, crédit), montant, référence opérateur, statut.
- **Client** : nom, MSISDN, plafond, encours, points.
- **Remboursement de crédit**, **Mouvement de points**.
- **Événement de synchro** : identifiant unique, appareil, compteur, horodatages, statut d'envoi.
- **Entrée d'audit** : acteur, action, objet, avant / après, empreinte de l'entrée précédente.
- **Alerte** : type (seuil, péremption, survente, annulations, synchro), destinataire, statut.
- **Abonnement** : palier, échéance, paiements.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Un nouveau commerçant termine l'inscription en moins de 5 minutes, et 95 % des inscrits commencées aboutissent (abandon < 5 %).
- **SC-002**: Le code de confirmation s'affiche en moins de 2 s après l'envoi du formulaire dans 95 % des cas (réseau 3G).
- **SC-003**: Le parcours « jour 1 » complet (inscription → première clôture) prend moins de 15 minutes sans formation.
- **SC-004**: L'encaissement d'un client (panier de 3 articles, espèces) prend moins de 60 s ; la mise à jour du panier prend moins de 200 ms sur le téléphone de référence d'entrée de gamme.
- **SC-005**: L'accès caissier par PIN ou biométrie prend moins de 3 s.
- **SC-006**: Le paiement mobile money est confirmé en moins de 10 s dans 90 % des cas, hors temps de saisie du PIN par le client.
- **SC-007**: Zéro perte et zéro doublon de vente sur une campagne de 1 000 ventes hors ligne réparties sur 3 téléphones puis synchronisées.
- **SC-008**: 100 % des écritures sont présentes dans le journal d'audit ; aucune écriture validée n'est modifiable ou supprimable.
- **SC-009**: Aucun trou dans la numérotation des tickets sur la campagne SC-007.
- **SC-010**: L'écart de clôture calculé est exact au FCFA près sur 100 % des sessions de la campagne de test.
- **SC-011**: Un rapport est partagé en PDF sur WhatsApp en 3 appuis au plus.

## Assumptions

- Le téléphone de référence est un Android d'entrée de gamme (2 Go de RAM, Android 10 ou plus) ; c'est sur lui que se mesurent SC-004 et SC-005.
- Les codes de confirmation et d'activation s'affichent à l'écran (pas d'envoi). Les e-mails d'inscription et de bienvenue, le lien de mot de passe oublié et toutes les notifications sortantes (alertes, abonnement, exports) sont envoyés par e-mail depuis noreply@trugroup.cm (décision métier du 2026-12-10, remplace le SMS). Le propriétaire doit avoir une adresse e-mail ; les gérants et caissiers peuvent ne pas en avoir (activation sur place par le propriétaire). L'envoi par SMS sera intégré plus tard, comme second canal, sans changer les parcours. Les alertes restent aussi visibles dans l'application (badge, notification locale du téléphone, qui fonctionne hors ligne).
- Le propriétaire est caissier par défaut et peut avoir plusieurs commerces au palier Premium uniquement.
- Les montants sont des entiers en FCFA ; les quantités au poids ou au volume acceptent 3 décimales.
- Pas de TVA calculée au MVP : le régime fiscal est collecté mais le ticket n'est pas une facture normalisée. À confirmer avec le métier (le CDC mentionne « taxe » dans les Paramètres).
- La marge brute utilise le dernier prix d'achat (CDC §US-6.3) et non un coût moyen pondéré.
- Un produit périmé reste vendable avec un avertissement.
- Les relances WhatsApp sont manuelles au MVP (limite de wa.me).
- L'annulation d'une vente d'une session clôturée est rattachée à la session ouverte de celui qui annule.
- Le back-office opérateur est une application web distincte de l'application mobile.

## Annexe A — Matrice des droits (proposée)

| Action | Propriétaire | Gérant | Caissier |
| --- | :-: | :-: | :-: |
| Créer / désactiver des utilisateurs | ✓ | — | — |
| Paramètres du commerce, abonnement | ✓ | — | — |
| Créer / modifier produits, catégories, import CSV | ✓ | ✓ | — |
| Ajustement de stock | ✓ | ✓ | — |
| Configurer remises, taux de fidélité | ✓ | ✓ | — |
| Fixer un plafond de crédit | ✓ | ✓ | — |
| Ouvrir / clore sa caisse, vendre, mouvements | ✓ | ✓ | ✓ |
| Appliquer une remise de la liste | ✓ | ✓ | ✓ |
| Créer un client, enregistrer un remboursement | ✓ | ✓ | ✓ |
| Annuler une vente | ✓ | ✓ | sur permission |
| Relancer un client | ✓ | ✓ | — |
| Tableau de bord | ✓ | ✓ | ses ventes du jour |
| Rapports marge, stock, exports | ✓ | ✓ | — |

## Annexe B — Traçabilité CDC → user stories

| CDC | Story | Phase |
| --- | --- | --- |
| US-1.1, US-1.2 | US1 | 1 |
| US-1.3 | absente du CDC | — |
| US-1.4 à US-1.9 | US7 | 2 |
| US-2.1, US-2.7, US-2.8 | US2 | 1 |
| US-2.2, US-2.3 | absentes du CDC | — |
| US-2.4 | US10 | 3 |
| US-2.5, US-2.6 | US11 | 3 |
| US-2.9 | US12 | 3 |
| US-3.1, US-3.4, US-3.7 (WhatsApp) | US3 | 1 |
| US-3.2 | US16 | 5 |
| US-3.3 | US17 | 5 |
| US-3.5 | US13 | 4 |
| US-3.6, US-3.8 | US9 | 2 |
| US-3.7 (ESC/POS) | US18 | 5 |
| US-4.1 à US-4.4 | US4 | 1 |
| US-4.5 | US8 | 2 |
| US-5.1, US-5.2 | US13 | 4 |
| US-5.3, US-5.4 | US14 | 4 |
| US-5.5, US-5.6 | US15 | 4 |
| US-6.1 | US6 | 1 |
| US-6.2, US-6.3 | US19 | 6 |
| US-6.4, US-6.5 | US20 | 6 |
| US-7.1 à US-7.3 | US5 | 1 |
| US-7.4 | US8 | 2 |
| Sommaire (paliers) | US21 | 7 |
| Alertes opérateur | US22 | 7 |
| Sommaire (iOS) | US23 | 8 |
