# Eslaide

App de barra de menus para macOS que transforma as bordas do trackpad em controles:

- **Borda direita:** volume
- **Borda esquerda:** brilho

Deslize um dedo para cima ou para baixo começando na borda. Cada passo dá uma vibração leve no trackpad e mostra o aviso padrão do macOS, o mesmo das teclas. Depois que o deslize começa, ele segue o dedo pelo trackpad inteiro até você levantar, e o ponteiro fica parado.

No painel da barra de menus dá para escolher quem mostra o **aviso na tela**: o macOS, outro app (como o Vorssaint) ou automático, que usa o Vorssaint quando ele está aberto. Também dá para ligar o **som ao mudar o volume**, o mesmo "pop" das teclas.

Na primeira vez o app pede permissão de **Acessibilidade** (Ajustes do Sistema → Privacidade e Segurança). Ela é usada para acionar as teclas de volume e brilho do sistema e segurar o ponteiro. Sem ela, o app ainda muda volume e brilho, mas sem o aviso na tela.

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

## Como funciona

| Arquivo | O que faz |
| --- | --- |
| `Sources/MTBridge` | Ponte em C para as bibliotecas internas da Apple: toques do trackpad (MultitouchSupport), vibração e brilho (DisplayServices) |
| `TouchEngine.swift` | Reconhece o gesto: só um dedo, começando na borda, movendo mais na vertical que na horizontal |
| `SystemControls.swift` | Volume (CoreAudio), brilho, vibração e trava do cursor |
| `SystemKeys.swift` | Aciona as teclas de volume e brilho do sistema e bloqueia o ponteiro durante o deslize |
| `MenuView.swift` | Painel da barra de menus |
| `Scripts/make_icon.swift` | Gera o ícone: camadas Liquid Glass em `Icon/AppIcon.icon` e versão achatada para macOS antigo |

Como usa APIs internas do macOS, o app não pode ir para a App Store.

## Licença

MIT. Veja [LICENSE](LICENSE).
