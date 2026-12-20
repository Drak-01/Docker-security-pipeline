# DevSecOps Pipeline Jenkins de Référence.

## Etape 0: vérifier que les ouvriers sont sur le chantier

- Jenkins 

Elle avoir : trivy, hadolink, jq, gitleaks, cosign.

## Etape 1 : un premier Jenkinsfile minimal

il faut établir le squelette 

le token entre jenkins et github :
doit avoir les permissions: 

- commit status
- contents 
- pull request
- metadat : read-only

## J02 - Gitleaks

- `git rev-parse --is-shallow-repository :` affiche true si Jenkins n'a récupéré qu'une partie de l'historique, false s'il l'a récupéré en entier. Si c'est true, Gitleaks ne verrait qu'une partie des commits et tu aurais une fausse impression de sécurité. C'est une vérification de contexte, qu'on retirera ou qu'on transformera en contrôle plus tard.

- `--redact :` masque les secrets trouvés dans la sortie. Sans cela, la console de Jenkins afficherait le secret en clair, et toute personne qui peut lire les logs le verrait : le scanner créerait une deuxième fuite.
- `--no-banner :` retire le logo d'en-tête, pour une console plus lisible.
Pas d'option pour l'échec : si Gitleaks trouve un secret, il se termine avec un code d'erreur. sh le voit, le job échoue, et donc le build aussi. C'est ce qu'on veut d'un contrôle bloquant.

























