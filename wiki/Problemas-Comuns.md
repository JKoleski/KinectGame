[English](Troubleshooting)

Estes são problemas que a documentação do projeto já descreve. Para detalhes
das pontes e do sensor, veja a
[wiki do utfpr_kinect](https://github.com/lucthesloth/utfpr_kinect/wiki).

## O projeto não carrega os autoloads

A pasta `addons/utfpr_kinect/` está vazia porque o submódulo não foi baixado.
Rode isto dentro da pasta clonada:

```bash
git submodule update --init
```

Da próxima vez, clone com `git clone --recurse-submodules`.

## O Kinect está conectado, mas o jogo usa o mouse

1. Aperte `F1`. O painel da direita mostra o estado da ponte, o último erro e
   as últimas dez linhas que a ponte imprimiu.
2. Se a ponte disser que falta um runtime, instale o Kinect for Windows
   Runtime do seu sensor: 1.8 para o v1, 2.0 para o v2.
3. Se os dois runtimes estiverem instalados, remova um. Com os dois, o
   Gerenciador de Dispositivos pode mostrar o sensor funcionando enquanto o SDK
   diz que não há nada conectado.

## O cursor do mouse sumiu

Enquanto o Kinect vê as suas mãos, o mouse fica escondido e é ignorado. Mova
bem o mouse ou clique para retomar o controle.

## Uma mão baixa é ignorada

Uma mão abaixo de 10 por cento da sua altura calibrada conta como em repouso.
Levante a mão além de 16 por cento e o cursor volta. Se o seu alcance mudou,
aperte `F2` para calibrar de novo.

## O SimBridge não abre

O SimBridge já compilado precisa do runtime do .NET 7 ou mais recente. O
`dotnet run --project addons/utfpr_kinect/bridge/SimBridge` precisa do .NET
SDK.

## O jogo exportado não acha o Kinect

O Godot não exporta as pontes. Copie cada pasta
`addons/utfpr_kinect/bridge/prebuilt/<Nome>/` para `bridge/<Nome>/` ao lado do
executável. Veja [Exportar o Jogo](Exportar-o-Jogo).

## Os ajustes salvos sumiram

A pasta de salvamento segue o nome do projeto Godot, "City Power". Renomear o
projeto aponta `user://` para uma pasta nova e vazia.

## A calibração não fala

As instruções usam texto para fala quando não existe gravação. Numa máquina
sem voz instalada, o jogo considera cada fala como dita e segue em silêncio.
Adicione uma gravação em `assets/audio/narration/` para ter voz em qualquer
máquina.

## Aparece uma chave no lugar do texto

A chave não existe em nenhum arquivo de idioma. O jogo registra isso uma vez
no log e mostra a própria chave. Adicione a chave em `locales/en.json` e nos
outros arquivos. Veja [Idiomas](Idiomas).

## Um modelo aparece sem textura

O `.glb` saiu de perto do `Textures/colormap.png` do pacote dele. Coloque o
arquivo de volta numa pasta ao lado dessa pasta `Textures/`. Os modelos do
Nature Kit são a exceção: eles não têm textura mesmo.

## Aparece um aviso de "scene missing"

O `SceneManager` não achou um arquivo de cena. O aviso mostra o caminho que
ele tentou. Recupere esse arquivo.

## O script de testes diz que não achou o Godot

Coloque em `GODOT` o executável de console do Godot 4.7, ou passe `-Godot`
para o `tests/run_tests.ps1`. Nesse caso o script sai com código 2.

## O `test_bridge_integration.gd` falha

Ele precisa do SimBridge rodando antes de começar. Por isso os scripts de
testes pulam essa suíte.

## A sala diz "levante a mão" com `stand_still`

É uma limitação conhecida. O modo de entrada `stand_still` aceita um jogador
que estica a mão para a frente, mas o aviso ainda não diz isso.
