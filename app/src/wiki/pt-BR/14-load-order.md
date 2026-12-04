---
title: Ordem de carregamento, conflitos e pastas
group: Primeiros passos
summary: Qual mod vence quando dois mudam a mesma coisa, e como manter uma lista longa organizada.
---

## Ordem de carregamento {#load-order}

Quando dois mods ligados mudam o mesmo recurso do jogo, vence o que está mais abaixo na lista. O número ao lado de cada mod é o lugar na ordem de carregamento. Arraste um mod para cima ou para baixo para mudá-lo, ou selecione-o e use Alt+Cima e Alt+Baixo.

## Conflitos {#conflicts}

Quando um mod divide recursos com outros mods ligados, um sinal de alerta aparece na linha. Um sinal amarelo quer dizer que este mod sobrescreve arquivos de outros, e um sinal cinza quer dizer que outros mods sobrescrevem alguns arquivos deste. Passe o mouse sobre o sinal para ver quais mods e quantos arquivos, ou clique nele para a lista completa nos detalhes.

Um conflito muitas vezes não é problema. Dois mods podem mudar o mesmo script de propósito, e a ordem decide qual versão chega ao jogo. Quando o resultado parece errado no jogo, tente primeiro a outra ordem.

Os conflitos contam só os recursos que um mod aplicaria com as opções escolhidas, então uma opção desligada nunca causa um. As listas que dizem ao jogo quais unidades existem são uma exceção: mods que adicionam uma arma ou unidade nova mudam essas listas, e o Obsidian as junta, então esses mods funcionam juntos em qualquer ordem.

## Ordenar mods {#sort-mods}

Mods podem pedir um lugar na ordem de carregamento: primeiro, último, antes ou depois de outros mods, ou antes ou depois de todo mod que substitui arquivos do jogo. Quando mods novos entram num perfil, eles tomam o lugar que pedem. Depois disso a ordem é do jogador, até que **Ordenar mods**, o botão logo depois do perfil no topo da aba Mods, ponha a lista toda de acordo com os pedidos.

Nada se move antes de **Aplicar**. A janela lista a nova ordem com cada mod movido marcado, o lugar antigo e o novo, e o motivo; passar o mouse sobre um motivo que cita arquivos os mostra. Depois de Aplicar, **Desfazer**, na barra no rodapé da lista, devolve a ordem antiga.

- Mods que não pedem nada mantêm a ordem, e o menor número possível de mods se move.
- Quando duas ordens movem a mesma quantidade de mods, vence a que perde menos arquivos. O mod posterior leva um arquivo compartilhado inteiro, então o mod com menos arquivos vai depois e sobrescreve uma parte menor do outro.
- Pedidos que não podem valer todos juntos, como dois mods que pedem para carregar por último, não são adivinhados. Esses mods ficam no lugar, listados em **Não movidos** para ordenar à mão.
- Mods numa pasta trancada não se movem, e nenhum mod entra numa pasta trancada. Um mod que cai dentro de outra pasta entra nela.

## Pastas {#folders}

Pastas agrupam mods na lista e não mudam nada no jogo: a ordem de carregamento vai do topo da lista até o fim, passando por todas as pastas.

- **Criar pasta**, no topo da aba Mods, cria uma, e um clique com o botão direito em mods marcados os coloca numa pasta nova.
- Arraste mods para o nome de uma pasta para colocá-los nela, e arraste a pasta para mover os mods dela juntos.
- Clique na seta para recolher uma pasta.
- Clique com o botão direito numa pasta para renomeá-la, mudar a cor ou apagá-la. Ao apagar, o Obsidian pergunta se os mods vão junto ou ficam na lista.
- O cadeado antes do nome tranca a pasta: o nome, a cor, o lugar e os mods ficam como estão até ela ser destrancada.

**Cor das pastas de mods**, na aba Tema das [Configurações](app:settings), define a força com que a cor da pasta aparece nas linhas.
