<?php

namespace App\Account;

use App\Http\ApiException;
use App\Http\Json;
use App\Support\Clock;
use Doctrine\DBAL\Connection;

/** Enrôlement d'un téléphone (un téléphone peut servir à plusieurs personnes du même commerce). */
final class Devices
{
    public function __construct(private readonly Connection $db)
    {
    }

    /** @return array{device_id: string, platform: string, app_version: string, label: ?string} */
    public static function readInfo(array $body): array
    {
        $d = $body['device'] ?? null;
        if (!is_array($d)) {
            throw ApiException::invalid('device', 'Informations du téléphone manquantes.');
        }

        return [
            'device_id' => strtolower((string) Json::uuid($d, 'device_id')),
            'platform' => Json::oneOf($d, 'platform', ['android', 'ios']),
            'app_version' => (string) Json::str($d, 'app_version', 32),
            'label' => Json::str($d, 'label', 120, false),
        ];
    }

    /** Crée ou met à jour l'appareil et le rattache au commerce de l'utilisateur. */
    public function enroll(string $userId, array $info, ?string $shopId): void
    {
        $existing = $this->db->fetchAssociative('SELECT * FROM devices WHERE id = ?', [$info['device_id']]);
        if (false === $existing) {
            $this->db->insert('devices', [
                'id' => $info['device_id'],
                'user_id' => $userId,
                'shop_id' => $shopId,
                'label' => $info['label'],
                'platform' => $info['platform'],
                'app_version' => $info['app_version'],
                'series_prefix' => null === $shopId ? null : $this->nextSeries($shopId),
                'created_at' => Clock::now(),
            ]);
            if (null !== $shopId) {
                $this->closeReplacedSeries($userId, $shopId, $info['device_id']);
            }

            return;
        }
        if (null !== $existing['shop_id'] && null !== $shopId && $existing['shop_id'] !== $shopId) {
            throw new ApiException(409, 'device_other_shop', 'Ce téléphone est déjà rattaché à un autre commerce.');
        }
        $set = ['app_version' => $info['app_version'], 'updated_at' => Clock::now()];
        if (null !== $info['label']) {
            $set['label'] = $info['label'];
        }
        if (null === $existing['shop_id'] && null !== $shopId) {
            $set['shop_id'] = $shopId;
            $set['series_prefix'] = $this->nextSeries($shopId);
        }
        $this->db->update('devices', $set, ['id' => $info['device_id']]);
        if (isset($set['shop_id'])) {
            $this->closeReplacedSeries($userId, $shopId, $info['device_id']);
        }
    }

    public function attachToShop(string $deviceId, string $shopId): string
    {
        $prefix = $this->nextSeries($shopId);
        $this->db->update('devices', ['shop_id' => $shopId, 'series_prefix' => $prefix, 'updated_at' => Clock::now()], ['id' => $deviceId]);
        $userId = $this->db->fetchOne('SELECT user_id FROM devices WHERE id = ?', [$deviceId]);
        if (false !== $userId) {
            $this->closeReplacedSeries((string) $userId, $shopId, $deviceId);
        }

        return $prefix;
    }

    /**
     * Réinstallation (R4) : l'application tire un nouvel identifiant, donc un nouveau téléphone pour le serveur.
     * Les séries ouvertes du même utilisateur, dans le même commerce, sur le même modèle et la même plateforme,
     * sont déclarées fermées avec leur dernier numéro connu. Rien n'est révoqué : si l'ancien téléphone envoie
     * encore des ventes, elles sont acceptées et sa série est rouverte (voir reopenSeries).
     *
     * @return int nombre de séries fermées
     */
    public function closeReplacedSeries(string $userId, string $shopId, string $newDeviceId): int
    {
        $new = $this->db->fetchAssociative('SELECT label, platform FROM devices WHERE id = ?', [$newDeviceId]);
        if (false === $new || null === $new['label'] || '' === trim((string) $new['label'])) {
            return 0;
        }
        $old = $this->db->fetchAllAssociative(
            "SELECT id FROM devices WHERE user_id = ? AND shop_id = ? AND id <> ? AND label = ? AND platform = ? AND series_status = 'open' AND series_prefix IS NOT NULL",
            [$userId, $shopId, $newDeviceId, $new['label'], $new['platform']]
        );
        foreach ($old as $o) {
            $last = $this->db->fetchOne("SELECT MAX(ticket_no) FROM sales WHERE device_id = ? AND status <> 'reversal'", [$o['id']]);
            $this->db->update('devices', [
                'series_status' => 'closed', 'series_closed_at' => Clock::now(),
                'series_last_ticket' => false === $last ? null : $last, 'updated_at' => Clock::now(),
            ], ['id' => $o['id']]);
        }

        return \count($old);
    }

    /** Un téléphone dont la série était fermée envoie encore des événements : c'était une fausse réinstallation. */
    public function reopenSeries(string $deviceId): void
    {
        $this->db->update('devices', ['series_status' => 'open', 'series_closed_at' => null, 'series_last_ticket' => null, 'updated_at' => Clock::now()],
            ['id' => $deviceId, 'series_status' => 'closed']);
    }

    /** Hypothèse A3 : C01, C02… une série de tickets par téléphone du commerce. */
    public function nextSeries(string $shopId): string
    {
        $n = (int) $this->db->fetchOne('SELECT COUNT(*) FROM devices WHERE shop_id = ? AND series_prefix IS NOT NULL', [$shopId]);
        do {
            ++$n;
            $prefix = sprintf('C%02d', $n);
        } while (false !== $this->db->fetchOne('SELECT 1 FROM devices WHERE shop_id = ? AND series_prefix = ?', [$shopId, $prefix]));

        return $prefix;
    }
}
