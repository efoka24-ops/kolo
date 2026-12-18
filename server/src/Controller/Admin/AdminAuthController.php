<?php

namespace App\Controller\Admin;

use App\Admin\AdminAudit;
use App\Admin\AdminAuth;
use App\Admin\AdminInvitations;
use App\Admin\AdminView;
use App\Admin\Totp;
use BaconQrCode\Renderer\Image\SvgImageBackEnd;
use BaconQrCode\Renderer\ImageRenderer;
use BaconQrCode\Renderer\RendererStyle\RendererStyle;
use BaconQrCode\Writer;
use Doctrine\DBAL\Connection;
use Symfony\Component\HttpFoundation\RedirectResponse;
use Symfony\Component\HttpFoundation\Request;
use Symfony\Component\HttpFoundation\Response;
use Symfony\Component\Routing\Attribute\Route;

/** Connexion des agents (mot de passe puis code à 6 chiffres) et activation par invitation. */
final class AdminAuthController
{
    public function __construct(
        private readonly AdminAuth $auth,
        private readonly AdminInvitations $invitations,
        private readonly AdminAudit $audit,
        private readonly AdminView $view,
        private readonly Connection $db,
    ) {
    }

    #[Route('/admin/connexion', name: 'admin_login', methods: ['GET', 'POST'])]
    public function login(Request $request): Response
    {
        if (null !== $this->auth->current($request)) {
            return new RedirectResponse('/admin');
        }
        $error = null;
        $email = '';
        if ($request->isMethod('POST')) {
            $this->auth->checkCsrf($request);
            $email = (string) $request->request->get('email', '');
            $r = $this->auth->checkPassword($email, (string) $request->request->get('password', ''));
            if (\is_array($r)) {
                $request->getSession()->set('admin_pending', ['id' => $r['id'], 'at' => time()]);

                return new RedirectResponse('/admin/connexion/code');
            }
            $error = $r;
        }

        return $this->view->page('admin/login.html.twig', ['csrf' => $this->auth->csrf($request), 'error' => $error, 'email' => $email]);
    }

    #[Route('/admin/connexion/code', name: 'admin_login_code', methods: ['GET', 'POST'])]
    public function code(Request $request): Response
    {
        $pending = $request->getSession()->get('admin_pending');
        if (!\is_array($pending) || time() - $pending['at'] > 300) {
            return new RedirectResponse('/admin/connexion');
        }
        $error = null;
        if ($request->isMethod('POST')) {
            $this->auth->checkCsrf($request);
            $admin = $this->db->fetchAssociative('SELECT * FROM admin_users WHERE id = ? AND status = ?', [$pending['id'], 'active']);
            if (false !== $admin && $this->auth->checkCode($admin, (string) $request->request->get('code', ''))) {
                $this->auth->login($request, $admin['id']);
                $this->audit->log($admin['id'], 'login');

                return new RedirectResponse('/admin');
            }
            $error = 'Code incorrect ou expiré. Prenez le code affiché maintenant dans votre application.';
        }

        return $this->view->page('admin/login_code.html.twig', ['csrf' => $this->auth->csrf($request), 'error' => $error]);
    }

    #[Route('/admin/deconnexion', name: 'admin_logout', methods: ['POST'])]
    public function logout(Request $request): Response
    {
        $admin = $this->auth->current($request);
        if (null !== $admin) {
            $this->auth->checkCsrf($request);
            $this->audit->log($admin['id'], 'logout');
        }
        $this->auth->logout($request);

        return new RedirectResponse('/admin/connexion');
    }

    #[Route('/admin/invitation/{token}', name: 'admin_invitation', methods: ['GET', 'POST'], requirements: ['token' => '[A-Za-z0-9_-]{20,64}'])]
    public function invitation(Request $request, string $token): Response
    {
        $invite = $this->invitations->find($token);
        if (null === $invite) {
            return $this->view->page('admin/invitation_expired.html.twig', [], 410);
        }
        $session = $request->getSession();
        $key = 'admin_invite_secret_'.substr(hash('sha256', $token), 0, 16);
        $secret = $session->get($key) ?? Totp::newSecret();
        $session->set($key, $secret);
        $error = null;
        if ($request->isMethod('POST')) {
            $this->auth->checkCsrf($request);
            $password = (string) $request->request->get('password', '');
            $step = Totp::verify($secret, (string) $request->request->get('code', ''), time());
            if (mb_strlen($password) < 12) {
                $error = 'Choisissez un mot de passe d’au moins 12 caractères.';
            } elseif ($password !== (string) $request->request->get('password_again', '')) {
                $error = 'Les deux mots de passe sont différents.';
            } elseif (null === $step) {
                $error = 'Code incorrect. Scannez le QR code, puis tapez le code à 6 chiffres affiché.';
            } else {
                $this->invitations->complete($token, password_hash($password, PASSWORD_DEFAULT), $secret, $step);
                $session->remove($key);
                $this->auth->login($request, $invite['id']);
                $this->audit->log($invite['id'], 'account_activated', 'admin_user', $invite['id']);

                return new RedirectResponse('/admin');
            }
        }
        $uri = Totp::uri($secret, $invite['email']);
        $qr = (new Writer(new ImageRenderer(new RendererStyle(200, 1), new SvgImageBackEnd())))->writeString($uri);

        return $this->view->page('admin/invitation.html.twig', [
            'csrf' => $this->auth->csrf($request), 'error' => $error, 'invite' => $invite,
            'role_label' => AdminAuth::ROLES[$invite['role']] ?? $invite['role'],
            'qr' => preg_replace('/^<\?xml[^>]*>\s*/', '', $qr), 'secret' => trim(chunk_split($secret, 4, ' ')),
        ]);
    }
}
