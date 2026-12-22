"""Números por extenso viram dígitos, para comparar a fala com o que o Whisper escreve. Copiado do skill simulator-video."""
NUMS = {"pt": "zero um dois tres quatro cinco seis sete oito nove dez",
        "en": "zero one two three four five six seven eight nine ten",
        "es": "cero uno dos tres cuatro cinco seis siete ocho nueve diez"}


_UN = {"en": "zero one two three four five six seven eight nine",
       "pt": "zero um dois tres quatro cinco seis sete oito nove",
       "es": "cero uno dos tres cuatro cinco seis siete ocho nueve"}
_TEENS = {"en": "ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen",
          "pt": "dez onze doze treze quatorze quinze dezesseis dezessete dezoito dezenove",
          "es": "diez once doce trece catorce quince dieciseis diecisiete dieciocho diecinueve"}
_TENS = {"en": "twenty thirty forty fifty sixty seventy eighty ninety",
         "pt": "vinte trinta quarenta cinquenta sessenta setenta oitenta noventa",
         "es": "veinte treinta cuarenta cincuenta sesenta setenta ochenta noventa"}
_EXTRA = {"pt": {"uma": 1, "duas": 2, "catorze": 14}, "es": {"una": 1}, "en": {}}
_E = {"pt": "e", "es": "y", "en": ""}
_PCT = {"percent", "porcento", "cento", "ciento"}


def numeros(toks, lingua="pt"):
    """Troca números por extenso por dígitos ("fifty two", "cinquenta e dois" -> "52") e
    tira "percent"/"por cento", para comparar a fala com o que o whisper escreve ("52 %")."""
    lg = lingua if lingua in _UN else "en"
    val = {w: i for i, w in enumerate(_UN[lg].split())}
    val.update({w: 10 + i for i, w in enumerate(_TEENS[lg].split())})
    val.update(_EXTRA[lg])
    dez = {w: 20 + 10 * i for i, w in enumerate(_TENS[lg].split())}
    out, i = [], 0
    while i < len(toks):
        w = toks[i]
        if w in dez:
            n = dez[w]; j = i + 1
            if j < len(toks) and _E[lg] and toks[j] == _E[lg] and j + 1 < len(toks) and val.get(toks[j + 1], 99) < 10:
                n += val[toks[j + 1]]; j += 2
            elif j < len(toks) and val.get(toks[j], 99) < 10 and toks[j] not in ("zero", "cero"):
                n += val[toks[j]]; j += 1
            out.append(str(n)); i = j; continue
        if w in val:
            out.append(str(val[w]))
        elif w == "por" and i + 1 < len(toks) and toks[i + 1] in _PCT:
            i += 1
        elif w not in _PCT:
            out.append(w)
        i += 1
    return out
