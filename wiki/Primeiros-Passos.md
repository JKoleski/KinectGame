[English](Getting-Started)

Esta página põe o jogo para rodar a partir de um clone novo, com ou sem
Kinect.

## O que você precisa

- Godot 4.7.2 ou mais recente. O jogo usa só GDScript, então a versão padrão
  serve. Você não precisa da versão .NET do Godot.
- Para usar o sensor: Windows, .NET Framework 4.8 e o Kinect for Windows
  Runtime do seu sensor. É o 1.8 para o Kinect do Xbox 360 (v1) e o 2.0 para o
  Kinect do Xbox One (v2).
- Para rodar o SimBridge pelo código-fonte: o .NET SDK 7 ou mais recente. O
  SimBridge já compilado precisa só do runtime do .NET 7 ou mais recente.

O Kinect SDK só é necessário para recompilar uma ponte de sensor. O módulo já
traz as três pontes compiladas em `addons/utfpr_kinect/bridge/prebuilt/`.

## Clone com o submódulo

O código do Kinect é o submódulo `addons/utfpr_kinect/`. No `.gitmodules`, o
endereço é o caminho relativo `../utfpr_kinect`, que no GitHub aponta para
[lucthesloth/utfpr_kinect](https://github.com/lucthesloth/utfpr_kinect).

```bash
git clone --recurse-submodules https://github.com/lucthesloth/KinectGame.git
```

Se você clonou sem `--recurse-submodules`, rode isto dentro da pasta clonada:

```bash
git submodule update --init
```

Sem o submódulo, `addons/utfpr_kinect/` fica vazia e o Godot não consegue
carregar os autoloads `UTFKctAccessibilityManager` e `UTFKctInputManager`.

## Abra e rode

Abra a pasta no editor do Godot e aperte Play, ou rode pelo terminal:

```bash
godot --path .
```

Para conferir se o projeto importa sem erros de script:

```bash
godot --headless --path . --quit
```

## Primeira vez: calibração

Na primeira vez o jogo abre a calibração e depois a tela de jogos. Nas
próximas, vai direto para a tela de jogos, onde você escolhe um minijogo.

A calibração tem quatro etapas numeradas:

1. Leve a mão esquerda para a esquerda até onde for confortável.
2. Leve a mão direita para a direita.
3. Levante as duas mãos.
4. Abaixe as duas mãos.

Cada borda é lida pela mão que ela pede, então as duas mãos nunca se
confundem. Se uma das mãos não aparecer, a outra assume depois de alguns
segundos. Depois que você para numa borda, a etapa seguinte espera você mover
a mão daquela etapa em direção à nova borda. Assim, uma mão esquecida na borda
anterior não marca o próximo limite.

Aperte `Espaço` ou `Enter` para pular a calibração e usar os ajustes padrão.
Pular salva um perfil padrão, então quem joga com mouse só vê a calibração uma
vez. Aperte `F2` a qualquer momento para calibrar de novo.

## Jogue com o Kinect

Conecte o sensor e abra o jogo. O próprio jogo inicia o processo da ponte, lê
o que ela imprime e reinicia a ponte se ela parar. A variante padrão é `auto`:
ela tenta primeiro a ponte do v2 e, se essa fechar sem enviar nada, a próxima
tentativa usa a do v1.

Quando o sensor vê você, o cursor do mouse some. Mova bem o mouse ou clique
para retomar o controle.

## Jogue com o mouse

Sem Kinect, o adaptador de mouse e teclado assume. Segure o botão esquerdo e
arraste por cima de um alvo para cortar. Para apertar um botão, deixe o cursor
parado em cima dele ou clique.

Numa máquina que só usa mouse, pule a inicialização da ponte:

```bash
godot --path . -- --no-bridge
```

Para deixar isso fixo, coloque `autostart` como false em `user://bridge.cfg`.

## Teste sem sensor

O SimBridge envia um esqueleto simulado, sentado, pelo protocolo real. Deixe o
jogo iniciar ele:

```bash
godot --path . -- --bridge-variant=sim
```

Ou inicie você mesmo antes do jogo. O jogo adota uma ponte que já esteja
enviando dados.

```bash
dotnet run --project addons/utfpr_kinect/bridge/SimBridge -- --dev kinect_v1 --reach 0.10
```

`--dev kinect_v1` se anuncia como um Kinect v1, com o tremor mais forte dele.
`--reach 0.10` simula um jogador que move a mão uns dez centímetros. Outras
opções úteis são `--motion swipe`, `--motion dwell` e `--motion sweep`. Aperte
`Ctrl+C` para parar, e o jogo volta para o mouse na hora.

Para ver todas as opções:

```bash
dotnet run --project addons/utfpr_kinect/bridge/SimBridge -- --help
```

## Teclas de depuração

`F1` abre o painel de depuração da entrada. Ele mostra o adaptador ativo, se
quem controla é o Kinect ou o mouse, a posição do cursor e a área de
calibração atual. Com o painel aberto, as teclas de `F3` a `F11` iniciam, param
e configuram a ponte. A [wiki do utfpr_kinect](https://github.com/lucthesloth/utfpr_kinect/wiki)
lista cada tecla.

## Próximos passos

- [Como Jogar](Como-Jogar)
- [Acessibilidade e Ajustes](Acessibilidade-e-Ajustes)
- [Problemas Comuns](Problemas-Comuns)
