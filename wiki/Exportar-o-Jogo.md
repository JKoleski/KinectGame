[English](Exporting)

## O preset

O `export_presets.cfg` tem um único preset, "Windows Desktop":

- arquitetura x86_64
- saída `./City Power.exe` na raiz do projeto
- dados do jogo embutidos no executável, sem um `.pck` separado

O `.gitignore` já ignora `*.exe` e `*.pck` na raiz do projeto.

## Exporte

1. Instale os modelos de exportação do Godot da mesma versão do seu editor,
   em **Editor > Gerenciar Modelos de Exportação**.
2. Abra **Projeto > Exportar**.
3. Escolha "Windows Desktop" e exporte.

## Leve as pontes junto

O Godot não empacota nada dentro de `addons/utfpr_kinect/bridge/`, porque essa
pasta tem um `.gdignore`. Copie as pontes à mão. Para cada ponte que você
quiser distribuir, copie `addons/utfpr_kinect/bridge/prebuilt/<Nome>/` para
`bridge/<Nome>/` ao lado do executável:

```
City Power.exe
bridge/
  KinectV1Bridge/
  KinectV2Bridge/
  SimBridge/
```

O jogo exportado procura primeiro `bridge/<Nome>/<Nome>.exe`, depois
`bridge/<Nome>.exe`, depois `<Nome>.exe` ao lado do jogo.

## Deixe os testes do módulo de fora

Hoje o filtro de exclusão do preset está vazio, então os testes do módulo vão
dentro do jogo. Para tirar, adicione isto ao filtro de exclusão do preset:

```
addons/utfpr_kinect/tests/*
```

## O que a máquina do jogador precisa

- Para Kinect v1: .NET Framework 4.8 e o Kinect for Windows Runtime 1.8.
- Para Kinect v2: .NET Framework 4.8 e o Kinect for Windows Runtime 2.0.
- Para o SimBridge: o runtime do .NET 7 ou mais recente.

As pontes não incluem o `Microsoft.Kinect.dll`. Quem instala esse arquivo é o
runtime do Kinect, e a Microsoft só permite redistribuir o instalador do
runtime. Uma ponte de sensor aberta sem o runtime avisa qual runtime instalar
e fecha.

Deixe só um runtime do Kinect instalado numa máquina que roda uma ponte. Veja
[Problemas Comuns](Problemas-Comuns).

## Máquinas só com mouse

Numa máquina que só vai ser jogada com mouse, coloque `autostart` como false em
`user://bridge.cfg`, ou aperte `F10` no painel `F1` para o jogo parar de
iniciar a ponte ao abrir.

A estrutura da pasta das pontes, as opções de linha de comando e os passos para
recompilar estão na
[wiki do utfpr_kinect](https://github.com/lucthesloth/utfpr_kinect/wiki).
