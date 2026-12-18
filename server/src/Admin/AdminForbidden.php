<?php

namespace App\Admin;

/** Agent connecté, mais son rôle ne permet pas cette page ou cette action (403). */
final class AdminForbidden extends \RuntimeException
{
    public function __construct(string $message = 'Votre rôle ne permet pas cette action.')
    {
        parent::__construct($message);
    }
}
