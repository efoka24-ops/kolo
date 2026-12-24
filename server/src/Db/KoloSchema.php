<?php

namespace App\Db;

use Doctrine\DBAL\Schema\Schema;
use Doctrine\DBAL\Schema\Table;

/**
 * Schéma unique de la base Kolo (source de vérité).
 *
 * Il sert à créer la base de test (SQLite) et à mettre à jour la production (MySQL 8)
 * par différence, en ajout seul : on n'y retire jamais une table ni une colonne.
 *
 * Conventions : identifiants UUID en texte (36 caractères) créés par le téléphone,
 * montants en entiers FCFA, quantités en texte décimal à 3 chiffres (« 1.500 »),
 * dates en texte ISO 8601 UTC.
 */
final class KoloSchema
{
    public static function build(): Schema
    {
        $s = new Schema();

        // ── Comptes et accès ────────────────────────────────────────────────
        $t = $s->createTable('users');
        self::uuid($t, 'id');
        $t->addColumn('email', 'string', ['length' => 190, 'notnull' => false]);
        $t->addColumn('email_verified_at', 'string', ['length' => 32, 'notnull' => false]);
        $t->addColumn('msisdn', 'string', ['length' => 16]);
        $t->addColumn('msisdn_verified_at', 'string', ['length' => 32, 'notnull' => false]);
        $t->addColumn('name', 'string', ['length' => 120]);
        $t->addColumn('password_hash', 'string', ['length' => 255, 'notnull' => false]);
        $t->addColumn('status', 'string', ['length' => 16, 'default' => 'active']);
        $t->addColumn('locale', 'string', ['length' => 2, 'default' => 'fr']);
        self::stamps($t);
        $t->setPrimaryKey(['id']);
        $t->addUniqueIndex(['email'], 'uniq_users_email');
        $t->addUniqueIndex(['msisdn'], 'uniq_users_msisdn');

        $t = $s->createTable('shops');
        self::uuid($t, 'id');
        self::uuid($t, 'owner_id');
        $t->addColumn('name', 'string', ['length' => 120]);
        $t->addColumn('address', 'string', ['length' => 255, 'notnull' => false]);
        $t->addColumn('rccm', 'string', ['length' => 64, 'notnull' => false]);
        $t->addColumn('niu', 'string', ['length' => 64, 'notnull' => false]);
        $t->addColumn('sector', 'string', ['length' => 64, 'notnull' => false]);
        $t->addColumn('tax_regime', 'string', ['length' => 16, 'notnull' => false]);
        $t->addColumn('locale', 'string', ['length' => 2, 'default' => 'fr']);
        $t->addColumn('status', 'string', ['length' => 16, 'default' => 'incomplete']);
        $t->addColumn('plan_code', 'string', ['length' => 16, 'default' => 'basique']);
        $t->addColumn('plan_expires_at', 'string', ['length' => 32, 'notnull' => false]);
        $t->addColumn('status_before_suspension', 'string', ['length' => 16, 'notnull' => false]);
        // Abonnement (spec 002) : dates du Cameroun « AAAA-MM-JJ », incluses.
        $t->addColumn('trial_ends_at', 'string', ['length' => 10, 'notnull' => false]);
        $t->addColumn('access_until', 'string', ['length' => 10, 'notnull' => false]);
        $t->addColumn('blocked_after', 'string', ['length' => 10, 'notnull' => false]); // échéance + délai de grâce
        $t->addColumn('monthly_fee_fcfa', 'integer', ['notnull' => false]);
        self::stamps($t);
        $t->setPrimaryKey(['id']);
        $t->addIndex(['owner_id'], 'idx_shops_owner');

        $t = $s->createTable('memberships');
        self::uuid($t, 'id');
        self::uuid($t, 'user_id');
        self::uuid($t, 'shop_id');
        $t->addColumn('role', 'string', ['length' => 16]);
        $t->addColumn('can_cancel_sales', 'boolean', ['default' => false]);
        $t->addColumn('status', 'string', ['length' => 16, 'default' => 'active']);
        self::stamps($t);
        $t->setPrimaryKey(['id']);
        $t->addUniqueIndex(['user_id', 'shop_id'], 'uniq_membership');
        $t->addIndex(['shop_id'], 'idx_membership_shop');

        $t = $s->createTable('devices');
        self::uuid($t, 'id');
        self::uuid($t, 'user_id');
        self::uuid($t, 'shop_id', false);
        $t->addColumn('label', 'string', ['length' => 120, 'notnull' => false]);
        $t->addColumn('platform', 'string', ['length' => 16]);
        $t->addColumn('app_version', 'string', ['length' => 32, 'notnull' => false]);
        $t->addColumn('series_prefix', 'string', ['length' => 8, 'notnull' => false]);
        $t->addColumn('series_status', 'string', ['length' => 16, 'default' => 'open']); // open | closed
        // Série fermée (réinstallation, R4) : date et dernier numéro connu du serveur.
        $t->addColumn('series_closed_at', 'string', ['length' => 32, 'notnull' => false]);
        $t->addColumn('series_last_ticket', 'string', ['length' => 32, 'notnull' => false]);
        $t->addColumn('last_seq_received', 'bigint', ['default' => 0]);
        $t->addColumn('last_hash', 'string', ['length' => 64, 'default' => str_repeat('0', 64)]);
        $t->addColumn('last_sync_at', 'string', ['length' => 32, 'notnull' => false]);
        $t->addColumn('status', 'string', ['length' => 16, 'default' => 'active']);
        self::stamps($t);
        $t->setPrimaryKey(['id']);
        $t->addUniqueIndex(['shop_id', 'series_prefix'], 'uniq_device_series');

        $t = $s->createTable('api_tokens');
        $t->addColumn('token_hash', 'string', ['length' => 64]);
        self::uuid($t, 'user_id');
        self::uuid($t, 'device_id');
        $t->addColumn('created_at', 'string', ['length' => 32]);
        $t->addColumn('last_used_at', 'string', ['length' => 32, 'notnull' => false]);
        $t->addColumn('revoked_at', 'string', ['length' => 32, 'notnull' => false]);
        $t->setPrimaryKey(['token_hash']);
        $t->addIndex(['device_id'], 'idx_tokens_device');

        $t = $s->createTable('confirmation_codes');
        self::uuid($t, 'id');
        $t->addColumn('email_hash', 'string', ['length' => 64, 'notnull' => false]);
        self::uuid($t, 'user_id', false);
        $t->addColumn('code_hash', 'string', ['length' => 64]);
        $t->addColumn('purpose', 'string', ['length' => 24]);
        $t->addColumn('channel', 'string', ['length' => 16]);
        $t->addColumn('device_id', 'string', ['length' => 36, 'notnull' => false]);
        $t->addColumn('ip_hash', 'string', ['length' => 64, 'notnull' => false]);
        $t->addColumn('expires_at', 'string', ['length' => 32]);
        $t->addColumn('used_at', 'string', ['length' => 32, 'notnull' => false]);
        $t->addColumn('attempts', 'integer', ['default' => 0]);
        $t->addColumn('created_at', 'string', ['length' => 32]);
        $t->setPrimaryKey(['id']);
        $t->addIndex(['device_id', 'created_at'], 'idx_codes_device');
        $t->addIndex(['ip_hash', 'created_at'], 'idx_codes_ip');

        $t = $s->createTable('password_resets');
        self::uuid($t, 'id');
        self::uuid($t, 'user_id');
        $t->addColumn('token_hash', 'string', ['length' => 64]);
        $t->addColumn('expires_at', 'string', ['length' => 32]);
        $t->addColumn('used_at', 'string', ['length' => 32, 'notnull' => false]);
        $t->addColumn('created_at', 'string', ['length' => 32]);
        $t->setPrimaryKey(['id']);
        $t->addUniqueIndex(['token_hash'], 'uniq_reset_token');

        // ── Journal, audit, alertes ─────────────────────────────────────────
        $t = $s->createTable('events');
        self::uuid($t, 'event_id');
        self::uuid($t, 'shop_id');
        self::uuid($t, 'device_id');
        $t->addColumn('device_seq', 'bigint');
        $t->addColumn('type', 'string', ['length' => 48]);
        $t->addColumn('payload', 'text');
        self::uuid($t, 'user_id');
        self::uuid($t, 'session_id', false);
        $t->addColumn('occurred_at', 'string', ['length' => 32]);
        $t->addColumn('received_at', 'string', ['length' => 32]);
        $t->addColumn('prev_hash', 'string', ['length' => 64]);
        $t->addColumn('hash', 'string', ['length' => 64]);
        $t->addColumn('status', 'string', ['length' => 16]);
        $t->addColumn('reason', 'string', ['length' => 255, 'notnull' => false]);
        $t->setPrimaryKey(['event_id']);
        $t->addUniqueIndex(['device_id', 'device_seq'], 'uniq_event_device_seq');
        $t->addIndex(['shop_id', 'received_at'], 'idx_events_shop');

        $t = $s->createTable('audit_entries');
        $t->addColumn('id', 'bigint', ['autoincrement' => true]);
        self::uuid($t, 'shop_id');
        self::uuid($t, 'event_id', false);
        self::uuid($t, 'actor_id', false);
        $t->addColumn('action', 'string', ['length' => 48]);
        $t->addColumn('object_type', 'string', ['length' => 32]);
        $t->addColumn('object_id', 'string', ['length' => 36, 'notnull' => false]);
        $t->addColumn('payload', 'text');
        $t->addColumn('prev_hash', 'string', ['length' => 64]);
        $t->addColumn('hash', 'string', ['length' => 64]);
        $t->addColumn('created_at', 'string', ['length' => 32]);
        $t->setPrimaryKey(['id']);
        $t->addIndex(['shop_id', 'id'], 'idx_audit_shop');

        $t = $s->createTable('alerts');
        self::uuid($t, 'id');
        self::uuid($t, 'shop_id');
        $t->addColumn('type', 'string', ['length' => 32]);
        $t->addColumn('subject_ref', 'string', ['length' => 64, 'notnull' => false]);
        $t->addColumn('message', 'string', ['length' => 500]);
        $t->addColumn('recipient_role', 'string', ['length' => 16, 'default' => 'manager']);
        $t->addColumn('status', 'string', ['length' => 16, 'default' => 'open']);
        $t->addColumn('raised_at', 'string', ['length' => 32]);
        $t->addColumn('closed_at', 'string', ['length' => 32, 'notnull' => false]);
        $t->setPrimaryKey(['id']);
        $t->addIndex(['shop_id', 'status'], 'idx_alerts_shop');

        $t = $s->createTable('change_log');
        $t->addColumn('id', 'bigint', ['autoincrement' => true]);
        self::uuid($t, 'shop_id');
        $t->addColumn('entity', 'string', ['length' => 32]);
        $t->addColumn('entity_id', 'string', ['length' => 36]);
        $t->addColumn('op', 'string', ['length' => 16]);
        $t->addColumn('data', 'text');
        $t->addColumn('created_at', 'string', ['length' => 32]);
        $t->setPrimaryKey(['id']);
        $t->addIndex(['shop_id', 'id'], 'idx_changes_shop');

        // ── Notifications, support, offre ───────────────────────────────────
        $t = $s->createTable('outgoing_mails');
        self::uuid($t, 'id');
        self::uuid($t, 'shop_id', false);
        $t->addColumn('template', 'string', ['length' => 32]);
        $t->addColumn('recipient_hash', 'string', ['length' => 64]);
        $t->addColumn('locale', 'string', ['length' => 2]);
        $t->addColumn('status', 'string', ['length' => 16]);
        $t->addColumn('attempts', 'integer', ['default' => 0]);
        $t->addColumn('error', 'string', ['length' => 255, 'notnull' => false]);
        $t->addColumn('created_at', 'string', ['length' => 32]);
        $t->addColumn('sent_at', 'string', ['length' => 32, 'notnull' => false]);
        $t->setPrimaryKey(['id']);

        $t = $s->createTable('support_tickets');
        self::uuid($t, 'id');
        $t->addColumn('source', 'string', ['length' => 8]);
        self::uuid($t, 'shop_id', false);
        $t->addColumn('name', 'string', ['length' => 120]);
        $t->addColumn('email', 'string', ['length' => 190]);
        $t->addColumn('msisdn', 'string', ['length' => 32, 'notnull' => false]);
        $t->addColumn('message', 'text');
        $t->addColumn('status', 'string', ['length' => 16, 'default' => 'new']);
        $t->addColumn('assigned_to', 'string', ['length' => 36, 'notnull' => false]);
        $t->addColumn('ip_hash', 'string', ['length' => 64, 'notnull' => false]);
        $t->addColumn('created_at', 'string', ['length' => 32]);
        $t->setPrimaryKey(['id']);
        $t->addIndex(['ip_hash', 'created_at'], 'idx_tickets_ip');

        $t = $s->createTable('plans');
        $t->addColumn('code', 'string', ['length' => 16]);
        $t->addColumn('name', 'string', ['length' => 32]);
        $t->addColumn('price_fcfa', 'integer', ['notnull' => false]);
        $t->addColumn('max_shops', 'integer', ['notnull' => false]);
        $t->addColumn('max_products', 'integer', ['notnull' => false]);
        $t->addColumn('max_cashiers', 'integer', ['notnull' => false]);
        $t->addColumn('report_level', 'string', ['length' => 16]);
        $t->addColumn('pdf_reports', 'boolean', ['default' => false]);
        $t->addColumn('active', 'boolean', ['default' => true]);
        $t->addColumn('sort', 'integer', ['default' => 0]);
        $t->setPrimaryKey(['code']);

        // ── Catalogue et stock ──────────────────────────────────────────────
        $t = $s->createTable('categories');
        self::uuid($t, 'id');
        self::uuid($t, 'shop_id');
        $t->addColumn('name', 'string', ['length' => 64]);
        $t->addColumn('color', 'string', ['length' => 9]);
        $t->addColumn('is_food', 'boolean', ['default' => false]);
        $t->addColumn('updated_at', 'string', ['length' => 32]);
        $t->setPrimaryKey(['id']);
        $t->addIndex(['shop_id'], 'idx_categories_shop');

        $t = $s->createTable('products');
        self::uuid($t, 'id');
        self::uuid($t, 'shop_id');
        self::uuid($t, 'category_id', false);
        $t->addColumn('name', 'string', ['length' => 120]);
        $t->addColumn('sale_price', 'integer');
        $t->addColumn('last_purchase_price', 'integer', ['notnull' => false]);
        $t->addColumn('unit', 'string', ['length' => 8, 'default' => 'piece']);
        $t->addColumn('pack_size', 'integer', ['notnull' => false]);
        $t->addColumn('barcode', 'string', ['length' => 64, 'notnull' => false]);
        $t->addColumn('alert_threshold', 'string', ['length' => 16, 'default' => '5.000']);
        $t->addColumn('expiry_date', 'string', ['length' => 10, 'notnull' => false]);
        $t->addColumn('photo_path', 'string', ['length' => 255, 'notnull' => false]);
        $t->addColumn('stock_qty', 'string', ['length' => 24, 'default' => '0.000']);
        $t->addColumn('active', 'boolean', ['default' => true]);
        $t->addColumn('updated_at', 'string', ['length' => 32]);
        $t->setPrimaryKey(['id']);
        $t->addIndex(['shop_id', 'barcode'], 'idx_products_barcode');

        $t = $s->createTable('stock_movements');
        self::uuid($t, 'id');
        self::uuid($t, 'shop_id');
        self::uuid($t, 'product_id');
        $t->addColumn('type', 'string', ['length' => 16]);
        $t->addColumn('qty', 'string', ['length' => 24]);
        $t->addColumn('resulting_qty', 'string', ['length' => 24]);
        $t->addColumn('reason', 'string', ['length' => 255, 'notnull' => false]);
        self::uuid($t, 'user_id');
        self::uuid($t, 'device_id');
        $t->addColumn('ref_type', 'string', ['length' => 16, 'notnull' => false]);
        $t->addColumn('ref_id', 'string', ['length' => 36, 'notnull' => false]);
        $t->addColumn('occurred_at', 'string', ['length' => 32]);
        $t->setPrimaryKey(['id']);
        $t->addIndex(['shop_id', 'product_id'], 'idx_stock_product');

        // ── Clients ─────────────────────────────────────────────────────────
        $t = $s->createTable('customers');
        self::uuid($t, 'id');
        self::uuid($t, 'shop_id');
        $t->addColumn('name', 'string', ['length' => 120]);
        $t->addColumn('msisdn', 'string', ['length' => 16, 'notnull' => false]);
        $t->addColumn('credit_limit', 'integer', ['default' => 0]);
        $t->addColumn('balance', 'integer', ['default' => 0]);
        $t->addColumn('points', 'integer', ['default' => 0]);
        $t->addColumn('is_default', 'boolean', ['default' => false]);
        $t->addColumn('updated_at', 'string', ['length' => 32]);
        $t->setPrimaryKey(['id']);
        $t->addIndex(['shop_id'], 'idx_customers_shop');

        // Plafonds de crédit : chaque modification est tracée (auteur, ancien et nouveau plafond).
        $t = $s->createTable('customer_limit_changes');
        self::uuid($t, 'id');
        self::uuid($t, 'shop_id');
        self::uuid($t, 'customer_id');
        $t->addColumn('old_limit', 'integer');
        $t->addColumn('new_limit', 'integer');
        self::uuid($t, 'user_id');
        $t->addColumn('occurred_at', 'string', ['length' => 32]);
        $t->setPrimaryKey(['id']);
        $t->addIndex(['customer_id'], 'idx_limit_customer');

        // Remboursements de crédit (ajout seul).
        $t = $s->createTable('credit_repayments');
        self::uuid($t, 'id');
        self::uuid($t, 'shop_id');
        self::uuid($t, 'customer_id');
        self::uuid($t, 'session_id');
        $t->addColumn('method', 'string', ['length' => 16]);
        $t->addColumn('amount', 'integer');
        self::uuid($t, 'user_id');
        $t->addColumn('occurred_at', 'string', ['length' => 32]);
        $t->setPrimaryKey(['id']);
        $t->addIndex(['customer_id'], 'idx_repay_customer');

        // Fidélité : réglages par commerce (id = shop_id) et mouvements de points (ajout seul).
        $t = $s->createTable('loyalty_settings');
        self::uuid($t, 'id');
        $t->addColumn('fcfa_per_point', 'integer', ['default' => 100]);
        $t->addColumn('redeem_points', 'integer', ['default' => 100]);
        $t->addColumn('redeem_value', 'integer', ['default' => 500]);
        $t->addColumn('updated_at', 'string', ['length' => 32]);
        $t->setPrimaryKey(['id']);

        $t = $s->createTable('loyalty_movements');
        self::uuid($t, 'id');
        self::uuid($t, 'shop_id');
        self::uuid($t, 'customer_id');
        self::uuid($t, 'sale_id', false);
        $t->addColumn('type', 'string', ['length' => 8]);
        $t->addColumn('points', 'integer');
        $t->addColumn('occurred_at', 'string', ['length' => 32]);
        $t->setPrimaryKey(['id']);
        $t->addIndex(['customer_id'], 'idx_loyalty_customer');

        // ── Caisse et ventes ────────────────────────────────────────────────
        $t = $s->createTable('cash_sessions');
        self::uuid($t, 'id');
        self::uuid($t, 'shop_id');
        self::uuid($t, 'user_id');
        self::uuid($t, 'device_id');
        $t->addColumn('opening_float', 'integer');
        $t->addColumn('opened_at', 'string', ['length' => 32]);
        $t->addColumn('closed_at', 'string', ['length' => 32, 'notnull' => false]);
        $t->addColumn('counted', 'integer', ['notnull' => false]);
        $t->addColumn('theoretical', 'integer', ['notnull' => false]);
        $t->addColumn('gap', 'integer', ['notnull' => false]);
        $t->addColumn('gap_confirmed', 'boolean', ['default' => false]);
        $t->addColumn('status', 'string', ['length' => 16, 'default' => 'open']);
        $t->setPrimaryKey(['id']);
        $t->addIndex(['shop_id', 'user_id', 'status'], 'idx_sessions_user');

        $t = $s->createTable('cash_movements');
        self::uuid($t, 'id');
        self::uuid($t, 'shop_id');
        self::uuid($t, 'session_id');
        $t->addColumn('type', 'string', ['length' => 16]);
        $t->addColumn('reason', 'string', ['length' => 24]);
        $t->addColumn('label', 'string', ['length' => 255, 'notnull' => false]);
        $t->addColumn('amount', 'integer');
        self::uuid($t, 'user_id');
        $t->addColumn('occurred_at', 'string', ['length' => 32]);
        $t->setPrimaryKey(['id']);
        $t->addIndex(['session_id'], 'idx_cashmov_session');

        $t = $s->createTable('sales');
        self::uuid($t, 'id');
        self::uuid($t, 'shop_id');
        self::uuid($t, 'session_id');
        self::uuid($t, 'device_id');
        self::uuid($t, 'user_id');
        self::uuid($t, 'customer_id', false);
        $t->addColumn('ticket_no', 'string', ['length' => 16]);
        $t->addColumn('subtotal', 'integer');
        $t->addColumn('discount_total', 'integer', ['default' => 0]);
        $t->addColumn('total', 'integer');
        $t->addColumn('change_given', 'integer', ['default' => 0]);
        $t->addColumn('status', 'string', ['length' => 16, 'default' => 'validated']);
        self::uuid($t, 'cancels_sale_id', false);
        $t->addColumn('cancel_reason', 'string', ['length' => 255, 'notnull' => false]);
        self::uuid($t, 'cancelled_by', false);
        $t->addColumn('occurred_at', 'string', ['length' => 32]);
        $t->setPrimaryKey(['id']);
        $t->addUniqueIndex(['shop_id', 'ticket_no'], 'uniq_sale_ticket');
        $t->addIndex(['shop_id', 'occurred_at'], 'idx_sales_shop_date');

        // Paiements mobile money (US16) : la demande, son statut chez la passerelle et la réponse de l'opérateur.
        $t = $s->createTable('mobile_money_payments');
        self::uuid($t, 'id');
        self::uuid($t, 'shop_id');
        self::uuid($t, 'device_id');
        self::uuid($t, 'user_id');
        self::uuid($t, 'sale_id');
        $t->addColumn('msisdn', 'string', ['length' => 16]);
        $t->addColumn('amount', 'integer');
        $t->addColumn('status', 'string', ['length' => 16, 'default' => 'pending']);
        $t->addColumn('transaction_id', 'string', ['length' => 64, 'notnull' => false]);
        $t->addColumn('operator_ref', 'string', ['length' => 64, 'notnull' => false]);
        $t->addColumn('message', 'string', ['length' => 255, 'notnull' => false]);
        $t->addColumn('late', 'boolean', ['default' => false]);
        $t->addColumn('created_at', 'string', ['length' => 32]);
        $t->addColumn('updated_at', 'string', ['length' => 32]);
        $t->setPrimaryKey(['id']);
        $t->addIndex(['shop_id', 'created_at'], 'idx_mm_shop');
        $t->addIndex(['transaction_id'], 'idx_mm_tx');

        $t = $s->createTable('discounts');
        self::uuid($t, 'id');
        self::uuid($t, 'shop_id');
        $t->addColumn('label', 'string', ['length' => 60]);
        $t->addColumn('amount', 'integer');
        $t->addColumn('active', 'boolean', ['default' => true]);
        $t->addColumn('updated_at', 'string', ['length' => 32]);
        $t->setPrimaryKey(['id']);
        $t->addIndex(['shop_id'], 'idx_discounts_shop');

        $t = $s->createTable('sale_lines');
        self::uuid($t, 'id');
        self::uuid($t, 'sale_id');
        self::uuid($t, 'product_id');
        $t->addColumn('name_snapshot', 'string', ['length' => 120]);
        $t->addColumn('unit_price', 'integer');
        $t->addColumn('qty', 'string', ['length' => 24]);
        $t->addColumn('line_total', 'integer');
        $t->addColumn('purchase_price', 'integer', ['notnull' => false]);
        $t->setPrimaryKey(['id']);
        $t->addIndex(['sale_id'], 'idx_lines_sale');

        $t = $s->createTable('payments');
        self::uuid($t, 'id');
        self::uuid($t, 'sale_id');
        $t->addColumn('method', 'string', ['length' => 16]);
        $t->addColumn('amount', 'integer');
        $t->addColumn('operator_ref', 'string', ['length' => 64, 'notnull' => false]);
        $t->addColumn('status', 'string', ['length' => 16, 'default' => 'confirmed']);
        $t->setPrimaryKey(['id']);
        $t->addIndex(['sale_id'], 'idx_payments_sale');

        // Back-office Super admin TRU GROUP (US22). Comptes séparés de ceux des commerçants.
        $t = $s->createTable('admin_users');
        self::uuid($t, 'id');
        $t->addColumn('email', 'string', ['length' => 190]);
        $t->addColumn('name', 'string', ['length' => 120]);
        $t->addColumn('role', 'string', ['length' => 16]); // super_admin | support | finance | commercial | read_only
        $t->addColumn('password_hash', 'string', ['length' => 255, 'notnull' => false]);
        $t->addColumn('totp_secret', 'string', ['length' => 64, 'notnull' => false]);
        $t->addColumn('totp_last_step', 'bigint', ['default' => 0]);
        $t->addColumn('status', 'string', ['length' => 16, 'default' => 'invited']); // invited | active | disabled
        $t->addColumn('failed_logins', 'integer', ['default' => 0]);
        $t->addColumn('locked_until', 'string', ['length' => 32, 'notnull' => false]);
        $t->addColumn('last_login_at', 'string', ['length' => 32, 'notnull' => false]);
        self::stamps($t);
        $t->setPrimaryKey(['id']);
        $t->addUniqueIndex(['email'], 'uniq_admin_email');

        $t = $s->createTable('admin_invitations');
        $t->addColumn('token_hash', 'string', ['length' => 64, 'fixed' => true]);
        self::uuid($t, 'admin_id');
        $t->addColumn('expires_at', 'string', ['length' => 32]);
        $t->addColumn('used_at', 'string', ['length' => 32, 'notnull' => false]);
        $t->setPrimaryKey(['token_hash']);

        $t = $s->createTable('admin_audit_entries');
        $t->addColumn('id', 'bigint', ['autoincrement' => true]);
        self::uuid($t, 'admin_id', false);
        $t->addColumn('action', 'string', ['length' => 48]);
        $t->addColumn('target_type', 'string', ['length' => 24, 'notnull' => false]);
        $t->addColumn('target_id', 'string', ['length' => 64, 'notnull' => false]);
        $t->addColumn('details', 'string', ['length' => 500, 'notnull' => false]);
        $t->addColumn('created_at', 'string', ['length' => 32]);
        $t->setPrimaryKey(['id']);
        $t->addIndex(['target_type', 'target_id'], 'idx_admin_audit_target');

        $t = $s->createTable('campaigns');
        self::uuid($t, 'id');
        $t->addColumn('segment', 'string', ['length' => 24]);
        $t->addColumn('subject', 'string', ['length' => 150]);
        $t->addColumn('body', 'text');
        $t->addColumn('recipients', 'integer', ['default' => 0]);
        self::uuid($t, 'sent_by', false);
        $t->addColumn('created_at', 'string', ['length' => 32]);
        $t->setPrimaryKey(['id']);

        $t = $s->createTable('settings');
        $t->addColumn('name', 'string', ['length' => 48]);
        $t->addColumn('value', 'string', ['length' => 255]);
        $t->addColumn('updated_at', 'string', ['length' => 32]);
        self::uuid($t, 'updated_by', false);
        $t->setPrimaryKey(['name']);

        // ── Abonnements (spec 002) ──────────────────────────────────────────
        $t = $s->createTable('subscription_entries');
        self::uuid($t, 'id');
        self::uuid($t, 'shop_id');
        $t->addColumn('kind', 'string', ['length' => 16]);
        $t->addColumn('months', 'integer', ['notnull' => false]);
        $t->addColumn('days', 'integer', ['notnull' => false]);
        $t->addColumn('amount_fcfa', 'integer', ['default' => 0]);
        $t->addColumn('method', 'string', ['length' => 16, 'notnull' => false]);
        $t->addColumn('reference', 'string', ['length' => 64, 'notnull' => false]);
        $t->addColumn('note', 'string', ['length' => 255, 'notnull' => false]);
        $t->addColumn('recorded_by', 'string', ['length' => 36]);
        $t->addColumn('created_at', 'string', ['length' => 32]);
        $t->addColumn('period_start', 'string', ['length' => 10, 'notnull' => false]);
        $t->addColumn('period_end', 'string', ['length' => 10, 'notnull' => false]);
        $t->addColumn('cancelled_at', 'string', ['length' => 32, 'notnull' => false]);
        $t->addColumn('cancelled_by', 'string', ['length' => 36, 'notnull' => false]);
        $t->addColumn('cancel_reason', 'string', ['length' => 255, 'notnull' => false]);
        $t->setPrimaryKey(['id']);
        $t->addIndex(['shop_id', 'created_at'], 'idx_sub_entries_shop');

        $t = $s->createTable('subscription_reminders');
        self::uuid($t, 'shop_id');
        $t->addColumn('due_date', 'string', ['length' => 10]);
        $t->addColumn('step', 'string', ['length' => 4]);
        $t->addColumn('sent_at', 'string', ['length' => 32]);
        $t->setPrimaryKey(['shop_id', 'due_date', 'step']);

        // ── Export complet des données (FR-051) ─────────────────────────────
        $t = $s->createTable('data_exports');
        self::uuid($t, 'id');
        self::uuid($t, 'shop_id');
        self::uuid($t, 'user_id');
        $t->addColumn('token_hash', 'string', ['length' => 64]);
        $t->addColumn('expires_at', 'string', ['length' => 32]);
        $t->addColumn('created_at', 'string', ['length' => 32]);
        $t->addColumn('downloaded_at', 'string', ['length' => 32, 'notnull' => false]);
        $t->setPrimaryKey(['id']);
        $t->addUniqueIndex(['token_hash'], 'uniq_export_token');
        $t->addIndex(['shop_id', 'created_at'], 'idx_exports_shop');

        return $s;
    }

    private static function uuid(Table $t, string $name, bool $required = true): void
    {
        $t->addColumn($name, 'string', ['length' => 36, 'fixed' => true, 'notnull' => $required]);
    }

    private static function stamps(Table $t): void
    {
        $t->addColumn('created_at', 'string', ['length' => 32]);
        $t->addColumn('updated_at', 'string', ['length' => 32, 'notnull' => false]);
    }
}
