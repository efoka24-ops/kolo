<?php

namespace App\Command;

use App\Ops\Scheduler;
use Symfony\Component\Console\Attribute\AsCommand;
use Symfony\Component\Console\Command\Command;
use Symfony\Component\Console\Input\InputInterface;
use Symfony\Component\Console\Input\InputOption;
use Symfony\Component\Console\Output\OutputInterface;

/** Tâche cron Camoo (si disponible) : `php app/bin/console kolo:cron`, toutes les heures. */
#[AsCommand(name: 'kolo:cron', description: 'Tâches périodiques Kolo : rappels d’abonnement, alertes de téléphone sans synchro')]
final class CronCommand extends Command
{
    public function __construct(private readonly Scheduler $scheduler)
    {
        parent::__construct();
    }

    protected function configure(): void
    {
        $this->addOption('force', null, InputOption::VALUE_NONE, 'Lancer même si le dernier passage date de moins d’une heure');
    }

    protected function execute(InputInterface $input, OutputInterface $output): int
    {
        $report = $this->scheduler->tick((bool) $input->getOption('force'));
        $output->writeln(null === $report ? 'Rien à faire : dernier passage il y a moins d’une heure.' : json_encode($report));

        return Command::SUCCESS;
    }
}
