# Video Editor Studio, estúdio de vídeo para Mac — especificação (rascunho 1)

> Notas de projeto, escritas enquanto o app era feito. Parte do que está aqui ainda é só um plano. Para usar o app, veja o [README](README.md) e o [manual](manual/MANUAL.md).

App criado para o Marcelo Rovai para criar vídeos do zero (roteiro → narração → imagens → som →
legendas → exportação → YouTube) e editá-los numa linha do tempo, com os assistentes de IA que ele
escolher, locais ou por API. Nome: **Video Editor Studio** (até 23/12/2026, Estúdio).

## 1. Objetivo

Fazer, dentro de um único app, um vídeo como os da série "Da Terra à Lua" e "Apollo 11", e poder
ajustar qualquer detalhe com o mouse: cortes, volumes, transições, legendas, títulos e PIP. Hoje isso
é feito com scripts soltos, e cada ajuste exige pedir e esperar uma nova montagem.

Fora do escopo, por enquanto: uso por outras pessoas, colaboração, nuvem, venda na App Store.

## 2. Assistentes de IA

Um único painel de configuração lista os provedores. Cada tarefa do app pode usar um provedor
diferente.

| Provedor | Onde roda | Como fala com o app |
|---|---|---|
| Splash | local, `127.0.0.1:8085` | API compatível com OpenAI (`/v1/chat/completions`); modelos com visão |
| Ollama | local, `127.0.0.1:11434` | API compatível com OpenAI (`/v1`) ou API própria |
| DeepSeek | API | compatível com OpenAI (`api.deepseek.com`) |
| Claude | API | API da Anthropic |
| Outros | local ou API | qualquer servidor compatível com OpenAI, informando endereço e modelo |

- **Tarefas e provedor padrão de cada uma:** escrever e revisar roteiro, sugerir cenas, traduzir
  legendas, escrever título e descrição do YouTube, descrever imagens (modelos com visão).
- **Modo só local:** um botão que impede qualquer chamada para fora do Mac (só Splash, Ollama e
  modelos locais de voz e transcrição).
- **Chaves de API** guardadas no Keychain do macOS, nunca no arquivo do projeto.
- **Registro do que cada assistente fez** (tarefa, provedor, modelo, data). Os créditos finais e a
  linha "gerado por … sob a direção de Marcelo Rovai" saem desse registro, com o nome do modelo que
  de fato trabalhou.
- Voz e transcrição continuam locais: OmniVoice (voz clonada) e Whisper.

## 3. Fluxo de trabalho

1. **Roteiro.** Cenas com falas (Rovai, MJRoBot ou outra personagem) e notas de imagem. O assistente
   escolhido ajuda a escrever; o texto final é sempre do Marcelo.
2. **Narração.** Gera várias tomadas por frase com a voz clonada; o Whisper marca palavras trocadas;
   o Marcelo ouve e escolhe. Tratamento de voz igual ao do skill `video-voices` (ganho único por
   voz, sem normalizar frase por frase).
3. **Imagens.** Para cada frase, o que aparece: simulador gravado, foto com movimento, gravura,
   clipe real, robô 3D, lousa, imagem gerada. Cada item fica preso a uma palavra da fala (âncora).
4. **Som.** Efeitos e música em trilhas próprias, com abaixamento automático sob a voz.
5. **Legendas.** Saem do roteiro com os tempos da montagem; tradução com revisão lado a lado.
6. **Exportação e publicação.**

Qualquer etapa pode ser refeita sem perder o que veio depois: trocar uma frase move as imagens
ancoradas nela.

### 3.1 Partir de um vídeo bruto (aula gravada, Google Meet)

O segundo jeito de começar: importar uma gravação longa e editar a partir dela.

- **Importação** de MP4 do Meet, Zoom, OBS ou celular, de uma a duas horas. O app cria uma cópia
  leve para editar com fluidez e usa o original só na exportação.
- **Transcrição automática** (Whisper, local) com o tempo de cada palavra.
- **Cortar pelo texto:** apagar um trecho da transcrição corta o vídeo e o som juntos. Serve para
  tirar o "está me ouvindo?", o tempo esperando alguém, erros e repetições.
- **Limpeza sugerida:** pausas longas, "é…", "né", tosses e ruído do microfone marcados para o
  Marcelo aceitar ou recusar, um por um ou todos.
- **Slides:** importar a apresentação (PDF, Keynote ou PowerPoint exportado em PDF) e colocar cada
  slide na linha do tempo. O app sugere onde cada slide entra, comparando o texto do slide com a
  fala e com a tela compartilhada da gravação. Com isso dá para trocar a tela compartilhada borrada
  do Meet pelo slide limpo em alta resolução.
- **Professor em PIP** sobre o slide (recortado da câmera da gravação), com posição e tamanho
  ajustáveis, ou em tela cheia nos trechos sem slide.
- **Inserções:** simuladores gravados, clipes, títulos e a abertura com o robô, como num vídeo
  feito do zero.
- **Capítulos automáticos** a partir dos títulos dos slides, para a descrição do YouTube.
- **Áudio da aula:** redução de ruído, nivelamento da voz e a mesma meta de −16 LUFS.
- **Outras pessoas na gravação** (alunos, convidados): o app lista os trechos em que aparecem ou
  falam, com opção de cortar, borrar o rosto ou tirar o nome da tela. Publicar só com a
  autorização delas.

## 4. Editor (linha do tempo)

- Trilhas separadas: vídeo principal, sobreposições (PIP, títulos), narração, personagens, efeitos,
  música, legendas.
- Cortar, aparar, dividir, mover, duplicar; encaixe nas bordas e nas âncoras; desfazer sem limite.
- Volume por clipe e por trilha, com curva desenhada; fade de entrada e saída.
- Transições: corte seco, fusão, fade para preto ou branco, cortina, zoom.
- Títulos e textos com estilos salvos (lousa, selo "Filme real…", nome sob a pessoa, créditos).
- PIP: imagem ou vídeo sobre outro, com posição, tamanho, borda, sombra e animação.
- Movimento de câmera sobre fotos (zoom e deslocamento lentos, "Ken Burns").
- Velocidade do clipe (câmera lenta, acelerado) com o selo correspondente.
- Cor: brilho, contraste, sépia (para gravuras).
- Prévia em tempo real, em qualidade reduzida quando necessário.
- Marcadores e comentários na linha do tempo.

## 5. Som com as regras da casa

- Medidores sempre visíveis: volume integrado (meta −16 LUFS), pico (abaixo de −1 dBFS) e
  equilíbrio entre vozes (diferença de até 1,5 LU).
- Abaixamento automático: fundo pelo menos 26 dB abaixo da voz, frase por frase; efeitos fortes só
  nas pausas.
- Trecho marcado como "gravação original" (ex.: Armstrong) não aceita nada por baixo.
- Biblioteca de efeitos com origem e licença de cada um.
- O app nunca toca som sozinho; só quando o Marcelo aperta o play.

## 6. Fontes de imagem

- Gravação de simuladores HTML (Playwright): câmera, zoom e recorte animados, sem interface.
- Robô MJRoBot 3D e lousa (projeto `robozinho-3d`).
- Fotos, gravuras e clipes, com campo obrigatório de origem e licença; selo automático na imagem.
- Captura de tela e câmera, para aulas.
- Imagens e vídeos de modelos locais (skill `local-media-studio`).

## 7. Exportação

Predefinições:

| Destino | Formato |
|---|---|
| Original | 1080p, H.264 crf 17, AAC 192k, 30 fps |
| Celular | 720p, até 30 MB |
| WhatsApp | 720p, capa nos primeiros quadros |
| Site | 720p, com pôster JPG |
| Short | 1080×1920 |
| Legendas | SRT e VTT por língua |

- Cada exportação vira uma versão numerada (v1, v2…), sem apagar as anteriores.
- Comparação entre versões: lista dos trechos que mudaram, quadros lado a lado.
- Folha de contato automática para revisão.
- Publicação no YouTube pelo fluxo do skill `youtube-upload`: privado primeiro, idioma, aviso de
  IA, playlist, miniatura, legendas.

## 8. Arquitetura

- **Interface:** Swift + SwiftUI; prévia e composição com AVFoundation e Metal.
- **Motor:** os scripts Python que já existem (OmniVoice, Whisper, Playwright, mixagem, ffmpeg),
  organizados como um serviço local que o app chama. Nada é reescrito no começo.
- **Assistentes:** uma camada única "provedor de chat" com dois tipos, compatível com OpenAI e
  Anthropic.
- **Projeto:** uma pasta (ex.: no Dropbox) com `projeto.json` legível (cenas, falas, trilhas, clipes,
  âncoras, estilos, créditos) e as mídias ao lado. O Claude Code pode editar o mesmo JSON, e o app
  recarrega.

## 9. Etapas

| Etapa | Entrega | Teste |
|---|---|---|
| 1 | Linha do tempo com trilhas, cortes, volume, transições simples, exportação 1080p | abrir a Apollo 11 a partir das mídias e exportar igual |
| 2 | Títulos, legendas (SRT/VTT), PIP, movimento sobre fotos | refazer a Parte 1 |
| 2b | Vídeo bruto: importação longa, transcrição, cortar pelo texto, slides do PDF, professor em PIP, capítulos | editar uma aula do Meet de uma hora |
| 3 | Narração com voz clonada, escolha de tomadas, âncoras | trocar uma frase e ver as imagens acompanharem |
| 4 | Assistentes (Splash, Ollama, DeepSeek, Claude) e modo só local | escrever um roteiro curto com cada um |
| 5 | Som: medidores, abaixamento automático, biblioteca de efeitos | conferir as regras num vídeo novo |
| 6 | Gravação de simuladores, robô 3D | vídeo de um simulador do zero |
| 7 | Predefinições de exportação, versões, publicação no YouTube | um vídeo novo, do roteiro ao YouTube |

## 10. Perguntas em aberto

1. Nome do app.
2. Onde fica o código: repositório novo no GitHub (privado ou público)?
3. Música: usar só trilhas livres de direitos, ou também gerar música com modelo local?
4. Preciso suportar outro idioma de interface além do português?
5. Mac mínimo (chip, versão do macOS)?
6. Uma aula gravada do Meet (com os slides em PDF) para usar como teste da etapa 2b.

## Pasta do projeto (22/12/2026)

Cada projeto novo é uma pasta: `projeto.json`, `midias/` (cópias; no mesmo disco o macOS clona e não gasta espaço), `legendas/` (um .srt por língua, atualizado ao salvar) e `videos/` (lugar sugerido para exportar). Os originais nunca são movidos nem apagados. Os caminhos são relativos: a pasta pode mudar de lugar ou de computador. Projetos antigos, com um .json solto, continuam funcionando como estavam; "Salvar como…" cria a pasta.

## Títulos (22/12/2026)

Lista `titulos` no projeto.json, numa trilha própria. Três modelos: abertura, letreiro (nome e cargo) e créditos finais (depois do fim do vídeo, com fundo preto automático). O mesmo desenho serve ao preview e à exportação. O exportador grava sempre a taxa completa de quadros, também sobre imagem parada.

- "Título antes do vídeo" abre 4 s no começo e empurra clipes, títulos, legendas e marcadores (`Espaco.swift`). "Empurrar tudo a partir do cursor" faz o mesmo em qualquer ponto, dividindo os clipes que o atravessam.
- Cores: paleta pronta no painel, além do seletor do macOS.

## Movimento nas fotos (22/12/2026)

Cada foto pode aparecer inteira ou preencher a tela, e se mover devagar: aproximar, afastar, deslizar (4 direções) ou "do meu jeito", com quadros de início e fim arrastáveis no painel. `Movimento.swift` faz as contas para o preview, a exportação e o painel. A foto é preparada no tamanho do momento mais próximo (até 4096 px). Dividir um clipe continua o movimento no pedaço seguinte.

## Pequeno num canto, PIP (22/12/2026)

Um vídeo ou foto pode ficar pequeno por cima do resto: lugar, tamanho, forma (reta, redonda, círculo) e borda. O clipe coberto por outro vai sozinho para uma trilha por cima. Projetos com PIP usam o compositor próprio (`Pip.swift`, Core Image); os demais seguem no montador do sistema. Com isto a etapa 2 está completa.

## Narração escrita (22/12/2026)

Um texto preso a uma foto ou vídeo, ou solto a partir do cursor, vira voz (OmniVoice local) e legendas com os tempos das palavras. Três tomadas por frase; o Whisper escolhe. A foto espera a fala terminar e o resto anda junto. `Recursos/narrador/narrador.py` é um programa auxiliar que fica aberto dois minutos depois do último pedido. Vozes: Marcelo (pt, en, es) e as pastas de `~/.claude/skills/video-voices/voices`.

## Apresentação com notas (22/12/2026)

Arquivo → Importar apresentação (.pptx): cada slide visível vira uma imagem (LibreOffice com perfil próprio, ou o PDF de mesmo nome ao lado, se não for mais antigo) e as notas viram narrações por confirmar. A janela Roteiro mostra tudo em ordem para revisar e gerar; cada fala entra no projeto assim que fica pronta. Animações e vídeos dos slides não são importados.

## Animação dos slides (22/12/2026)

As partes de um slide entram quando a fala chega nelas, com contorno de destaque e uma bolinha que segue as setas. `formas.py` lê as formas do .pptx e as junta em blocos; um modelo local diz em que frase cada bloco é tratado (sem modelo, por palavras em comum). Cada passo fica preso a uma palavra da narração. O LibreOffice desenha o slide como está antes de cada passo; só o pedaço que muda é guardado (`midias/animacao-*.png`) e se desfaz quando o passo chega. Se a ordem muda, os pedaços são refeitos. Véus transparentes ficam sempre à vista. Slides que não combinam com o PowerPoint, ou imagens soltas, aceitam áreas marcadas à mão. As animações do próprio PowerPoint não são lidas.

## Limpar gravação (etapa 2b, 22/12/2026)
- `Limpeza.swift` (núcleo) e `LimpezaApp.swift` (janela). O projeto guarda em `gravacoes` as palavras ouvidas e os cortes de cada gravação, com os tempos do arquivo original.
- Análise: Whisper local, sem os nomes no pedido (com eles repete palavras em gravações compridas); pausas de mais de 2 s; palavras repetidas; e duas passagens do modelo local, uma só para trechos pessoais (que prevalece) e outra para avisos, problemas técnicos e conversa.
- Nada é cortado sem decisão. "Aplicar" tira os trechos de todas as trilhas, fecha os espaços e é um só desfazer; "Trazer de volta" recupera um trecho.
- Os cortes caem no ponto mais silencioso perto do limite, e o som desce e sobe em 8 ms para não estalar.
- Falta: capítulos e resumo da aula.

## Cópia automática (recuperação)
- O que não foi salvo é copiado, cerca de 2 s depois de cada mudança, para `~/Library/Application Support/Estudio/recuperacao`. O `projeto.json` não é tocado.
- Se o app fechar de repente, ao abrir ele oferece recuperar. Salvar, sair respondendo à pergunta ou abrir outro projeto apaga a cópia.
- Os painéis recebem o clipe, o título ou a legenda, nunca a posição na lista: posições mudam ao cortar e desfazer.

## Abertura e fechamento (23/12/2026)

Linha do tempo → Abertura e fechamento… (também no painel da direita e no botão direito de um clipe). A pessoa escolhe o PowerPoint da aula; o slide 1 vira o cartão de abertura e o último visível, o de fechamento (`Apresentacao.ler(soPontas:)`, o arquivo só é lido). Também aceita uma imagem.

O padrão reproduz as aulas editadas do Marcelo (medido em "Class 1" e "Class 17"): 4 s, sem som, movimento de aproximação; zoom borrado de 0,5 s para a aula; corte seco para o cartão final. Tudo pode ser mudado; as escolhas ficam lembradas.

`Clipe.cartao` marca o clipe. A abertura empurra o vídeo com títulos, legendas e marcadores; cortar ou devolver trechos em Limpar gravação não encurta nem divide os cartões. O zoom borrado passa pelo `Compositor` (exportação medida: 89 s de vídeo em 6 s).

## Legendas da aula e nomes (23/12/2026)

Numa gravação já analisada em Limpar gravação, "Gerar legendas da fala…" oferece criar as legendas na hora com a transcrição que já existe (só do que ficou no vídeo, no tempo da linha do tempo).

Corrigir nomes…: o modelo local lê as legendas em blocos de 60 e sugere trocas de nomes e siglas escritos pelo som. Recebe a lista de nomes da pessoa e as siglas dos slides (`slides_da_aula`, gravado ao pôr a abertura). Vêm marcadas só as trocas por um nome da lista que soa parecido; o resto fica para a pessoa decidir. Nada muda antes de Corrigir. Medido na aula 17c: 833 legendas em 9 s, cerca de 60 sugestões.

### Tradução que não perde tudo

Se o modelo não responde a uma legenda, o app pergunta de novo sem JSON; se ainda faltar (até 5%), ela fica no original e a mensagem dá o tempo. Se uma língua falha, a que já ficou pronta entra no projeto. Medido na aula 17c (833 legendas, Splash): cerca de 2 minutos por língua.

### Exportar uma aula

"Aula 1080p" (3 Mbit/s): numa gravação do Meet em 720p, o Original 1080p dá 3,4 GB para 51 min sem ganho visível. As legendas saem ao lado do vídeo em SRT e VTT, uma por língua.

## Instalação (23/12/2026)

Versão 1.0, com ícone próprio (`Recursos/icone/gera_icone.py`), em `/Applications/Video Editor Studio.app`. `./instalar.sh` compila e troca o app, só com ele fechado; a versão anterior fica em `build/anterior/`.

## Manual e vídeo (23/12/2026)

`manual/MANUAL.md` é o texto a editar; `gera_html.py` faz a página única que vai dentro do app (menu Ajuda). O vídeo de apresentação foi montado no próprio app, no projeto `~/video/projetos/Manual do Video Editor Studio`, e não entra no repositório. As telas vêm do app de verdade, com uma aula inventada: `ESTUDIO_TELAS=pasta ESTUDIO_FASE=geral|aula|edicao|roteiro|filme`. `ESTUDIO_PRODUZ=saida.mp4` gera as vozes que faltam e exporta sem abrir a janela.

## Outro Mac e vozes criadas no app (23/12/2026)

`./pacote.sh` faz `build/pacote/<data>/Video-Editor-Studio.zip`, com o `uv` dentro. Ajuda → Preparar este Mac… roda `Recursos/preparar/preparar.sh`: Python, Whisper, OmniVoice e ffmpeg em `~/Library/Application Support/Estudio/programas` (versões fixas em `requisitos.txt`, com hash), LibreOffice e Ollama em Aplicativos (só com a assinatura de quem os faz). Um modelo que já esteja no Ollama serve. Instalado de verdade num M1 com 16 GB.

Ajuda → Vozes… grava ou importa uma amostra e a guarda em `~/Library/Application Support/Estudio/vozes`, um par .wav e .txt por língua. `Ferramentas.swift` procura primeiro os programas que a pessoa já tinha. Teste: `ESTUDIO_PROGRAMAS=pasta ESTUDIO_OUTROMAC=pasta`.

## Pacote com manual em PDF e vídeo novo (24/12/2026)

`empacotar.sh` gera também o PDF (`manual/gera_pdf.py`, com o Chrome). Ele vai dentro do app (Ajuda → Manual em PDF) e ao lado do app no zip do `pacote.sh`, que agora é uma pasta. O vídeo de apresentação passou para o projeto `~/video/projetos/Manual do Video Editor Studio`; o pacote leva a versão de celular. No Roteiro, Marcar todos e Desmarcar todos foram para o rodapé: a barra não cabia numa janela de 1380 pontos.
