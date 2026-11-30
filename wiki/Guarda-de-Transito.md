[English](Traffic-Conductor)

## O objetivo

Você comanda os semáforos de uma cidade que não para de crescer. Não há limite
de tempo. O turno acaba quando o congestionamento, ou a paciência dos pedestres,
sai do controle e fica assim. Quanto mais tempo você aguenta, mais vale cada
veículo.

Só uma rua fica verde em cada cruzamento. Quando você troca, a rua verde fica
amarela, depois as duas ficam vermelhas até o cruzamento esvaziar, e então a
outra rua fica verde.

## Controles

- Segure a mão parada, ou o mouse, sobre um semáforo para abrir o sinal da rua
  dele. Cada semáforo fica ao lado da rua que comanda: o da rua da esquerda para
  a direita acima do braço esquerdo, o da rua de cima para baixo junto ao braço
  de baixo. O semáforo que já está verde não é um alvo.
- Com **Um semáforo grande** ligado (Ajustes, Opções por jogo), cada cruzamento
  tem um semáforo no meio. As luzes da esquerda e da direita mostram a rua da
  esquerda para a direita, e as de cima e de baixo mostram a rua de cima para
  baixo. Segure para trocar de rua. Tire a mão antes de trocar de novo.
- Teclas, no cruzamento mais perto da mão ou do mouse: Esquerda ou Direita para
  a rua da esquerda para a direita, Cima ou Baixo para a rua de cima para baixo,
  Espaço para trocar.
- Com o Kinect v2, feche a mão sobre um semáforo para escolher na hora. Com o
  mouse, clique nele.

A rua mostra a mesma coisa. Setas correm pela rua que está verde, e uma barra
grossa fica atravessada na rua que não está. Cada luz do semáforo grande tem uma
marca além da cor: seta para seguir, ponto para o amarelo, barra para parar.

## Pontos

Um veículo pontua uma vez, ao sair do último cruzamento da sua rua. Um pedestre
pontua ao chegar do outro lado.

| | Pontos |
| --- | --- |
| Carro | 5 |
| Polícia, bombeiros, ambulância | 15 |
| Caminhão, caminhão de lixo, caminhão de entrega, ônibus | 20 |
| Pedestre | 5 |

Os pontos são multiplicados pelo tempo que você aguentou. O multiplicador começa
em x1,0 e sobe 0,5 a cada 30 segundos, até x5,0. A tela não mostra esse valor.

## Como o turno acaba

O número sobre um cruzamento é quantos veículos estão esperando ali, contando os
que estão na fila fora da tela.

- **Congestionamento.** Quando um cruzamento chega ao limite de fila, começa uma
  contagem regressiva. Se ela chegar ao fim, o turno acaba. Ela volta quando a
  fila fica abaixo do limite.
- **Pedestres.** Um pedestre esperando na calçada perde a paciência, e a barra
  sobre ele mostra quanto resta. Em zero, ele fica irritado. Pedestres irritados
  demais em um cruzamento começam outra contagem regressiva.

## Pedestres e trens

Os pedestres atravessam uma rua enquanto ela está vermelha, então quem está na
faixa da rua da esquerda para a direita precisa que a rua de cima para baixo
fique verde. Ninguém começa a atravessar depois que você pede uma troca, e o novo
verde espera quem ainda está na faixa.

Nenhum veículo para em cima de uma faixa, de um cruzamento ou de um trilho. O
veículo espera na linha de parada, mesmo no verde, se a fila à frente puder
deixá-lo parado ali.

Os trens passam de norte a sul e cortam todas as ruas da esquerda para a direita.
Cada cancela fecha depois do último veículo, o trem passa e o trânsito espera.
Nada que você faça abre a cancela antes da hora, então se prepare para a fila que
fica. A partir de 9 segundos antes do trem, um veículo só entra no cruzamento se
couber antes do trilho.

## Novos cruzamentos

No Normal e no Difícil o mapa cresce de um cruzamento para 2, 4 e depois 6. Uma
rua nova cresce pelo mapa, o cruzamento fica em obra por pelo menos 4 segundos,
com cones em volta, e então os semáforos sobem e o trânsito começa a usá-lo. Ele
abre quando nenhuma fila está parada na obra, verde para a rua que já tinha
trânsito. Uma fileira nova traz um cruzamento por coluna,
porque toda rua encontra as outras em um cruzamento.

## Dificuldade

| | Fácil | Normal | Difícil |
| --- | --- | --- | --- |
| Cruzamentos | 1 | até 6 | até 6 |
| Um novo cruzamento a cada | nunca | 70 s | 55 s |
| Pedestres | não | sim | sim |
| Trens | não | não | a cada 26 a 42 s por trilho |
| Segundos entre veículos em uma pista | 11, caindo para 3,6 em 300 s | 9,5, caindo para 3,4 em 280 s | 8, caindo para 3 em 240 s |
| Limite de fila | 12 | 12 | 12 |
| Tempo permitido acima do limite | 20 s | 18 s | 16 s |
| Paciência de um pedestre | | 40 s | 32 s |
| Pedestres irritados permitidos | | 3 | 3 |
| Tempo permitido nesse limite | | 15 s | 12 s |
| Amarelo | 2 s | 1,6 s | 1,4 s |
| Todos vermelhos, no mínimo | 1 s | 0,8 s | 0,7 s |
| Verde mais curto | 2 s | 1,5 s | 1,2 s |

Todos esses números são constantes em `minigames/traffic/traffic_config.gd`.

## Jogando juntos

O mapa começa com pelo menos um cruzamento por jogador sentado, arredondado para
uma grade completa. Qualquer jogador pode trocar qualquer semáforo.

Regras: `minigames/traffic/traffic_rules.gd`, testadas por
`tests/test_traffic.gd`.
