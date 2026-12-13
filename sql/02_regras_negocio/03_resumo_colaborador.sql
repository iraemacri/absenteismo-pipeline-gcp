-- =============================================================================
-- Regras de negócio: resumo por colaborador (tabela principal do painel e do Reverse ETL)
-- Destino: regras_negocio.resumo_colaborador (1 linha por colaborador ativo)
--
-- Fórmulas do Financeiro:
--   Valor Hora       = Salário Mensal / Divisor Contratual
--   Valor Diária DSR = Valor Hora * (Jornada Semanal / 6)
--   Desconto Total   = (Horas Faltadas Injustificadas * Valor Hora) + (DSRs Perdidos * Valor Diária DSR)
--
-- Régua disciplinar (jun–ago/2025):
--   0 faltas                                  -> Sem ação requerida
--   1 falta                                   -> Alinhamento em 1-on-1
--   2 a 3 faltas (sem DSRs consecutivos)      -> Advertência Escrita
--   4+ faltas OU 2+ perdas consecutivas de DSR -> Suspensão Disciplinar (1 a 3 dias)
-- =============================================================================
CREATE OR REPLACE TABLE `regras_negocio.resumo_colaborador` AS

WITH totais AS (
  SELECT
    id_colaborador,
    SUM(faltas_injustificadas)          AS total_faltas_injustificadas,
    SUM(faltas_abonadas)                AS total_faltas_abonadas,
    SUM(horas_faltadas_injustificadas)  AS horas_faltadas_injustificadas,
    COUNTIF(perdeu_dsr)                 AS total_dsr_perdido,
    LOGICAL_OR(dsr_perdido_consecutivo) AS possui_dsr_consecutivo
  FROM `regras_negocio.dsr_semanal`
  GROUP BY id_colaborador
),

atrasos AS (
  SELECT id_colaborador, COUNTIF(situacao_dia = 'Atraso / saída antecipada') AS total_atrasos
  FROM `regras_negocio.apuracao_diaria`
  GROUP BY id_colaborador
),

base AS (
  SELECT
    c.id_colaborador,
    c.nome,
    c.cargo,
    c.departamento,
    c.id_gestor,
    -- Premissa 9: gestor nulo ou fora do quadro ativo
    COALESCE(g.nome, 'Sem gestor ativo')               AS nome_gestor,
    c.id_escala,
    e.jornada_semanal,
    e.divisor_folha,
    c.salario_mensal,
    c.custo_nao_calculavel,
    c.escala_inferida,
    c.id_duplicado_na_origem,
    COALESCE(t.total_faltas_injustificadas, 0)         AS total_faltas_injustificadas,
    COALESCE(t.total_faltas_abonadas, 0)               AS total_faltas_abonadas,
    COALESCE(a.total_atrasos, 0)                       AS total_atrasos,
    COALESCE(t.horas_faltadas_injustificadas, 0)       AS horas_faltadas_injustificadas,
    COALESCE(t.total_dsr_perdido, 0)                   AS total_dsr_perdido,
    COALESCE(t.possui_dsr_consecutivo, FALSE)          AS possui_dsr_consecutivo
  FROM `tratamento.colaboradores` AS c
  LEFT JOIN `tratamento.escalas`       AS e USING (id_escala)
  LEFT JOIN `tratamento.colaboradores` AS g ON g.id_colaborador = c.id_gestor
  LEFT JOIN totais                     AS t ON t.id_colaborador = c.id_colaborador
  LEFT JOIN atrasos                    AS a ON a.id_colaborador = c.id_colaborador
),

valores AS (
  SELECT
    *,
    -- Premissa 3: sem salário, o custo fica nulo (não estimado)
    ROUND(SAFE_DIVIDE(salario_mensal, divisor_folha), 2)                         AS valor_hora,
    ROUND(SAFE_DIVIDE(salario_mensal, divisor_folha) * jornada_semanal / 6, 2)  AS valor_diaria_dsr
  FROM base
)

SELECT
  *,
  ROUND(horas_faltadas_injustificadas * valor_hora, 2)                      AS desconto_horas,
  ROUND(total_dsr_perdido * valor_diaria_dsr, 2)                            AS desconto_dsr,
  ROUND(horas_faltadas_injustificadas * valor_hora
        + total_dsr_perdido * valor_diaria_dsr, 2)                          AS desconto_total,
  CASE
    WHEN total_faltas_injustificadas >= 4 OR possui_dsr_consecutivo
      THEN 'Suspensão Disciplinar (1 a 3 dias)'
    WHEN total_faltas_injustificadas BETWEEN 2 AND 3
      THEN 'Advertência Escrita'
    WHEN total_faltas_injustificadas = 1
      THEN 'Alinhamento em 1-on-1'
    ELSE 'Sem ação requerida'
  END AS acao_disciplinar_recomendada,
  CURRENT_DATE('America/Sao_Paulo') AS data_processamento
FROM valores;
