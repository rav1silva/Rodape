"""Gera docs/Rodape-Documentacao.pdf a partir do README e da documentação técnica.

Parte I  = README.md (a partir de "## Integrantes")
Parte II = docs/documentacao-tecnica.md (sem o título e o sumário próprios)

Uso (na raiz do repositório):
    python docs/gerar_documentacao_pdf.py

Requer o pacote `markdown` (pip install markdown) e o Microsoft Edge ou o
Google Chrome instalados. Precisa de internet para baixar as fontes do Google
Fonts e o Mermaid (diagrama do banco de dados).
"""

from __future__ import annotations

import datetime as dt
import html
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

import markdown

RAIZ = Path(__file__).resolve().parent.parent
README = RAIZ / "README.md"
TECNICA = RAIZ / "docs" / "documentacao-tecnica.md"
SAIDA = RAIZ / "docs" / "Rodape-Documentacao.pdf"
REPO_URL = "https://github.com/rav1silva/Rodape/blob/main/"

NAVEGADORES = [
    r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
    r"C:\Program Files\Microsoft\Edge\Application\msedge.exe",
    r"C:\Program Files\Google\Chrome\Application\chrome.exe",
    "msedge",
    "google-chrome",
    "chromium",
]

MESES = [
    "janeiro", "fevereiro", "março", "abril", "maio", "junho", "julho",
    "agosto", "setembro", "outubro", "novembro", "dezembro",
]


def slug_github(valor: str, separador: str = "-") -> str:
    """Mesmo formato de âncora que o GitHub gera para os títulos."""
    valor = re.sub(r"<[^>]+>", "", valor)
    valor = html.unescape(valor).strip().lower()
    valor = re.sub(r"[^\w\- ]", "", valor)
    return valor.replace(" ", separador)


ITEM_LISTA = re.compile(r"^\s*([-*+]|\d+\.)\s")


def separar_listas(texto: str) -> str:
    """Põe uma linha em branco antes de listas coladas num parágrafo.

    O GitHub aceita a lista logo abaixo do texto; o Python-Markdown não.
    """
    saida: list[str] = []
    em_codigo = False
    for linha in texto.split("\n"):
        if linha.lstrip().startswith("```"):
            em_codigo = not em_codigo
        anterior = saida[-1] if saida else ""
        if (
            not em_codigo
            and ITEM_LISTA.match(linha)
            and not linha.startswith(" ")
            and anterior.strip()
            and not ITEM_LISTA.match(anterior)
            and not anterior.startswith((" ", "|", ">", "#"))
        ):
            saida.append("")
        saida.append(linha)
    return "\n".join(saida)


def converter(texto: str) -> tuple[str, list]:
    texto = separar_listas(texto)
    md = markdown.Markdown(
        extensions=["tables", "fenced_code", "sane_lists", "toc", "md_in_html"],
        extension_configs={"toc": {"slugify": slug_github}},
    )
    corpo = md.convert(texto)
    return corpo, md.toc_tokens


def ajustar_links(corpo: str, prefixo: str, base: Path) -> str:
    """Prefixa as âncoras da parte e troca caminhos relativos por links do GitHub."""
    corpo = re.sub(r'(<h[1-6][^>]*\sid=")', rf"\g<1>{prefixo}", corpo)

    def href(m: re.Match) -> str:
        alvo = html.unescape(m.group(1))
        if alvo.startswith("#"):
            return f'href="#{prefixo}{alvo[1:]}"'
        if re.match(r"^[a-z]+:", alvo):
            return m.group(0)
        caminho, _, ancora = alvo.partition("#")
        destino = (base / caminho).resolve()
        if destino == README.resolve():
            return f'href="#p1-{ancora}"' if ancora else 'href="#parte-1"'
        if destino == TECNICA.resolve():
            return f'href="#p2-{ancora}"' if ancora else 'href="#parte-2"'
        try:
            relativo = destino.relative_to(RAIZ).as_posix()
        except ValueError:
            return m.group(0)
        return f'href="{REPO_URL}{relativo}"'

    corpo = re.sub(r'href="([^"]+)"', href, corpo)

    def src(m: re.Match) -> str:
        alvo = html.unescape(m.group(1))
        if re.match(r"^[a-z]+:", alvo):
            return m.group(0)
        return f'src="{imagem_reduzida((base / alvo).resolve()).as_uri()}"'

    return re.sub(r'src="([^"]+)"', src, corpo)


PASTA_IMAGENS = Path(tempfile.mkdtemp(prefix="rodape-pdf-"))


def imagem_reduzida(caminho: Path, lado_max: int = 1400) -> Path:
    """Copia a imagem como JPEG menor, para o PDF não ficar pesado."""
    try:
        from PIL import Image
    except ImportError:
        return caminho
    destino = PASTA_IMAGENS / (caminho.stem + ".jpg")
    with Image.open(caminho) as img:
        img = img.convert("RGB")
        img.thumbnail((lado_max, lado_max))
        img.save(destino, "JPEG", quality=82, optimize=True)
    return destino


def mermaid(corpo: str) -> str:
    """Troca os blocos ```mermaid por um elemento que o Mermaid renderiza."""
    def troca(m: re.Match) -> str:
        return (
            f'<figure class="diagrama"><pre class="mermaid">{m.group(1)}</pre>'
            "<figcaption>Figura 1 — Modelo lógico do banco de dados "
            "(tabelas e colunas usadas pelo app).</figcaption></figure>"
        )

    return re.sub(
        r'<pre><code class="language-mermaid">(.*?)</code></pre>',
        troca,
        corpo,
        flags=re.S,
    )


def parte_readme() -> tuple[str, list]:
    texto = README.read_text(encoding="utf-8")
    inicio = texto.index("## Integrantes")
    texto = texto[inicio:]
    # O rodapé do README repete o slogan da capa.
    texto = re.split(r"\n---\s*\n", texto)[0]
    corpo, toc = converter(texto)
    return ajustar_links(corpo, "p1-", README.parent), toc


def parte_tecnica() -> tuple[str, list]:
    texto = TECNICA.read_text(encoding="utf-8")
    texto = re.sub(r"^# .*\n", "", texto, count=1)
    # Remove o sumário próprio (até a primeira linha ---).
    texto = re.sub(r"## Sumário\n.*?\n---\s*\n", "", texto, count=1, flags=re.S)
    corpo, toc = converter(texto)
    corpo = mermaid(corpo)
    return ajustar_links(corpo, "p2-", TECNICA.parent), toc


def sumario(toc: list, prefixo: str, niveis: int) -> str:
    itens = []
    for h in toc:
        itens.append(
            f'<li class="n1"><a href="#{prefixo}{h["id"]}">{h["name"]}</a></li>'
        )
        if niveis > 1:
            for sub in h["children"]:
                itens.append(
                    f'<li class="n2"><a href="#{prefixo}{sub["id"]}">{sub["name"]}</a></li>'
                )
    return "\n".join(itens)


def versao_app() -> str:
    pubspec = RAIZ / "rodape-app" / "rodape" / "pubspec.yaml"
    m = re.search(r"^version:\s*([\d.]+)", pubspec.read_text(encoding="utf-8"), re.M)
    return m.group(1) if m else ""


CSS = """
@page { size: A4; margin: 18mm 16mm 18mm 16mm; }
@page :first { margin: 0; }
:root {
  --tinta: #141A21; --papel: #F4EFE6; --papel2: #FBF8F2;
  --vinho: #8A2E3B; --petroleo: #1F6F68; --oliva: #5E6B3A;
  --mostarda: #D9A52B; --laranja: #CF5A2E; --cinza: #4A5560;
}
* { box-sizing: border-box; }
html { -webkit-print-color-adjust: exact; print-color-adjust: exact; }
body { font-family: 'IBM Plex Sans', sans-serif; font-size: 10pt; line-height: 1.6;
       color: var(--tinta); margin: 0; }
a { color: var(--petroleo); }
h1, h2, h3, h4 { font-family: 'Saira Condensed', sans-serif; line-height: 1.15;
                 break-after: avoid; }
h2 { font-size: 21pt; font-weight: 700; text-transform: uppercase; margin: 26px 0 10px;
     padding-bottom: 4px; border-bottom: 2px solid var(--tinta); }
h3 { font-size: 14pt; font-weight: 700; color: var(--laranja); margin: 20px 0 8px; }
h4 { font-size: 12pt; font-weight: 700; margin: 16px 0 6px; }
p { margin: 0 0 9px; }
ul, ol { margin: 0 0 10px; padding-left: 20px; }
li { margin-bottom: 3px; }
code { font-family: 'IBM Plex Mono', monospace; font-size: 8.4pt; background: #EFE9DD;
       padding: 1px 4px; border-radius: 2px; overflow-wrap: anywhere; }
pre { background: #F3EEE3; border-left: 4px solid var(--mostarda); padding: 10px 14px;
      font-size: 8.2pt; line-height: 1.55; white-space: pre-wrap; break-inside: avoid; }
pre code { background: none; padding: 0; font-size: inherit; }
blockquote { margin: 0 0 12px; padding: 8px 14px; border-left: 4px solid var(--petroleo);
             background: var(--papel2); }
table { width: 100%; border-collapse: collapse; margin: 6px 0 14px; font-size: 8.8pt; }
th { background: var(--tinta); color: #fff; text-align: left; padding: 6px 8px;
     font-weight: 600; }
td { padding: 6px 8px; border-bottom: 1px solid #E2DACB; vertical-align: top;
     overflow-wrap: anywhere; }
tr:nth-child(even) td { background: var(--papel2); }
tr { break-inside: avoid; }
td img { max-width: 100%; height: auto; }
img { max-width: 100%; }
hr { display: none; }

/* Capa */
.capa { height: 296.5mm; width: 100%; background: var(--papel); position: relative;
        break-after: page; overflow: hidden; }
.lombadas { position: absolute; left: 0; top: 0; bottom: 0; width: 14mm; display: flex;
            flex-direction: column; }
.lombadas span { flex: 1; }
.capa-conteudo { position: absolute; left: 22mm; right: 22mm; top: 34mm; bottom: 22mm;
                 display: flex; flex-direction: column; }
.faixa { display: flex; width: 48mm; height: 2.6mm; margin-bottom: 7mm; }
.faixa span { flex: 1; }
.rotulo { font-family: 'IBM Plex Mono', monospace; font-size: 8.5pt; letter-spacing: 2px;
          color: var(--petroleo); text-transform: uppercase; }
.capa h1 { font-size: 68pt; font-weight: 800; margin: 2mm 0 0; letter-spacing: -1px; }
.subtitulo { font-family: 'Saira Condensed', sans-serif; font-weight: 700; font-size: 22pt;
             color: var(--cinza); text-transform: uppercase; margin-top: 2mm; }
.lema { font-style: italic; font-size: 13pt; margin-top: 9mm; }
.lema2 { font-family: 'Saira Condensed', sans-serif; font-weight: 700; font-size: 15pt;
         color: var(--laranja); text-transform: uppercase; margin-top: 3mm; }
.meta { margin-top: auto; border-top: 2px solid var(--tinta); padding-top: 5mm; }
.meta table { font-size: 9.5pt; margin: 0; }
.meta td { border: 0; padding: 2.4px 0; background: none !important; }
.meta td:first-child { font-family: 'IBM Plex Mono', monospace; font-size: 7.5pt;
                       letter-spacing: 1.5px; color: var(--cinza); text-transform: uppercase;
                       width: 38mm; padding-top: 4px; }

/* Sumário */
.sumario { break-after: page; }
.sumario h2 { margin-top: 0; }
.sumario .parte { font-family: 'IBM Plex Mono', monospace; font-size: 8.5pt; letter-spacing: 2px;
                  color: var(--petroleo); text-transform: uppercase; margin: 14px 0 4px; }
.sumario ul { list-style: none; padding: 0; margin: 0; }
.sumario li { border-bottom: 1px dotted #CFC6B6; margin: 0; padding: 3px 0; }
.sumario li a { color: var(--tinta); text-decoration: none; }
.sumario li.n2 { padding-left: 16px; font-size: 8.6pt; }
.sumario li.n2 a { color: var(--cinza); }

/* Abertura das partes */
.abertura { border-left: 6px solid var(--petroleo); padding: 2px 0 2px 16px; margin: 0 0 14px; }
.abertura .rotulo { color: var(--cinza); }
.abertura h1 { font-size: 34pt; font-weight: 800; text-transform: uppercase; margin: 0; }
.parte-doc { break-before: page; }
.parte-doc > h2:first-of-type, .abertura + h2 { margin-top: 10px; }

/* Diagrama */
.diagrama { margin: 10px 0 16px; text-align: center; break-inside: avoid; break-before: page; }
.diagrama pre.mermaid { background: none; border: 0; padding: 0; white-space: pre; }
.diagrama svg { max-width: 100% !important; max-height: 235mm; height: auto; }
.diagrama figcaption { font-style: italic; font-size: 9pt; color: var(--cinza); margin-top: 6px; }
"""


def montar_html() -> str:
    corpo1, toc1 = parte_readme()
    corpo2, toc2 = parte_tecnica()
    hoje = dt.date.today()
    data = f"{hoje.day} de {MESES[hoje.month - 1]} de {hoje.year}"
    cores = ["vinho", "petroleo", "oliva", "mostarda", "laranja"]
    lombadas = "".join(f'<span style="background:var(--{c})"></span>' for c in cores)
    versao = versao_app()

    meta = [
        ("Instituição", "PUC Minas · Campus Coração Eucarístico"),
        ("Curso", "Engenharia de Computação"),
        ("Disciplina", "Desenvolvimento Mobile"),
        ("Integrantes", "Leonardo de Souza Fernandes · Lucas · Ravi Dornelas e Silva"),
        ("Orientação", "Ilo Amy Saldanha Rivero"),
        ("Tecnologias", "Flutter · Dart · Supabase · Mercado Pago"),
        ("Repositório", '<a href="https://github.com/rav1silva/Rodape">github.com/rav1silva/Rodape</a>'),
        ("Instagram", '<a href="https://www.instagram.com/rodape_app/">@rodape_app</a>'),
    ]
    if versao:
        meta.append(("Versão do app", versao))
    meta.append(("Data", data))
    linhas_meta = "".join(f"<tr><td>{k}</td><td>{v}</td></tr>" for k, v in meta)

    return f"""<!DOCTYPE html>
<html lang="pt-BR">
<head>
<meta charset="utf-8">
<title>Rodapé — Documentação</title>
<link rel="preconnect" href="https://fonts.googleapis.com">
<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
<link href="https://fonts.googleapis.com/css2?family=IBM+Plex+Mono:wght@400;500&family=IBM+Plex+Sans:ital,wght@0,400;0,600;0,700;1,400&family=Saira+Condensed:wght@600;700;800&display=block" rel="stylesheet">
<style>{CSS}</style>
</head>
<body>
<section class="capa">
  <div class="lombadas">{lombadas}</div>
  <div class="capa-conteudo">
    <div class="faixa">{lombadas}</div>
    <div class="rotulo">Documentação do projeto</div>
    <h1>RODAPÉ</h1>
    <div class="subtitulo">Troca de livros entre leitores</div>
    <div class="lema">“Passe adiante. Resgate quando quiser.”</div>
    <div class="lema2">Todo livro merece outro leitor.</div>
    <div class="meta"><table>{linhas_meta}</table></div>
  </div>
</section>

<section class="sumario">
  <h2>Sumário</h2>
  <div class="parte">Parte I — Visão do produto</div>
  <ul>{sumario(toc1, "p1-", 1)}</ul>
  <div class="parte">Parte II — Documentação técnica</div>
  <ul>{sumario(toc2, "p2-", 2)}</ul>
</section>

<section class="parte-doc" id="parte-1">
  <div class="abertura"><div class="rotulo">Parte I</div><h1>Visão do produto</h1></div>
  {corpo1}
</section>

<section class="parte-doc" id="parte-2">
  <div class="abertura"><div class="rotulo">Parte II</div><h1>Documentação técnica</h1></div>
  {corpo2}
</section>

<script type="module">
  import mermaid from "https://cdn.jsdelivr.net/npm/mermaid@11/dist/mermaid.esm.min.mjs";
  mermaid.initialize({{
    startOnLoad: false,
    theme: "base",
    themeVariables: {{
      fontFamily: "IBM Plex Sans, sans-serif", fontSize: "11px",
      primaryColor: "#F4EFE6", primaryBorderColor: "#1F6F68",
      lineColor: "#4A5560", tertiaryColor: "#FBF8F2"
    }},
    er: {{ useMaxWidth: true }}
  }});
  await document.fonts.ready;
  await mermaid.run({{ querySelector: ".mermaid" }});
  document.body.dataset.pronto = "1";
</script>
</body>
</html>
"""


def navegador() -> str:
    for caminho in NAVEGADORES:
        if Path(caminho).exists() or shutil.which(caminho):
            return caminho
    sys.exit("Edge ou Chrome não encontrado.")


def main() -> None:
    html_doc = montar_html()
    with tempfile.TemporaryDirectory() as tmp:
        arquivo = Path(tmp) / "rodape-documentacao.html"
        arquivo.write_text(html_doc, encoding="utf-8")
        if "--html" in sys.argv:
            copia = SAIDA.with_suffix(".html")
            copia.write_text(html_doc, encoding="utf-8")
            print(f"HTML salvo em {copia}")
        subprocess.run(
            [
                navegador(),
                "--headless=new",
                "--disable-gpu",
                "--no-pdf-header-footer",
                "--allow-file-access-from-files",
                "--virtual-time-budget=30000",
                f"--user-data-dir={Path(tmp) / 'perfil'}",
                f"--print-to-pdf={SAIDA}",
                arquivo.as_uri(),
            ],
            check=True,
            capture_output=True,
        )
    shutil.rmtree(PASTA_IMAGENS, ignore_errors=True)
    print(f"PDF gerado em {SAIDA}")


if __name__ == "__main__":
    main()
