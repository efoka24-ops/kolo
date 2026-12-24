import 'package:drift/drift.dart';

/// Base locale SQLite du téléphone : source de vérité tant que le serveur n'a rien reçu.
///
/// Pas de génération de code : le schéma est écrit en SQL (comme KoloSchema côté serveur)
/// et les lectures passent par [customSelect]. Les tables métier sont des projections
/// des événements ; `local_events` et `outbox` sont en ajout seul.
class KoloDatabase extends GeneratedDatabase {
  KoloDatabase(super.executor);

  @override
  Iterable<TableInfo<Table, dynamic>> get allTables => const [];

  @override
  int get schemaVersion => 6;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          for (final sql in [...schemaV1, ...schemaV2, ...schemaV3, ...schemaV4, ...schemaV5, ...schemaV6]) {
            await customStatement(sql);
          }
        },
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            for (final sql in schemaV2) {
              await customStatement(sql);
            }
          }
          if (from < 3) {
            for (final sql in schemaV3) {
              await customStatement(sql);
            }
          }
          if (from < 4) {
            for (final sql in schemaV4) {
              await customStatement(sql);
            }
          }
          if (from < 5) {
            for (final sql in schemaV5) {
              await customStatement(sql);
            }
          }
          if (from < 6) {
            for (final sql in schemaV6) {
              await customStatement(sql);
            }
          }
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON');
        },
      );

  Future<List<Map<String, Object?>>> rows(String sql, [List<Object?> args = const []]) async {
    final result = await customSelect(sql, variables: args.map(_variable).toList()).get();
    return result.map((r) => r.data).toList();
  }

  Future<Map<String, Object?>?> row(String sql, [List<Object?> args = const []]) async {
    final all = await rows(sql, args);
    return all.isEmpty ? null : all.first;
  }

  Future<Object?> scalar(String sql, [List<Object?> args = const []]) async {
    final r = await row(sql, args);
    return r?.values.first;
  }

  Future<void> exec(String sql, [List<Object?> args = const []]) =>
      customStatement(sql, args.map((a) => a is bool ? (a ? 1 : 0) : a).toList());

  Future<void> insertRow(String table, Map<String, Object?> values) {
    final cols = values.keys.join(', ');
    final marks = List.filled(values.length, '?').join(', ');
    return exec('INSERT INTO $table ($cols) VALUES ($marks)', values.values.toList());
  }

  Future<void> upsertRow(String table, Map<String, Object?> values) {
    final cols = values.keys.join(', ');
    final marks = List.filled(values.length, '?').join(', ');
    return exec('INSERT OR REPLACE INTO $table ($cols) VALUES ($marks)', values.values.toList());
  }

  static Variable _variable(Object? v) => switch (v) {
        null => const Variable(null),
        final int i => Variable.withInt(i),
        final bool b => Variable.withBool(b),
        final String s => Variable.withString(s),
        _ => Variable(v),
      };

  /// Équipe : identifiant d'appartenance, nécessaire pour demander un code d'activation.
  static const schemaV2 = <String>['ALTER TABLE members ADD COLUMN membership_id TEXT'];

  /// Clients (phase 4) : plafonds tracés, remboursements de crédit, fidélité (ajout seul sauf réglages).
  static const schemaV6 = <String>[
    '''CREATE TABLE customer_limit_changes (
      id TEXT PRIMARY KEY, shop_id TEXT NOT NULL, customer_id TEXT NOT NULL, old_limit INTEGER NOT NULL,
      new_limit INTEGER NOT NULL, user_id TEXT NOT NULL, occurred_at TEXT NOT NULL)''',
    '''CREATE TABLE credit_repayments (
      id TEXT PRIMARY KEY, shop_id TEXT NOT NULL, customer_id TEXT NOT NULL, session_id TEXT NOT NULL,
      method TEXT NOT NULL, amount INTEGER NOT NULL, user_id TEXT NOT NULL, occurred_at TEXT NOT NULL)''',
    '''CREATE TABLE loyalty_settings (
      id TEXT PRIMARY KEY, fcfa_per_point INTEGER NOT NULL DEFAULT 100, redeem_points INTEGER NOT NULL DEFAULT 100,
      redeem_value INTEGER NOT NULL DEFAULT 500, updated_at TEXT NOT NULL)''',
    '''CREATE TABLE loyalty_movements (
      id TEXT PRIMARY KEY, shop_id TEXT NOT NULL, customer_id TEXT NOT NULL, sale_id TEXT, type TEXT NOT NULL,
      points INTEGER NOT NULL, occurred_at TEXT NOT NULL)''',
    'CREATE INDEX idx_repay_customer ON credit_repayments(customer_id)',
    'CREATE INDEX idx_loyalty_customer ON loyalty_movements(customer_id)',
  ];

  /// Alertes : sujet (le produit d'une survente) et destinataire.
  /// Abonnement (spec 002) : échéance (Cameroun, incluse), fin du délai de grâce et montant fixé.
  static const schemaV5 = <String>[
    'ALTER TABLE shops ADD COLUMN access_until TEXT',
    'ALTER TABLE shops ADD COLUMN monthly_fee_fcfa INTEGER',
    'ALTER TABLE shops ADD COLUMN blocked_after TEXT',
  ];

  static const schemaV4 = <String>[
    'ALTER TABLE alerts ADD COLUMN subject_ref TEXT',
    'ALTER TABLE alerts ADD COLUMN recipient_role TEXT',
  ];

  /// Remises du gérant, motif et auteur d'une annulation.
  static const schemaV3 = <String>[
    'ALTER TABLE sales ADD COLUMN cancel_reason TEXT',
    'ALTER TABLE sales ADD COLUMN cancelled_by TEXT',
    '''CREATE TABLE discounts (
      id TEXT PRIMARY KEY, shop_id TEXT NOT NULL, label TEXT NOT NULL, amount INTEGER NOT NULL,
      active INTEGER NOT NULL DEFAULT 1, updated_at TEXT NOT NULL)''',
  ];

  static const schemaV1 = <String>[
    // ── Journal et synchro ──
    '''CREATE TABLE local_events (
      event_id TEXT PRIMARY KEY, shop_id TEXT NOT NULL, device_seq INTEGER NOT NULL UNIQUE,
      type TEXT NOT NULL, payload TEXT NOT NULL, user_id TEXT NOT NULL, session_id TEXT,
      occurred_at TEXT NOT NULL, prev_hash TEXT NOT NULL, hash TEXT NOT NULL)''',
    '''CREATE TABLE outbox (
      event_id TEXT PRIMARY KEY REFERENCES local_events(event_id), attempts INTEGER NOT NULL DEFAULT 0,
      last_error TEXT, status TEXT NOT NULL DEFAULT 'pending')''',
    '''CREATE TABLE sync_state (
      key TEXT PRIMARY KEY, value TEXT)''',
    // ── Commerce et personnes ──
    '''CREATE TABLE shops (
      id TEXT PRIMARY KEY, name TEXT NOT NULL, address TEXT, rccm TEXT, niu TEXT, sector TEXT,
      tax_regime TEXT, locale TEXT NOT NULL DEFAULT 'fr', status TEXT NOT NULL DEFAULT 'incomplete',
      plan_code TEXT NOT NULL DEFAULT 'basique', updated_at TEXT)''',
    '''CREATE TABLE members (
      user_id TEXT NOT NULL, shop_id TEXT NOT NULL, name TEXT NOT NULL, role TEXT NOT NULL,
      pin_hash TEXT, can_cancel_sales INTEGER NOT NULL DEFAULT 0, status TEXT NOT NULL DEFAULT 'active',
      PRIMARY KEY (user_id, shop_id))''',
    // ── Catalogue et stock ──
    '''CREATE TABLE categories (
      id TEXT PRIMARY KEY, shop_id TEXT NOT NULL, name TEXT NOT NULL, color TEXT NOT NULL,
      is_food INTEGER NOT NULL DEFAULT 0, updated_at TEXT NOT NULL)''',
    '''CREATE TABLE products (
      id TEXT PRIMARY KEY, shop_id TEXT NOT NULL, category_id TEXT, name TEXT NOT NULL,
      sale_price INTEGER NOT NULL, last_purchase_price INTEGER, unit TEXT NOT NULL DEFAULT 'piece',
      pack_size INTEGER, barcode TEXT, alert_threshold INTEGER NOT NULL DEFAULT 5000,
      expiry_date TEXT, photo_path TEXT, stock_milli INTEGER NOT NULL DEFAULT 0,
      active INTEGER NOT NULL DEFAULT 1, updated_at TEXT NOT NULL)''',
    'CREATE INDEX idx_products_barcode ON products(shop_id, barcode)',
    '''CREATE TABLE stock_movements (
      id TEXT PRIMARY KEY, shop_id TEXT NOT NULL, product_id TEXT NOT NULL, type TEXT NOT NULL,
      qty_milli INTEGER NOT NULL, resulting_milli INTEGER NOT NULL, reason TEXT, user_id TEXT NOT NULL,
      ref_type TEXT, ref_id TEXT, occurred_at TEXT NOT NULL)''',
    // ── Clients ──
    '''CREATE TABLE customers (
      id TEXT PRIMARY KEY, shop_id TEXT NOT NULL, name TEXT NOT NULL, msisdn TEXT,
      credit_limit INTEGER NOT NULL DEFAULT 0, balance INTEGER NOT NULL DEFAULT 0,
      points INTEGER NOT NULL DEFAULT 0, is_default INTEGER NOT NULL DEFAULT 0, updated_at TEXT NOT NULL)''',
    // ── Caisse et ventes ──
    '''CREATE TABLE cash_sessions (
      id TEXT PRIMARY KEY, shop_id TEXT NOT NULL, user_id TEXT NOT NULL, opening_float INTEGER NOT NULL,
      opened_at TEXT NOT NULL, closed_at TEXT, counted INTEGER, theoretical INTEGER, gap INTEGER,
      gap_confirmed INTEGER NOT NULL DEFAULT 0, status TEXT NOT NULL DEFAULT 'open')''',
    '''CREATE TABLE cash_movements (
      id TEXT PRIMARY KEY, shop_id TEXT NOT NULL, session_id TEXT NOT NULL, type TEXT NOT NULL,
      reason TEXT NOT NULL, label TEXT, amount INTEGER NOT NULL, user_id TEXT NOT NULL, occurred_at TEXT NOT NULL)''',
    '''CREATE TABLE sales (
      id TEXT PRIMARY KEY, shop_id TEXT NOT NULL, session_id TEXT NOT NULL, user_id TEXT NOT NULL,
      customer_id TEXT, ticket_no TEXT NOT NULL UNIQUE, subtotal INTEGER NOT NULL,
      discount_total INTEGER NOT NULL DEFAULT 0, total INTEGER NOT NULL, received INTEGER,
      change_given INTEGER NOT NULL DEFAULT 0, status TEXT NOT NULL DEFAULT 'validated',
      cancels_sale_id TEXT, occurred_at TEXT NOT NULL)''',
    'CREATE INDEX idx_sales_date ON sales(shop_id, occurred_at)',
    '''CREATE TABLE sale_lines (
      id TEXT PRIMARY KEY, sale_id TEXT NOT NULL REFERENCES sales(id), product_id TEXT NOT NULL,
      name_snapshot TEXT NOT NULL, unit_price INTEGER NOT NULL, qty_milli INTEGER NOT NULL,
      line_total INTEGER NOT NULL, purchase_price INTEGER)''',
    '''CREATE TABLE payments (
      id TEXT PRIMARY KEY, sale_id TEXT NOT NULL REFERENCES sales(id), method TEXT NOT NULL,
      amount INTEGER NOT NULL, operator_ref TEXT, status TEXT NOT NULL DEFAULT 'confirmed')''',
    '''CREATE TABLE alerts (
      id TEXT PRIMARY KEY, shop_id TEXT NOT NULL, type TEXT NOT NULL, message TEXT NOT NULL,
      status TEXT NOT NULL DEFAULT 'open', raised_at TEXT NOT NULL)''',
  ];
}
