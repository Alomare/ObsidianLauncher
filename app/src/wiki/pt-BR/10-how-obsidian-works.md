---
title: Como o Obsidian funciona
group: Primeiros passos
summary: O que o Obsidian faz no jogo, as abas, as atualizações e onde ficam os arquivos.
---

O Obsidian é um launcher e gerenciador de mods para HELLDIVERS (2015). Os mods ficam numa biblioteca, um perfil escolhe quais jogam, e **Aplicar** os coloca no jogo. O Obsidian nunca edita um arquivo do jogo, então mods que mexem em coisas diferentes rodam lado a lado, e **Limpar** devolve o jogo ao vanilla a qualquer momento.

## Patches em vez de arquivos substituídos {#patches-instead-of-replaced-files}

O jogo guarda o conteúdo em bundles, na pasta `contents` da instalação. Ao lado de cada bundle, o motor também carrega arquivos chamados `<bundle>.patch_0`, `.patch_1` e assim por diante, e um recurso num patch toma o lugar do recurso no bundle.

Mods feitos à mão costumam substituir bundles inteiros, então dois deles se sobrescrevem mesmo quando mudam coisas diferentes. O Obsidian lê cada mod ligado, guarda só os recursos que cada um muda de fato e escreve os que cada mod vence em patches desse mod. Cada recurso fica em um patch só, então o jogo recebe o mesmo resultado em qualquer ordem de patches, e uma mudança em um mod deixa os patches dos outros como estão. Os bundles originais ficam como estavam, e depois de [limpar](wiki:deploy-and-purge#purge) a instalação é o jogo vanilla, byte por byte.

## Obsidian Loader {#obsidian-loader}

Mods que rodam código, como mods de câmera, precisam de um jeito de começar dentro do jogo. Cada aplicação põe um pequeno script no jogo, o Obsidian Loader. Ao abrir o jogo, o carregador lê a lista de mods aplicados, inicia cada um e aplica as regras do multijogador: num lobby público, mods que mudam o jogo compartilhado esperam até que todos os jogadores os permitam, e missões com mods ficam fora da Guerra Galáctica ([Escopos](wiki:scopes)).

## A janela {#the-window}

A barra no topo tem as abas **Início**, **Loja**, **Mods**, **Saves** e **Guerras**, depois o escudo das [Proteções](wiki:guardrails), **Jogar** e três ícones: a Wiki (um livro), a Conta (uma pessoa) e as Configurações (uma engrenagem). **Jogar** abre o jogo pela Steam com os mods da última aplicação. Quando há guerra ou save para escolher, o botão de menu ao lado de **Jogar** escolhe o que ele abre. Quando sai uma nova versão do Obsidian, um ponto aparece na engrenagem.

| Aba | Para que serve |
|---|---|
| Início | Links para a Loja, o Nexus Mods, o servidor do Discord, o apoio ao projeto e o código-fonte |
| [Loja](app:store) | Mods que instalam com um clique ([Loja](wiki:tab-store)) |
| [Mods](app:mods) | A biblioteca: mods ligados e desligados, ordem de carregamento, opções, teclas, **Aplicar** e **Limpar** ([Mods](wiki:tab-mods)) |
| [Saves](app:saves) | Saves Oficiais e Sandbox, e o editor de saves ([Saves](wiki:saves)) |
| [Guerras](app:commander) | Guerras Galácticas personalizadas com o Obsidian Commander, explicadas na subaba **Commander** desta Wiki ([O que é o Commander](wiki:commander)) |
| Wiki | Estes guias. A caixa de busca acha cada página com uma palavra, **Ctrl+F** busca na página aberta, e dicas com a etiqueta **WIKI** abrem a página daquele assunto |
| [Conta](app:account) | O login do GitHub, relatos de problemas e sincronização entre PCs ([Conta](wiki:tab-account)) |
| [Configurações](app:settings) | Pasta do jogo, idioma, atualizações, controle e aparência ([Configurações](wiki:tab-settings)) |

A barra de status, embaixo, mostra o que o Obsidian está fazendo, a versão, as notificações e a janela Sobre.

## Atualizar o Obsidian {#updating-obsidian}

A aba **Atualizações** das [Configurações](app:settings) mostra a versão instalada, procura uma nova e lista o que cada versão mudou. **Quando sair uma nova versão**, na aba Sistema, escolhe o que acontece ao iniciar: **Mostrar aqui**, **Perguntar ao iniciar** ou **Instalar**.

Uma atualização baixa com uma janela de progresso na frente do app. Depois o Obsidian fecha, o instalador roda por um instante e a nova versão abre. Cópias portáteis não se atualizam sozinhas: baixe a nova versão na página de releases e descompacte por cima da cópia antiga.

## Onde ficam os arquivos {#where-your-files-are}

| O quê | Windows | Linux |
|---|---|---|
| Biblioteca de mods, perfis, configurações do app | `%LOCALAPPDATA%\ObsidianLauncher`. Em cópias portáteis, a pasta `data` ao lado do app | `~/.local/share/ObsidianLauncher` |
| Opções e teclas que o jogo lê, logs, armazenamento dos mods | `ObsidianLauncher` na pasta do jogo. Se não der para escrever na pasta do jogo, `%APPDATA%\Arrowhead\Helldivers\ObsidianLauncher` | `ObsidianLauncher` na pasta do jogo |
| Saves, com os valores que os mods guardam num save | `%APPDATA%\Arrowhead\Helldivers\saves` | `drive_c/users/steamuser/AppData/Roaming/Arrowhead/Helldivers/saves` no prefixo Proton do jogo |
| Backups dos saves | `backups` na pasta de dados do app | O mesmo |

**Pasta de dados**, na aba Sistema das [Configurações](app:settings), abre a pasta de dados do app, e **Abrir logs** abre os logs. Cópias portáteis também guardam o tamanho da janela e o cache do navegador na pasta `data`.

Se o Obsidian parar por causa de um erro, ele mostra o erro numa caixa de mensagem e adiciona os detalhes ao `crash.log` na pasta de dados do app. Anexe esse arquivo aos relatos de bug.

A pasta do jogo leva os mods aplicados com as opções, teclas e armazenamento, então cópias dela os rodam em outros PCs sem o Obsidian. Copie a pasta `saves` também para manter o progresso.
