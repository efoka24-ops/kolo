# Modèle de données : Kolo · caisse mobile

Deux bases portent le même modèle :

- **Téléphone (SQLite)** : copie du commerce utile à la caisse, journal local `local_events`, file d'envoi `outbox`.
- **Serveur (MySQL 8, InnoDB, utf8mb4)** : journal de tous les appareils `events`, tables de lecture projetées à partir des événements, tables techniques et back-office.

Conventions : identifiants UUID (texte côté SQLite, `BINARY(16)` côté MySQL) créés par le téléphone, pour qu'un objet existe avant toute synchro ; montants en **entiers FCFA** ; quantités en `DECIMAL(12,3)` ; horodatages UTC `occurred_at` (téléphone) et `received_at` (serveur) ; toute table métier porte `shop_id`.

## Règles transverses

1. **Ajout seul** pour `events`, `sales`, `sale_lines`, `payments`, `cash_movements`, `stock_movements`, `credit_repayments`, `loyalty_movements`, `audit_entries` : aucune mise à jour ni suppression applicative. Une annulation est un nouvel événement qui crée l'écriture inverse.
2. **Isolation** : toute requête serveur passe par une portée `shop_id` liée au jeton ; le back-office n'accède qu'aux agrégats et aux tables marquées « technique ».
3. **Chaîne d'audit** : `hash = SHA256(prev_hash || canonical_json(payload) || device_id || device_seq)`. Côté téléphone, une chaîne par appareil ; côté serveur, une chaîne par commerce dans `audit_entries`, calculée à la réception.
4. **Données personnelles** : MSISDN et noms des clients ne sortent jamais vers le back-office ni vers les journaux techniques.

## Entités

### Compte et accès

| Entité | Champs principaux | Règles |
| --- | --- | --- |
| **User** | id, email? (identifiant de connexion, unique ; obligatoire pour le propriétaire, facultatif pour gérant et caissier), email_verified_at (null = non vérifié), msisdn (+237 et 9 chiffres, unique), msisdn_verified_at (null = non vérifié), name, password_hash (Argon2id), status (`active`, `disabled`), locale | Inscription confirmée par code affiché à l'écran ; e-mail et MSISDN « non vérifiés » (FR-001) |
| **Membership** | user_id, shop_id, role (`owner`, `manager`, `cashier`), can_cancel_sales (bool), status | Un rôle par commerce ; le propriétaire est caissier par défaut (FR-002) |
| **Device** | id, shop_id, label, platform, app_version, series_prefix (`C01`…), series_status (`open`, `closed`), last_seq_received, last_sync_at, status (`active`, `suspended`) | Préfixe unique par commerce (R4) ; suspendu si trou de séquence |
| **DeviceUserPin** *(téléphone seulement)* | user_id, pin_hash, salt, failed_count, locked_until | Jamais synchronisé (FR-006, FR-008) |
| **ConfirmationCode** *(serveur)* | id, email_hash?, user_id?, code_hash, purpose (`signup`, `new_device`, `staff_activation`), channel (`screen` pour l'inscription et le nouveau téléphone, `owner_screen` pour l'activation, `sms` plus tard), device_id, ip_hash, expires_at, attempts | Code renvoyé à l'écran (5 min), ou au propriétaire pour `staff_activation` (15 min) ; 5 demandes par appareil et par IP et par heure ; 5 min, 5 essais, renvoi après 60 s |
| **PasswordReset** *(serveur)* | id, user_id, token_hash, expires_at (30 min), used_at | Lien envoyé à l'e-mail du compte, seule vérification envoyée hors de l'écran |

### Commerce

| Entité | Champs principaux | Règles |
| --- | --- | --- |
| **Shop** | id, owner_id, name, address, rccm, niu, sector, tax_regime (`liberatoire`, `simplifie`, `reel`), locale (`fr`, `en`), status (`incomplete`, `active`, `suspended`), plan_code, plan_expires_at | `incomplete` tant que RCCM ou NIU manque, sans bloquer la vente (FR-003) |
| **Plan** *(serveur)* | code (`basique`, `standard`, `premium`), price_fcfa, max_shops, max_products, max_cashiers, report_level, active | Paramétrable par le back-office (R10, A1, A4) |
| **Subscription** | id, shop_id, plan_code, period_start, period_end, status, payment_ref | Échéance non payée : retour à Basique sans perte (US21) |

### Catalogue et stock

| Entité | Champs principaux | Règles |
| --- | --- | --- |
| **Category** | id, shop_id, name, color, is_food | Couleur affichée en caisse (FR-012) |
| **Product** | id, shop_id, category_id?, name, sale_price (> 0), last_purchase_price?, unit (`piece`, `kg`, `g`, `l`, `ml`, `pack`), pack_size?, barcode?, alert_threshold (5), expiry_date?, photo_path?, stock_qty (projection), active | Code-barres unique par commerce (FR-011) ; date obligatoire si `is_food` (FR-017) ; désactivé et non supprimé s'il a été vendu (FR-019) |
| **StockMovement** | id, shop_id, product_id, type (`initial`, `in`, `out`, `sale`, `sale_cancel`, `adjust`, `import`), qty (signée), resulting_qty, reason?, user_id, device_id, ref_type, ref_id | Motif obligatoire pour `adjust` (FR-015) ; stock négatif permis et signalé (FR-037) |
| **Alert** | id, shop_id, type (`low_stock`, `expiry_30`, `expiry_7`, `expiry_1`, `oversell`, `cancel_ratio`, `no_sync`, `pin_failures`, `negative_balance`), subject_ref, recipient_role, status (`open`, `closed`), raised_at, closed_at | Une seule alerte par échéance de péremption |

### Caisse et ventes

| Entité | Champs principaux | Règles |
| --- | --- | --- |
| **CashSession** | id, shop_id, user_id, device_id, opening_float, opened_at, closed_at?, counted?, theoretical?, gap?, gap_confirmed (bool), status (`open`, `closed`) | Une seule session ouverte par caissier (FR-032) ; figée à la clôture (FR-036) |
| **CashMovement** | id, session_id, type (`expense`, `deposit`, `credit_repayment`), reason (`achat_fournisseur`, `depense_courante`, `apport`, `remboursement_credit`, `autre`), label, amount | Texte libre obligatoire si `autre` (FR-033) |
| **Sale** | id, shop_id, session_id, device_id, user_id, customer_id, ticket_no (`C01-000123`), subtotal, discount_total, total, change_given, status (`validated`, `cancelled`), cancels_sale_id?, cancel_reason?, cancelled_by? | Numéro attribué dans la transaction locale (R4) ; annulation = vente inverse liée (FR-027) |
| **SaleLine** | id, sale_id, product_id, name_snapshot, unit_price_snapshot, qty, line_total, purchase_price_snapshot? | Le prix au moment de l'ajout fait foi |
| **Discount** | id, shop_id, label, amount | Jamais supérieure au total (FR-026) |
| **Payment** | id, sale_id, method (`cash`, `mobile_money`, `credit`), amount, operator_ref?, status (`pending`, `confirmed`, `failed`, `refunded`) | Vente validée quand la somme des paiements confirmés ≥ total (FR-023, FR-029) |

**Clôture** : `theoretical = opening_float + Σ deposits − Σ expenses + Σ cash payments + Σ cash credit_repayments` ; `gap = counted − theoretical` ; confirmation exigée si `|gap| > 5 % × theoretical` (FR-035).

### Clients, crédit, fidélité

| Entité | Champs principaux | Règles |
| --- | --- | --- |
| **Customer** | id, shop_id, name, msisdn?, credit_limit (0), balance (projection), points (projection), is_default (Client Divers) | Client Divers créé avec le commerce, sans crédit ni points (FR-004) |
| **CreditRepayment** | id, customer_id, session_id, method, amount | ≤ encours (FR-040) |
| **LoyaltyMovement** | id, customer_id, sale_id?, type (`earn`, `redeem`, `reverse`), points | 1 point / 100 FCFA par défaut, arrondi à l'inférieur (FR-042) |
| **LoyaltySettings** | shop_id, fcfa_per_point (100), redeem_points (100), redeem_value (500) | Modifiable par gérant ou propriétaire |

### Synchronisation et audit

| Entité | Champs principaux | Règles |
| --- | --- | --- |
| **Event** | event_id (unique), shop_id, device_id, device_seq, type, payload (JSON), occurred_at, received_at, prev_hash, hash, status (`applied`, `rejected`, `flagged`) | Unicité `event_id` et `(device_id, device_seq)` : idempotence (FR-047) |
| **Outbox** *(téléphone)* | event_id, attempts, last_error, sent_at? | Retiré seulement après accusé |
| **SyncCursor** *(téléphone)* | shop_id, cursor, last_success_at | Bannière rouge si `last_success_at` > 24 h (FR-049) |
| **AuditEntry** *(serveur)* | id, shop_id, event_id, actor_id, action, object_type, object_id, before (JSON), after (JSON), prev_hash, hash | Chaîne par commerce (FR-050) |
| **AdminUser**, **AdminAuditEntry** *(back-office)* | id, email, role (`super_admin`, `support`, `finance`, `read_only`), mfa_secret ; journal de chaque action d'administration | Séparés des utilisateurs commerçants |
| **OutgoingMail** *(serveur, technique)* | id, shop_id?, template (`password_reset`, `welcome`, `signup_confirmed`, `alert`, `subscription`, `export_ready`, `support_copy`), recipient_hash, locale, status (`queued`, `sent`, `failed`), attempts, sent_at | Historique des envois sans adresse ni contenu en clair (constitution IV) ; un échec ne bloque jamais la caisse (FR-055) |
| **SupportTicket** *(serveur)* | id, source (`site`, `app`), shop_id?, name, email, msisdn?, message, status (`new`, `in_progress`, `closed`), assigned_to? | Créé par le formulaire du site ou l'aide de l'application ; copie envoyée à tru.partners@trugroup.cm ; visible dans Opérations · Support |

## Transitions d'état

```text
Shop          : incomplete ──(RCCM + NIU saisis)──▶ active ──(suspension admin)──▶ suspended ──▶ active
CashSession   : open ──(clôture, confirmation si écart > 5 %)──▶ closed   (définitif)
Sale          : validated ──(événement sale.cancelled + vente inverse)──▶ cancelled   (ticket d'origine inchangé)
Payment (MM)  : pending ──▶ confirmed | failed ;  confirmed ──(annulation)──▶ refunded
Device        : active ──(trou de séquence ou désactivation)──▶ suspended ──(réactivation par code)──▶ active
Alert         : open ──(régularisation ou fermeture par le gérant)──▶ closed
```
