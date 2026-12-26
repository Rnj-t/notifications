# Code Island

Squelette macOS pour récupérer les codes de vérification reçus par Gmail et les copier depuis une future Dynamic Island.

## État actuel

- Client Gmail OAuth 2.0 : PKCE, callback local `127.0.0.1`, refresh token
- Stockage des identifiants et du jeton dans le trousseau macOS
- Polling local incrémental toutes les 20 s via `users.history.list`
- Extraction OTP locale avec score de confiance et filtrage des promotions / numéros de suivi
- Interface SwiftUI de connexion et liste des codes détectés
- Menu bar macOS
- Dynamic Island flottante : `NSPanel` non-activant au niveau de la barre de menus, code détecté, copie en un clic, empilement des codes et repli automatique après 8 s

La source Messages/iMessage et l’historique persistant ne sont pas encore implémentés.

## Prérequis

- macOS 14 ou plus récent
- Xcode 16 ou plus récent pour compiler la cible SwiftUI
- Un projet Google Cloud personnel avec l’API Gmail activée

> L’environnement de développement actuel ne contient que les Command Line Tools : le moteur `CodeIslandCore` et ses vérifications compilent, mais la cible SwiftUI nécessite Xcode pour ses macros.

## Installateur DMG

La CI produit `CodeIsland-0.1.0-debug.dmg` dans l’artefact **CodeIsland-installer-dmg**. Le DMG contient `Installer Code Island.pkg`, un véritable installateur macOS qui place `CodeIsland.app` dans `/Applications`.

1. Télécharger et ouvrir le DMG.
2. Double-cliquer sur **Installer Code Island.pkg**.
3. Suivre les étapes de l’installateur, puis ouvrir Code Island depuis Applications.

L’installateur est signé ad hoc et non notarié : pour un usage personnel, utiliser clic droit → **Ouvrir** si macOS affiche un avertissement.

Pour construire le DMG localement (Xcode requis) :

```sh
./scripts/package-dmg.sh
```

## Configuration Google

1. Créer un projet dans Google Cloud Console.
2. Activer **Gmail API**.
3. Configurer l’écran de consentement OAuth en mode externe et ajouter votre adresse Gmail comme utilisateur de test.
4. Créer un identifiant OAuth de type **Application de bureau**.
5. Ouvrir `Package.swift` dans Xcode, lancer le schéma `CodeIsland`, puis coller le Client ID et le Client Secret.

Le scope demandé est uniquement `https://www.googleapis.com/auth/gmail.readonly`.

## Vérifications du moteur

```sh
swift run --disable-sandbox CodeIslandChecks
```

Les vérifications couvrent l’extraction OTP, le décodage MIME, le polling incrémental, le rafraîchissement OAuth, le PKCE et le callback local. Le test du callback démarre un serveur `127.0.0.1` temporaire.

Les tests Swift Testing dans `Tests/` sont prévus pour Xcode :

```sh
swift test
```

## Tester la Dynamic Island sans Gmail

1. Lancer l’application en configuration **Debug** (Xcode ou artefact de build).
2. Dans l’icône de la barre de menus **Code Island**, ouvrir **Debug → Déclencher un faux code Gmail**.
3. L’îlot s’ouvre avec le code `482 913`, marqué **GitHub (démo)**. Tester **Copier**, l’état « Code copié », puis le repli automatique après 8 s.
4. **Debug → Fermer l’îlot** masque immédiatement le panneau.

Ce menu et ce déclencheur sont compilés uniquement avec le flag `DEBUG`. Le faux code n’appelle pas Gmail, ne modifie pas le `historyId` et n’est pas persisté.

## Structure

- `Sources/CodeIslandCore/` — OAuth, client Gmail, polling, extraction OTP, trousseau
- `Sources/CodeIsland/` — application SwiftUI, Dynamic Island et menu bar
- `Sources/CodeIslandChecks/` — vérifications exécutables sans Xcode
- `Tests/CodeIslandCoreTests/` — tests unitaires Swift Testing
- `packaging/` — Info.plist, écrans d’installation, script post-installation
- `scripts/package-dmg.sh` — construction du `.app`, `.pkg` et `.dmg`

## Sécurité

- Les jetons OAuth et le Client Secret sont stockés dans le trousseau macOS.
- Le contenu des emails reste local et n’est envoyé à aucun serveur.
- Le menu Debug et le faux code ne sont compilés qu’avec le flag `DEBUG`.
- L’historique persistant des codes et la source Messages restent à ajouter.
