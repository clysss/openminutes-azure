# Enregistrer le son d'un onglet Chrome

Cette page enregistre localement le son d'un onglet Chrome, éventuellement
avec votre microphone, dans un fichier WebM. Elle ne transmet pas l'audio à
un serveur. Informez les participants et obtenez leur accord avant d'enregistrer
une conversation.

## Utilisation sur votre ordinateur

1. Téléchargez ce dossier sur votre ordinateur et ouvrez un terminal dans ce dossier.
2. Lancez `python3 -m http.server 8000` (sous Windows : `py -m http.server 8000`).
3. Dans Chrome **sur ce même ordinateur**, ouvrez <http://localhost:8000/>.
4. Ouvrez la réunion ou le site dans un autre onglet Chrome.
5. Pour enregistrer votre propre voix aussi, cochez « Ajouter mon microphone ».
6. Cliquez sur « Choisir l'onglet et enregistrer ». Dans la fenêtre Chrome,
   sélectionnez « Onglet Chrome », puis l'onglet voulu. Activez le partage de
   l'audio de l'onglet avant de cliquer sur « Partager ». Si demandé, autorisez
   le microphone.
7. Cliquez sur « Arrêter », puis sur « Télécharger l'enregistrement ». Le
   fichier est lisible dans Chrome et dans les lecteurs compatibles WebM.

Pendant l'enregistrement, le chronomètre indique la durée écoulée. Les barres
indiquent le niveau du son de l'onglet et, si activé, celui du microphone.
Parlez ou lancez du son pour vérifier que la barre correspondante bouge.

Gardez la page ouverte pendant l'enregistrement et téléchargez le fichier
avant de la fermer. Un seul onglet peut être enregistré à la fois : Chrome
demande une nouvelle autorisation à chaque enregistrement. Si vous arrêtez le
partage depuis Chrome, l'enregistrement s'arrête également. Le fichier est
conservé en mémoire jusqu'au téléchargement : évitez les enregistrements très
longs.

Pour héberger la page, publiez les trois fichiers `index.html`, `style.css`
et `recorder.js` sur un serveur HTTPS. L'accès par `localhost` est aussi
autorisé ; une adresse HTTP distante ne permet pas la capture. Aucun service
serveur particulier n'est nécessaire.

Si aucun son n'est enregistré, vérifiez que vous avez choisi un **onglet
Chrome** et activé le partage de son. L'option microphone est nécessaire pour
capturer votre propre voix, qui ne fait généralement pas partie du son de la
réunion. Pour éviter l'écho, utilisez de préférence un casque.
