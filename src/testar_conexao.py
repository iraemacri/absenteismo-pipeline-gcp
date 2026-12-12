"""Valida acesso ao BigQuery e à planilha dos gestores antes de rodar o pipeline."""
import os

import gspread
from dotenv import load_dotenv
from google.cloud import bigquery

load_dotenv()

PROJETO = os.environ["GCP_PROJECT_ID"]
CHAVE = os.environ["GOOGLE_APPLICATION_CREDENTIALS"]
SHEET_ID = os.environ["SHEET_ID"]
SHEET_ABA = os.environ["SHEET_ABA"]


def testar_bigquery() -> None:
    cliente = bigquery.Client(project=PROJETO)
    datasets = [d.dataset_id for d in cliente.list_datasets()]
    print(f"[OK] BigQuery - datasets encontrados: {datasets}")


def testar_planilha() -> None:
    cliente = gspread.service_account(filename=CHAVE)
    aba = cliente.open_by_key(SHEET_ID).worksheet(SHEET_ABA)
    cabecalho = aba.row_values(1)
    print(f"[OK] Planilha - {len(cabecalho)} colunas: {cabecalho}")


if __name__ == "__main__":
    testar_bigquery()
    testar_planilha()