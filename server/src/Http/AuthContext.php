<?php

namespace App\Http;

/** Identité résolue à partir du jeton d'appareil. */
final class AuthContext
{
    public function __construct(
        public readonly string $userId,
        public readonly string $deviceId,
        public readonly ?string $shopId,
        public readonly ?string $role,
    ) {
    }

    public function requireShop(): string
    {
        if (null === $this->shopId) {
            throw new ApiException(409, 'no_shop', 'Créez d\'abord votre commerce.');
        }

        return $this->shopId;
    }
}
