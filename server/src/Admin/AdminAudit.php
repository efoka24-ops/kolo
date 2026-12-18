<?php

namespace App\Admin;

use App\Support\Clock;
use Doctrine\DBAL\Connection;

/**
 * Journal des actions des agents (contrat du back-office) : qui a fait quoi, sur quoi, quand.
 * Jamais de donnée client, de PIN ni de mot de passe dans les détails.
 */
final class AdminAudit
{
    public function __construct(private readonly Connection $db)
    {
    }

    public function log(?string $adminId, string $action, ?string $targetType = null, ?string $targetId = null, ?string $details = null): void
    {
        $this->db->insert('admin_audit_entries', [
            'admin_id' => $adminId,
            'action' => $action,
            'target_type' => $targetType,
            'target_id' => $targetId,
            'details' => null === $details ? null : mb_substr($details, 0, 500),
            'created_at' => Clock::now(),
        ]);
    }
}
