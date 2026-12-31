<p align="center">
  <img src="docs/icon.png" width="128" alt="Ícone do Eslaide">
</p>

<h1 align="center">Eslaide</h1>

<p align="center">
  Volume, brilho e luz do teclado nas bordas do trackpad do Mac.<br>
  <a href="https://github.com/carcaralivre/eslaide/releases/latest"><b>Baixar</b></a>
</p>

<p align="center">
  <img src="docs/gesture.gif" width="460" alt="Um dedo deslizando em cada borda do trackpad">
</p>

Deslize um dedo ao longo de uma borda do trackpad: para cima e para baixo nas laterais, para os lados em cima e embaixo. Por padrão:

- **Borda direita:** volume
- **Borda esquerda:** brilho da tela onde está o cursor, inclusive monitores externos
- **Borda de baixo:** luz do teclado
- **Borda de cima:** nada, por ficar perto demais do teclado

Cada passo dá uma vibração leve no trackpad, sem aviso na tela nem som. Brilho e luz do teclado pedem um deslize um pouco mais longo e reto que o volume, para não mudarem sem querer. Durante o deslize, o ponteiro fica parado. Se o dedo fizer uma curva ou um círculo, o Eslaide entende que você só está movendo o ponteiro: desfaz a mudança e solta o ponteiro.

<p align="center">
  <img src="docs/panel.png" width="340" alt="Painel do Eslaide na barra de menus">
  &nbsp;&nbsp;
  <img src="docs/settings.png" width="340" alt="Aba Ajustes do painel">
</p>

## O que dá para ajustar

- **O que cada borda faz:** volume, brilho, luz do teclado ou nada.
- **Largura da borda e sensibilidade:** quanto o dedo precisa andar para ir de 0 a 100%.
- **Vibração:** leve, média ou forte.

**Monitores externos:** o brilho é ajustado pelo próprio monitor (DDC), o mesmo protocolo dos botões dele. Se o monitor não aceitar, comum em HDMI e telas portáteis, a imagem é escurecida por software. Em Macs com Intel, é sempre por software.

**Magic Trackpad:** funciona junto com o trackpad do MacBook, com vibração no trackpad onde está o dedo. Pode conectar e desconectar com o app aberto.

**Atualização automática:** o app procura versões novas nas releases deste repositório e se atualiza sozinho. Antes de instalar, confere se a versão baixada está assinada pelo mesmo desenvolvedor e é mesmo a anunciada. O app precisa estar na pasta Aplicativos.

## Baixar e instalar

Pegue o `Eslaide.zip` na [última release](https://github.com/carcaralivre/eslaide/releases/latest), descompacte e arraste o Eslaide para Aplicativos. Requer macOS 13 ou mais novo.

O app é assinado, mas não é notarizado pela Apple. Na primeira vez o macOS vai bloquear a abertura. Para liberar, abra Ajustes do Sistema → Privacidade e Segurança e clique em **Abrir Mesmo Assim**. Ou rode:

```bash
xattr -dr com.apple.quarantine /Applications/Eslaide.app
```

Na primeira abertura, uma janela explica o gesto e pede a permissão de **Acessibilidade**. Ela é usada para segurar o ponteiro durante o deslize. Sem ela, o app ainda muda os níveis, mas cliques e rolagem durante o deslize não são bloqueados.

<p align="center">
  <img src="docs/welcome.png" width="400" alt="Janela de boas-vindas">
</p>

## Compilar

```bash
Scripts/build.sh
```

Gera `build/Eslaide.app`. Para instalar em `/Applications` e abrir:

```bash
Scripts/build.sh install
```

Requer Xcode e macOS 13 ou mais novo.

Para publicar uma versão nova, rode primeiro só com o número, envie a mudança do `Info.plist` ao GitHub e depois publique. As cópias instaladas se atualizam a partir dela:

```bash
Scripts/release.sh 1.5
```

```bash
Scripts/release.sh 1.5 publish
```

A publicação para se a versão atual não fosse aceitar a assinatura da nova. Os testes rodam com `swift test`.

As imagens deste README são geradas pelo próprio app:

```bash
ESLAIDE_DEV=1 Scripts/build.sh
```

```bash
build/Eslaide.app/Contents/MacOS/Eslaide --readme docs
```

## Como funciona

| Arquivo | O que faz |
| --- | --- |
| `Sources/MTBridge` | Ponte em C para as bibliotecas internas da Apple: toques dos trackpads (MultitouchSupport), vibração e brilho (DisplayServices) |
| `Logic/` | Regras sem chamadas ao sistema, cobertas por testes: gesto, escurecimento, monitores e atualização |
| `TouchEngine.swift` | Recebe os toques e transforma o gesto em mudanças de nível |
| `SystemControls.swift` | Volume (CoreAudio), vibração e trava do cursor |
| `Displays.swift` | Brilho de cada tela (nativo, DDC ou escurecimento) e luz do teclado |
| `PointerBlocker.swift` | Permissão de Acessibilidade, pausa ao digitar e bloqueio do ponteiro e dos cliques durante o deslize |
| `Updater.swift` | Atualização automática pelas releases do GitHub |
| `MenuView.swift` | Painel da barra de menus |
| `Onboarding.swift` | Janela de boas-vindas |
| `Snapshot.swift` | Gera as imagens do README |
| `Scripts/make_icon.swift` | Gera o ícone: camadas Liquid Glass em `Icon/AppIcon.icon` e versão achatada para macOS antigo |

Como usa APIs internas do macOS, o app não pode ir para a App Store.

## Licença

MIT. Veja [LICENSE](LICENSE).
