<?php

namespace App\Sync;

/** Événement refusé par un projecteur (donnée invalide) : il reste au journal avec le statut « rejected ». */
final class RejectEvent extends \RuntimeException
{
}
