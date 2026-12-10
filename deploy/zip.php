<?php
// Construit l'archive de déploiement (chemins avec « / », fichiers cachés inclus).
[$_, $src, $dest] = $argv;
$zip = new ZipArchive();
$zip->open($dest, ZipArchive::CREATE | ZipArchive::OVERWRITE) || exit(1);
$base = realpath($src);
$it = new RecursiveIteratorIterator(new RecursiveDirectoryIterator($base, FilesystemIterator::SKIP_DOTS));
$n = 0;
foreach ($it as $file) {
    if ($file->isFile()) {
        $rel = str_replace('\\', '/', substr($file->getPathname(), strlen($base) + 1));
        $zip->addFile($file->getPathname(), $rel);
        ++$n;
    }
}
$zip->close();
echo "$n fichiers\n";
