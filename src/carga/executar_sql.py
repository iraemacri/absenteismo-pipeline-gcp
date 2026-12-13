"""
Executa, em ordem, as queries SQL das camadas de tratamento e regras de negócio.

A ordem é dada pelo nome das pastas e arquivos (01_..., 02_...), o que torna a
sequência do pipeline explícita no próprio repositório.

Uso:
    python src/carga/executar_sql.py                 # executa todas as camadas
    python src/carga/executar_sql.py 01_tratamento   # executa só uma camada
"""
import os
import sys
from pathlib import Path

from dotenv import load_dotenv
from google.cloud import bigquery

load_dotenv()

PROJETO = os.environ["GCP_PROJECT_ID"]
LOCAL = os.environ["GCP_LOCATION"]
PASTA_SQL = Path("sql")


def listar_queries(camada: str | None) -> list[Path]:
    padrao = f"{camada}/*.sql" if camada else "*/*.sql"
    return sorted(PASTA_SQL.glob(padrao))


def main() -> None:
    camada = sys.argv[1] if len(sys.argv) > 1 else None
    queries = listar_queries(camada)
    if not queries:
        raise SystemExit(f"Nenhum arquivo .sql encontrado em {PASTA_SQL}/{camada or ''}")

    cliente = bigquery.Client(project=PROJETO, location=LOCAL)
    for arquivo in queries:
        print(f"Executando {arquivo.as_posix()} ...", end=" ", flush=True)
        cliente.query(arquivo.read_text(encoding="utf-8")).result()
        print("[OK]")


if __name__ == "__main__":
    main()
