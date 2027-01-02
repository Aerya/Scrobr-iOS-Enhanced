# Scrobr iOS Enhanced

**Français** | [English](README_EN.md)

Client pour **[Scrob](https://github.com/ellite/scrob)** sur **iPhone et iPad**, avec un **IPA iOS à télécharger dans les [Releases](https://github.com/Aerya/Scrobr-iOS-Enhanced/releases)**.

Je remercie **[driftywinds](https://github.com/driftywinds)** pour son travail sur **[Scrobr](https://github.com/driftywinds/scrobr)**, le projet original sur lequel repose ce portage iOS.

L’IPA disponible dans les **[Releases](https://github.com/Aerya/Scrobr-iOS-Enhanced/releases)** doit être **sideloadé sur iOS** avec par exemple SideStore, AltStore Classic ou Sideloadly. Conservez l’extension widget et les App Groups lors de l’installation.

GitHub Actions conserve les builds de test pendant 3 jours. Les IPA publiés dans les Releases restent disponibles après ce délai.

[Source des mises à jour AltStore et SideStore](https://raw.githubusercontent.com/Aerya/Scrobr-iOS-Enhanced/main/altstore.json)

**Interface disponible en français et en anglais.** Choisissez la langue dans les paramètres de l’application, ou utilisez la langue du système.

**SeerrNG en direct, ou Seerr et SeerrCatalog via Scrob.** [Choisissez votre mode de connexion](#seerrng-en-direct).

Le fork [vérifie les changements de Scrobr](IOS.md#synchronisation) tous les trois jours. La fusion automatique exige une intégration sans conflit et la réussite des tests Flutter, Android et iOS sur le même commit. Après chaque fusion automatique, GitHub publie l'IPA testé, son empreinte SHA-256, les sources et le fichier JSON, puis met à jour le flux AltStore et SideStore.

## Depuis Scrobr 1.13.9

Les actions de visionnage en attente restent liées à leur compte. Lors d'un changement de compte, iOS efface les rappels et vide le calendrier du widget en conservant les réglages. Le client bloque aussi la transmission de la clé API lors des redirections.

## Scrobr 1.13.9

- Le tableau de bord permet de réorganiser ou de masquer les sections de l'accueil. Les affichages en grille ou en liste se règlent séparément pour les films, les séries et les prochains épisodes.
- L'historique peut se limiter à une série, une saison ou une liste. Après confirmation, vous pouvez marquer comme vus les épisodes déjà diffusés jusqu'à celui de votre choix.
- Les réglages anti-spoilers permettent de masquer les informations des épisodes non vus et de les révéler temporairement sur leur fiche.

## Scrobr 1.13.6

Cette mise à jour intègre les correctifs des menus déroulants de `material_ui` 1.13.0 et actualise `cached_network_image` en version 4.1.1 pour la mise en cache des affiches et des arrière-plans.

## Nouveautés intégrées de Scrobr 1.13.5

- Le calendrier s'ouvre sur aujourd'hui, conserve les jours passés en remontant et compte uniquement les éléments à venir. Un changement de période ou une actualisation ramène à aujourd'hui.
- La police optionnelle Allo 1.2.4 propose des réglages de graisse, d'arrondi et de taille optique, avec aperçu immédiat, mémorisation et réinitialisation aux valeurs 400 / 10 / 10. La police système reste disponible.
- Les dépendances Flutter et les workflows Android reprennent les mises à jour du projet original. Le portage iOS, le widget, les notifications et les demandes Seerr/SeerrCatalog sont conservés.

## SeerrNG en direct

Dans **Paramètres > SeerrNG**, saisissez l'adresse HTTPS de votre instance [SeerrNG](https://github.com/snapetech-org/seerrng). Choisissez **Jellyfin / Emby** avec votre identifiant ou **Compte local** avec votre adresse e-mail. Entrez votre mot de passe et touchez **Connecter SeerrNG**. Vérifiez le nom du compte affiché.

La connexion est facultative et propre à chaque profil Scrob sur cet appareil. Sur iOS, le trousseau conserve la session, sans le mot de passe. Aucune clé administrateur n'est nécessaire. Les connexions Plex, SSO et Quick Connect seules ne sont pas prises en charge.

Sur une fiche film ou série avec un identifiant TMDB, le panneau **SeerrNG** affiche le compte, le statut du titre et sa présence dans votre liste.

- **Ajouter à ma liste de souhaits** et **Retirer de ma liste de souhaits** modifient votre liste personnelle dans SeerrNG. **Ajouter à une liste** reste réservé aux listes Scrob.
- **Demander** crée une demande SeerrNG après confirmation. Pour une série, cochez les saisons voulues ou toutes les saisons manquantes. Les permissions, quotas, règles d'approbation et éventuels automatismes de votre serveur s'appliquent.
- Touchez l'icône d'actualisation pour relire l'état après un changement externe. Si la session expire, déconnectez SeerrNG puis reconnectez-vous.

En mode direct, les actions ne transitent ni par SeerrCatalog ni par une passerelle. Une erreur ne déclenche aucun envoi à un autre service.

## Seerr et SeerrCatalog via Scrob

Ce mode reste celui par défaut. Pour le retrouver, touchez **Déconnecter SeerrNG** dans les paramètres. Le bouton **Demander** utilise alors le connecteur configuré sur votre serveur Scrob compatible. Les instructions ci-dessous concernent [Scrob-Enhanced](https://github.com/Aerya/Scrob-Enhanced).

- **[Seerr](https://github.com/seerr-team/seerr)** : les demandes utilisent le compte Seerr associé et respectent ses permissions, quotas et validations.
- **[SeerrCatalog](https://github.com/Aerya/Stremio-Seerr-Catalog)** : les films et séries sont ajoutés directement au catalogue personnel associé, sans passer par les validations de Seerr. SeerrCatalog est un connecteur Seerr pour Stremio et [Ether-Remix](https://github.com/Remix-Media/Ether-Remix) ; un ajout au catalogue ne garantit pas la disponibilité immédiate des sources.

### Configuration pour l'application iOS

1. Dans l'interface web de **Scrob-Enhanced**, ouvrez **Connexions → Gestionnaires de médias** et choisissez **Seerr** ou **SeerrCatalog**.
2. Saisissez l'adresse de l'instance et sa clé API. Pour SeerrCatalog, récupérez ces valeurs dans **Paramètres → Connexion à Scrob** de SeerrCatalog.
3. Cliquez sur **Tester et récupérer**, associez votre compte Scrob au compte de la destination, puis activez le connecteur et enregistrez. Une seule destination peut être active ; désactivez et enregistrez l'autre au préalable si nécessaire.
4. Dans Scrobr sur iPhone ou iPad, connecté à ce serveur, ouvrez la fiche d'un film ou d'une série et utilisez **Demander**. Le serveur doit autoriser les demandes pour ce compte.

Les clés API restent sur le serveur : aucune clé Seerr ou SeerrCatalog n'est à saisir dans l'application. La destination se choisit côté serveur, pas pour chaque demande dans l'application. Le connecteur direct SeerrCatalog ajoute les séries entières et nécessite un identifiant TMDB. La configuration du catalogue dans Stremio ou Ether-Remix reste une étape séparée.

Consultez le [guide des connecteurs de Scrob-Enhanced](https://github.com/Aerya/Scrob-Enhanced#readme) et la [documentation SeerrCatalog](https://github.com/Aerya/Stremio-Seerr-Catalog#readme).

Pour la présentation du projet, ses fonctionnalités et sa documentation, consultez le **[README original](https://github.com/driftywinds/scrobr/blob/main/README.md)**.

Projet distribué sous licence **[AGPL-3.0](LICENSE)**. Les crédits du développeur original sont conservés.

## Demander un contenu

Le bouton "Demander" sur une fiche de film, avec la destination configurée côté serveur.

<p align="center">
  <img src="docs/screenshots/ios/demande-contenu-fr.png" width="310" alt="Bouton Demander sur une fiche de film">
</p>

## Captures sur iPhone

<p align="center">
  <img src="docs/screenshots/ios/accueil.png" width="230" alt="Accueil et suivi des séries sur iPhone">
  <img src="docs/screenshots/ios/exploration.png" width="230" alt="Exploration des films sur iPhone">
</p>
<p align="center">
  <img src="docs/screenshots/ios/fiche-film.png" width="230" alt="Fiche détaillée d’un film sur iPhone">
  <img src="docs/screenshots/ios/reglages.png" width="230" alt="Réglages de Scrobr sur iPhone">
</p>
