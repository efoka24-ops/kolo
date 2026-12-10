# Analyse du cahier des charges DigiCaisse v1.2 (produit : Kolo · caisse mobile)

Écarts, contradictions et manques relevés lors de la spécification. Chaque point porte une proposition ; les points **bloquants** doivent être arbitrés avant `/speckit-plan`.

## A. Bloquants

| # | Constat | Où | Proposition |
| --- | --- | --- | --- |
| A1 | **Modèle économique contradictoire** : trois paliers dont deux payants (Standard 5 000 FCFA/mois, Premium) ; mais « l'app DigiCaisse est gratuite » au §1.2. Le prix du Premium n'est pas donné. | Sommaire, §1.2 | Garder les paliers, ne commercialiser que Basique au lancement (phases 1 à 5), activer Standard et Premium en phase 7. Fixer le prix du Premium. |
| A2 | **Moyen de paiement ambigu** : « TRU GROUP Money », « OM » et l'USSD `#150*50#` (code Orange Money) sont employés indifféremment. MTN MoMo n'est pas cité alors qu'il pèse lourd au Cameroun. | US-3.2, US-3.8, US-5.3 | Préciser l'opérateur (ou les opérateurs) et le canal : API marchand direct ou agrégateur (ex. la passerelle mutualisée apisungku sur pawaPay). Conditionne la phase 5. |
| A3 | **Numérotation sans trou vs offline multi-téléphones** : impossible de garantir une série unique sans trou quand deux téléphones vendent hors ligne. | §1.3, US-4.5, US-7.1 | Une série par téléphone (`C01-000123`), sans trou dans chaque série, chaque série étant déclarée et rattachée au commerce. À valider fiscalement. |
| A4 | **Multi-caissiers et paliers** : « multi-caissiers » est réservé au Premium dans le sommaire, alors que US-4.5 décrit plusieurs caissiers pour « un propriétaire » sans palier, et que la cible est « solo ou avec 1+ caissiers ». | Sommaire, §1.1, US-4.5 | Indiquer le nombre de caissiers par palier (ex. Basique 1, Standard 3, Premium illimité). |

## B. Contradictions et formulations à corriger

| # | Constat | Où | Proposition |
| --- | --- | --- | --- |
| B1 | US-1.1 dit « le premier commerce est auto-créé », US-1.2 et §4.1 décrivent un écran de création du commerce. | US-1.1, US-1.2 | Écran de création obligatoire juste après l'OTP (retenu dans la spec). |
| B2 | « Un client **peut** dépasser son encours crédit autorisé → vente refusée. » | US-5.1/5.2 | Lire « ne peut pas » (retenu). |
| B3 | L'alerte « ratio annulation/vente > 10 % » est placée dans US-3.6 (remises). Le risque des remises libres (sans autorisation) n'a, lui, aucun garde-fou. | US-3.6 | Déplacer l'alerte vers US-3.8 ; ajouter un suivi du total des remises par caissier dans les rapports. |
| B4 | Biométrie « pour un accès au-delà de 5 minutes sans interaction » : sens ambigu. | US-1.4 à 1.9 | Après 5 minutes d'inactivité, l'application redemande PIN ou biométrie (retenu). |
| B5 | Annulation (« la vente passe en statut Annulée ») vs archivage immuable (« impossibilité de modification post-facto »). | US-3.8, §1.3 | Annulation par écriture inverse ; le ticket d'origine n'est jamais modifié (retenu). |
| B6 | La formule de clôture ignore les remboursements de crédit encaissés en espèces. | US-4.4, US-5.3 | Les inclure dans le théorique (retenu, FR-035). |
| B7 | Export PDF « via intent Android » ; incompatible avec la parité iOS. | US-6.4 | Feuille de partage native de chaque OS (retenu). |
| B8 | « Paiement porté par TRU GROUP Money (conformité KYA marchand) » : faut-il un compte marchand par commerçant ? Si oui, l'onboarding « 5 minutes » ne tient plus pour le mobile money. | US-3.2 | Préciser si les encaissements arrivent sur le compte du commerçant ou sur un compte de collecte reversé. |

## C. Manques

| # | Manque | Proposition |
| --- | --- | --- |
| C1 | US-1.3, US-2.2, US-2.3 sont absentes (numérotation discontinue). | Vérifier qu'aucune exigence n'a été perdue (modification / suppression de produit ? connexion / mot de passe oublié ?). La spec couvre ces deux besoins par FR-019 et US1-6. |
| C2 | Aucune US pour l'abonnement : souscription, paiement, échéance, rétrogradation. | US21 ajoutée (phase 7). |
| C3 | Aucune US pour le back-office opérateur, pourtant destinataire des alertes de fraude. | US22 ajoutée (phase 7). |
| C4 | Paramètres « taxe » cités (§4.2) sans règle : TVA (19,25 %) ? Facture normalisée ? | Hors MVP par hypothèse ; à confirmer selon le régime fiscal. |
| C5 | Connexion du propriétaire sur un nouveau téléphone, mot de passe oublié, changement de numéro. | À ajouter à US1 / US7 après arbitrage. |
| C6 | Inventaire physique (comptage complet) non prévu, seulement des ajustements. | Candidat V2. |
| C7 | Fournisseurs et achats (prix d'achat mis à jour comment ?). | Le dernier prix d'achat se saisit sur la fiche produit ou par import ; module achats en V2. |
| C8 | Conservation et suppression des données (départ d'un commerçant, données clients). | Durée de conservation à fixer ; export complet garanti (FR-051). |
| C9 | Aucune exigence de sauvegarde ou de restauration en cas de perte du téléphone avant synchro. | Accepté comme risque résiduel ; la bannière 24 h le réduit. |

## D. Questions pour le métier (à passer en `/speckit-clarify`)

1. Quel(s) opérateur(s) de mobile money au lancement, par quel contrat ou agrégateur ? (A2, B8)
2. Les paliers payants sont-ils vendus dès le lancement, et combien de caissiers par palier ? (A1, A4)
3. Une série de tickets par téléphone est-elle acceptable fiscalement ? (A3)
4. Faut-il calculer la TVA ou éditer une facture normalisée pour le régime réel ? (C4)
5. ~~Le nom définitif du produit~~ : tranché le 2026-12-10, **Kolo · caisse mobile**.
