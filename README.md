# Video Editor Studio

App para Mac de edição e geração de vídeos, feito para uso pessoal: aulas gravadas, histórias narradas e vídeos para o YouTube. Quase tudo roda no próprio Mac.

## O que faz

- Linha do tempo com trilhas, cortes, transições, títulos, imagem sobre imagem e movimento em fotos.
- Limpeza de gravações de aula (pausas, trechos que não são aula, nomes de pessoas) a partir da transcrição.
- Abertura e fechamento a partir dos slides originais.
- Legendas, correção de nomes técnicos e tradução para inglês e espanhol.
- Narração com voz clonada, importação de PowerPoint, animação de slides e roteiro com ajuda de IA.
- Exportação em predefinições, inclusive "Aula 1080p (YouTube)", com as legendas em arquivos separados.

## Manual

[manual/MANUAL.md](manual/MANUAL.md). No app, menu Ajuda → Manual do Video Editor Studio. O `empacotar.sh` gera a página a partir desse texto.

## Instalar

Com o Video Editor Studio fechado:

```bash
./instalar.sh
```

Precisa das Command Line Tools da Apple (não precisa do Xcode) e do macOS 15 ou mais novo. O `empacotar.sh` só compila, sem instalar.

## Programas que o app usa

Ficam fora deste repositório. Sem um deles, só a função correspondente para.

| Função | Programa | Onde o app procura |
|---|---|---|
| Transcrição | mlx_whisper e ffmpeg | `~/miniconda3/bin`, `/opt/homebrew/bin` |
| Narração | OmniVoice e amostras de voz | `~/video/Omnivoice`, `~/.claude/skills/video-voices/voices` |
| Slides | LibreOffice | `/Applications` |
| Tradução, limpeza e roteiro | Splash ou Ollama | `localhost:8085` e `localhost:11434` |

A IA usada pelo app roda toda neste Mac; ele não usa serviços pagos nem chaves. Vídeos, aulas e vozes não entram neste repositório.

## Créditos

Código gerado por Claude Opus 5.5 e Claude Opus 5.6 (Anthropic), sob a direção de Marcelo Rovai.

O projeto completo está em [ESPECIFICACAO.md](ESPECIFICACAO.md).
