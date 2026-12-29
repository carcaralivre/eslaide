# Auditoria do Eslaide

Código auditado: commit `cd2b6cf` (versão 1.4.1), mais o `Eslaide.zip` público da release v1.4.1, lido sem executar.

## Situação das correções

Os nove lotes foram aplicados no branch `claude/happy-wozniak-y70dwb`. O texto abaixo descreve o app **antes** deles, e as linhas citadas são do commit `cd2b6cf`.

| Itens | Situação |
| --- | --- |
| A1, A2, A3, A4, A5, A6 | Corrigidos no código |
| M1, M2, M3, M4, M5, M6, M7, M8 | Corrigidos no código |
| M9 | Parcial: caminhos locais removidos. O e-mail só sai com outro tipo de certificado, e as releases antigas continuam no ar |
| B1 a B9, B11, B12 | Corrigidos |
| B10 | Corrigido, exceto o timer de 120 Hz, mantido porque é a única trava do ponteiro sem a permissão de Acessibilidade |

**Verificado:** compilação, testes, montagem e abertura do app em macOS, no GitHub Actions.

**Falta conferir em um Mac de verdade**, porque depende de trackpad, monitores e permissões:

1. Deslizar nas três bordas, com vibração e aviso, agora com hardened runtime.
2. Clicar durante o deslize e selecionar texto começando pela borda.
3. Revogar a Acessibilidade com o app aberto, tendo outra forma de acessar o Mac.
4. Digitar com a palma apoiada na borda (a detecção de digitação mudou de método).
5. Monitor externo: brilho, reconexão, suspensão e, se possível, dois ao mesmo tempo.
6. Painel com VoiceOver, no modo claro e escuro.
7. Compilar com o seu certificado e atualizar a partir da 1.4.1 instalada, antes de publicar.
8. Gerar de novo as imagens do README, que ainda mostram as cores antigas dos botões.

## O que é o app

Utilitário de barra de menus para macOS 13+, em Swift/SwiftUI com uma ponte em C. Um dedo deslizando nas bordas do trackpad controla volume, brilho e luz do teclado.

O caminho principal: quadros do trackpad (`MTBridge.c`) → `TouchEngine` (reconhece o gesto, na thread principal) → teclas do sistema (`SystemKeys`) ou ajuste direto (`SystemControls`, `Displays`). O `Updater` baixa e instala novas versões a partir das releases do GitHub.

**Partes do pedido que não existem aqui:** não há servidor, banco de dados, site nem versão para celular ou tablet. O equivalente real de "backend" é o motor de gestos e o atualizador. "Responsividade" se resume a como o painel de 360 pt se comporta em telas de Mac de alturas diferentes.

## Como cada achado foi verificado

| Marca | Significado |
| --- | --- |
| **Confirmado** | O comportamento está no código ou no binário publicado |
| **Testado** | Além disso, o trecho real foi executado em Linux, com as funções da Apple simuladas |
| **Parcial** | O defeito está no código, mas a frequência ou o efeito final depende de um Mac de verdade |

**O app não foi executado.** Ele só roda em macOS, este ambiente é Linux e não havia um Mac conectado. A parte visual foi avaliada pelo código e pelas três imagens em `docs/`, geradas pelo próprio app e atualizadas no commit da 1.4.1. Todas estão no modo escuro.

## Resumo

| # | Severidade | Problema | Verificação |
| --- | --- | --- | --- |
| A1 | Alta | App publicado sem hardened runtime, apesar de ter Acessibilidade | Confirmado |
| A2 | Alta | Atualizador apaga o app antes de copiar o novo; se falhar, o app some ou entra em ciclo | Confirmado |
| A3 | Alta | Escurecimento por software se acumula e a tela não volta ao normal | Testado / Parcial |
| A4 | Alta | Tirar a permissão de Acessibilidade com o app aberto pode travar mouse e teclado | Parcial |
| A5 | Alta | Todo o mouse e teclado do Mac passam por uma thread que o app bloqueia | Confirmado |
| A6 | Alta | Conexão com monitor externo fica obsoleta depois de reconectar | Parcial |
| M1 | Média | Release pode sair com assinatura que nenhuma cópia instalada aceita | Confirmado |
| M2 | Média | Atualizador não confere versão nem macOS mínimo do app baixado | Confirmado |
| M3 | Média | Com dois monitores, o brilho pode ir para o monitor errado | Parcial |
| M4 | Média | Borda de cima prende o ponteiro à toa em Macs sem luz de teclado | Confirmado |
| M5 | Média | Clicar ou arrastar pela borda conflita com o deslize | Confirmado |
| M6 | Média | Painel não funciona com VoiceOver nem só pelo teclado | Confirmado |
| M7 | Média | Monitor externo: sem aviso na tela, e o painel só controla a tela interna | Confirmado |
| M8 | Média | "Pausado" não pausa a captura | Confirmado |
| M9 | Média | E-mail da conta Apple e caminhos locais dentro do binário público | Confirmado |
| B1–B12 | Baixa | Contraste, log, limpeza, código morto, testes e outros | ver abaixo |

Nenhum achado crítico: não encontrei forma de um atacante remoto executar código sem a sua chave de assinatura.

**Segredos:** nenhuma chave, token ou senha no código nem nos 7 commits do histórico (busca por padrões). Veja M9 para os dados pessoais.

---

## Severidade alta

### A1. App publicado sem hardened runtime

**Onde:** `Scripts/build.sh:48`. O `codesign` não usa `--options runtime`. No binário da v1.4.1, o campo de flags da assinatura é `0x0` nas duas arquiteturas.

**Impacto:** sem essa proteção, outro programa rodando na sua conta pode abrir o Eslaide com uma biblioteca própria injetada (`DYLD_INSERT_LIBRARIES`). Esse código passa a rodar com a identidade do Eslaide e pode herdar a permissão de Acessibilidade, que permite observar teclas e controlar o Mac. Exige que já exista código malicioso na máquina; o Eslaide vira o degrau para mais acesso. A técnica é conhecida, mas não a reproduzi aqui.

**Correção:** adicionar `--options runtime` ao `codesign`, sem exceções de entitlement. As bibliotecas internas usadas são assinadas pela Apple, então devem continuar carregando; confirmar em um Mac toque, vibração, brilho, DDC e luz do teclado. No fim do `build.sh`, falhar se `codesign -dv` não mostrar `runtime`.

### A2. A troca de versão pode apagar o app ou criar um ciclo de reinício

**Onde:** `Sources/Eslaide/Updater.swift:134-138`, `148`, `61`, `33`

O script faz `rm -rf` do app atual, **depois** copia o novo e, **independentemente do resultado**, tenta abrir. O Eslaide já se encerrou e ninguém confere o resultado.

**Impacto:**
- **Cópia falha (disco cheio, por exemplo):** o app antigo já foi apagado e o usuário fica sem Eslaide.
- **Pasta sem permissão de escrita**, como conta não administradora ou app aberto direto de Downloads (que o macOS pode rodar de um local somente leitura): nada é trocado e o app antigo reabre. Quinze segundos depois ele acha a mesma versão, baixa cerca de 3,8 MB, fecha e reabre, de novo e de novo. Só para temporariamente quando o limite de consultas do GitHub é atingido. A atualização automática vem ligada por padrão.
- **Caminho com `$` ou crase:** o texto é interpretado pelo shell. Testei só a expansão: `/Applications/Apps $x/Eslaide.app` vira `/Applications/Apps /Eslaide.app`, ou seja, o `rm -rf` miraria outro lugar. É raro, mas é um comando destrutivo.

O script em si não foi executado (o teste com `rm -rf` foi bloqueado neste ambiente); a conclusão vem da leitura.

**Correção:**
1. Antes de fechar o app, copiar a versão nova para a **mesma pasta** do app com nome temporário. Se falhar, mostrar "Mova o Eslaide para Aplicativos" e continuar aberto.
2. Trocar com `FileManager.replaceItemAt`, guardando a cópia antiga até a troca terminar.
3. Se restar um script para reabrir, passar caminhos como argumentos (`"$1"`), nunca dentro do texto.
4. Gravar a versão que falhou e não tentar de novo sozinho.

### A3. O escurecimento por software se acumula

**Onde:** `Sources/Eslaide/Displays.swift:230-236` e `244-254`; chamado em `EslaideApp.swift:27`, `36` e `45`

`reapplyAll()` esquece as cores originais e lê a tabela atual da tela como se fosse a original. Se a tela já estava escurecida pelo Eslaide, ele escurece por cima.

**Teste:** rodei o `Dimmer` real com uma tela simulada que mantém a tabela entre as chamadas:

| Passo | Brilho máximo da imagem |
| --- | --- |
| Usuário põe 50% | 0,56 |
| 1ª reaplicação | 0,31 |
| 2ª | 0,18 |
| 3ª | 0,10 |
| 5ª | 0,03 |
| Usuário põe **100%** | **0,06** |

**Impacto:** a tela externa fica cada vez mais escura e o controle em 100% não a recupera; só fechando o app. A função é chamada a cada mudança de telas e 1 s depois de acordar, e essas duas podem ocorrer juntas. **Não confirmado:** em quais desses eventos o macOS restaura a tabela sozinho, o que esconderia o problema.

**Correção:** guardar a tabela original enquanto a tela continuar conectada e descartá-la só quando ela sair. Se for preciso recapturar por troca de perfil de cor, restaurar as cores do sistema antes de ler. Incluir um teste que chame `reapplyAll()` duas vezes.

### A4. Revogar a Acessibilidade com o app aberto

**Onde:** `Sources/Eslaide/SystemKeys.swift:72-73`, `82-84`, `120-129`; `EslaideApp.swift:53-65`

O app mantém um interceptador ativo de mouse e teclado durante toda a execução. Nada observa a perda da permissão e nada o desmonta.

**Impacto:**
- Há relatos no fórum da Apple de que revogar a Acessibilidade com um interceptador ativo deixa mouse e teclado do Mac inteiro sem resposta ([844416](https://developer.apple.com/forums/thread/844416), [735204](https://developer.apple.com/forums/thread/735204)). O Eslaide se encaixa nesse cenário. **Não reproduzido aqui.**
- Confirmado no código: `tap` nunca volta a `nil`. Se o interceptador morrer, `installIfPossible()` retorna logo na primeira linha. Conceder a permissão de novo não o reinstala até reabrir o app.
- Na primeira concessão, o timer é encerrado antes de verificar se a instalação funcionou (`EslaideApp.swift:61-64`); se falhar, não há nova tentativa.

**Correção:** criar o interceptador só durante o deslize e nos 0,15 s seguintes, e desmontá-lo depois (`CFMachPortInvalidate`, remover do run loop, `tap = nil`). Verificar a permissão periodicamente enquanto ele existir. Fazer `installIfPossible()` devolver sucesso e só encerrar o timer nesse caso. Um dos relatos diz que `AXIsProcessTrusted()` continua verdadeiro quando o app é *removido* da lista, então testar os dois casos.

### A5. O mouse e o teclado do Mac inteiro esperam pela thread principal do Eslaide

**Onde:** `Sources/Eslaide/SystemKeys.swift:79-84` e `123`; bloqueios em `Displays.swift:157-171`, via `Displays.swift:59`, `230-236` e `TouchEngine.swift:333`

O interceptador é do tipo ativo e está na thread principal: cada movimento de mouse e cada tecla, em qualquer app, só segue adiante quando essa thread responde. Na mesma thread o app conversa com monitores externos usando `usleep`.

**Impacto:** se um monitor não responde ao DDC, a sondagem dorme de 90 a 240 ms, mais o tempo da comunicação, **por monitor**. Nesse período o ponteiro e o teclado engasgam no sistema todo. Acontece ao abrir o app, no primeiro deslize em um monitor ainda não testado e a cada aviso de mudança de telas, porque `Displays.reset()` descarta o resultado e tudo é sondado de novo. Log em disco (`SystemControls.swift:255-269`) e desenho do painel disputam a mesma thread.

**Correção, em ordem de ganho:**
1. Sondar o DDC na fila `eslaide.ddc` já existente e publicar o resultado depois; agrupar os avisos de mudança de telas com uma espera de cerca de 1 s.
2. Manter o interceptador só durante o deslize (mesma mudança de A4).
3. Tirar `.keyDown` da lista. A detecção de digitação pode usar `CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyDown)` no início do toque. Assim o app deixa de receber teclas. Não consegui confirmar se essa chamada exige outra permissão; testar no Mac.

### A6. O monitor externo perde o controle de brilho depois de reconectar

**Onde:** `Sources/Eslaide/Displays.swift:117`, `129`, `148`; `reset()` em `71-74`

`Displays.reset()` limpa o método e o nível, mas não `DDC.cache`. Nenhum ponto do código limpa esse cache.

**Impacto:** se o monitor volta com o mesmo identificador, o app reutiliza a conexão antiga. Se ela não responder, a tela é classificada como "sem DDC" e passa a ser escurecida por software, o que também aciona A3. Falhas de escrita são ignoradas (`Displays.swift:192-195`), então o usuário só percebe que o brilho parou. Uma falha passageira, como um monitor ainda acordando, também fica gravada até a próxima mudança de telas. **Não confirmado:** se a conexão antiga realmente falha em cada modelo de Mac e monitor.

**Correção:** limpar `DDC.cache` em `reset()`. Não gravar `.dimming` na primeira falha: tentar de novo após alguns segundos. Depois de falhas seguidas de escrita, descartar a conexão e refazer a detecção.

---

## Severidade média

### M1. Uma release pode sair com assinatura que ninguém aceita

**Onde:** `Scripts/build.sh:43-48`, `Scripts/release.sh:18-24`

Se não houver certificado "Apple Development" válido, o build usa assinatura anônima (ad-hoc) sem avisar, e o `release.sh` publica assim mesmo. O certificado atual vence em **5 de novembro de 2027**. O mesmo ocorre ao compilar em outro Mac. Com mais de um certificado, o script pega o primeiro da lista.

**Impacto:** todas as cópias instaladas recusam a atualização e baixam o arquivo de novo a cada 6 horas. Além disso, a identidade exigida está presa ao nome do certificado atual: migrar para um Developer ID, necessário para notarizar, quebraria a atualização de todos os usuários.

**Correção:** com `publish`, exigir o certificado esperado e abortar se a assinatura for ad-hoc ou não atender à identidade da release anterior. Antes de qualquer migração, publicar uma versão de transição, assinada com o certificado atual, cuja regra aceite o **time** (`certificate leaf[subject.OU]`) em vez do nome. A permissão de Acessibilidade pode precisar ser concedida de novo na migração; testar.

### M2. O atualizador confia só no nome da tag

**Onde:** `Sources/Eslaide/Updater.swift:53-60` e `110-113`

A versão comparada é a da tag. O app baixado tem a assinatura conferida, mas não o número da versão nem o macOS mínimo.

**Impacto:**
- Tag nova com zip antigo, por engano ou por alguém com acesso às releases: instala a versão antiga e, como a tag continua "mais nova", repete o ciclo de A2.
- Se uma versão futura exigir macOS 14, quem está no 13 recebe um app que não abre e perde o atualizador que poderia corrigir.

Hoje todas as seis tags batem com o `Info.plist` do respectivo commit.

**Correção:** depois de validar a assinatura, ler o `Info.plist` baixado e exigir versão igual à da tag, maior que a atual, e `LSMinimumSystemVersion` compatível.

### M3. Dois monitores externos podem ser trocados entre si

**Onde:** `Sources/Eslaide/Displays.swift:126-149`

O app associa a enésima tela externa à enésima saída de vídeo. São duas listas independentes, e nada garante a mesma ordem. Telas virtuais, AirPlay ou Sidecar entram só em uma delas e deslocam a contagem. O comentário no código reconhece que só é exato com um monitor.

**Impacto:** o deslize sobre um monitor muda o brilho do outro, contrariando o que o README promete. **Não confirmado** em hardware.

**Correção:** associar pela identidade do monitor (fabricante, modelo e série do EDID, ou localização no registro de dispositivos). Se a associação for ambígua, usar escurecimento por software em vez de arriscar o monitor errado.

### M4. A borda de cima sequestra o toque em Macs sem luz de teclado

**Onde:** `Sources/Eslaide/Settings.swift:196`, `TouchEngine.swift:304-311` e `315-318`, `MenuView.swift:190-192`

O padrão da borda de cima é "Luz do teclado" mesmo quando o recurso não existe, e o motor não verifica `KeyboardBacklight.isAvailable`.

**Impacto:** em Mac mini, iMac ou Studio com Magic Trackpad, uso que o README anuncia, deslizar no topo esconde e prende o ponteiro e vibra sem mudar nada. Em Ajustes, a opção selecionada não existe no menu, que tende a aparecer vazio.

**Correção:** tratar `.keyboard` como `.none` quando indisponível, em um único ponto (`Settings.action(for:)`), e usar esse método em `edges(atX:y:)` e no diagrama.

### M5. Clique e arraste pela borda conflitam com o deslize

**Onde:** `Sources/Eslaide/TouchEngine.swift:243-261`, `Sources/Eslaide/SystemKeys.swift:79`

O motor não verifica se o botão está pressionado, e o interceptador bloqueia arrastes, mas não cliques nem rolagem.

**Impacto:**
- Selecionar texto ou arrastar uma janela com o dedo perto da borda vira mudança de volume ou brilho, e o arraste para no meio.
- Um clique físico durante o deslize chega ao que está sob o ponteiro escondido, embora o comentário em `SystemKeys.swift:64-65` diga que nada ali reage.

**Correção:** não iniciar o deslize com botão pressionado (`CGEventSource.buttonState`). Durante o deslize, bloquear também o par de pressionar/soltar e a rolagem, sempre deixando passar o "soltar" de um clique que começou antes.

### M6. Painel inacessível por VoiceOver e teclado

**Onde:** `Sources/Eslaide/MenuView.swift:391-397` (abas), `492-497` (interruptores), `551-591` (controles deslizantes), `128`, `188`, `214`, `231`, `466` (rótulos vazios)

- As abas são textos com toque, sem papel de botão nem estado de seleção.
- Os controles de volume, brilho e teclado só aceitam arraste do mouse, sem ação de aumentar ou diminuir.
- Os interruptores são desenhados à mão e respondem só a clique. Com rótulo vazio, o VoiceOver tende a dizer "Ligado" sem dizer o quê.

**Impacto:** quem usa VoiceOver ou só o teclado não consegue chegar em Ajustes.

**Correção:** usar `Button` nas abas e nos interruptores, com `.isSelected` na aba ativa; dar nome real a cada `Toggle` e `Picker`, mantendo `.labelsHidden()`; adicionar `accessibilityLabel`, `accessibilityValue` e `accessibilityAdjustableAction` ao `ControlSlider`.

### M7. Monitor externo sem retorno visual e fora do painel

**Onde:** `Sources/Eslaide/TouchEngine.swift:325-326` e `59`; `Displays.swift:83-84`

- Fora da tela interna, o nível é mudado direto e **nenhum aviso aparece**, mesmo em Ajustes → "macOS", cuja legenda diz "Sempre o aviso padrão do Mac". O README também promete o aviso a cada passo.
- O controle "Brilho" do painel sempre age na tela interna, sem dizer isso, mesmo com o painel aberto no monitor externo.
- O nível DDC é lido uma vez e guardado. Se o usuário mexer nos botões do monitor, o próximo deslize parte do valor antigo e dá um salto.

**Correção:** mostrar um aviso próprio e simples quando a tela não for a interna, ou ao menos corrigir a legenda e o README. No painel, identificar a tela no rótulo (`Displays.name(of:)` já existe) e agir na tela onde o painel está. Reler o nível em segundo plano quando o cache estiver velho.

### M8. "Pausado" continua capturando

**Onde:** `Sources/Eslaide/TouchEngine.swift:246` é o único ponto do motor que consulta `enabled`

**Impacto:** com o app pausado, os quadros do trackpad continuam chegando e o interceptador de mouse e teclado continua ativo, com o custo de A5 e a mesma captura de teclas. Pausar durante um deslize também não o interrompe.

**Correção:** ao desligar, chamar `stop()` e desmontar o interceptador; ao ligar, `start()`.

### M9. Dados pessoais no binário público

**Onde:** assinatura e tabela de símbolos de `Eslaide.app/Contents/MacOS/Eslaide`, em todas as releases que abri (v1.0 e v1.4.1); origem em `Scripts/build.sh:43-48`

O nome do certificado contém o **e-mail da conta Apple do autor** (valor omitido aqui). Os símbolos de depuração da v1.4.1 trazem caminhos da pasta pessoal do Mac. Os commits usam endereços locais do tipo `usuário@nome-do-Mac`.

**Impacto:** qualquer pessoa que baixe o app lê o e-mail. Não dá acesso à conta, mas expõe a spam e golpes direcionados.

**Correção:** remover os símbolos com `strip -S -x` antes de assinar (ver também B5). O e-mail só sai com outro tipo de certificado, como Developer ID, seguindo a transição de M1. Decidir se as releases antigas continuam no ar.

---

## Severidade baixa

**B1. Contraste insuficiente.** `Theme.swift:18-20`, `MenuView.swift:511-517` e `575-577`. Branco sobre as cores de início dos degradês: amarelo 1,4:1, menta 1,3:1, ciano 1,6:1; meio do botão, cerca de 2,7:1. O recomendado é 3:1 para ícones e 4,5:1 para texto pequeno. Nas imagens, o ícone do teclado quase some e o começo dos botões fica lavado. *Correção:* ícone escuro sobre as cores claras e degradê mais escuro nos botões. **Confirmado** (calculado).

**B2. Log de depuração ligado para todos.** `SystemControls.swift:246-270`, usado em `TouchEngine.swift:256`, `260`, `340` e, dentro do interceptador, `SystemKeys.swift:105` e `110`. Cada toque na borda abre, grava e fecha um arquivo na thread principal. Registra horários de toque e de digitação e posições do ponteiro, nunca teclas. *Correção:* usar `os.Logger`, ou gravar só com uma opção de diagnóstico e em fila própria. **Confirmado.**

**B3. Cada quadro do trackpad acorda a thread principal.** `TouchEngine.swift:154-167`. Mesmo toques no meio do trackpad, quase todo o uso, alocam uma lista e agendam trabalho a cada quadro, só para serem ignorados. *Correção:* classificar o início do toque na própria callback e só repassar quando for candidato a deslize. **Confirmado** no código; gasto de energia não medido.

**B4. Restos e downloads repetidos do atualizador.** `Updater.swift:95-113`, `46-52`, `75-81`. A pasta temporária, com zip e app, nunca é apagada. Uma versão recusada é baixada de novo a cada 6 h. O código HTTP não é verificado, então um erro do servidor aparece como "Não consegui abrir o arquivo baixado". *Correção:* apagar com `defer` em caso de erro e depois da troca; lembrar a versão recusada; conferir status 200. **Confirmado.**

**B5. Peso evitável no download e no README.** O binário publicado leva cerca de 12 mil símbolos por arquitetura; a área que os contém soma cerca de 0,8 MB por arquitetura, em um binário de 2,4 MB. `README.md:2` carrega um ícone de 724 KB para exibir a 128 px, e `README.md:13` um GIF de 1,8 MB. *Correção:* `strip` antes de assinar, ícone de 256 px para o README e GIF otimizado. **Confirmado.**

**B6. Falha possível se a Apple mudar a luz do teclado.** `Displays.swift:281-291`. `method(for:)` não devolve `nil` para um método inexistente, então o `guard` não protege e a chamada derruba o app. Como `refresh()` roda ao abrir (`EslaideApp.swift:24`), o app cairia antes de o atualizador agir, 15 s depois. *Correção:* testar `responds(to:)` nos dois métodos. **Parcial** (hipotético até a API mudar).

**B7. Fechar o app altera as cores de todas as telas.** `Displays.swift:239-241`, `EslaideApp.swift:129`. A restauração é global e ocorre mesmo que o Eslaide não tenha escurecido nada, desfazendo ajustes de apps como o f.lux; acontece também em cada atualização. Além disso, dois monitores iguais sem número de série dividem o mesmo nível salvo (`Displays.swift:215-217`). *Correção:* restaurar só se houver tela escurecida, usando a tabela original guardada. **Confirmado** no código.

**B8. "Abrir ao iniciar o Mac" pode mentir.** `Settings.swift:168-182` e `213`. O estado só é lido ao abrir o app, e se o macOS exigir aprovação o botão volta sozinho, sem explicação. *Correção:* reler `SMAppService.mainApp.status` ao abrir o painel e, em `.requiresApproval`, oferecer o atalho para Itens de Início. **Confirmado** no código.

**B9. Dois pedidos de permissão ao mesmo tempo.** `Onboarding.swift:80-81`, `MenuView.swift:174-175`. "Permitir" dispara o aviso do sistema e abre os Ajustes por cima. *Correção:* só o aviso na primeira vez; depois, só abrir os Ajustes. **Confirmado** no código.

**B10. Código morto ou duplicado.**
- Sem uso: `ESMultitouchDeviceCount` (`MTBridge.c:160`, `MTBridge.h:47`), `Displays.underPointer` (`Displays.swift:23`), `PointerBlocker.isInstalled` (`SystemKeys.swift:70`).
- `TouchEngine.display(at:)` (`TouchEngine.swift:403`) repete `underPointer`.
- O ponteiro é reposicionado por três caminhos simultâneos: timer de 120 Hz (`SystemControls.swift:232`), quadro do trackpad (`TouchEngine.swift:385`) e interceptador (`SystemKeys.swift:114`). Com o interceptador ativo, o timer parece dispensável; testar antes de remover.
- `Snapshot.swift` inteiro e o modo `--open-panel` (`EslaideApp.swift:70-125`), cerca de 200 linhas, vão no app do usuário. *Correção:* compilar só com uma flag de desenvolvimento.

**Confirmado** por busca no repositório.

**B11. Sem testes nem verificação automática.** `Package.swift:7-28` não tem alvo de testes e não há CI. A3, M2 e M4 seriam pegos por testes pequenos. *Correção:* começar por `Dimmer`, `Updater.isNewer` e a máquina de estados do `TouchEngine` com quadros simulados, mais um build em macOS no GitHub Actions. **Confirmado.**

**B12. Documentação imprecisa.** `README.md:38` não diz que o DDC só funciona em Apple Silicon; em Intel, sempre há escurecimento (`Displays.swift:106-114`). `README.md:77` usa `release.sh 1.4 publish`: copiado hoje, regrava o `Info.plist` com versão menor antes de falhar por tag repetida. *Correção:* esclarecer o README e fazer o script recusar versão menor ou igual à atual. **Confirmado** no código.

---

## Telas

| Tela | Tamanho | Avaliação |
| --- | --- | --- |
| Início | 360 × 533 pt | Cabe em qualquer Mac atual |
| Ajustes | 360 × 722 pt | Cabe em 1440 × 900. Em 1280 × 800 com o Dock visível deve faltar pouco, e o código passa a rolar o conteúdo (`MenuView.swift:72-80`) |
| Boas-vindas | 480 × 657 pt | Sem rolagem (`Onboarding.swift:35-43`), mas cabe nas alturas comuns |
| Celular e tablet | n/a | O app não existe nessas plataformas |

A hierarquia é clara, os textos são curtos e não vi cortes nas imagens. Os problemas visuais reais são contraste (B1), acessibilidade (M6) e a falta de indicação da tela controlada (M7).

**Não confirmado:** a altura máxima vem de `NSScreen.main` (`MenuView.swift:51`), que pode não ser a tela onde o painel abriu. Usar `window?.screen` evitaria a dúvida.

## O que está bem feito

- O atualizador valida a assinatura contra a identidade do próprio app; trocar o zip no GitHub não basta para instalar código de terceiros.
- Volume e DDC agrupam escritas em filas, então saídas lentas não atrasam o deslize.
- Rejeição de palma, vigia de 0,6 s para devolver o ponteiro e retomada após suspensão.
- A estrutura de toque em C tem os 96 bytes documentados (conferido com o compilador).

---

## Plano de correção em lotes

Cada lote cabe em uma alteração pequena e pode ser publicado sozinho.

| Lote | Conteúdo | Itens | Como validar |
| --- | --- | --- | --- |
| **1. Atualizador seguro** | Troca sem apagar antes, conferência de versão e macOS, sem ciclo de repetição, limpeza | A2, M2, B4 | Atualizar de uma versão de teste; repetir com pasta sem permissão e com zip errado |
| **2. Assinatura e release** | Hardened runtime, `strip`, abortar se ad-hoc, regra por time | A1, M1, parte de M9 e B5 | `codesign -dv` mostra `runtime`; a versão anterior aceita a nova; todos os recursos funcionam |
| **3. Tela que escurece** | Guardar tabela original, restaurar só o necessário, teste | A3, B7, parte de B11 | Escurecer, suspender, acordar e reconectar várias vezes; 100% volta ao normal |
| **4. Monitores externos** | Limpar cache, sondar fora da thread principal, agrupar avisos | A6, parte 1 de A5 | Reconectar o monitor com o mouse em movimento |
| **5. Interceptador sob demanda** | Só durante o deslize, sem `.keyDown`, desmontar ao perder permissão ou pausar | A4, resto de A5, M8 | Revogar e conceder a permissão com o app aberto, **com um acesso remoto ou outra saída à mão, pois a entrada pode travar** |
| **6. Gesto** | Ignorar luz de teclado ausente, cliques e arrastes | M4, M5 | Mac sem luz de teclado; selecionar texto pela borda |
| **7. Painel** | Acessibilidade, contraste, permissões, início automático | M6, B1, B8, B9 | Usar o painel só com VoiceOver e só com o teclado |
| **8. Vários monitores** | Associação por identidade, aviso e rótulo da tela | M3, M7 | Dois monitores, trocando o principal |
| **9. Limpeza** | Log, código morto, quadros, testes, CI, README | B2, B3, B5, B6, B10, B11, B12 | Build e testes automáticos |

**Ordem sugerida:** o lote 1 vem primeiro porque as correções seguintes chegam aos usuários pelo atualizador. A passagem para a primeira versão corrigida ainda usa o script antigo de cada cópia instalada; quem estiver em pasta sem permissão precisará instalar à mão.

## O que ficou sem analisar

- **Execução real do app:** gesto, vibração, avisos, painel, animações, modo claro e contraste sobre o fundo real da barra de menus.
- **Compilação completa:** exige Xcode e as bibliotecas da Apple.
- **Hardware:** monitores com DDC, dois monitores, Magic Trackpad, Mac Intel e Mac sem luz de teclado.
- **Desempenho medido:** processador, bateria, memória e vazamentos (requer Instruments). Também não confirmei se o painel para de consultar os níveis a cada 0,5 s ao fechar (`MenuView.swift:57-64`), o que depende de o macOS chamar `onDisappear`.
- **Atualização de ponta a ponta:** incluindo se o macOS exige a permissão "Gerenciamento de Apps" para a troca.
- **Precisão no modo de teclas:** se o nível exibido coincide com o do sistema quando o volume inicial não é múltiplo de 1/16 (`TouchEngine.swift:345` e `369-372`).
- **Releases v1.1 a v1.4:** só conferi tag e versão, sem abrir os arquivos.
- **Conta do GitHub:** autenticação em dois fatores e tokens não são visíveis daqui. O branch `main` não tem proteção, o que é comum em projeto de uma pessoa.
