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
Une tranche horaire (et, une fois établi sur 6 semaines, un jour de la semaine) : les prix de l'HV ont leurs habitudes. Le cycle de l'heure est celui de tout le marché (profil commun par palier de prix : le moins cher le soir et la nuit, quand l'offre s'empile ; le plus cher en fin de matinée et début d'après-midi) ; objet par objet, quelques jours de relevés ne donnent que du bruit.

**Cours habituel**:
Le niveau d'un objet ramené au moment présent : médiane de ses prix les plus bas sur les 72 dernières heures (moments retirés), corrigée de la moitié de sa propre pente sur 7 jours (bornée à ±10 %). Une mémoire courte : en déflation, une médiane sur 7 jours prend la baisse pour une affaire.
_Avoid_: prix moyen, prix du marché

**Prix de revente**:
Le premier quartile des prix les plus bas des 7 jours, avancé le long de la pente de l'objet, au meilleur moment des 3 jours à venir : le marché devrait rester au-dessus trois fois sur quatre ; c'est le prix d'une mise en vente qui part.

**Afflux d'offre**:
La quantité en vente d'un objet à 1,5 fois ou plus sa médiane des 72 h : du stock bon marché qui s'empile, signe d'un changement de niveau plutôt que d'une pression passagère ; on n'achète pas. À l'inverse, un creux dont le stock bon marché part est le meilleur achat. Une crue qui ne redescend pas ; toute crue n'est pas un afflux.

**Offre**:
La quantité d'un objet en vente à l'HV par les autres (nos annonces retirées). C'est elle qui fait le prix et la chance de vente : on lit le moment de poser sur l'offre, pas sur le prix.
_Avoid_: stock (le stock, c'est le nôtre)

**Creux** / **Pic**:
Le prix au plus bas / au plus haut. Un creux : le prix le plus bas tombe nettement sous son niveau (≤ 85 % de la médiane des 72 h) ; le moment d'acheter, et jamais celui de couper un lot. Le pic tombe à l'étiage.

**Carte des prix**:
Le moins cher d'un objet heure par heure sur 7 jours, dessiné comme un agenda (un jour par colonne), coloré face à son habitude : la médiane de ces 7 jours. Elle répond à l'acheteur : acheter maintenant, ou attendre. C'est l'écart du prix à son habitude qui le dit, pas l'heure.
_Avoid_: heatmap (à l'écrit)

**Étiage** / **Crue**:
L'offre d'un objet à son plus bas / à son plus haut de la journée. À l'étiage le prix est au pic : le moment de poser ; à la crue (le soir, quand l'offre s'empile), le moment d'acheter, pas de poser. L'étiage habituel : la médiane des minima quotidiens de l'offre sur 7 jours, avec l'heure où il tombe le plus souvent.
_Avoid_: creux de l'offre, creux du stock (creux, c'est le prix)

**Séance**:
Une visite du perso de négoce à l'HV : elle commence à l'ouverture de l'HV quand la précédente a plus de 4 h ; deux ouvertures rapprochées font la même séance. Le jeu y montre le bilan des lots, puis les ordres qu'il tire du barème et du moins cher en vente à cet instant.

**Ordre**:
Un coup à jouer pendant une séance (acheter jusqu'à un prix et une quantité, mettre en vente au-dessus d'un plancher, garder, baisser ou solder, envoyer de l'or au perso banque) ; il n'existe que tant que le jeu l'affiche : rien n'est retenu d'avance, cliquer c'est retenir.
_Avoid_: move, conseil

**Perso de négoce**:
Le perso, choisi par le joueur, qui tient la mise et les lots et fait toutes les ventes à l'HV (aujourd'hui Durgan) ; le Journal tourne sur tous les persos, le mode marchand seulement sur lui.

**Mode marchand**:
Ce que le Négoce montre seulement sur le perso de négoce : à l'HV, l'onglet Vendre (les lots en cours, puis ce qu'on a hors lot, mêmes colonnes) et l'onglet Acheter (les ordres d'achat du barème, puis la réserve, puis la Surveillance), un bouton par ligne qui la joue en un clic. Hors perso de négoce, l'onglet Acheter ne montre que la Surveillance.
_Avoid_: mode trader, mode acheteur

**Plancher**:
Le prix sous lequel une mise en vente ne vend pas : pour un lot, sa revente, sauf quand la séance en fixe un autre (solder, remettre au niveau du jour), pour cette séance seulement ; pour le reste, fixé par la séance, qui décide seule de vendre ou non : la mise en vente se fait à l'HV, au moment du clic, au moins cher en vente (aligné, ou 1 pc dessous pour ce qui se vend à l'unité), sans jamais descendre sous le plancher ; un marché plus bas que lui, et l'annonce est posée au plancher, au-dessus du moins cher (c'est le cas voulu d'une mise en vente à la revente).
_Avoid_: prix minimum, prix de vente

**Plafond**:
Le prix au-dessus duquel une mise en vente ne s'aligne plus sur le moins cher : trois fois le haut des prix auxquels l'objet s'est réellement vendu sur les 72 dernières heures (9 unités vendues sur 10 l'ont été au plus à ce haut), calculé hors du jeu (Bourselourde) et lu en jeu au `/reload` ; sans assez de ventes connues, trois fois le plancher. Un filtre des aberrations, pas un prix conseillé : un vide laissé par nos achats peut se vendre bien au-dessus du marché habituel. Un moins cher au-dessus (le vide laissé par nos achats, une annonce isolée hors marché) et l'annonce est posée au plafond ; une vraie hausse a du débit, donc garde un plafond haut. Jamais sous le plancher.
_Avoid_: prix max (c'est l'achat)

**Prix max**:
Le prix à l'unité au-dessus duquel un ordre d'achat n'achète pas, donné par le barème avec la revente visée, et figé dans le lot au premier achat : à l'HV, chaque clic achète au moins cher en vente, jamais au-dessus.
_Avoid_: prix limite, prix d'achat

**Barème**:
Pour chaque marchandise, ce que le marché dit sur des jours et qui vaut pour tous les joueurs : prix max, revente visée, plafond, débit, étiage et crue, et les drapeaux (correctif, à l'unité, famille). Il bouge lentement et vieillit bien ; c'est le jeu qui le confronte au moins cher en vente, au moment même, pour reconnaître une affaire. Il ne sait rien d'un joueur : ni mise, ni lots, ni sacs.
_Avoid_: candidats (une liste d'affaires est périmée avant d'arriver), règles

**Réserve**:
Les candidats suivants d'une séance, jusqu'à 5, que la mise (ou la famille, ou la place) ne couvre pas encore : montrés grisés sous les ordres, recherchés d'avance, jamais achetés. Ce qui est en vente se lit sur la recherche de la séance plutôt que sur le scan de l'ouverture : un ordre dont l'annonce est partie sort et libère la mise, et le premier de la réserve monte.
_Avoid_: liste d'attente

**Lot**:
Les unités d'un objet achetées à l'HV pour l'ordre d'achat d'une séance : un objet et une séance font un lot, chaque achat confirmé en jeu le fait grossir, jusqu'à la quantité de l'ordre (celle affichée au premier clic, figée comme le prix max : le scan, aveugle à nos achats, ne la fait pas remonter), et il garde la revente que l'ordre a fixée : jamais vendues au-dessous. Les données du jeu font foi : un clic dont l'achat ne passe pas n'en fait pas partie. Ce qu'on en pose à l'HV part en annonces, chacune rattachée à son lot (le plus ancien d'abord) : la vente d'une annonce consomme son lot, pas un autre ; une vente au marchand ou ce qui en est repris consomme ce qui n'est pas en annonce, le plus ancien lot d'abord ; tout parti, il est fermé. Son résultat : ce que rapportent ces ventes, moins l'achat et les dépôts. Seuls le résultat d'un lot et les apports font bouger la mise.

**Repris**:
Des unités d'un lot envoyées par courrier à un autre de mes persos (pour ses métiers) : elles sortent du lot comme vendues, au moins cher du moment net de la part de l'HV, payées sur le mis de côté. C'est l'envoi qui le dit, pas une décision à part.
_Avoid_: gardé, autoconsommation

**Lots en cours**:
Ce que le mode marchand montre des lots pas encore tout vendus : pour chacun, ce qui reste à vendre, sa revente et son conseil (vendre, mettre en vente à la revente, garder, solder, au marchand), tiré en jeu du barème et du moins cher, et un bouton qui le joue pour ce qui est dans les sacs ; garder et au marchand s'écrivent sur le bouton, sans clic.

**Annonce**:
Une mise en vente à l'HV : une quantité d'un objet, à un prix, posée à un instant ; elle a sa propre place dans la file, donc sa propre attente. Ce qu'on a d'un objet, c'est ses annonces en cours plus ce qui reste dans les sacs, quelle qu'en soit l'origine (lot, fabrication, récolte). Le jeu lui donne un identifiant : elle est rattachée à son lot à la pose et suivie jusqu'à son sort (vendue, en une ou plusieurs fois, ou revenue).

**À lire au courrier**:
Les unités d'une annonce qui n'est plus à l'HV et dont la boîte aux lettres n'a pas encore dit le sort (vendues ou revenues) : ni à vendre, ni perdues. Le Négoce ne suppose pas, il attend la boîte.
_Avoid_: fantôme, disparu

**Place**:
Les cases de sac du perso de négoce où poser du stock : c'est elle qui borne une séance, puisque tout achat et toute mise en vente passent par les sacs. La banque n'en fait pas partie : un tampon pour ce qui est déjà acheté et attend son heure, jamais une raison d'acheter.
_Avoid_: stockage, inventaire

**Encombrement**:
Les cases de sac qu'occupe ce qui reste d'un lot hors annonces : une par pile, une par unité pour ce qui ne s'empile pas. Ce qui est en vente à l'HV n'encombre pas.

**Rendement de la place**:
Ce qu'un ordre d'achat devrait rapporter par case et par jour : son gain attendu, divisé par son encombrement et par le temps qu'il met à s'écouler. Quand la place manque, c'est lui qui classe les candidats : la séance guide vers ce qui encombre peu ou rend vite sa place, plutôt que d'acheter moins.

**Devant nous**:
Pour une annonce, les unités de l'objet qu'un acheteur prendra avant les siennes : toutes les moins chères, et, au même prix, celles posées après elle (à prix égal, la plus récente part la première ; c'est ce que gagne une remise en vente, et une annonce neuve passe aussi devant nos anciennes).
_Avoid_: pile, file d'attente

**Dépassée**:
Une annonce dont quelqu'un d'autre est moins cher : un drapeau, pas une mesure ; ce qu'il coûte se lit dans devant nous et l'attente.
_Avoid_: undercut, sous-cotée

**Débit**:
Les unités d'un objet achetées par heure ; les annonces retirées puis reposées ne sont pas des ventes.
_Avoid_: ventes par jour (le chiffre de forever-ah, gonflé par les reposées)

**Attente**:
Le temps avant que la première unité d'une annonce parte : devant elle, divisé par le débit.

**Écoulement**:
Le temps avant que la dernière unité d'une annonce parte : devant elle plus ses unités, divisé par le débit ; celui d'un objet est celui de sa dernière annonce.

**Chance de vente**:
Pour une annonce et un instant à venir, la probabilité que ses unités soient parties avant cet instant (la première, puis la dernière) ; elle tient compte du débit qui change d'heure en heure, de ceux qui se placent devant entre-temps et de notre prix face à son niveau des 72 h. Pour ce qui reste dans les sacs, c'est celle d'une annonce posée maintenant au prix que choisirait le mode marchand. L'attente et l'écoulement disent le temps que prendrait la file si personne ne passait devant ; une échéance (la prochaine visite, la fin de l'annonce) se lit dessus, elle ne se choisit pas d'avance.
_Avoid_: probabilité de vente

**Échéance**:
La fin d'une annonce (2, 8 ou 24 h après sa pose) : au-delà, elle revient et son dépôt est perdu. C'est à elle qu'on lit la chance de vente pour choisir un prix ; partir plus vite avant elle ne rapporte rien, l'or n'étant pas attendu avant.

**Rejeu**:
Refaire une estimation à un instant passé avec seulement ce qu'on savait alors, puis la comparer à ce qui est arrivé ; une chance de vente annoncée à 70 % doit se réaliser à peu près 7 fois sur 10. C'est ainsi qu'on juge une estimation, objets à l'unité compris, plutôt que de la déclarer bonne ou du bruit d'avance.
_Avoid_: backtest

**Rendez-vous**:
Un moment à venir où un objet devrait être bon à acheter ou à vendre, annoncé en fin de séance quand il s'écarte d'au moins 10 % de son niveau ; indicatif, rien n'est programmé, et le gain réel est plutôt la moitié de l'écart annoncé.

**Correctif**:
Un changement du jeu annoncé par Blizzard (hotfix, ajustement) qui déplace le niveau de certains objets : recette, butin, caisse, quête, durée d'un consommable. Il a une heure, celle du post de Blizzard, et un sens par objet, à la baisse ou à la hausse. Ce n'est pas un creux : rien ne ramène l'objet à son niveau d'avant.
_Avoid_: patch (un patch du client change le jeu, pas forcément les prix), nerf

**Coupure**:
L'heure du dernier correctif qui a touché un objet : son historique d'avant est ignoré (cours habituel, niveau, candidats), et un lot touché se juge au nouveau niveau, sans attendre les 72 h.

**Famille**:
Les objets dont les prix bougent ensemble : même classe, même sous-classe, même tranche de 10 niveaux. Une famille n'engage jamais plus de 40 % de la mise, lots en cours compris.

**Solder**:
Vendre un lot au prix du moins cher sans attendre la revente : quand il est revenu 3 fois (1 fois pour ce qui se vend à l'unité), ou quand, passé 72 h, son stock dépasse une journée de ventes à notre part de la tête de file. Jamais au creux avant 72 h. Sauf pour la place : quand la séance n'a plus de cases où acheter, elle propose de solder les lots au plus mauvais rendement de la place, même avant 72 h, jusqu'à retrouver de quoi acheter ; garder n'est gratuit que tant que les sacs ne sont pas pleins.

**Mise**:
L'or que les ordres peuvent engager, ce que le joueur peut se permettre de perdre : grandit de la moitié de chaque gain réalisé, baisse de chaque perte ; regonflée par le mis de côté seulement par un apport.
_Avoid_: capital, fond de roulement

**Apport**:
De l'or que le joueur fait passer du mis de côté (encore sur le perso de négoce) à la mise, pour acheter plus de lots : sa décision, par `/negoce apport N` (négatif : l'inverse), noté au Journal et rejoué comme les autres opérations. Une vente hors lot du perso de négoce (à l'HV ou au marchand : une fabrication, une récolte, ce qu'aucun lot ouvert ne consomme) est aussi un apport, aussitôt : son produit net (moins la part de l'HV et le dépôt perdu, comme pour un lot) ; vendue en partie par des lots, seule la part hors lot, au prorata des unités. Les ventes des autres persos ne touchent pas la mise. Pas un gain : la mise de départ plus les apports, c'est ce que la mise doit au joueur.

**Arrêté**:
L'état de la mise à un instant passé : mise, mis de côté, or déjà envoyé et lots encore ouverts. Le Journal ne gardant que ses dernières opérations, celles qu'il oublie y sont d'abord reportées ; la mise d'aujourd'hui, c'est l'arrêté plus les opérations qui suivent, en jeu comme hors du jeu.
_Avoid_: snapshot, checkpoint

**Écart**:
Une différence entre ce que le Journal dit qu'un perso a (objets, or) et ce que le jeu montre. Le jeu a raison : l'écart ne reste pas, il devient un constat.

**Nature**:
La sorte d'une opération du Journal ; leur liste est finie, et chacune a sa règle : ce qu'elle fait aux objets, à l'or et aux lots. L'état d'un perso (ce qu'il a de chaque objet, son or) se recalcule en rejouant les opérations, et se vérifie contre le jeu.
_Avoid_: type, kind (à l'écrit)

**Constat**:
L'opération que le Négoce inscrit lui-même quand le jeu contredit le Journal : apparu, sorti, or en plus ou en moins. La dernière nature, celle de tout ce qu'on n'a pas vu (butin, récolte, objet utilisé ou détruit). Il ne crée jamais de valeur : ce qui apparaît entre à coût nul, hors lot ; ce qui sort d'un lot sans cause connue est une perte du lot. Un constat d'or sur le perso de négoce est un apport ou un retrait, jamais un résultat de lot. Son total par perso et par jour mesure la divergence : sur le perso de négoce il doit tendre vers zéro, et quand il monte il désigne la nature manquante ou la capture ratée.
_Avoid_: correction, ajustement, régularisation

**Resynchroniser**:
Prendre un arrêté neuf sur ce que le perso de négoce a vraiment, une seule fois : au passage au Journal vérifié, pour partir d'un état juste. Ensuite le constat tient le Journal d'accord avec le jeu, en continu ; on ne corrige jamais un lot à la main.

**Égalité de la mise**:
Ce qui est toujours vrai sur le perso de négoce, et se vérifie : son or (bourse et courrier) = la mise, moins ce que les lots ouverts ont coûté et pas encore rendu, plus le mis de côté pas encore envoyé. Tout or qui entre ou sort hors lot la respecte : une entrée est un apport ; une sortie prend sur le mis de côté en attente, puis sur la mise (un retrait).

**Mis de côté**:
L'autre moitié de chaque gain réalisé, retirée du jeu pour de bon. Un envoi d'or du perso de négoce à un de mes persos qui dépasse le mis de côté en attente (pas encore envoyé) est un retrait : l'excès baisse la mise, comme un apport négatif.
_Avoid_: réserve (le fond de roulement de Mécréant)

**Session**:
Une journée de négoce, de 17 h à 17 h le lendemain (heure de Paris) : les achats du soir et leurs ventes du lendemain y tombent ensemble. La session en cours part de la dernière coupure de 17 h, ou de la resynchronisation si elle est plus récente.
_Avoid_: séance (une visite à l'HV), journée

**Réalisé**:
Ce qu'une session a gagné, compté seulement à la vente : pour chaque vente, le net reçu (après la part de l'HV, sans le dépôt rendu) moins le coût moyen des unités vendues ; moins les dépôts perdus des annonces revenues. Le dépôt d'une annonce vendue ne compte pas : payé à la pose, rendu à la vente. C'est le chiffre « gagné aujourd'hui » du jeu (décidé le 13/12, Negoce#142 ; la marge brute d'un commerçant).
_Avoid_: bourse (l'or entré moins l'or sorti, achats compris), bilan

**Latent**:
Ce que vaut le stock au cours du moment (plafonné à la revente, moins la part de l'HV) moins ce qu'il a coûté : un gain ou une perte pas encore vendus ; un objet sans cours connu n'y compte pas. Montré à côté du réalisé, jamais mélangé avec lui, et une perte latente reste visible (on décide sur ce que vaut le stock, jamais sur le prix payé). Réalisé + variation du latent = la marche du bilan du tableau de bord de l'atelier.
_Avoid_: virtuel

### La Surveillance

**Surveillance**:
Les objets que le joueur veut pour lui (équipement, composants), chacun pour un perso et en une quantité : ceux ajoutés à la main et ce qui reste à acheter pour les projets de Composants pas finis (leurs Besoins), chaque ligne disant d'où elle vient (dans sa bulle). Une seule pour le compte, dans l'onglet Acheter à l'HV sur tous les persos, sous les ordres et la réserve du perso de négoce ; rien à voir avec l'achat-revente.
_Avoid_: watchlist, sniper, liste de souhaits

**Seuil**:
Le prix sous lequel un objet de la Surveillance alerte : le premier quartile des prix les plus bas des 7 jours, ou le prix que le joueur a fixé sur la ligne. N'empêche jamais d'acheter.
_Avoid_: prix max (l'ordre d'achat), plancher (la vente)

**Alerte**:
Un objet de la Surveillance mis en vente sous son seuil, ou mis en vente tout court quand il n'a pas assez d'historique ; annoncée une fois par annonce, sur le bureau du PC et dans l'onglet.

**Achat pour soi**:
Un achat fait depuis la Surveillance : il entre au Journal (donc au stock à coût connu), mais ne fait jamais de lot ; toujours montré à part des lots. Payé par un autre perso, il ne touche à rien ; payé par le perso de négoce, c'est de l'or qui sort hors lot : pris sur le mis de côté en attente, puis sur la mise (égalité de la mise). Pour un autre perso, il part au courrier.

## Limites connues

- Le stock à coût connu fait la moyenne quand il mélange du récolté et de l'acheté, et dérive quand des objets partent par courrier ou par échange.
- Une fabrication sur commande (apports du client, paiement par échange) n'est pas suivie : ni l'échange ni l'or reçu n'entrent au Journal.
