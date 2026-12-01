# Installation des applications (préversion)

Les applications sont compilées par GitHub Actions et jointes à chaque release avec leurs sommes de contrôle (`SHA256SUMS`) et une attestation de provenance. **Vérifiez toujours la somme avant d'installer.**

```bash
sha256sum -c SHA256SUMS --ignore-missing
gh attestation verify NIAL-Client-Android-vX.Y.Z.apk --repo Nial-Techcom/Remote-access-for-android
```

## Ce qui est livré

| Fichier | Rôle | Signature |
|---|---|---|
| `NIAL-Client-Android-*.apk` | **Client** : les téléphones Android à piloter | Clé de **debug** (voir ci-dessous) |
| `NIAL-Controller-Android-*.apk` | **Controller** : ton téléphone principal Android | Clé de **debug** |
| `NIAL-Controller-Windows-*.exe` | **Controller** : PC Windows | Installateur non signé (SmartScreen : « Informations complémentaires » → « Exécuter quand même ») |
| `NIAL-Controller-Linux-*.deb` | **Controller** : PC Debian/Ubuntu | `sudo apt install ./NIAL-Controller-Linux-v….deb` puis lancer `nial-controller` |
| `NIAL-Controller-iOS-*.ipa` | **Controller** : ton iPhone principal | **Non signé** : à signer par vous |
| `NIAL-Client-iOS-*.ipa` | **Client** : les iPhone à piloter | **Non signé** : à signer par vous |

La clé de debug est la clé standard des outils de développement : elle permet d'installer l'application mais **n'atteste pas l'identité de l'éditeur**. Pour une diffusion publique, signez avec votre propre clé (`apksigner`) ; une signature de production sera ajoutée avant la v1.0.0.

## Android (Client et Controller)

1. Téléchargez l'APK depuis la release, vérifiez la somme SHA-256.
2. Autorisez l'installation depuis cette source (Paramètres → Sécurité → Installer des applis inconnues) pour le navigateur ou le gestionnaire de fichiers utilisé.
3. Installez, puis **retirez l'autorisation** une fois terminé.

### Client (téléphone à piloter)
1. Dans le Controller : bouton **+**, nommez l'appareil, un code d'association à usage unique (10 min) s'affiche.
2. Dans le Client : saisissez l'adresse `https://…` du serveur et le code, puis **Associer cet appareil**. Acceptez les notifications et Bluetooth (pour afficher le nom de la sortie audio).
3. Dans le Controller : **Valider** l'appareil. Il passe « En ligne ».
4. Pour une connexion stable, désactivez l'optimisation de batterie pour l'application.

### Controller
Saisissez l'adresse du serveur, votre identifiant et votre mot de passe. Le jeton de rafraîchissement est conservé dans le stockage sécurisé du téléphone.

## iPhone (Client)

L'IPA n'est pas signée : il faut la signer avec votre identité (compte développeur gratuit ou payant) avec l'outil de votre choix (AltStore, Sideloadly, LiveContainer, Xcode…). Un compte gratuit impose un renouvellement tous les 7 jours. Ensuite, même procédure d'association que sur Android.

## Limites connues de cette préversion

- **Partage et contrôle d'écran : non implémentés** (étape 9 du plan). Le Client répond « non pris en charge » à ces commandes ; aucune capture n'est possible.
- **Changement de sortie audio à distance : non implémenté.** Le nom et le type de la sortie (haut-parleur, Bluetooth, filaire) sont affichés en lecture seule.
- **Pas de redémarrage automatique au démarrage du téléphone.** Android 15 interdit de lancer un service de lecture depuis le démarrage : ouvrez l'application une fois après chaque redémarrage.
- **iOS** : la connexion au serveur est suspendue quand l'application est en arrière-plan sans lecture en cours (limite du système). Pendant une lecture, l'application reste active.
- Mode « Flux » : un lien de flux n'est demandé qu'au moment de lire une piste ; hors connexion, seules les pistes téléchargées sont lisibles (modes « Hors ligne » et « Hybride »).
- Le Controller n'a pas encore de gestion des utilisateurs ni des permissions par appareil (disponible via l'API et la ligne de commande).
- **Non testé sur de vrais appareils** : ces applications compilent et leurs tests unitaires (vérification des signatures contre les vecteurs du serveur) passent, mais aucun test avec un vrai téléphone, un vrai Navidrome ou un vrai casque Bluetooth n'a encore été fait. Ne les exposez pas sur Internet avant l'audit des applications (MobSF, revue du manifeste) prévu au plan.

## Compiler soi-même

- **Client Android** : `cd apps/android-client && gradle assembleDebug` (JDK 17, SDK Android 35, Gradle 8.10).
- **Controller** : `cd apps/controller && tool/prepare-platform.sh android && flutter pub get && flutter build apk --release` (Flutter 3.27).
- **Client iOS** : `cd apps/ios-client && brew install xcodegen && cp ../../docs/protocole/vecteurs.json Tests/NialClientTests/ && xcodegen generate`, puis ouvrir `NialClient.xcodeproj` dans Xcode 16.
