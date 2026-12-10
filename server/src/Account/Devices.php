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
    }

    public function attachToShop(string $deviceId, string $shopId): string
    {
        $prefix = $this->nextSeries($shopId);
        $this->db->update('devices', ['shop_id' => $shopId, 'series_prefix' => $prefix, 'updated_at' => Clock::now()], ['id' => $deviceId]);

        return $prefix;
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
