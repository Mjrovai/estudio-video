#!/usr/bin/env python3
"""Gera "Manual do Video Editor Studio.pdf" a partir de Manual.html, com o Chrome. Precisa do playwright (~/.venvs/mjrobot-video)."""
from pathlib import Path
from playwright.sync_api import sync_playwright
A = Path(__file__).resolve().parent
with sync_playwright() as p:
    b = p.chromium.launch(channel="chrome"); g = b.new_page(color_scheme="light")
    g.goto((A / "Manual.html").as_uri()); g.emulate_media(media="print"); g.wait_for_timeout(800)
    g.pdf(path=str(A / "Manual do Video Editor Studio.pdf"), format="A4", print_background=True, outline=True, tagged=True,
          margin=dict(top="15mm", bottom="15mm", left="14mm", right="14mm")); b.close()
print("Manual do Video Editor Studio.pdf")
