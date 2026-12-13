"""
Reverse ETL: atualiza a planilha de ações disciplinares dos gestores (Google Sheets)
com os resultados calculados no BigQuery (regras_negocio.resumo_colaborador).

Regras de segurança — o histórico manual dos gestores NUNCA é alterado:
  1. Apenas as 4 colunas calculadas são escritas (COLUNAS_CALCULADAS).
     As colunas são localizadas pelo NOME do cabeçalho, não pela letra:
     se alguém inserir ou mover colunas, o script continua escrevendo no lugar certo.
  2. As colunas calculadas precisam ser contíguas; caso contrário o script aborta
     sem escrever nada (evita uma escrita que atravesse colunas manuais).
  3. O cruzamento é feito por ID_Colaborador. O script não cria nem apaga linhas:
     IDs sem cálculo mantêm os valores atuais e são registrados em log.
  4. Após a escrita, as colunas manuais são relidas e comparadas com o estado
     anterior. Qualquer diferença é reportada como erro.

Uso:
    python src/reverse_etl/atualizar_planilha_gestores.py            # atualiza a planilha
    python src/reverse_etl/atualizar_planilha_gestores.py --simular  # só mostra o que faria
"""
import os
import sys

import gspread
from dotenv import load_dotenv
from google.cloud import bigquery
from gspread.utils import rowcol_to_a1

load_dotenv()

PROJETO = os.environ["GCP_PROJECT_ID"]
LOCAL = os.environ["GCP_LOCATION"]
CHAVE = os.environ["GOOGLE_APPLICATION_CREDENTIALS"]
SHEET_ID = os.environ["SHEET_ID"]
SHEET_ABA = os.environ["SHEET_ABA"]

COLUNA_CHAVE = "ID_Colaborador"

# coluna da planilha -> coluna da tabela resumo_colaborador
COLUNAS_CALCULADAS = {
    "Total_Faltas_Injustificadas": "total_faltas_injustificadas",
    "Total_DSR_Perdido": "total_dsr_perdido",
    "Acao_Disciplinar_Recomendada": "acao_disciplinar_recomendada",
    "Data_Ultimo_Processamento": "data_processamento",
}

QUERY = """
SELECT
  id_colaborador,
  total_faltas_injustificadas,
  total_dsr_perdido,
  acao_disciplinar_recomendada,
  FORMAT_DATE('%Y-%m-%d', data_processamento) AS data_processamento
FROM `regras_negocio.resumo_colaborador`
"""


def buscar_resultados() -> dict[str, dict]:
    cliente = bigquery.Client(project=PROJETO, location=LOCAL)
    linhas = cliente.query(QUERY).result()
    return {linha["id_colaborador"]: dict(linha) for linha in linhas}


def colunas_manuais(cabecalho: list[str]) -> list[int]:
    """Índices (base 0) de todas as colunas que o pipeline NÃO pode tocar."""
    protegidas = set(COLUNAS_CALCULADAS) | {COLUNA_CHAVE}
    return [i for i, nome in enumerate(cabecalho) if nome not in protegidas]


def extrair(valores: list[list[str]], indices: list[int]) -> list[tuple]:
    """Recorta as colunas informadas de todas as linhas (para comparar antes x depois)."""
    return [tuple(linha[i] if i < len(linha) else "" for i in indices) for linha in valores]


def main(simular: bool) -> None:
    aba = gspread.service_account(filename=CHAVE).open_by_key(SHEET_ID).worksheet(SHEET_ABA)
    valores = aba.get_all_values()
    cabecalho, linhas = valores[0], valores[1:]

    # localiza as colunas pelo nome e valida que são contíguas
    faltando = [c for c in [COLUNA_CHAVE, *COLUNAS_CALCULADAS] if c not in cabecalho]
    if faltando:
        raise SystemExit(f"Colunas não encontradas na planilha: {faltando}")
    idx_chave = cabecalho.index(COLUNA_CHAVE)
    idx_calc = [cabecalho.index(c) for c in COLUNAS_CALCULADAS]
    if idx_calc != list(range(idx_calc[0], idx_calc[0] + len(idx_calc))):
        raise SystemExit("As colunas calculadas não estão lado a lado. Nada foi escrito.")

    resultados = buscar_resultados()
    manuais_antes = extrair(linhas, colunas_manuais(cabecalho))

    # monta o bloco a ser escrito, linha a linha, na ordem da planilha
    bloco, sem_calculo = [], []
    for linha in linhas:
        id_colab = linha[idx_chave].strip()
        resultado = resultados.get(id_colab)
        if resultado is None:
            sem_calculo.append(id_colab)
            bloco.append([linha[i] if i < len(linha) else "" for i in idx_calc])  # mantém o atual
        else:
            bloco.append([resultado[col] for col in COLUNAS_CALCULADAS.values()])

    fora_da_planilha = sorted(set(resultados) - {l[idx_chave].strip() for l in linhas})
    intervalo = f"{rowcol_to_a1(2, idx_calc[0] + 1)}:{rowcol_to_a1(len(linhas) + 1, idx_calc[-1] + 1)}"

    print(f"Linhas na planilha: {len(linhas)} | com cálculo: {len(linhas) - len(sem_calculo)}")
    print(f"Intervalo a escrever: {intervalo} ({', '.join(COLUNAS_CALCULADAS)})")
    if sem_calculo:
        print(f"[AVISO] IDs da planilha sem cálculo (valores mantidos): {sem_calculo}")
    if fora_da_planilha:
        print(f"[AVISO] IDs calculados que não estão na planilha (não criados): {fora_da_planilha}")

    if simular:
        print("[SIMULAÇÃO] Nada foi escrito.")
        return

    aba.update(range_name=intervalo, values=bloco, value_input_option="RAW")

    # prova de preservação: relê as colunas manuais e compara com o estado anterior
    manuais_depois = extrair(aba.get_all_values()[1:], colunas_manuais(cabecalho))
    if manuais_depois != manuais_antes:
        raise SystemExit("[ERRO] As colunas manuais mudaram durante a atualização!")
    print(f"[OK] Planilha atualizada. Colunas manuais verificadas: intactas.")


if __name__ == "__main__":
    main(simular="--simular" in sys.argv)
