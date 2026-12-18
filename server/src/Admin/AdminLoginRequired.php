<?php

namespace App\Admin;

/** Pas d'agent connecté : renvoi vers la page de connexion. */
final class AdminLoginRequired extends \RuntimeException
{
}
