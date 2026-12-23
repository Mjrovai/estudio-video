#!/usr/bin/env python3
"""Gera Manual.html (um arquivo só, com as telas dentro) a partir de MANUAL.md. Uso: python3 gera_html.py"""
import base64, html, os, re
A = os.path.dirname(os.path.abspath(__file__)); os.chdir(A)
def ident(t): return re.sub(r'[^\w\- ]', '', t.lower()).strip().replace(' ', '-')
def linha(t):
    t = html.escape(t, quote=False)
    t = re.sub(r'`([^`]+)`', r'<code>\1</code>', t); t = re.sub(r'\*\*(.+?)\*\*', r'<strong>\1</strong>', t)
    return re.sub(r'\[([^\]]+)\]\(([^)]+)\)', r'<a href="\2">\1</a>', t)
def figura(alt, arq):
    b = base64.b64encode(open(arq, 'rb').read()).decode()
    c = ' class="estreita"' if 'painel' in arq else ''
    return f'<figure{c}><img src="data:image/jpeg;base64,{b}" alt="{html.escape(alt)}"><figcaption>{html.escape(alt)}</figcaption></figure>'
L = open('MANUAL.md', encoding='utf-8').read().split('\n')
sai, indice, lede, i, aberta = [], [], [], 0, False
while i < len(L):
    s = L[i]
    if s.startswith('# '): titulo = s[2:]
    elif s.startswith('## '):
        if aberta: sai.append('</section>')
        t = s[3:]; indice.append(t); aberta = True
        sai.append(f'<section id="{ident(t)}"><h2>{linha(t)}</h2>')
    elif s.startswith('### '): sai.append(f'<h3 id="{ident(s[4:])}">{linha(s[4:])}</h3>')
    elif m := re.match(r'!\[(.*)\]\((.*)\)$', s): sai.append(figura(*m.groups()))
    elif s.startswith('> '): sai.append(f'<p class="note">{linha(s[2:])}</p>')
    elif s.startswith('|'):
        r = []
        while i < len(L) and L[i].startswith('|'): r.append([linha(c.strip()) for c in L[i].strip('|').split('|')]); i += 1
        sai.append('<div class="tab"><table><thead><tr>' + ''.join(f'<th>{c}</th>' for c in r[0]) + '</tr></thead><tbody>' + ''.join('<tr>' + ''.join(f'<td>{c}</td>' for c in x) + '</tr>' for x in r[2:]) + '</tbody></table></div>'); continue
    elif re.match(r'(- |\d+\. )', s):
        n = s[0].isdigit(); tag = 'ol' if n else 'ul'; ini = f' start="{int(s.split(".")[0])}"' if n else ''
        sai.append(f'<{tag}{ini}>')
        while i < len(L) and re.match(r'\d+\. ' if n else r'- ', L[i]): sai.append('<li>' + linha(re.sub(r'^(- |\d+\. )', '', L[i])) + '</li>'); i += 1
        sai.append(f'</{tag}>'); continue
    elif s.strip(): (sai if indice else lede).append(f'<p>{linha(s)}</p>')
    i += 1
if aberta: sai.append('</section>')
m = open('modelo.html', encoding='utf-8').read()
m = m.replace('{{TITULO}}', titulo).replace('{{LEDE}}', ''.join(lede)).replace('{{INDICE}}', ''.join(f'<li><a href="#{ident(t)}">{linha(t)}</a></li>' for t in indice)).replace('{{CORPO}}', '\n'.join(sai))
faltam = [h for h in re.findall(r'href="#([^"]+)"', m) if f'id="{h}"' not in m]
assert not faltam, faltam
open('Manual.html', 'w', encoding='utf-8').write(m); print('Manual.html', len(m) // 1024, 'KB')
