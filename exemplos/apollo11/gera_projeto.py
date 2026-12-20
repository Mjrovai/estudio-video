"""Gera o projeto de teste da etapa 1: a Apollo 11 (Parte 2) remontada a partir das mídias.
Imagem: o vídeo sem som (work/mudo.mp4) cortado nas cenas. Som: cada frase da narração e do robô
na posição do filme, Armstrong e o fundo (efeitos já com o recuo sob a voz), de work/trilhas/.
Uso: python3 gera_projeto.py [pasta do episódio]  ->  <pasta>/estudio/projeto.json"""
import json,sys,uuid
from pathlib import Path
E2=Path(sys.argv[1] if len(sys.argv)>1 else Path.home()/"video/apollo11-historia")
L=json.loads((E2/"work/linha.json").read_text()); T=json.loads((E2/"work/trilhas/trilhas.json").read_text())
dur=float(L["TOT"]); S=sorted(L["S"].items(),key=lambda k:k[1][0])
cortes=[0.0]+[round((S[i][1][1]+S[i+1][1][0])/2,4) for i in range(len(S)-1)]+[dur]
img=[{"id":str(uuid.uuid4()),"nome":S[i][0],"arquivo":str(E2/"work/mudo.mp4"),"inicio":cortes[i],"de":cortes[i],"duracao":round(cortes[i+1]-cortes[i],4)} for i in range(len(S))]
def frase(f): return {"id":str(uuid.uuid4()),"nome":f["frase"],"arquivo":f["arquivo"],"inicio":f["inicio"],"de":0,"duracao":f["duracao"]}
tr=[{"id":"imagem","nome":"Imagem","tipo":"video","clipes":img},
    {"id":"narracao","nome":"Narração","tipo":"audio","clipes":[frase(f) for f in T["frases"] if not f["robo"]]},
    {"id":"robo","nome":"MJRoBot","tipo":"audio","clipes":[frase(f) for f in T["frases"] if f["robo"]]},
    {"id":"armstrong","nome":"Armstrong (NASA)","tipo":"audio","clipes":[{"id":str(uuid.uuid4()),"nome":"Armstrong","arquivo":str(E2/"work/trilhas/armstrong.wav"),"inicio":0,"de":0,"duracao":dur}]},
    {"id":"fundo","nome":"Efeitos","tipo":"audio","clipes":[{"id":str(uuid.uuid4()),"nome":"Efeitos","arquivo":str(E2/"work/trilhas/fundo.wav"),"inicio":0,"de":0,"duracao":dur}]}]
o=E2/"estudio"; o.mkdir(exist_ok=True)
json.dump({"versao":1,"nome":"Apollo 11: a viagem de verdade (Parte 2)","formato":{"largura":1920,"altura":1080,"fps":30},"trilhas":tr},open(o/"projeto.json","w"),ensure_ascii=False,indent=1)
print(o/"projeto.json",len(img),"cenas",sum(len(t["clipes"]) for t in tr),"clipes",dur,"s")
