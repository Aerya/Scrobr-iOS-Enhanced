# Scrobr iOS 1.13.9 (build 52) - Sauvegardes et partage des exports

Le statut de la dernière sauvegarde se rafraîchit au retour dans l’application. Scrobr nettoie aussi les copies temporaires des fichiers partagés.

## Changements depuis le build 51

- L’écran des sauvegardes relit le dernier résultat à l’ouverture et au retour au premier plan. Les réglages en cours de modification restent en place.
- Au démarrage et avant un nouvel export, Scrobr nettoie les anciennes copies temporaires des exports ZIP et des sauvegardes de la base. La copie la plus récente reste disponible pour l’application qui la reçoit.
- En cas d’échec avant l’ouverture de la feuille de partage, Scrobr tente de supprimer immédiatement la copie temporaire. Les fichiers que vous avez enregistrés dans le dossier de sauvegarde sont conservés.

## Vérification

Ouvrez l’écran des sauvegardes, lancez une sauvegarde et revenez dans l’application. Vérifiez le dernier résultat affiché. Sur iPad, vous pouvez également vérifier le partage d’un export depuis les réglages.

## Installation

iOS 15 minimum sur iPhone ou iPad ARM64. Utilisez AltStore Classic, SideStore ou Sideloadly et conservez le widget et les App Groups lors de la signature. iOS choisit le moment des sauvegardes en arrière-plan.

[Source AltStore et SideStore](https://raw.githubusercontent.com/Aerya/Scrobr-iOS-Enhanced/main/altstore.json) · [Scrobr par driftywinds](https://github.com/driftywinds/scrobr) · Licence AGPL-3.0

**Full Changelog**: https://github.com/Aerya/Scrobr-iOS-Enhanced/compare/ios-v1.13.9...ios-v1.13.9-build.52
