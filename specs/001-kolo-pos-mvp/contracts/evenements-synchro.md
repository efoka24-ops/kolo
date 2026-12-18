# Catalogue des événements de synchronisation

Chaque écriture métier du téléphone produit un événement (enveloppe `Event` de [api-mobile.openapi.yaml](./api-mobile.openapi.yaml)). Les événements sont immuables. Le serveur les projette dans ses tables de lecture et dans le journal d'audit.

**Colonne « Contrôle serveur »** : *rejet* = l'événement est refusé (droit absent au moment des faits, donnée invalide) ; *alerte* = l'événement est appliqué et une alerte est levée (constitution V : on constate, le gérant décide).

| Type | Payload (champs clés) | Phase | Contrôle serveur |
| --- | --- | --- | --- |
| `shop.created` | shop_id, name, sector, locale, tax_regime?, rccm?, niu? | 1 | — |
| `shop.updated` | champs modifiés | 1 | rôle propriétaire, sinon rejet |
| `category.upserted` | category_id, name, color, is_food | 1 | rôle gérant+ |
| `product.created` / `product.updated` | product_id, champs | 1 | rôle gérant+ ; code-barres en double : alerte (deux téléphones hors ligne) |
| `product.deactivated` | product_id | 1 | rôle gérant+ |
| `stock.adjusted` | movement_id, product_id, type (in, out, adjust), qty (écart signé), reason, unit_cost? | 3 | motif obligatoire, sinon rejet |
| `stock.imported` | import_id, lignes appliquées | 3 | limite de palier |
| `cash_session.opened` | session_id, opening_float | 1 | seconde session ouverte du même caissier : alerte |
| `cash_movement.recorded` | movement_id, type, reason, label, amount | 1 | motif obligatoire |
| `cash_session.closed` | session_id, counted, theoretical, gap, gap_confirmed | 1 | recalcul serveur ; divergence : alerte |
| `sale.validated` | sale_id, ticket_no, lignes, remises, paiements, customer_id, change_given | 1 | continuité du numéro dans la série ; stock négatif : alerte `oversell` ; encours > plafond : alerte |
| `sale.cancelled` | sale_id, reverse_sale_id, reason, authorized_by, session_id | 2 | droit d'annulation, sinon rejet ; ratio > 10 % : alerte `cancel_ratio` |
| `customer.upserted` | customer_id, name, msisdn? | 4 | — |
| `customer.credit_limit_set` | customer_id, limit | 4 | rôle gérant+, sinon rejet |
| `credit.repaid` | repayment_id, customer_id, method, amount, session_id | 4 | remboursement > encours : alerte (deux téléphones) |
| `loyalty.redeemed` | customer_id, points, sale_id | 4 | solde négatif : alerte |
| `membership.created` / `membership.disabled` | user_name, user_msisdn, user_email?, role | 2 | rôle propriétaire |
| `pin.failed` | user_id, count | 2 | 10e échec cumulé : e-mail d'alerte au propriétaire |
| `discount.upserted` | discount_id, label, amount, active | 2 | rôle gérant+ ; montant nul : rejet |
| `alert.closed` | alert_id | 2 | rôle gérant+ ; alerte inconnue : rejet |
| `settings.updated` | fidélité, seuils | 2–4 | rôle gérant+ |

Les événements `payment.*` du mobile money sont créés par le serveur à la réception des rappels de l'opérateur, puis redescendus au téléphone par `sync/pull`.
