<?php

namespace App\Export;

use App\Http\ApiException;
use App\Support\Clock;
use App\Support\Ids;
use Doctrine\DBAL\Connection;

/**
 * Export complet des données d'un commerce (FR-051) : un ZIP de CSV (une table par fichier) et le
 * journal d'événements en JSON. Gardé 7 jours hors du dossier public, téléchargeable par un lien
 * à usage du propriétaire (jeton aléatoire, seule son empreinte est stockée).
 */
final class DataExport
{
    public const DAYS = 7;
    private const MAX_PER_DAY = 3;

    /** Table => colonne qui la rattache au commerce (null : via une autre table). */
    private const TABLES = [
        'shops' => 'SELECT * FROM shops WHERE id = :shop',
        'categories' => 'SELECT * FROM categories WHERE shop_id = :shop',
        'products' => 'SELECT * FROM products WHERE shop_id = :shop',
        'stock_movements' => 'SELECT * FROM stock_movements WHERE shop_id = :shop',
        'customers' => 'SELECT * FROM customers WHERE shop_id = :shop',
        'customer_limit_changes' => 'SELECT * FROM customer_limit_changes WHERE shop_id = :shop',
        'credit_repayments' => 'SELECT * FROM credit_repayments WHERE shop_id = :shop',
        'loyalty_movements' => 'SELECT * FROM loyalty_movements WHERE shop_id = :shop',
        'cash_sessions' => 'SELECT * FROM cash_sessions WHERE shop_id = :shop',
        'cash_movements' => 'SELECT * FROM cash_movements WHERE shop_id = :shop',
        'sales' => 'SELECT * FROM sales WHERE shop_id = :shop',
        'sale_lines' => 'SELECT l.* FROM sale_lines l JOIN sales s ON s.id = l.sale_id WHERE s.shop_id = :shop',
        'payments' => 'SELECT p.* FROM payments p JOIN sales s ON s.id = p.sale_id WHERE s.shop_id = :shop',
        'discounts' => 'SELECT * FROM discounts WHERE shop_id = :shop',
    ];

    public function __construct(private readonly Connection $db, private readonly string $projectDir)
    {
    }

    /** Fabrique l'archive et renvoie le jeton du lien. */
    public function create(string $shopId, string $userId): string
    {
        if (!class_exists(\ZipArchive::class)) {
            throw new ApiException(503, 'export_unavailable', 'L’export n’est pas disponible pour le moment. Réessaie plus tard.');
        }
        $this->purge();
        $today = (int) $this->db->fetchOne('SELECT COUNT(*) FROM data_exports WHERE shop_id = ? AND created_at > ?', [$shopId, Clock::inSeconds(-86400)]);
        if ($today >= self::MAX_PER_DAY) {
            throw new ApiException(429, 'too_many_exports', 'Trois exports par jour au plus : le dernier lien reçu reste valable 7 jours.');
        }
        $id = Ids::new();
        $dir = $this->dir();
        $file = $dir.'/'.$id.'.zip';
        $zip = new \ZipArchive();
        if (true !== $zip->open($file, \ZipArchive::CREATE | \ZipArchive::OVERWRITE)) {
            throw new ApiException(503, 'export_unavailable', 'L’export n’a pas pu être préparé. Réessaie plus tard.');
        }
        foreach (self::TABLES as $name => $sql) {
            $zip->addFromString($name.'.csv', self::csv($this->db->fetchAllAssociative($sql, ['shop' => $shopId])));
        }
        $events = $this->db->fetchAllAssociative(
            'SELECT event_id, device_id, device_seq, type, payload, user_id, session_id, occurred_at, received_at, prev_hash, hash, status, reason FROM events WHERE shop_id = ? ORDER BY received_at, device_id, device_seq',
            [$shopId]
        );
        foreach ($events as &$e) {
            $e['payload'] = json_decode((string) $e['payload'], true);
        }
        unset($e);
        $zip->addFromString('journal.json', (string) json_encode($events, JSON_PRETTY_PRINT | JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES));
        $zip->addFromString('LISEZMOI.txt', 'Export Kolo du '.Clock::now()."\nUn fichier CSV par table (séparateur « ; », UTF-8) et le journal complet des opérations (journal.json).\nMontants en francs CFA entiers ; dates en UTC.\n");
        $zip->close();

        $token = bin2hex(random_bytes(32));
        $this->db->insert('data_exports', [
            'id' => $id, 'shop_id' => $shopId, 'user_id' => $userId, 'token_hash' => hash('sha256', $token),
            'expires_at' => Clock::inSeconds(self::DAYS * 86400), 'created_at' => Clock::now(),
        ]);

        return $token;
    }

    /** Chemin du fichier pour un jeton valable, ou null. */
    public function fileFor(string $token): ?string
    {
        if (!preg_match('/^[0-9a-f]{64}$/', $token)) {
            return null;
        }
        $row = $this->db->fetchAssociative('SELECT id, expires_at FROM data_exports WHERE token_hash = ?', [hash('sha256', $token)]);
        if (false === $row || $row['expires_at'] < Clock::now()) {
            return null;
        }
        $file = $this->dir().'/'.$row['id'].'.zip';
        if (!is_file($file)) {
            return null;
        }
        $this->db->update('data_exports', ['downloaded_at' => Clock::now()], ['id' => $row['id']]);

        return $file;
    }

    public static function csv(array $rows): string
    {
        if ([] === $rows) {
            return '';
        }
        $out = fopen('php://temp', 'r+');
        fwrite($out, "\xEF\xBB\xBF"); // BOM : Excel lit les accents
        fputcsv($out, array_keys($rows[0]), ';');
        foreach ($rows as $r) {
            fputcsv($out, array_map(fn ($v) => is_bool($v) ? (int) $v : $v, $r), ';');
        }
        rewind($out);

        return (string) stream_get_contents($out);
    }

    private function purge(): void
    {
        foreach ($this->db->fetchAllAssociative('SELECT id FROM data_exports WHERE expires_at < ?', [Clock::now()]) as $old) {
            @unlink($this->dir().'/'.$old['id'].'.zip');
            $this->db->delete('data_exports', ['id' => $old['id']]);
        }
    }

    private function dir(): string
    {
        $dir = $this->projectDir.'/var/exports';
        if (!is_dir($dir)) {
            mkdir($dir, 0700, true);
        }

        return $dir;
    }
}
