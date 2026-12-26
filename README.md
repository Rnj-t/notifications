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

## Structure

- `Sources/CodeIslandCore/` — OAuth, client Gmail, polling, extraction OTP, trousseau
- `Sources/CodeIsland/` — application SwiftUI et menu bar
- `Sources/CodeIslandChecks/` — vérifications exécutables sans Xcode
- `Tests/CodeIslandCoreTests/` — tests unitaires Swift Testing

## Sécurité

- Les jetons OAuth et le Client Secret sont stockés dans le trousseau macOS.
- Le contenu des emails reste local et n’est envoyé à aucun serveur.
- Un historique persistant des codes et l’interface Dynamic Island restent à ajouter.
