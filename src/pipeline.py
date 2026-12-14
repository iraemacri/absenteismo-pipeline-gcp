"""
Orquestrador do pipeline de absenteísmo — executa todas as etapas em ordem:

  1. Ingestão:  arquivos brutos            -> BigQuery (dataset brutos)
  2. Tratamento: sql/01_tratamento         -> BigQuery (dataset tratamento)
  3. Regras:     sql/02_regras_negocio     -> BigQuery (dataset regras_negocio)
  4. Reverse ETL: regras_negocio           -> planilha dos gestores (Google Sheets)

Uso:
    python src/pipeline.py              # execução completa
    python src/pipeline.py --simular    # executa tudo, mas NÃO escreve na planilha
"""
import subprocess
import sys

simular = "--simular" in sys.argv

ETAPAS = [
    ("Ingestão dos arquivos brutos", ["src/ingestao/carregar_brutos.py"]),
    ("Tratamento (SQL)", ["src/carga/executar_sql.py", "01_tratamento"]),
    ("Regras de negócio (SQL)", ["src/carga/executar_sql.py", "02_regras_negocio"]),
    ("Reverse ETL da planilha dos gestores",
     ["src/reverse_etl/atualizar_planilha_gestores.py"] + (["--simular"] if simular else [])),
]

for numero, (nome, comando) in enumerate(ETAPAS, start=1):
    print(f"\n=== Etapa {numero}/{len(ETAPAS)}: {nome} ===")
    resultado = subprocess.run([sys.executable, *comando])
    if resultado.returncode != 0:
        sys.exit(f"[ERRO] Pipeline interrompido na etapa {numero} ({nome}).")

print("\n[OK] Pipeline concluído.")
