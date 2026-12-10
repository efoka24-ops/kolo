<?php
// Script de dépaquetage à usage unique, supprimé après exécution. Protégé par jeton.
header('Content-Type: text/plain; charset=UTF-8');
if (!hash_equals('__TOKEN__', (string) ($_SERVER['HTTP_X_UNPACK_TOKEN'] ?? ''))) { http_response_code(404); exit; }
@set_time_limit(300);
$root = __DIR__;
$zipFile = $root.'/app/kolo-build.zip';
$zip = new ZipArchive();
if (true !== $zip->open($zipFile)) { http_response_code(500); echo "zip illisible\n"; exit; }
// Ancien vendor retiré pour éviter des fichiers périmés.
$rm = function (string $dir) use (&$rm) { if (!is_dir($dir)) return; foreach (scandir($dir) as $f) { if ('.' === $f || '..' === $f) continue; $p = "$dir/$f"; is_dir($p) && !is_link($p) ? $rm($p) : @unlink($p); } @rmdir($dir); };
$rm($root.'/app/vendor');
$rm($root.'/app/src');
$rm($root.'/app/templates');
$ok = $zip->extractTo($root);
$n = $zip->numFiles;
$zip->close();
@unlink($zipFile);
@mkdir($root.'/app/var', 0775, true);
echo $ok ? "ok $n fichiers\n" : "échec\n";
@unlink(__FILE__);
