[English](Plant-the-City)

## O objetivo

Cada rodada constrói uma cidade nova, com contorno, ruas, linhas de trem e bairros
próprios: centro, indústria e subúrbio. Cada bairro tem duas metas: quadrados frescos suficientes e energia solar suficiente. O
medidor de felicidade no alto da tela mostra a cidade inteira. Ele enche conforme os bairros
chegam às metas e fica cheio quando todos chegam às duas, o que termina a rodada.

No mapa, um quadrado quente demais mostra um emote de suor ou de raiva, e uma lâmpada
fica sobre o bairro que ainda precisa de energia. Uma carinha feliz fica sobre o bairro pronto.

O estoque de árvores e painéis é limitado, então gastar demais num bairro deixa outro
sem nada. Passar da meta não rende nada.

O que você coloca depende do quadrado:

| Quadrado | Recebe | O que faz |
| --- | --- | --- |
| Terreno aberto | árvores | Esfria o quadrado e os quadrados ao redor, inclusive do outro lado da rua ou no bairro vizinho, mas não do outro lado de uma linha de trem |
| Telhado | painéis solares | Soma a produção do telhado ao bairro e esfria só esse telhado |
| Rua | nada | |
| Linha de trem | nada | Barra o frescor das árvores, então os quadrados do outro lado continuam quentes |
| Floresta | nada | Morros, pedras e árvores depois dos limites da cidade. Não contam para nenhuma meta |

Telhados maiores geram mais energia. Ao passar a mão, o jogo mostra "+1", "+2" ou "+3".
Sobre um terreno aberto, ele contorna de verde cada quadrado que uma árvore deixaria
fresco.

## Controles

- Segure a mão parada sobre um quadrado pelo seu tempo para selecionar e o item é
  colocado. Isso funciona com qualquer sensor e com o mouse.
- Com o Kinect v2, feche a mão sobre um quadrado para colocar na hora. Com o mouse,
  clique. O painel de início só mostra essa linha quando o seu sensor consegue ler a
  mão aberta e fechada.
- Segure a mão sobre **Desfazer** para devolver o último item ao estoque. Cada uso gasta
  uma das poucas vezes disponíveis, e cada vez que você segura desfaz um item só.
- Quando não há mais nada para colocar, aparece **Terminar**. Você ainda pode desfazer
  para mudar algo de lugar.

Dá para jogar com uma mão ou com as duas. Cada quadrado recebe um item só.

## Pontuação

A sua pontuação é o progresso do bairro mais fraco, em porcentagem. A cidade só é tão
equilibrada quanto a sua pior parte. A rodada termina quando todos os bairros chegam às
metas, quando você escolhe Terminar, quando o relógio zera, ou quando não há mais nada
para colocar nem para desfazer.

- 3 estrelas por equilibrar a cidade em até 2 minutos e 30 segundos. No Fácil, equilibrar
  a qualquer momento vale 3 estrelas.
- 2 estrelas por equilibrar depois disso, ou por terminar com o bairro mais fraco em pelo
  menos três quartos.
- 1 estrela nos outros casos.

## Dificuldade

| | Fácil | Normal | Difícil |
| --- | --- | --- | --- |
| Mapa | 10 por 7 | 12 por 8 | 14 por 8 |
| Bairros | 3 | 3 | 4 |
| Linhas de trem | 1 | 2 | 2 |
| Quadrados a esfriar em cada bairro | 55 por cento | 65 por cento | 70 por cento |
| Produção a instalar em cada bairro | 35 por cento | 45 por cento | 50 por cento |
| Estoque além do plano do gerador | 50 por cento | 15 por cento | 5 por cento |
| Desfazer | 5 | 3 | 2 |
| Tempo | sem limite | 4 min | 3 min 30 s |
| Frescor das árvores | mais forte | normal | mais fraco |
| Ondas de calor | não | não | sim |

A cidade ocupa cerca de três quartos do mapa, e a floresta ocupa o resto. Toda linha de
trem passa por dentro da cidade, com cidade dos dois lados em pelo menos três quadrados.

O gerador monta o próprio plano vencedor para cada cidade e calcula o estoque a partir
dele, então toda cidade pode ser vencida.

No Difícil, uma onda de calor começa aos 30 segundos e depois a cada 35 segundos. O jogo
mostra "Onda de calor chegando" e contorna a área 6 segundos antes. Durante 12 segundos, a
onda esquenta os quadrados abertos numa área de até 3 por 3 quadrados. Os quadrados com
item continuam frescos. O calor extra some quando a onda acaba, então ela pode atrasar a
vitória, mas não gasta estoque. Durante o aviso, o contorno pulsa uma vez por segundo, bem
abaixo do limite de piscadas. A Tela mais calma deixa o contorno parado.

## A vida na cidade

Carros, pessoas e trens circulam pela cidade. Ruas e linhas de trem seguem além da borda
do mapa, e os carros entram e saem por elas. Os carros param na passagem de nível
enquanto o trem passa. Quando um bairro chega às metas, as pessoas por perto comemoram
e mais gente sai para a rua. A Tela mais calma deixa todos parados.

## Jogar juntos

Todos os jogadores da sala colocam itens na mesma cidade, cada um com o próprio cursor. O
estoque e os desfazeres são compartilhados.

Regras no código: `minigames/plant_city/plant_city_rules.gd`, testado por
`tests/test_plant_city.gd`.
