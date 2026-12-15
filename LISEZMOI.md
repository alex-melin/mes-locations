# Mes Locations : app Mac (version 3)

## Ce que fait l'app

- **Accueil** : résumé de la journée, logements avec photo et état du jour, **calendrier multi-logements** (une ligne par logement : prix par nuit, séjours avec le voyageur et la plateforme, dates bloquées), arrivées, départs et messages récents. Données Hostaway, mises à jour toutes les 10 minutes.
- **Locations** : un bouton par site (Hostaway, Airbnb, Booking, Abritel, HomeExchange, PriceLabs, WhatsApp Business, Emergent, Facebook & Instagram), avec son logo et une pastille rouge quand le site signale des messages non lus.
- **Maison** : ouvre les apps Somfy Protect et TaHoma installées sur le Mac.
- **Comptabilité** : vos accès fournisseurs classés en trois parties (Kérity-Ki, Villa Mana, commun), puis par catégorie. Bouton « Ajouter un accès » dans chaque partie.

Les connexions restent ouvertes : l'app garde les cookies d'un lancement à l'autre et rafraîchit en arrière-plan les onglets non consultés. Les banques et les impôts redemandent quand même leur double authentification, c'est imposé par ces sites.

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
4. **Somfy Protect / TaHoma** : sur un Mac à puce Apple, installez les apps depuis l'App Store (onglet « Apps iPhone et iPad »).

## Réglages (⌘ ,)

Clé Hostaway ; afficher, masquer, renommer un site ou changer son adresse ; ajouter un site.

## Pour le développement

- `Sources/` : code SwiftUI. `scripts/build-app.sh` : compilation. `.github/workflows/build.yml` : compilation sur GitHub à chaque modification ; une étiquette `vX.Y.Z` publie le .dmg et la mise à jour automatique.
