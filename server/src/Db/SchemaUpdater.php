<?php

namespace App\Db;

use Doctrine\DBAL\Connection;
use Doctrine\DBAL\Schema\TableDiff;

/**
 * Met la base au niveau de KoloSchema, en ajout seul : tables, colonnes et index manquants.
 *
 * Une colonne existante n'est jamais modifiée ni supprimée : une donnée de caisse ne disparaît
 * jamais à cause d'un déploiement. Un changement de type se fait par une nouvelle colonne.
 * Relancer la mise à jour sur une base à jour n'exécute rien.
 */
final class SchemaUpdater
{
    public function __construct(private readonly Connection $db)
    {
    }

    /** @return list<string> instructions SQL exécutées */
    public function update(): array
    {
        $manager = $this->db->createSchemaManager();
        $platform = $this->db->getDatabasePlatform();
        $target = KoloSchema::build();
        $existing = array_map('strtolower', $manager->listTableNames());

        $sql = [];
        foreach ($target->getTables() as $table) {
            $name = strtolower($table->getName());
            if (!in_array($name, $existing, true)) {
                $sql = array_merge($sql, $platform->getCreateTableSQL($table));
                continue;
            }
            $current = $manager->introspectTable($table->getName());
            $added = [];
            foreach ($table->getColumns() as $column) {
                if (!$current->hasColumn($column->getName())) {
                    $added[$column->getName()] = $column;
                }
            }
            if ([] !== $added) {
                $sql = array_merge($sql, $platform->getAlterTableSQL(new TableDiff($current->getName(), $added, [], [], [], [], [], $current)));
            }
            $currentIndexes = array_map('strtolower', array_keys($current->getIndexes()));
            foreach ($table->getIndexes() as $index) {
                if ($index->isPrimary() || in_array(strtolower($index->getName()), $currentIndexes, true)) {
                    continue;
                }
                $sql[] = $platform->getCreateIndexSQL($index, $table->getQuotedName($platform));
            }
        }

        foreach ($sql as $q) {
            $this->db->executeStatement($q);
        }

        return $sql;
    }
}
