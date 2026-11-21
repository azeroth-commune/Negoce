# Négoce — exploration privée du négoce

Acheter, fabriquer, revendre, et juger après coup ce qui a rapporté.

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

## Limites connues

- Le stock à coût connu fait la moyenne quand il mélange du récolté et de l'acheté, et dérive quand des objets partent par courrier ou par échange.
- Une fabrication sur commande (apports du client, paiement par échange) n'est pas suivie : ni l'échange ni l'or reçu n'entrent au Journal.
