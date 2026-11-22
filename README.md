# ExtractSousTitre

Application macOS (SwiftUI) : elle extrait les sous-titres anglais intégrés à une vidéo (MKV, MP4) et les traduit en sous-titres français, directement sur le Mac.

Projet perso : je crée mes propres applications pour me simplifier la vie.

## Vidéo de présentation

https://github.com/user-attachments/assets/b20aa6f1-1b59-4d55-89e5-3087def72e6d

Aussi sur YouTube : https://youtu.be/516w3760smo et sur Instagram : https://www.instagram.com/reel/DgCaahUii2t/

## Ce que fait l'app

- Une vidéo déposée (glisser-déposer ou bouton), le reste est automatique.
- Extraction de la première piste de sous-titres texte avec ffmpeg (SRT, ASS, WebVTT…).
- Traduction anglais → français par le moteur de traduction d'Apple, sur le Mac : sans abonnement, rien n'est envoyé sur un serveur.
- Fichier `.srt` français enregistré à côté de la vidéo, sous le même nom.
- Aperçu de la traduction dans l'application.

**Uniquement de l'anglais vers le français.** Les sous-titres en image (PGS des Blu-ray, VobSub des DVD) ne sont pas pris en charge, et c'est la première piste de sous-titres qui est traduite : elle doit être en anglais.

## Construire

- ffmpeg installé : `brew install ffmpeg`
- Ouvrir `ExtractSousTitre.xcodeproj` dans Xcode, schéma **ExtractSousTitre**.
- Le code utilise l'API Translation d'Apple (macOS 15 ou plus récent) ; le projet Xcode est réglé sur macOS 26.4 : baisser la cible de déploiement pour compiler pour un Mac plus ancien.

Architecture détaillée : [ARCHITECTURE.md](ARCHITECTURE.md).

## Contact

Une question, une idée ? ditel@wanadoo.fr
