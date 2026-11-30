[English](Sort-It)

## O objetivo

O lixo chega numa esteira na parte de cima da tela. Coloque cada item na
lixeira da cor certa, na parte de baixo. Toda lixeira e todo item têm o nome
escrito, então as cores ajudam, mas nunca são a única pista.

As cores das lixeiras seguem a Resolução CONAMA 275/2001:

| Lixeira | Cor | Itens |
| --- | --- | --- |
| Papel | azul | Jornal, Caixa de entrega, Folha amassada, Caderno velho, Saco de pão, Saco de compras, Rolo higiênico, Caixa de batata frita, Caixa de ovo, Caixa de leite, Caixinha de suco, Caixa de pizza limpa |
| Plástico | vermelha | Garrafa de água, Pote de iogurte, Frasco de detergente, Copo descartável, Frasco de ketchup, Frasco de mostarda, Frasco de xampu, Pote de margarina, Copo de milk-shake, Sacola, Caixa de isopor, Tampinha de refrigerante |
| Vidro | verde | Garrafa de suco, Pote de azeitona, Garrafa de cerveja, Pote de geleia, Garrafa de vinho, Garrafa de refri, Garrafa de azeite, Pote de conserva, Frasco de perfume |
| Metal | amarela | Latinha, Lata de conserva, Lata de tomate, Latinha amassada, Lata de atum, Marmita, Garfo velho, Colher velha, Faca velha, Tampa de pote, Bolinha prateada, Tampinha de cerveja, Frigideira velha, Panela velha |
| Lixo orgânico | marrom | Banana velha, Casca de banana, Resto de maçã, Miolo de maçã, Pão velho, Cenoura velha, Limão espremido, Resto de pizza, Sanduíche velho, Hambúrguer velho, Morango velho, Casca de ovo, Espinha de peixe, Resto de pera, Rodela de tomate, Espiga de milho, Brócolis velho, Queijo mofado, Croissant velho, Casca de coco, Saquinho de chá, Abacate velho, Resto de cebola, Concha de mexilhão, Ossos de costela |
| Reciclável | branca, só no Fácil | tudo o que não é lixo orgânico |

## Controles

Segurar a mão funciona com qualquer sensor e com o mouse:

1. Segure a mão parada sobre um item para pegar. O item acompanha a sua mão.
2. Leve o item até uma lixeira e segure a mão parada de novo para soltar.

Com o Kinect v2 ou o mouse, você também pode agarrar, sem precisar segurar
parado. Mantenha a mão fechada sobre um item por 0,2 segundo, leve até a
lixeira e abra a mão em cima dela. Com o mouse, aperte o
botão esquerdo sobre o item e solte em cima da lixeira. O painel de início só
mostra a linha de agarrar quando o seu sensor consegue ler a mão aberta e
fechada.

Um item que você carrega por 8 segundos sem nenhuma lixeira embaixo volta
para a esteira.

## Pontuação

- Um item na lixeira certa de primeira vale 10 pontos. Depois de um erro,
  vale 5.
- Acertos seguidos formam uma sequência. Cada acerto depois do primeiro da
  sequência vale mais 5 pontos, até 20 a mais.
- A lixeira errada tira o dobro dos pontos do item. O item volta, a lixeira
  certa brilha por 1,6 segundo e a sequência recomeça. No Difícil, a rodada termina.
- Depois de 2 erros no Fácil, ou 3 no Normal, o item vai sozinho para a
  lixeira certa, sem pontos.
- Todos os pontos ganhos e perdidos usam o multiplicador da dificuldade. A pontuação nunca fica abaixo de 0.

O painel de fim mostra a sua pontuação, quantos itens você separou e quantos acertou de primeira. Estrelas:

- 1 estrela por jogar.
- 2 estrelas quando pelo menos 60 por cento foram para a lixeira certa de
  primeira.
- 3 estrelas com 85 por cento ou mais. As estrelas contam pelo menos 10 itens.

## Dificuldade

| | Fácil | Normal | Difícil |
| --- | --- | --- | --- |
| Lixeiras | Reciclável, Lixo orgânico | Papel, Plástico, Vidro, Metal | Papel, Plástico, Vidro, Metal, Lixo orgânico |
| Espaço entre as lixeiras | um quinto da largura da tela | 1,5% da largura da tela | 1,5% da largura da tela |
| Pontos | x0,8 | x1 | x1,5 |
| Item na frente da esteira | espera até você separar | sai depois de 5 s | sai depois de 3 s |
| Item que sai da esteira | nunca acontece | tira o dobro dos pontos | termina a rodada |
| Lixeira errada | tira o dobro dos pontos | tira o dobro dos pontos | termina a rodada |
| A rodada termina | 8 itens ou mais na esteira por 12 s | depois de 3 min | no primeiro item perdido ou lixeira errada |
| Tempo entre itens, do início ao mais rápido | 6 s a 2,5 s em 4 min | 5 s a 2 s em 3 min | 4 s a 1,6 s em 2 min 30 s |

Os itens entram pela direita e fazem fila à esquerda. Eles chegam mais rápido quanto mais a rodada dura.

Segurar a mão sobre um item, ou fechar a mão nele, faz o item parar na esteira.

Todos os números estão em `minigames/sort_it/sort_it_config.gd`.

## Remover itens difíceis

O quadro Remover itens difíceis, em Configurações, tira estes itens do Separe o
lixo: Caixa de leite, Caixinha de suco, Caixa de isopor, Caixa de ovo, Caixa de
pizza limpa, Caixa de batata frita, Copo de milk-shake, Frasco de perfume, Bola
de papel-alumínio, Garrafa de refri, Tampinha de refrigerante, Tampinha de cerveja,
Frigideira velha, Panela velha e Faca velha. O material deles é escondido ou
discutível, a lixeira depende de estarem limpos, eles parecem outro material ou
as pessoas não pensam neles como lixo. A lista é `HARD_ITEMS` no arquivo de configuração.

## Qual lixeira

Os itens vão para onde costumam ir no Brasil, e cada cidade tem as suas regras.
O isopor é o caso mais claro: algumas cidades recolhem junto com o plástico, e
outras não reciclam.

## Jogar juntos

Cada jogador a mais faz os itens chegarem 35 por cento mais rápido. Qualquer
jogador pode pegar um item livre, e ninguém tira um item que outro jogador está
segurando.

Regras no código: `minigames/sort_it/sort_it_rules.gd`, testado por
`tests/test_sort_it.gd`.
