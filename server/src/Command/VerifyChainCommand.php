<?php

namespace App\Command;

use App\Sync\ChainVerifier;
use Symfony\Component\Console\Attribute\AsCommand;
use Symfony\Component\Console\Command\Command;
use Symfony\Component\Console\Input\InputInterface;
use Symfony\Component\Console\Input\InputOption;
use Symfony\Component\Console\Output\OutputInterface;

/** Contrôle d'intégrité des journaux : `php app/bin/console kolo:verify-chain [--shop=<id>]`. Code de sortie 1 en cas de problème. */
#[AsCommand(name: 'kolo:verify-chain', description: 'Vérifie séquences, chaînes d’empreintes et numérotation des tickets, téléphone par téléphone')]
final class VerifyChainCommand extends Command
{
    public function __construct(private readonly ChainVerifier $verifier)
    {
        parent::__construct();
    }

    protected function configure(): void
    {
        $this->addOption('shop', null, InputOption::VALUE_REQUIRED, 'Limiter à un commerce');
    }

    protected function execute(InputInterface $input, OutputInterface $output): int
    {
        $report = $this->verifier->verify($input->getOption('shop'));
        $bad = 0;
        foreach ($report as $r) {
            $state = [] === $r['problems'] ? 'OK' : 'PROBLÈME';
            $output->writeln(sprintf('%s  téléphone %s : %d événements, %d ventes', $state, $r['device_id'], $r['events'], $r['sales']));
            foreach ($r['problems'] as $p) {
                $output->writeln('    - '.$p);
            }
            $bad += [] === $r['problems'] ? 0 : 1;
        }
        $output->writeln(sprintf('%d téléphone(s) vérifié(s), %d avec un problème.', \count($report), $bad));

        return 0 === $bad ? Command::SUCCESS : Command::FAILURE;
    }
}
