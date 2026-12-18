<?php

namespace App\Admin;

use Symfony\Component\EventDispatcher\EventSubscriberInterface;
use Symfony\Component\HttpFoundation\RedirectResponse;
use Symfony\Component\HttpFoundation\Response;
use Symfony\Component\HttpKernel\Event\ExceptionEvent;
use Symfony\Component\HttpKernel\KernelEvents;
use Twig\Environment;

/** Sous /admin : connexion exigée → page de connexion ; rôle insuffisant → page 403 sobre. */
final class AdminExceptionSubscriber implements EventSubscriberInterface
{
    public function __construct(private readonly Environment $twig)
    {
    }

    public static function getSubscribedEvents(): array
    {
        return [KernelEvents::EXCEPTION => ['onException', 20]];
    }

    public function onException(ExceptionEvent $event): void
    {
        $e = $event->getThrowable();
        if ($e instanceof AdminLoginRequired) {
            $event->setResponse(new RedirectResponse('/admin/connexion'));
        } elseif ($e instanceof AdminForbidden) {
            $event->setResponse(new Response($this->twig->render('admin/forbidden.html.twig', ['message' => $e->getMessage()]), 403));
        }
    }
}
