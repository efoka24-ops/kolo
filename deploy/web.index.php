<?php

// Contrôleur frontal Kolo sur l'hébergement mutualisé : le code est dans app/, interdit au web (app/.htaccess).
use App\Kernel;

require_once __DIR__.'/app/vendor/autoload_runtime.php';

return function (array $context) {
    return new Kernel($context['APP_ENV'], (bool) $context['APP_DEBUG']);
};
