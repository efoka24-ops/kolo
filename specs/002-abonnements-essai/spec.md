# Feature Specification: Abonnements — essai gratuit, tarif selon la taille, accès suspendu jusqu'au paiement

**Feature Branch**: `main` (pas de branche dédiée ; dossier `specs/002-abonnements-essai`)
**Created**: 2026-12-24
**Status**: Draft (validé par l'utilisateur pour implémentation)
**Input**: « Depuis le back-office, quand un nouveau client arrive sur la plateforme, on configure 3 mois d'essai gratuit ; après expiration du délai, on choisit le montant en fonction de la taille de la boutique et on retire les accès jusqu'au paiement du montant par le client ; l'accès est rétabli immédiatement après. »

**Remplace** dans `specs/001-kolo-pos-mvp/spec.md` : l'US21 (paliers Basique / Standard / Premium, retour au palier Basique gratuit à l'échéance) et la partie « Abonnements » de l'US22. Les limites fonctionnelles par palier (50 produits, 1 caissier…) sont retirées : un commerce en règle a accès à tout.

## Clarifications

### Session 2026-12-24

- Q: Qui fixe les tarifs ? → A: TRU GROUP garde la main : tailles renommables, créables, masquables et montants modifiables dans le back-office (FR-017).
- Q: Délai de grâce ? → A: 3 mois, réglable (FR-016).
- Q: Qui enregistre le paiement ? → A: Un agent à la main ; l'API TRU GROUP Money viendra après.
- Q: Fin de la version gratuite permanente ? → A: Confirmée.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Essai gratuit de 3 mois à l'inscription (Priority: P1)

Un commerçant crée son commerce dans l'application. Il a aussitôt 3 mois d'essai gratuit, sans rien payer ni saisir. L'application lui montre la date de fin d'essai. Dans le back-office, le commerce apparaît « En essai » avec sa date de fin.

**Why this priority**: c'est le point d'entrée de tous les commerces ; sans essai, pas d'acquisition.

**Independent Test**: créer un commerce le 1er février : l'application affiche « Essai gratuit jusqu'au 2 mai » ; la fiche back-office indique « En essai · fin le 2 mai ».

**Acceptance Scenarios**:

1. **Given** un nouveau commerce, **When** il est créé, **Then** son essai commence le jour même et finit 90 jours plus tard (durée réglable dans « Règles et seuils »).
2. **Given** un commerce déjà inscrit avant la mise en service de ce module, **When** le module est mis en service, **Then** il reçoit un essai de 90 jours à partir de la date de mise en service (personne n'est coupé du jour au lendemain).
3. **Given** un commerce en essai, **When** un agent Super admin ou Finance prolonge l'essai depuis la fiche, **Then** la nouvelle date s'applique immédiatement et l'action est tracée dans le journal d'audit.
4. **Given** un propriétaire qui ouvre un deuxième commerce, **When** il le crée, **Then** ce commerce a son propre essai et son propre abonnement.

---

### User Story 2 - L'agent fixe le montant selon la taille de la boutique (Priority: P1)

Avant ou à la fin de l'essai, un agent (Super admin ou Finance) ouvre la fiche du commerce, choisit sa taille (Petite, Moyenne, Grande boutique) et le montant mensuel correspondant est proposé ; il peut l'ajuster pour ce commerce. Les tarifs de référence par taille se règlent dans « Plans et tarifs ».

**Why this priority**: sans montant, le commerçant ne sait pas quoi payer à la fin de l'essai.

**Independent Test**: sur la fiche, choisir « Moyenne boutique » : 5 000 FCFA/mois est proposé ; saisir 4 000 et enregistrer : la fiche et l'application affichent 4 000 FCFA/mois.

**Acceptance Scenarios**:

1. **Given** la fiche d'un commerce, **When** l'agent choisit une taille, **Then** le montant de référence de cette taille est proposé, et pour l'aider la fiche montre le nombre de produits, de membres d'équipe, d'appareils et le chiffre d'affaires des 30 derniers jours.
2. **Given** un montant ajusté pour un commerce, **When** le tarif de référence de la taille change plus tard, **Then** le montant de ce commerce ne change pas.
3. **Given** un changement du tarif de référence d'une taille, **When** il est enregistré, **Then** il ne s'applique qu'aux commerces qui n'ont pas encore de montant fixé, et l'agent voit combien de commerces sont concernés.
4. **Given** un commerce à la fin de l'essai sans taille choisie, **When** l'essai expire, **Then** la taille « Petite boutique » et son tarif s'appliquent par défaut, et le commerce apparaît dans « À traiter » au back-office.
5. **Given** un agent Support ou Lecture seule, **When** il ouvre la fiche, **Then** il voit la taille et le montant mais ne peut pas les modifier.

---

### User Story 3 - Accès suspendu à l'échéance, sans jamais casser une vente (Priority: P1)

À la fin de l'essai ou de la période payée, si le commerce n'a pas payé, l'application ne permet plus d'encaisser. Elle affiche « Abonnement à renouveler » avec le montant, la façon de payer et le contact TRU GROUP. Aucune donnée n'est perdue : tout ce qui a été vendu continue à se synchroniser.

**Why this priority**: c'est le mécanisme qui fait payer.

**Independent Test**: régler la fin d'essai à hier : en ouvrant l'application, l'écran « Abonnement à renouveler » apparaît ; le bouton « Encaisser » n'est plus accessible ; les ventes faites avant l'échéance arrivent bien au serveur.

**Acceptance Scenarios**:

1. **Given** un commerce dont l'échéance est passée, **When** un membre ouvre l'application (même sans réseau), **Then** l'écran « Abonnement à renouveler » s'affiche à la place de la caisse, avec le montant dû, les moyens de paiement et le contact.
2. **Given** un panier en cours ou une vente en cours d'encaissement au moment exact de l'échéance, **When** l'échéance passe, **Then** cette vente se termine normalement et le ticket est émis (constitution : une vente en cours n'est jamais bloquée).
3. **Given** une session de caisse ouverte à l'échéance, **When** l'accès est suspendu, **Then** le caissier peut encore clôturer sa session (compter la caisse) ; il ne peut plus ouvrir de nouvelle vente.
4. **Given** des ventes faites hors ligne avant l'échéance et pas encore envoyées, **When** le téléphone retrouve le réseau, **Then** elles sont acceptées et synchronisées.
5. **Given** un accès suspendu, **When** le propriétaire ouvre l'application, **Then** il peut encore voir l'historique des ventes et des rapports déjà présents sur le téléphone (lecture seule) ; aucune création, modification ou vente n'est possible.
6. **Given** un accès suspendu pour impayé, **When** l'agent regarde la liste des commerçants, **Then** le statut affiché est « Impayé » (différent de « Suspendu » qui reste une décision manuelle, par exemple pour fraude).

---

### User Story 4 - Paiement et rétablissement immédiat (Priority: P1)

Le commerçant paie le montant dû. Dès que le paiement est enregistré, l'accès revient : l'application le découvre à la synchronisation suivante ou quand il appuie sur « J'ai payé, vérifier ». Il reçoit un reçu par e-mail.

**Why this priority**: l'utilisateur a demandé le rétablissement immédiat ; un commerçant qui a payé et ne peut pas vendre est perdu.

**Independent Test**: commerce « Impayé » ; l'agent Finance enregistre un paiement de 3 mois (15 000 FCFA, référence de la transaction) ; sur le téléphone, appuyer sur « J'ai payé, vérifier » : la caisse revient en moins de 10 secondes et affiche « Abonnement payé jusqu'au … » ; le reçu arrive par e-mail.

**Acceptance Scenarios**:

1. **Given** un commerce impayé, **When** un agent Super admin ou Finance enregistre un paiement (nombre de mois 1, 3, 6 ou 12, montant, moyen, référence), **Then** l'échéance devient « date du paiement + durée » et l'accès est rétabli immédiatement côté serveur.
2. **Given** un commerce encore en règle qui paie d'avance, **When** le paiement est enregistré, **Then** la durée s'ajoute à l'échéance en cours (il ne perd aucun jour).
3. **Given** un paiement enregistré, **When** le téléphone a du réseau, **Then** l'accès revient au plus tard à la synchronisation suivante, ou tout de suite avec « J'ai payé, vérifier ».
4. **Given** un paiement enregistré, **When** il est validé, **Then** un reçu est envoyé par e-mail au propriétaire (montant, période couverte, référence) depuis noreply@trugroup.cm, et le paiement apparaît dans l'historique de la fiche et dans « Abonnements ».
5. **Given** un paiement saisi par erreur, **When** un Super admin l'annule avec un motif, **Then** l'échéance est recalculée, l'annulation est tracée et le paiement d'origine reste visible (rien n'est effacé).
6. **Given** le paiement mobile money en ligne (phase 5 de la 001) disponible, **When** l'opérateur confirme un paiement d'abonnement, **Then** il est enregistré de la même façon automatiquement ; un paiement n'est jamais pris en compte avant la confirmation de l'opérateur.

---

### User Story 5 - Rappels avant l'échéance (Priority: P2)

Le propriétaire est prévenu avant la fin de l'essai et avant chaque échéance, pour payer à temps.

**Why this priority**: réduit les coupures et la charge du support, mais le module fonctionne sans.

**Independent Test**: échéance dans 7 jours : un e-mail « Votre essai se termine le … » part une seule fois ; l'application affiche un bandeau « Plus que 7 jours ».

**Acceptance Scenarios**:

1. **Given** une échéance à 7 jours, à 1 jour et le jour même, **When** le rappel quotidien passe, **Then** le propriétaire reçoit un e-mail (une seule fois par étape) indiquant la date, le montant et comment payer.
2. **Given** une échéance à 7 jours ou moins, **When** un membre ouvre la caisse, **Then** un bandeau discret indique le nombre de jours restants, sans gêner l'encaissement.
3. **Given** un e-mail de rappel qui échoue, **When** l'envoi échoue, **Then** la caisse n'est pas affectée et l'échec est visible dans « Supervision ».

---

### User Story 6 - Suivi des abonnements au back-office (Priority: P2)

L'équipe TRU GROUP voit d'un coup d'œil les commerces en essai, en règle, bientôt échus et impayés, le revenu attendu et encaissé.

**Why this priority**: pilotage ; s'appuie sur les écrans existants.

**Independent Test**: la page « Abonnements » montre les quatre compteurs et la liste « À traiter » (échéance sous 7 jours ou impayé), filtrable, avec un lien vers chaque fiche.

**Acceptance Scenarios**:

1. **Given** la page « Abonnements », **When** elle s'ouvre, **Then** elle affiche : en essai, en règle, échéance sous 7 jours, impayés, revenu mensuel attendu (somme des montants des commerces en règle) et encaissé ce mois.
2. **Given** la liste « À traiter », **When** l'agent clique un commerce, **Then** il arrive sur la fiche où il peut fixer la taille, enregistrer un paiement ou prolonger.
3. **Given** toute action sur un abonnement (taille, montant, prolongation, paiement, annulation), **When** elle est faite, **Then** elle figure dans le journal d'audit avec l'agent, la date et l'avant/après.

### Edge Cases

- **Horloge du téléphone reculée** pour contourner l'échéance : le téléphone retient la date la plus récente qu'il a vue (heure du serveur à la dernière synchro, ou heure locale si elle est plus grande) ; reculer l'horloge ne rouvre pas l'accès.
- **Téléphone resté hors ligne longtemps** : il applique l'échéance qu'il connaît. Un paiement fait pendant ce temps n'est découvert qu'au retour du réseau (payer suppose de toute façon un moyen de contact).
- **Échéance pendant la nuit, caisse fermée** : le lendemain l'écran « Abonnement à renouveler » s'affiche dès l'ouverture.
- **Commerce suspendu manuellement (fraude) et impayé** : la suspension manuelle prime ; un paiement ne la lève pas, seule la réactivation par un agent la lève.
- **Plusieurs téléphones du même commerce** : tous appliquent la même échéance ; un paiement rétablit tous les téléphones.
- **Montant à 0** fixé par un agent (partenaire, geste commercial) : le commerce reste en règle jusqu'à l'échéance fixée par l'agent ; il n'y a pas d'abonnement gratuit illimité sans date.
- **Gérant ou caissier** : voient l'écran de blocage avec « Contactez le propriétaire » ; seul le propriétaire voit le montant.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Tout nouveau commerce DOIT recevoir un essai gratuit qui commence à sa création et dure la valeur « Durée de l'essai » des règles (90 jours par défaut).
- **FR-002**: Les commerces existants à la mise en service DOIVENT recevoir un essai de la même durée à partir de la date de mise en service.
- **FR-003**: Le back-office DOIT proposer trois tailles de boutique (Petite, Moyenne, Grande) avec un tarif mensuel de référence modifiable dans « Plans et tarifs ».
- **FR-004**: Un agent Super admin ou Finance DOIT pouvoir fixer la taille d'un commerce et son montant mensuel (le tarif de référence par défaut, ajustable par commerce, 0 autorisé), prolonger l'essai ou l'échéance, enregistrer un paiement et (Super admin seulement) annuler un paiement avec motif.
- **FR-005**: Un paiement DOIT porter la durée (1, 3, 6 ou 12 mois), le montant, le moyen (TRU GROUP Money, espèces, virement, autre), la référence ; il fait passer l'échéance à max(échéance actuelle, date du paiement) + durée.
- **FR-006**: L'état d'abonnement d'un commerce DOIT être l'un de : En essai, En règle, En retard, Impayé ; il se déduit de l'échéance (fin d'essai ou fin de période payée), du délai de grâce et de la date du jour. En retard = échéance dépassée mais délai de grâce en cours (la caisse vend encore, avec un bandeau) ; Impayé = délai de grâce écoulé.
- **FR-007**: Quand l'état est Impayé (échéance + délai de grâce dépassés), l'application DOIT empêcher toute nouvelle vente et toute création ou modification (produits, stock, équipe, paramètres), et afficher l'écran « Abonnement à renouveler » ; elle DOIT laisser terminer une vente en cours, clôturer une session ouverte, consulter l'historique local et synchroniser.
- **FR-008**: Le blocage DOIT fonctionner sans réseau, à partir de la dernière échéance connue par le téléphone, et résister au recul de l'horloge.
- **FR-009**: Le serveur DOIT continuer d'accepter les événements datés d'avant l'échéance ; il n'en perd aucun. Les événements de vente datés d'après l'échéance d'un commerce impayé sont acceptés aussi (rien n'est jamais perdu) mais signalés dans les alertes.
- **FR-010**: Dès l'enregistrement d'un paiement, le serveur DOIT considérer le commerce En règle ; le téléphone DOIT le savoir à sa synchronisation suivante ou par « J'ai payé, vérifier ».
- **FR-011**: Un reçu DOIT être envoyé par e-mail au propriétaire après chaque paiement ; des rappels DOIVENT partir à J-7, J-1 et J0, une seule fois par étape et par échéance.
- **FR-012**: L'application DOIT afficher l'état d'abonnement dans « Paramètres → Mon abonnement » (propriétaire : taille, montant, échéance, historique des paiements, comment payer) et un bandeau à partir de J-7.
- **FR-013**: Toute action d'agent sur un abonnement DOIT être tracée dans le journal d'audit.
- **FR-014**: La suspension manuelle existante (« Suspendre ») DOIT rester distincte de l'impayé et primer sur lui.
- **FR-016**: Le délai de grâce DOIT être réglable par le Super admin (règle « grace_days », 90 jours par défaut, 0 = blocage dès le lendemain de l'échéance) ; un changement s'applique à tous les commerces et redescend aux téléphones. Des rappels sont envoyés 7 jours et 1 jour avant le blocage.
- **FR-017**: Le Super admin DOIT pouvoir renommer une taille, changer son montant, créer une nouvelle taille et masquer une taille qu'aucun commerce n'utilise.
- **FR-015**: Les limites fonctionnelles par palier (nombre de produits, de caissiers, de commerces, niveau de rapports) DOIVENT être retirées ; la page publique des tarifs DOIT présenter « 3 mois gratuits, puis selon la taille de la boutique » avec les tarifs de référence.

### Key Entities

- **Commerce (complété)** : taille (petite, moyenne, grande), montant mensuel fixé, fin d'essai, échéance (date jusqu'à laquelle l'accès est ouvert), état d'abonnement déduit.
- **Taille de boutique** : code, libellé, tarif mensuel de référence, ordre.
- **Paiement d'abonnement** : commerce, durée en mois, montant, moyen, référence, agent ou opérateur qui l'a enregistré, date, période couverte (du … au …), annulé (oui/non, motif, par qui).
- **Rappel d'abonnement** : commerce, échéance concernée, étape (J-7, J-1, J0), date d'envoi — pour n'envoyer qu'une fois.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: 100 % des commerces créés ont une date de fin d'essai visible dans l'application et au back-office dès leur création.
- **SC-002**: Après l'enregistrement d'un paiement, la caisse redevient utilisable en moins de 10 secondes après « J'ai payé, vérifier » (téléphone en ligne).
- **SC-003**: Aucune vente commencée avant l'échéance n'est interrompue ni perdue (0 vente perdue sur l'ensemble des tests).
- **SC-004**: Un agent fixe la taille et le montant d'un commerce en moins d'une minute depuis sa fiche.
- **SC-005**: Reculer l'horloge du téléphone ne rouvre jamais l'accès (testé sur 3 décalages : 1 jour, 1 mois, 1 an).
- **SC-006**: Chaque échéance donne au plus un e-mail par étape (J-7, J-1, J0).

## Assumptions

- Tarifs de référence de départ, modifiables au back-office et **à confirmer par TRU GROUP** : Petite 3 000, Moyenne 5 000, Grande 10 000 FCFA par mois.
- Tant que le paiement mobile money en ligne (phase 5 de la 001, opérateur Sungku « TRU GROUP Money ») n'est pas branché, le commerçant paie par TRU GROUP Money ou un autre moyen convenu et un agent Finance enregistre le paiement au back-office ; c'est ce qui rétablit l'accès « immédiatement ».
- Délai de grâce de 3 mois (90 jours, réglable) après l'échéance : la caisse vend encore, l'état passe « En retard », puis la caisse est bloquée le lendemain de la fin du délai. Un agent peut aussi prolonger.
- Paiement saisi à la main par un agent en attendant l'API TRU GROUP Money, qui l'automatisera plus tard.
- Les jours sont comptés à l'heure du Cameroun (UTC+1).
- Le blocage porte sur le commerce entier (tous ses membres, tous ses téléphones), pas sur un utilisateur.
- L'écran de blocage affiche le contact support tru.partners@trugroup.cm.
