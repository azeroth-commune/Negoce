# Négoce — exploration privée du négoce

Acheter, fabriquer, revendre, et juger après coup ce qui a rapporté.

## Règle : le joueur clique

Le négoce à l'HV est une activité normale du jeu ; ce qui est interdit, c'est l'automatisation. Rien dans le Négoce ni dans `tools/negoce.py` n'achète, ne met en vente ni n'annule à la place du joueur : l'outil calcule hors du jeu (sauvegarde du socle, prix publics de forever-ah), le joueur clique chaque achat et chaque mise en vente. Pas non plus de vente d'or contre de l'argent réel.

## Language

### Le Journal

**Journal**:
Les opérations du joueur qui font entrer ou sortir de l'argent pour un objet (achats, ventes, mises en vente, retours, fabrications) ; la somme par objet est son bilan, et le total reste l'argent réellement gagné ou perdu.
_Avoid_: ledger (à l'écrit), historique

**Fabrication**:
Un transfert de valeur, sans argent : les composants consommés cèdent leur valeur à l'objet fabriqué, qui la porte comme coût.
_Avoid_: craft (à l'écrit)

**Coût de revient**:
Ce qu'a coûté un objet, de la matière première jusqu'à lui : un intermédiaire (barres) ne fait que transmettre le sien et finit à zéro ; c'est l'objet final qui porte tout.

**Stock à coût connu**:
Les unités d'un objet dont le Journal sait ce qu'elles ont coûté (achetées ou fabriquées), au coût moyen ; une fabrication ou une vente y puise d'abord.

**Utilisé par nous**:
Un composant consommé au-delà du stock à coût connu (récolté, ramassé, reçu), compté à son prix d'achat du moment ; c'est ce que la récolte a rapporté sans être vendue.
_Avoid_: autoconsommation

**Tracé**:
Toutes les opérations d'un objet, dans l'ordre et sur tout son historique, avec son bilan et le nombre de mises en vente par vente.
_Avoid_: historique, timeline

### Le négoce à l'HV

**Achat-revente**:
Acheter à l'HV ce qui est en vente sous son cours habituel, pour le remettre en vente au cours.
_Avoid_: flip (Mécréant achète chez un marchand, pas à l'HV)

**Moment**:
Un jour de la semaine et une tranche horaire : les prix de l'HV ont leurs habitudes (plus cher en semaine, moins cher le week-end, selon l'heure).

**Cours habituel**:
La médiane des prix les plus bas d'un objet au même moment de la semaine, ou sur les 7 derniers jours quand ce moment manque de relevés.
_Avoid_: prix moyen, prix du marché

**Prix de revente**:
Le premier quartile des prix les plus bas au même moment : le marché est resté au-dessus trois fois sur quatre ; c'est le prix d'une mise en vente qui part.

**Séance**:
Une visite à l'HV : le bilan des ordres précédents, puis la liste des ordres calculés sur le scan du moment.

**Ordre**:
Un coup à jouer pendant une séance (acheter jusqu'à un prix et une quantité, mettre en vente à un prix, garder, baisser ou solder, envoyer de l'or au perso banque) ; il ne vaut que pour cette séance.
_Avoid_: move, conseil

**Lot**:
Les unités achetées à l'HV pour un ordre d'achat ; son résultat, ce que rapportent les ventes de cet objet qui suivent (dans l'ordre, jusqu'à sa quantité), moins l'achat et les dépôts. Seul le résultat d'un lot fait bouger la mise.

**Rendez-vous**:
Un moment à venir où un objet devrait être bon à acheter ou à vendre, annoncé en fin de séance ; indicatif, rien n'est programmé.

**Mise**:
L'or que les ordres peuvent engager, ce que le joueur peut se permettre de perdre : grandit de la moitié de chaque gain réalisé, baisse de chaque perte, jamais regonflée par le mis de côté.
_Avoid_: capital, fond de roulement

**Mis de côté**:
L'autre moitié de chaque gain réalisé, retirée du jeu pour de bon.
_Avoid_: réserve (le fond de roulement de Mécréant)

## Limites connues

- Le stock à coût connu fait la moyenne quand il mélange du récolté et de l'acheté, et dérive quand des objets partent par courrier ou par échange.
- Une fabrication sur commande (apports du client, paiement par échange) n'est pas suivie : ni l'échange ni l'or reçu n'entrent au Journal.
