<?php

namespace App;

use Symfony\Bundle\FrameworkBundle\Kernel\MicroKernelTrait;
use Symfony\Component\HttpKernel\Kernel as BaseKernel;

class Kernel extends BaseKernel
{
    use MicroKernelTrait;

    /**
     * Sur l'hébergement mutualisé, on ne peut pas vider le cache en ligne de commande.
     * Chaque déploiement écrit un identifiant dans config/build_id : le cache de production
     * part alors dans un nouveau dossier, et l'ancien est supprimé par la route de migration.
     */
    public function getCacheDir(): string
    {
        $base = $this->getProjectDir().'/var/cache/'.$this->environment;
        if ('prod' !== $this->environment) {
            return $base;
        }
        $file = $this->getProjectDir().'/config/build_id';
        $build = is_file($file) ? preg_replace('/[^a-zA-Z0-9_-]/', '', trim((string) file_get_contents($file))) : '';

        return '' === $build ? $base : $base.'-'.$build;
    }
}
