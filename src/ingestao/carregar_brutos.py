"""
Ingestão: carrega os arquivos brutos no dataset `brutos` do BigQuery.

Princípio da camada bruta: os dados entram EXATAMENTE como vieram, todos como texto.
Nenhuma limpeza acontece aqui — toda a regra de tratamento fica nas queries SQL
(sql/01_tratamento), onde é rastreável e auditável.

Cada tabela recebe três colunas de controle:
  - _linha_origem:   posição da linha no arquivo
  - _arquivo_origem: nome do arquivo lido
  - _carregado_em:   data/hora da carga (UTC)

Uso:
    python src/ingestao/carregar_brutos.py
"""
import os
from datetime import datetime, timezone
from pathlib import Path

import pandas as pd
from dotenv import load_dotenv
from google.cloud import bigquery

load_dotenv()

PROJETO = os.environ["GCP_PROJECT_ID"]
LOCAL = os.environ["GCP_LOCATION"]
DATASET = "brutos"
PASTA_BRUTOS = Path("dados/brutos")

# arquivo (sem extensão) -> tabela de destino no BigQuery
ARQUIVOS = {
    "base_colaboradores": "colaboradores",
    "escalas": "escalas",
    "espelho_ponto_marcacoes": "espelho_ponto",
}


def localizar_arquivo(nome: str) -> Path:
    """Aceita .csv ou .xlsx — o briefing cita .csv, mas parte dos arquivos veio em .xlsx."""
    for extensao in (".csv", ".xlsx"):
        caminho = PASTA_BRUTOS / f"{nome}{extensao}"
        if caminho.exists():
            return caminho
    raise FileNotFoundError(f"Arquivo '{nome}' (.csv ou .xlsx) não encontrado em {PASTA_BRUTOS}")


def ler_como_texto(caminho: Path) -> pd.DataFrame:
    """Lê tudo como string e sem converter 'NULL'/'' em nulo: o bruto preserva a origem."""
    if caminho.suffix == ".csv":
        # sep=None detecta o separador (',' ou ';') — exportações do Excel em pt-BR usam ';'
        # e costumam vir em cp1252 em vez de UTF-8; tenta os dois encodings.
        for encoding in ("utf-8-sig", "cp1252"):
            try:
                df = pd.read_csv(
                    caminho, sep=None, engine="python",
                    dtype=str, keep_default_na=False, encoding=encoding,
                )
                break
            except UnicodeDecodeError:
                continue
        else:
            raise ValueError(f"Não foi possível decodificar {caminho.name}")
    else:
        df = pd.read_excel(caminho, dtype=str, keep_default_na=False)

    df.columns = [c.strip().lower() for c in df.columns]
    # número da linha no arquivo: permite desempates determinísticos no tratamento (ex.: IDs duplicados)
    df["_linha_origem"] = [str(i) for i in range(1, len(df) + 1)]
    df["_arquivo_origem"] = caminho.name
    df["_carregado_em"] = datetime.now(timezone.utc).isoformat(timespec="seconds")
    return df


def carregar(cliente: bigquery.Client, df: pd.DataFrame, tabela: str) -> None:
    destino = f"{PROJETO}.{DATASET}.{tabela}"
    config = bigquery.LoadJobConfig(
        write_disposition="WRITE_TRUNCATE",  # carga completa: reprocessar não duplica dados
        schema=[bigquery.SchemaField(c, "STRING") for c in df.columns],
    )
    cliente.load_table_from_dataframe(df, destino, job_config=config).result()
    print(f"[OK] {destino}: {len(df)} linhas")


def main() -> None:
    cliente = bigquery.Client(project=PROJETO, location=LOCAL)
    for arquivo, tabela in ARQUIVOS.items():
        df = ler_como_texto(localizar_arquivo(arquivo))
        carregar(cliente, df, tabela)


if __name__ == "__main__":
    main()
