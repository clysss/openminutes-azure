# Bonus indépendant : enregistrer le son d'un onglet Chrome

Cette page enregistre localement le son d'un onglet Chrome, éventuellement
avec votre microphone, dans un fichier WebM. Elle ne transmet pas l'audio à
un serveur. Informez les participants et obtenez leur accord avant d'enregistrer
une conversation.

Cet outil est totalement indépendant d'OpenMinutes et de son déploiement Azure.

Utilisez Chrome ou Edge sur ordinateur. Un avertissement visible apparaît dans
les autres navigateurs, notamment Firefox et Safari, qui ne permettent pas cette
capture audio d'onglet. La détection du navigateur est indicative ; les
autorisations de partage restent nécessaires.

## Utilisation en ligne

Ouvrez **<https://clysss.github.io/openminutes-azure/>** dans Chrome, puis
suivez les instructions affichées. Aucune installation ni connexion à
OpenMinutes n'est nécessaire.

Le lien sera disponible après activation de GitHub Pages et publication du
workflow sur `main`. Dans les paramètres du dépôt, allez dans **Settings >
Pages**, puis choisissez **GitHub Actions** comme source. Après la fusion sur
`main`, le workflow **Publish audio recorder** publie automatiquement les
fichiers du dossier `enregistreur-audio`. Il peut aussi être lancé manuellement
depuis l'onglet **Actions** sur `main`.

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
L'onglet porte une icône en forme de gros rond rouge. Son titre affiche
`REC` et la durée pendant l'enregistrement, puis revient au titre habituel à
l'arrêt ou en cas d'erreur.

Gardez la page ouverte pendant l'enregistrement et téléchargez le fichier
avant de la fermer. Un seul onglet peut être enregistré à la fois : Chrome
demande une nouvelle autorisation à chaque enregistrement. Si vous arrêtez le
partage depuis Chrome, l'enregistrement s'arrête également. Le fichier est
conservé en mémoire jusqu'au téléchargement : évitez les enregistrements très
longs.

Pour héberger la page, publiez les fichiers `index.html`, `style.css`,
`recorder.js` et `favicon.svg` sur un serveur HTTPS. L'accès par `localhost` est aussi
autorisé ; une adresse HTTP distante ne permet pas la capture. Aucun service
serveur particulier n'est nécessaire.

Si aucun son n'est enregistré, vérifiez que vous avez choisi un **onglet
Chrome** et activé le partage de son. L'option microphone est nécessaire pour
capturer votre propre voix, qui ne fait généralement pas partie du son de la
réunion. Pour éviter l'écho, utilisez de préférence un casque.
