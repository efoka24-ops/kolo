<?php

namespace App\Site;

/**
 * Textes du site public (FR, EN). Ton Kolo : phrases courtes, tutoiement, chiffres d'abord.
 * Décisions appliquées : pas de code par SMS (tout par e-mail), paiement mobile « TRU GROUP Money ».
 */
final class Content
{
    public static function get(string $locale): array
    {
        return 'en' === $locale ? self::en() : self::fr();
    }

    private static function fr(): array
    {
        return [
            'nav' => ['features' => 'Fonctions', 'offline' => 'Sans Internet', 'pricing' => 'Tarifs', 'faq' => 'Questions', 'download' => 'Télécharger', 'help' => 'Aide', 'terms' => 'Conditions', 'privacy' => 'Confidentialité', 'contact' => 'Contact', 'switch' => 'English', 'by' => 'une solution TRU GROUP'],
            'demo' => [
                'nav' => 'Démo', 'link' => 'Voir la démo →',
                'title' => 'Kolo en vrai, de bout en bout', 'video' => 'Vidéo : une journée avec Kolo (1 min 12)', 'video_note' => 'Vidéo en lecture seule. Les écrans détaillés sont juste en dessous.',
                'lead' => 'Voici une journée de la Boutique Awa, avec les vrais écrans de l’application. Les noms et les chiffres sont inventés pour la démo.',
                'steps' => [
                    ['k' => '1 · Démarrer', 't' => 'Ton compte en deux minutes', 'd' => 'Tu installes Kolo, tu crées ton compte avec ton nom, ton numéro et ton e-mail. Le code de confirmation s’affiche à l’écran : pas besoin d’attendre un SMS.', 'img' => ['01-bienvenue', '02-inscription', '03-code']],
                    ['k' => '2 · Ta boutique', 't' => 'Ton commerce, tes produits', 'd' => 'Le nom, l’activité et l’adresse suffisent. Ajoute ensuite tes produits : prix, stock, seuil d’alerte, photo prise avec le téléphone et code-barres scanné.', 'img' => ['04-commerce', '05-produits', '06-nouveau-produit']],
                    ['k' => '3 · Vendre', 't' => 'La caisse ouverte, la vente en trois gestes', 'd' => 'Le matin, Awa compte son fond de caisse. Elle touche les produits, encaisse, et Kolo calcule la monnaie à rendre. Le ticket part sur WhatsApp en un geste.', 'img' => ['07-ouvrir-caisse', '08-vente', '09-encaisser', '10-ticket']],
                    ['k' => '4 · Le soir', 't' => 'La journée et la clôture', 'd' => 'Le chiffre du jour, les ventes et le stock sous le seuil sont sur l’accueil. À la clôture, Awa compte ses espèces : Kolo dit tout de suite si la caisse tombe juste.', 'img' => ['11-jour', '12-cloture']],
                    ['k' => '5 · Ton abonnement', 't' => '3 mois d’essai, puis un prix selon ta taille', 'd' => 'Tout est ouvert pendant 3 mois. Ensuite, le montant dépend de la taille de ta boutique, et tu paies par TRU GROUP Money. Kolo te prévient avant l’échéance.', 'img' => ['13-abonnement']],
                ],
                'offline' => ['t' => 'Et quand le réseau coupe ?', 'd' => 'Rien ne change pour vendre. Les ventes sont gardées dans le téléphone et partent toutes seules dès que le réseau revient, même avec deux téléphones dans la même boutique. Aucune vente n’est perdue.'],
                'bo' => [
                    'k' => 'Côté TRU GROUP', 't' => 'Le back-office qui suit les commerçants', 'd' => 'Les agents TRU GROUP voient chaque commerce, son essai, ses paiements et ses alertes. Chaque agent a un rôle : support, finance, commercial…',
                    'img' => [['vue', 'Vue d’ensemble'], ['commercants', 'Les commerçants et leur abonnement'], ['abonnements', 'Abonnements : essais, paiements, retards'], ['fiche', 'La fiche d’un commerce']],
                ],
                'cta' => 'Prêt à essayer ? C’est gratuit pendant 3 mois.',
                'alt' => 'Écran de l’application Kolo',
            ],
            'meta' => ['title' => 'Kolo · la caisse de ta boutique, dans ton téléphone', 'description' => 'Vends, rends la monnaie, suis ton stock et tes crédits clients. Kolo marche même sans réseau, et tu commences gratuitement.'],
            'hero' => [
                'kicker' => 'Pour les boutiques, épiceries, salons et commerces du Cameroun',
                'title' => 'La caisse de ta boutique,', 'title_accent' => 'dans ton téléphone.',
                'lead' => 'Vends, rends la monnaie, suis ton stock et tes crédits clients. Kolo marche même sans réseau, et tu commences gratuitement.',
                'play_small' => 'Télécharger pour', 'play' => 'Android', 'ios_small' => 'iPhone', 'ios' => 'Bientôt',
                'points' => ['Marche sans Internet', 'Gratuit pour commencer', 'Paiement TRU GROUP Money'],
                'phone' => ['shop' => 'Épicerie Bello', 'ca' => "Chiffre d'affaires du jour", 'amount' => '128 500 F', 'sub' => '47 ventes · panier moyen 2 734 F', 'new' => 'Nouvelle vente →', 'low' => '3 produits sous le seuil', 'change' => 'Rendu à donner', 'change_amount' => '5 000 F', 'change_sub' => '1 × 5 000'],
            ],
            'compare' => [
                ['title' => 'Avec le cahier', 'text' => "Les calculs se font de tête, le stock se découvre vide, les crédits s'oublient, et le soir personne ne sait pourquoi la caisse ne tombe pas juste."],
                ['title' => 'Avec Kolo', 'text' => 'Chaque vente est enregistrée, le rendu se calcule tout seul, le stock prévient avant la rupture, et la clôture dit exactement combien il manque ou il reste.'],
            ],
            'features' => [
                'kicker' => 'Ce que fait Kolo', 'title' => "Tout ce qu'il faut pour tenir ta boutique.",
                'items' => [
                    ['c' => '#0B5D3B', 't' => 'Vendre en quelques secondes', 'd' => 'Grille de produits, recherche ou scan du code-barres. Le total s’affiche en direct.'],
                    ['c' => '#E8A33D', 't' => 'La monnaie calculée pour toi', 'd' => 'Tu saisis ce que le client donne, Kolo t’affiche le rendu, billet par billet.'],
                    ['c' => '#14804F', 't' => 'Espèces, TRU GROUP Money ou crédit', 'd' => 'Le client paie comme il veut, même en deux fois sur le même panier.'],
                    ['c' => '#3FAE7A', 't' => 'Les crédits clients sous contrôle', 'd' => 'Un plafond par client, la liste de qui te doit, et la relance prête sur WhatsApp.'],
                    ['c' => '#2F6FA3', 't' => 'Le stock qui te prévient', 'd' => 'Alertes avant la rupture et avant la péremption. Historique de chaque mouvement.'],
                    ['c' => '#14201A', 't' => 'Une clôture sans dispute', 'd' => 'Kolo calcule ce qui devrait être dans le tiroir. L’écart est clair, personne n’est accusé.'],
                ],
            ],
            'offline' => [
                'kicker' => 'Sans réseau ? Aucun problème', 'title' => 'La caisse continue, même quand le réseau s’arrête.',
                'text' => 'Tu vends en espèces ou à crédit, tu imprimes, tu clôtures. Tout est gardé sur ton téléphone et part tout seul dès que la connexion revient. Si rien n’est sauvegardé depuis 24 h, Kolo te prévient.',
                'rows' => [['Ventes en espèces et à crédit', 'Hors ligne'], ['Stock et clôture de caisse', 'Hors ligne'], ['Paiement TRU GROUP Money', 'Avec Internet'], ['Sauvegarde', 'Automatique au retour du réseau']],
            ],
            'steps' => [
                'kicker' => 'Démarrer', 'title' => 'Prêt à vendre en 15 minutes.',
                'items' => [
                    ['Télécharge Kolo', 'Sur Google Play, gratuitement.'],
                    ['Crée ta boutique', 'Ton nom, ton numéro, ton e-mail, et c’est parti. RCCM et NIU peuvent attendre.'],
                    ['Ajoute tes produits', 'Un par un, ou d’un coup depuis un fichier Excel.'],
                    ['Fais ta première vente', 'Ouvre la caisse, encaisse, envoie le reçu sur WhatsApp.'],
                ],
            ],
            'pricing' => [
                'kicker' => 'Tarifs', 'title' => '3 mois gratuits, puis selon la taille de ta boutique.', 'free' => 'Gratuit', 'month' => '/ mois', 'popular' => 'Le plus choisi',
                'from' => 'à partir de', 'trial' => '3 mois d’essai gratuit, sans rien payer',
                'all' => 'Toutes les fonctions : ventes, caisse, stock, crédit clients, équipe, rapports',
                'note' => 'Paiement par TRU GROUP Money · sans engagement · tes données restent à toi. L’équipe TRU GROUP fixe avec toi le montant selon la taille de ta boutique.',
            ],
            'faq' => [
                'title' => 'Questions fréquentes',
                'items' => [
                    ['Combien coûte Kolo ?', 'Les 3 premiers mois sont gratuits, avec toutes les fonctions. Ensuite tu paies chaque mois un montant selon la taille de ta boutique, par TRU GROUP Money. Sans paiement, la caisse ne permet plus de nouvelle vente, mais aucune donnée n’est perdue et tout revient dès que tu paies.'],
                    ['Il faut Internet pour vendre ?', 'Non. Ventes, stock et clôture marchent sans réseau. Internet sert à sauvegarder, à synchroniser plusieurs téléphones et au paiement TRU GROUP Money.'],
                    ['Mon téléphone est simple, ça marche ?', 'Kolo est fait pour les téléphones Android d’entrée de gamme (Android 8 et plus, 2 Go de mémoire). L’application est légère et économe en données.'],
                    ['Mes caissiers peuvent-ils tricher ?', 'Chaque caissier a son code PIN. Chaque vente, annulation et mouvement de caisse est enregistré avec son auteur et ne peut pas être effacé. À la clôture, l’écart est calculé : tu vois les faits, tu décides.'],
                    ['Et si je change d’application ?', 'Tes données sont à toi. Tu peux exporter tout ton commerce (produits, ventes, clients) à tout moment, en fichier Excel.'],
                ],
            ],
            'cta' => ['title' => 'Ta boutique mérite mieux qu’un cahier.', 'text' => 'Télécharge Kolo et fais ta première vente aujourd’hui.'],
            'contact' => [
                'title' => 'Nous écrire', 'lead' => 'Une question, un souci, une idée ? L’équipe TRU GROUP te répond par e-mail.',
                'name' => 'Ton nom', 'email' => 'Ton e-mail', 'phone' => 'Ton téléphone (facultatif)', 'message' => 'Ton message', 'send' => 'Envoyer',
                'sent' => 'Message reçu. On te répond par e-mail, en général sous 48 h.', 'limit' => 'Trop de messages envoyés. Réessaie dans une heure.',
                'errors' => ['name' => 'Indique ton nom.', 'email' => 'Adresse e-mail invalide.', 'phone' => 'Numéro invalide.', 'message' => 'Écris ton message (10 caractères au moins).'],
            ],
            'reset' => [
                'title' => 'Choisir un nouveau mot de passe', 'password' => 'Nouveau mot de passe (8 caractères au moins)', 'confirm' => 'Répète le mot de passe', 'save' => 'Enregistrer',
                'done' => 'Mot de passe changé. Reconnecte-toi dans l’application Kolo.', 'invalid' => 'Ce lien a expiré ou a déjà servi. Redemande un lien depuis l’application.',
                'mismatch' => 'Les deux mots de passe ne sont pas identiques.', 'short' => 'Le mot de passe doit contenir au moins 8 caractères.',
            ],
        ];
    }

    private static function en(): array
    {
        return [
            'nav' => ['features' => 'Features', 'offline' => 'Offline', 'pricing' => 'Pricing', 'faq' => 'Questions', 'download' => 'Download', 'help' => 'Help', 'terms' => 'Terms', 'privacy' => 'Privacy', 'contact' => 'Contact', 'switch' => 'Français', 'by' => 'a TRU GROUP solution'],
            'demo' => [
                'nav' => 'Demo', 'link' => 'See the demo →',
                'title' => 'Kolo for real, end to end', 'video' => 'Video: one day with Kolo (1 min 12)', 'video_note' => 'Watch-only video. The detailed screens are just below.',
                'lead' => 'Here is one day at Boutique Awa, with the real app screens (the app is in French). Names and figures are made up for the demo.',
                'steps' => [
                    ['k' => '1 · Get started', 't' => 'Your account in two minutes', 'd' => 'Install Kolo, create your account with your name, phone number and e-mail. The confirmation code shows on screen: no waiting for an SMS.', 'img' => ['01-bienvenue', '02-inscription', '03-code']],
                    ['k' => '2 · Your shop', 't' => 'Your business, your products', 'd' => 'Name, business type and address are enough. Then add your products: price, stock, alert level, a photo taken with the phone and a scanned barcode.', 'img' => ['04-commerce', '05-produits', '06-nouveau-produit']],
                    ['k' => '3 · Sell', 't' => 'Open the till, sell in three taps', 'd' => 'In the morning, Awa counts her starting cash. She taps the products, takes the payment, and Kolo works out the change. The receipt goes out on WhatsApp in one tap.', 'img' => ['07-ouvrir-caisse', '08-vente', '09-encaisser', '10-ticket']],
                    ['k' => '4 · Evening', 't' => 'The day and the closing', 'd' => 'Today’s takings, sales and low stock are on the home screen. At closing, Awa counts her cash: Kolo tells her right away whether the till balances.', 'img' => ['11-jour', '12-cloture']],
                    ['k' => '5 · Your subscription', 't' => '3-month trial, then a price for your size', 'd' => 'Everything is open for 3 months. After that, the price depends on the size of your shop, paid with TRU GROUP Money. Kolo reminds you before it is due.', 'img' => ['13-abonnement']],
                ],
                'offline' => ['t' => 'And when the network drops?', 'd' => 'Selling works the same. Sales stay on the phone and go out on their own as soon as the network is back, even with two phones in the same shop. No sale is lost.'],
                'bo' => [
                    'k' => 'At TRU GROUP', 't' => 'The back office that follows each shop', 'd' => 'TRU GROUP agents see each shop, its trial, its payments and its alerts. Each agent has a role: support, finance, sales…',
                    'img' => [['vue', 'Overview'], ['commercants', 'Shops and their subscription'], ['abonnements', 'Subscriptions: trials, payments, overdue'], ['fiche', 'A shop’s page']],
                ],
                'cta' => 'Ready to try? It is free for 3 months.',
                'alt' => 'Kolo app screen',
            ],
            'meta' => ['title' => 'Kolo · your shop’s till, in your phone', 'description' => 'Sell, give change, track your stock and customer credit. Kolo works even without network, and you start for free.'],
            'hero' => [
                'kicker' => 'For shops, grocery stores, salons and businesses in Cameroon',
                'title' => 'Your shop’s till,', 'title_accent' => 'in your phone.',
                'lead' => 'Sell, give change, track your stock and customer credit. Kolo works even without network, and you start for free.',
                'play_small' => 'Download for', 'play' => 'Android', 'ios_small' => 'iPhone', 'ios' => 'Soon',
                'points' => ['Works offline', 'Free to start', 'TRU GROUP Money payments'],
                'phone' => ['shop' => 'Bello Grocery', 'ca' => 'Today’s sales', 'amount' => '128 500 F', 'sub' => '47 sales · average basket 2 734 F', 'new' => 'New sale →', 'low' => '3 products below threshold', 'change' => 'Change to give', 'change_amount' => '5 000 F', 'change_sub' => '1 × 5 000'],
            ],
            'compare' => [
                ['title' => 'With a notebook', 'text' => 'Sums are done in your head, stock runs out by surprise, credit is forgotten, and at night nobody knows why the till doesn’t add up.'],
                ['title' => 'With Kolo', 'text' => 'Every sale is recorded, change is computed for you, stock warns you before it runs out, and closing tells you exactly what is missing or extra.'],
            ],
            'features' => [
                'kicker' => 'What Kolo does', 'title' => 'Everything you need to run your shop.',
                'items' => [
                    ['c' => '#0B5D3B', 't' => 'Sell in seconds', 'd' => 'Product grid, search or barcode scan. The total shows live.'],
                    ['c' => '#E8A33D', 't' => 'Change computed for you', 'd' => 'Enter what the customer hands over, Kolo shows the change, note by note.'],
                    ['c' => '#14804F', 't' => 'Cash, TRU GROUP Money or credit', 'd' => 'Customers pay how they like, even split on the same basket.'],
                    ['c' => '#3FAE7A', 't' => 'Customer credit under control', 'd' => 'A limit per customer, the list of who owes you, and a WhatsApp reminder ready to send.'],
                    ['c' => '#2F6FA3', 't' => 'Stock that warns you', 'd' => 'Alerts before running out and before expiry. History of every movement.'],
                    ['c' => '#14201A', 't' => 'Closing without arguments', 'd' => 'Kolo computes what should be in the drawer. The gap is clear, nobody is accused.'],
                ],
            ],
            'offline' => [
                'kicker' => 'No network? No problem', 'title' => 'The till keeps going, even when the network stops.',
                'text' => 'You sell in cash or on credit, print, and close. Everything is kept on your phone and sent automatically when the connection is back. If nothing has been backed up for 24 h, Kolo warns you.',
                'rows' => [['Cash and credit sales', 'Offline'], ['Stock and till closing', 'Offline'], ['TRU GROUP Money payment', 'Online'], ['Backup', 'Automatic when network returns']],
            ],
            'steps' => [
                'kicker' => 'Get started', 'title' => 'Ready to sell in 15 minutes.',
                'items' => [
                    ['Download Kolo', 'On Google Play, for free.'],
                    ['Create your shop', 'Your name, your number, your e-mail, and you’re set. RCCM and NIU can wait.'],
                    ['Add your products', 'One by one, or all at once from an Excel file.'],
                    ['Make your first sale', 'Open the till, take payment, send the receipt on WhatsApp.'],
                ],
            ],
            'pricing' => [
                'kicker' => 'Pricing', 'title' => '3 months free, then based on your shop’s size.', 'free' => 'Free', 'month' => '/ month', 'popular' => 'Most chosen',
                'from' => 'from', 'trial' => '3-month free trial, nothing to pay',
                'all' => 'Every feature: sales, till, stock, customer credit, team, reports',
                'note' => 'Pay with TRU GROUP Money · no commitment · your data stays yours. The TRU GROUP team sets the amount with you based on your shop’s size.',
            ],
            'faq' => [
                'title' => 'Frequently asked questions',
                'items' => [
                    ['How much does Kolo cost?', 'The first 3 months are free, with every feature. After that you pay a monthly amount based on your shop’s size, with TRU GROUP Money. Without payment the till no longer allows new sales, but no data is lost and everything comes back as soon as you pay.'],
                    ['Do I need Internet to sell?', 'No. Sales, stock and closing work offline. Internet is used for backup, syncing several phones and TRU GROUP Money payments.'],
                    ['My phone is basic, will it work?', 'Kolo is built for entry-level Android phones (Android 8+, 2 GB RAM). The app is light and saves data.'],
                    ['Can my cashiers cheat?', 'Each cashier has a PIN. Every sale, cancellation and cash movement is recorded with its author and cannot be erased. At closing the gap is computed: you see the facts, you decide.'],
                    ['What if I switch apps?', 'Your data is yours. You can export your whole shop (products, sales, customers) at any time as an Excel file.'],
                ],
            ],
            'cta' => ['title' => 'Your shop deserves better than a notebook.', 'text' => 'Download Kolo and make your first sale today.'],
            'contact' => [
                'title' => 'Write to us', 'lead' => 'A question, a problem, an idea? The TRU GROUP team answers by e-mail.',
                'name' => 'Your name', 'email' => 'Your e-mail', 'phone' => 'Your phone (optional)', 'message' => 'Your message', 'send' => 'Send',
                'sent' => 'Message received. We usually answer by e-mail within 48 h.', 'limit' => 'Too many messages sent. Try again in an hour.',
                'errors' => ['name' => 'Enter your name.', 'email' => 'Invalid e-mail address.', 'phone' => 'Invalid number.', 'message' => 'Write your message (at least 10 characters).'],
            ],
            'reset' => [
                'title' => 'Choose a new password', 'password' => 'New password (at least 8 characters)', 'confirm' => 'Repeat the password', 'save' => 'Save',
                'done' => 'Password changed. Sign in again in the Kolo app.', 'invalid' => 'This link has expired or was already used. Request a new link from the app.',
                'mismatch' => 'The two passwords do not match.', 'short' => 'The password must be at least 8 characters long.',
            ],
        ];
    }
}
