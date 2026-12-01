<p align="center">
  <img src="Icon/legacy-1024.png" width="128" alt="Ícone do Eslaide">
</p>

<h1 align="center">Eslaide</h1>

<p align="center">
  Volume, brilho e luz do teclado nas bordas do trackpad do Mac.<br>
  <a href="https://github.com/carcaralivre/eslaide/releases/latest"><b>Baixar</b></a>
</p>

<p align="center">
  <img src="docs/gesture.gif" width="460" alt="Um dedo deslizando em cada borda do trackpad">
</p>

Deslize um dedo ao longo de uma borda do trackpad: para cima e para baixo nas laterais, para os lados na borda de cima. Por padrão:

- **Borda direita:** volume
- **Borda esquerda:** brilho da tela onde está o cursor, inclusive monitores externos
- **Borda de cima:** luz do teclado

Cada passo dá uma vibração leve no trackpad e mostra o aviso padrão do macOS, o mesmo das teclas. Depois que o deslize começa, ele segue o dedo pelo trackpad inteiro até você levantar, e o ponteiro fica parado.

<p align="center">
  <img src="docs/panel.png" width="340" alt="Painel do Eslaide na barra de menus">
  &nbsp;&nbsp;
  <img src="docs/settings.png" width="340" alt="Aba Ajustes do painel">
</p>

## O que dá para ajustar

- **O que cada borda faz:** volume, brilho, luz do teclado ou nada.
- **Largura da borda e sensibilidade:** quanto o dedo precisa andar para ir de 0 a 100%.
- **Aviso na tela:** o do macOS, o de outro app (como o Vorssaint) ou automático, que usa o Vorssaint quando ele está aberto.
- **Som ao mudar o volume:** o mesmo "pop" das teclas.
- **Vibração:** leve, média ou forte.

**Monitores externos:** o brilho é ajustado pelo próprio monitor (DDC), o mesmo protocolo dos botões dele. Se o monitor não aceitar, comum em HDMI e telas portáteis, a imagem é escurecida por software.

**Magic Trackpad:** funciona junto com o trackpad do MacBook, com vibração no trackpad onde está o dedo. Pode conectar e desconectar com o app aberto.

**Atualização automática:** o app procura versões novas nas releases deste repositório e se atualiza sozinho. Antes de instalar, confere se a versão baixada está assinada pelo mesmo certificado.

## Baixar e instalar

Pegue o `Eslaide.zip` na [última release](https://github.com/carcaralivre/eslaide/releases/latest), descompacte e arraste o Eslaide para Aplicativos. Requer macOS 13 ou mais novo.

O app é assinado, mas não é notarizado pela Apple. Na primeira vez o macOS vai bloquear a abertura. Para liberar, abra Ajustes do Sistema → Privacidade e Segurança e clique em **Abrir Mesmo Assim**. Ou rode:

```bash
xattr -dr com.apple.quarantine /Applications/Eslaide.app
```

Na primeira abertura, uma janela explica o gesto e pede a permissão de **Acessibilidade**. Ela é usada para acionar as teclas de volume, brilho e luz do teclado do sistema e para segurar o ponteiro. Sem ela, o app ainda muda os níveis, mas sem o aviso na tela.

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

Para publicar uma versão nova (as cópias instaladas se atualizam a partir dela):

```bash
Scripts/release.sh 1.4 publish
```

As imagens deste README são geradas pelo próprio app:

```bash
build/Eslaide.app/Contents/MacOS/Eslaide --readme docs
```

## Como funciona

| Arquivo | O que faz |
| --- | --- |
| `Sources/MTBridge` | Ponte em C para as bibliotecas internas da Apple: toques dos trackpads (MultitouchSupport), vibração e brilho (DisplayServices) |
| `TouchEngine.swift` | Reconhece o gesto: só um dedo, começando na borda e movendo ao longo dela |
| `SystemControls.swift` | Volume (CoreAudio), vibração e trava do cursor |
| `Displays.swift` | Brilho de cada tela (nativo, DDC ou escurecimento) e luz do teclado |
| `SystemKeys.swift` | Aciona as teclas de volume e brilho do sistema e bloqueia o ponteiro durante o deslize |
| `Updater.swift` | Atualização automática pelas releases do GitHub |
| `MenuView.swift` | Painel da barra de menus |
| `Onboarding.swift` | Janela de boas-vindas |
| `Snapshot.swift` | Gera as imagens do README |
| `Scripts/make_icon.swift` | Gera o ícone: camadas Liquid Glass em `Icon/AppIcon.icon` e versão achatada para macOS antigo |

Como usa APIs internas do macOS, o app não pode ir para a App Store.

## Licença

MIT. Veja [LICENSE](LICENSE).
