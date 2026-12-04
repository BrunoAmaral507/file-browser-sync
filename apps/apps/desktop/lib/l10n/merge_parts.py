#!/usr/bin/env python3
"""Junta lib/l10n/parts/*_{pt,en}.json em app_pt.arb / app_en.arb.

Cada tela tem o seu par de arquivos (chaves com o prefixo da tela), para
duas pessoas mexendo em telas diferentes não brigarem pelo mesmo ARB. Depois
de editar uma parte: `python3 lib/l10n/merge_parts.py && flutter gen-l10n`.
Chave repetida entre partes é erro. As entradas "@chave" (placeholders,
descrição) ficam na parte pt, que é o modelo.
"""
import json, pathlib, sys

here = pathlib.Path(__file__).parent
for lang in ("pt", "en"):
    out = {"@@locale": lang}
    for part in sorted((here / "parts").glob(f"*_{lang}.json")):
        data = json.loads(part.read_text(encoding="utf-8"))
        for k, v in data.items():
            if k in out:
                sys.exit(f"chave repetida {k} em {part.name}")
            out[k] = v
    (here / f"app_{lang}.arb").write_text(
        json.dumps(out, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
