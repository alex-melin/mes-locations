# Mes Locations : app Mac (version 4)

## Ce que fait l'app

- **Accueil** : résumé de la journée, logements avec photo et état du jour, **calendrier multi-logements** (une ligne par logement : prix par nuit, séjours avec le voyageur et la plateforme, dates bloquées), arrivées, départs et messages récents. Données Hostaway, mises à jour toutes les 10 minutes.
- **Locations** : un bouton par site (Hostaway, Airbnb, Booking, Abritel, HomeExchange, PriceLabs, WhatsApp Business, Emergent, Facebook & Instagram), avec son logo et une pastille rouge quand le site signale des messages non lus.
- **Maison** : ouvre les apps Somfy Protect et TaHoma installées sur le Mac.
- **Comptabilité** : vos accès fournisseurs classés en trois parties (Kérity-Ki, Villa Mana, commun), puis par catégorie. Bouton « Ajouter un accès » dans chaque partie.
- **Paiements Stripe** (V4) : solde disponible et en attente, total encaissé ce mois-ci, prochain virement vers la banque, derniers paiements et derniers virements. Lecture seule, mis à jour toutes les 10 minutes. Bouton pour ouvrir le tableau de bord Stripe complet.

Les connexions restent ouvertes : l'app garde les cookies d'un lancement à l'autre et maintient une activité sur chaque site ouvert, y compris l'onglet affiché, quand l'app est en arrière-plan et au réveil du Mac. Une page où vous êtes en train d'écrire n'est jamais rechargée. Pour arrêter ce maintien sur un site, décochez « Rester connecté » dans *Réglages › Sites*. Quand l'app est fermée ou le Mac en veille, rien n'est maintenu. Les banques et les impôts redemandent quand même leur double authentification, c'est imposé par ces sites.

## Installer

1. Téléchargez **MesLocations.dmg** depuis la page « Releases » du dépôt GitHub.
2. Ouvrez-le et glissez **Mes Locations** dans **Applications**.
3. Au premier lancement seulement, macOS bloque l'app (elle n'est pas signée par Apple) : ouvrez **Réglages Système › Confidentialité et sécurité**, descendez et cliquez sur **Ouvrir quand même**.

Ensuite, l'app vérifie toute seule à chaque ouverture s'il existe une nouvelle version et propose de l'installer et de redémarrer. Menu **Mes Locations › Rechercher les mises à jour…** pour vérifier à la main.

Solution de secours sans GitHub : double-cliquez sur `Compiler.command` (installe les outils Apple si besoin et compile l'app sur votre Mac ; pas de mise à jour automatique dans ce cas).

## Premier lancement

1. **Clé Hostaway** : dans Hostaway, *Settings › Hostaway API › Create*, partenaire **Hostaway Public API**. Copiez l'Account ID et la clé dans l'écran d'accueil. Elles sont rangées dans le Trousseau. Si macOS demande l'accès au Trousseau, cliquez sur **Toujours autoriser** (la question peut revenir après une mise à jour).
2. **Sites** : connectez-vous une fois dans chaque onglet.
3. **WhatsApp** : scannez le QR code avec le téléphone (WhatsApp › Appareils connectés).
4. **Clé Stripe** (facultatif) : dans Stripe, *Développeurs › Clés API › Créer une clé restreinte*. Mettez **Lecture** pour Solde (Balance), Virements (Payouts) et Paiements (Charges), **Aucun** pour le reste. Collez la clé (`rk_live_…`) dans *Réglages › Stripe* ou sur la page Paiements Stripe. Elle est rangée dans le Trousseau et ne permet aucune modification dans Stripe.
5. **Somfy Protect / TaHoma** : sur un Mac à puce Apple, installez les apps depuis l'App Store (onglet « Apps iPhone et iPad »).

## Réglages (⌘ ,)

Clés Hostaway et Stripe ; afficher, masquer, renommer un site ou changer son adresse ; ajouter un site.

## Pour le développement

- `Sources/` : code SwiftUI. `scripts/build-app.sh` : compilation. `.github/workflows/build.yml` : compilation sur GitHub à chaque modification ; une étiquette `vX.Y.Z` publie le .dmg et la mise à jour automatique.
