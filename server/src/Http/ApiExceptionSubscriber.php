<?php

namespace App\Http;

use Psr\Log\LoggerInterface;
use Symfony\Component\EventDispatcher\EventSubscriberInterface;
use Symfony\Component\HttpFoundation\JsonResponse;
use Symfony\Component\HttpKernel\Event\ExceptionEvent;
use Symfony\Component\HttpKernel\Exception\HttpExceptionInterface;
use Symfony\Component\HttpKernel\KernelEvents;

/** Toute erreur sous /api devient une réponse JSON du contrat, sans détail technique ni donnée personnelle. */
final class ApiExceptionSubscriber implements EventSubscriberInterface
{
    public function __construct(private readonly LoggerInterface $logger)
    {
    }

    public static function getSubscribedEvents(): array
    {
        return [KernelEvents::EXCEPTION => ['onException', 10]];
    }

    public function onException(ExceptionEvent $event): void
    {
        $path = $event->getRequest()->getPathInfo();
        if (!str_starts_with($path, '/api/')) {
            return;
        }
        $e = $event->getThrowable();

        if ($e instanceof ApiException) {
            $body = ['code' => $e->errorCode, 'message' => $e->getMessage()];
            if (null !== $e->field) {
                $body['field'] = $e->field;
            }
            $event->setResponse(new JsonResponse($body, $e->status));

            return;
        }
        if ($e instanceof HttpExceptionInterface) {
            $event->setResponse(new JsonResponse(['code' => 'http_'.$e->getStatusCode(), 'message' => 'Requête refusée.'], $e->getStatusCode()));

            return;
        }

        $this->logger->error('Erreur API', ['path' => $path, 'exception' => $e::class, 'message' => $e->getMessage()]);
        $event->setResponse(new JsonResponse(['code' => 'server_error', 'message' => 'Erreur du serveur, réessayez.'], 500));
    }
}
