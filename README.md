# Eslaide

App de barra de menus para macOS que transforma as bordas do trackpad em controles. Por padrão:

- **Borda direita:** volume
- **Borda esquerda:** brilho da tela onde está o cursor, inclusive monitores externos
- **Borda de cima:** luz do teclado

Cada borda pode controlar volume, brilho, luz do teclado ou nada, na aba **Ajustes** do painel.

Deslize um dedo ao longo da borda: para cima e para baixo nas laterais, para os lados na borda de cima. Cada passo dá uma vibração leve no trackpad e mostra o aviso padrão do macOS, o mesmo das teclas. Depois que o deslize começa, ele segue o dedo pelo trackpad inteiro até você levantar, e o ponteiro fica parado.

**Monitores externos:** o brilho é ajustado pelo próprio monitor (DDC), o mesmo protocolo dos botões dele. Se o monitor não aceitar, comum em HDMI e telas portáteis, a imagem é escurecida por software.

No painel também dá para escolher quem mostra o **aviso na tela**: o macOS, outro app (como o Vorssaint) ou automático, que usa o Vorssaint quando ele está aberto. E dá para ligar o **som ao mudar o volume**, o mesmo "pop" das teclas.

**Atualização automática:** o app procura versões novas nas releases deste repositório e se atualiza sozinho. Antes de instalar, confere se a versão baixada está assinada pelo mesmo certificado.

Na primeira vez o app pede permissão de **Acessibilidade** (Ajustes do Sistema → Privacidade e Segurança). Ela é usada para acionar as teclas de volume, brilho e luz do teclado do sistema e para segurar o ponteiro. Sem ela, o app ainda muda os níveis, mas sem o aviso na tela.

## Baixar

Pegue o `Eslaide.zip` na [última release](https://github.com/carcaralivre/eslaide/releases/latest), descompacte e arraste o Eslaide para Aplicativos.

O app é assinado, mas não é notarizado pela Apple. Na primeira vez o macOS vai bloquear a abertura. Para liberar, abra Ajustes do Sistema → Privacidade e Segurança e clique em **Abrir Mesmo Assim**. Ou rode:

```bash
xattr -dr com.apple.quarantine /Applications/Eslaide.app
```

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
Scripts/release.sh 1.3 publish
```

## Como funciona

| Arquivo | O que faz |
| --- | --- |
| `Sources/MTBridge` | Ponte em C para as bibliotecas internas da Apple: toques do trackpad (MultitouchSupport), vibração e brilho (DisplayServices) |
| `TouchEngine.swift` | Reconhece o gesto: só um dedo, começando na borda e movendo ao longo dela |
| `SystemControls.swift` | Volume (CoreAudio), vibração e trava do cursor |
| `Displays.swift` | Brilho de cada tela (nativo, DDC ou escurecimento) e luz do teclado |
| `Updater.swift` | Atualização automática pelas releases do GitHub |
| `SystemKeys.swift` | Aciona as teclas de volume e brilho do sistema e bloqueia o ponteiro durante o deslize |
| `MenuView.swift` | Painel da barra de menus |
| `Scripts/make_icon.swift` | Gera o ícone: camadas Liquid Glass em `Icon/AppIcon.icon` e versão achatada para macOS antigo |

Como usa APIs internas do macOS, o app não pode ir para a App Store.

## Licença

MIT. Veja [LICENSE](LICENSE).
