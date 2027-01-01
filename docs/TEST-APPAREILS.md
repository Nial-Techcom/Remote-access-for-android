# Plan de test sur appareils réels

À suivre dans l'ordre. Chaque test dit **quoi faire**, **ce qui doit se passer**, et **quoi me renvoyer si ça échoue**. Cochez au fur et à mesure.

**Avant de commencer** : serveur installé ([INSTALLATION.md](../INSTALLATION.md)), `https://ton-domaine/api/health` répond `{"status":"ok"}` depuis le navigateur du téléphone, Controller installé et connecté.

## Où trouver les informations de diagnostic

| Quoi | Où |
|---|---|
| Journal du Client | Directement sur l'écran de l'application (60 dernières lignes, sans jeton ni lien) |
| Journal du serveur | `journalctl -u nial-control -n 100 --no-pager` dans le conteneur |
| Historique d'un appareil | `GET /api/devices/<id>/history` (ou journal d'audit : `GET /api/audit`, admin) |
| État du serveur | `GET /api/status` (admin) : version, Navidrome joignable, appareils connectés |

Quand vous me renvoyez un échec : **numéro du test, ce que vous voyez, les lignes du journal du Client et du serveur à ce moment-là**. Ne copiez jamais de mot de passe ni de jeton.

## A. Association et connexion

| # | Test | Résultat attendu |
|---|---|---|
| A1 | Controller : **+**, nom « Test 1 » | Un code de 8 caractères s'affiche |
| A2 | Client : adresse `https://…` + code, **Associer** | Message « Associé… » ; journal : `en attente de validation` |
| A3 | Controller : le téléphone apparaît « En attente de validation » → **Valider** | Client : journal `connecté et authentifié` ; Controller : « En ligne » en vert |
| A4 | Refaire A2 avec le **même code** | Refusé (« invalide ou expiré ») : le code est à usage unique |
| A5 | Client : couper le Wi-Fi 30 s puis le rallumer | Le Controller le voit « Hors ligne » puis « En ligne » sans intervention |
| A6 | Redémarrer le serveur (`systemctl restart nial-control`) | Le Client se reconnecte seul en moins d'une minute |

## B. Lecture en flux

| # | Test | Résultat attendu |
|---|---|---|
| B1 | Controller → Bibliothèque : les playlists Navidrome apparaissent avec leurs pochettes | Liste affichée (sinon `/api/status` : `navidrome: false`) |
| B2 | Ouvrir une playlist → **Lire sur un téléphone** → **Flux**, puis « Test 1 » | Le morceau démarre sur le téléphone ; titre et artiste visibles dans Téléphones |
| B3 | Pause / lecture / suivant / précédent depuis le Controller | Réaction en moins d'une seconde |
| B4 | Curseur de volume ; curseur de position | Volume et position changent sur le téléphone |
| B5 | Laisser jouer 15 minutes (au-delà de la durée d'un lien de flux, 10 min) | La lecture ne s'interrompt pas : les liens sont renouvelés |
| B6 | Écran verrouillé 5 minutes pendant la lecture | La lecture continue ; le Controller garde la main |
| B7 | Ouvrir un album (Artistes ou Recherche) et toucher le 3e morceau → « Test 1 » | La lecture commence au 3e morceau et continue avec le suivant |

## C. Bluetooth

| # | Test | Résultat attendu |
|---|---|---|
| C1 | Connecter une enceinte/un casque au téléphone Client | Controller → l'appareil : « Sortie audio : Bluetooth — <nom> » en quelques secondes |
| C2 | Lancer une lecture | Le son sort sur l'enceinte Bluetooth |
| C3 | Déconnecter le Bluetooth en cours de lecture | La lecture se met en pause (comportement Android/iOS normal) ; la sortie repasse à « Haut-parleur » |

Non testable ici, et **non implémenté** : changer la sortie depuis le Controller (affichage seulement).

## D. Hors ligne et mode hybride

| # | Test | Résultat attendu |
|---|---|---|
| D1 | Envoyer une petite playlist (5 morceaux) en mode **Téléchargement** | Appareil : « Téléchargement n/5 » ; stockage « utilisé par NIAL » augmente ; lecture démarre à la fin |
| D2 | Couper le Wi-Fi **et** les données du Client, relancer un morceau | Il joue (« Source : fichier local ») |
| D3 | Renvoyer la même playlist | Aucun nouveau téléchargement (pas de doublon) |
| D4 | Pendant un téléchargement long, couper puis rallumer le Wi-Fi | Le téléchargement reprend là où il s'était arrêté, sans échec final |
| D5 | Mode **Hybride** : jouer en ligne, puis couper le réseau | Les pistes téléchargées continuent depuis le stockage |
| D6 | Controller (administrateur) : page du téléphone, activer « Gérer les téléchargements », puis menu **⋮** → « Supprimer les téléchargements » | Stockage utilisé retombe à ~0 |

## E. Sécurité (à faire absolument)

| # | Test | Résultat attendu |
|---|---|---|
| E1 | Controller : menu **⋮** → **Révoquer** pendant qu'il joue | Il se déconnecte immédiatement, la musique s'arrête, l'application se remet à « Non associé » ; journal : `appareil révoqué : données effacées` |
| E2 | Réessayer de se connecter avec l'ancien téléphone | Impossible : il faut une nouvelle association |
| E3 | Se déconnecter du Controller, se reconnecter | Il faut ressaisir le mot de passe ; l'ancien jeton ne marche plus |
| E4 | Changer l'heure du Client de +10 minutes (heure manuelle) | Connexion refusée (« Authentification refusée… vérifiez l'heure ») : normal, c'est la protection anti-rejeu |
| E5 | Depuis l'extérieur : `curl https://ton-domaine/api/devices` | `{"error":"Authentification requise"}` |
| E6 | Depuis l'extérieur : `nmap -p 8080,8081 <ip-publique>` | Ports filtrés / fermés |

## F. iPhone (si vous testez le Client iOS)

| # | Test | Résultat attendu |
|---|---|---|
| F1 | Association (A1–A3) | Comme sur Android |
| F2 | Flux + verrouillage de l'écran | La lecture continue (mode audio en arrière-plan) |
| F3 | Application en arrière-plan **sans lecture** pendant 10 min | Le Client peut être déconnecté (limite d'iOS) ; il se reconnecte à l'ouverture |
| F4 | Contrôle d'écran / changement de sortie | Non disponibles sur iOS |

## Ce qui n'existe pas encore (ne pas tester)

Partage et contrôle d'écran, changement de sortie Bluetooth à distance. La gestion des comptes se fait dans la page web du serveur, pas dans le Controller.
