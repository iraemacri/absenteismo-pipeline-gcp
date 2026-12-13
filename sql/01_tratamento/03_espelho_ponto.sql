-- =============================================================================
-- Tratamento: espelho de ponto
-- Origem:  brutos.espelho_ponto
-- Destino: tratamento.espelho_ponto (1 linha por colaborador por dia)
-- Depende de: tratamento.colaboradores
-- Premissas aplicadas: 1, 8, 11 e 14 (ver docs/premissas.md)
-- =============================================================================
CREATE OR REPLACE TABLE `tratamento.espelho_ponto` AS

WITH base AS (
  SELECT
    TRIM(id_colaborador) AS id_colaborador,
    COALESCE(
      SAFE.PARSE_DATE('%Y-%m-%d', SUBSTR(TRIM(data_registro), 1, 10)),
      SAFE.PARSE_DATE('%d/%m/%Y', TRIM(data_registro))
    ) AS data_registro,
    SAFE_CAST(REPLACE(TRIM(jornada_esperada_horas), ',', '.') AS NUMERIC) AS jornada_esperada_horas,
    -- Premissa 14: horas negativas são erro de registro -> 0
    GREATEST(SAFE_CAST(REPLACE(TRIM(horas_trabalhadas), ',', '.') AS NUMERIC), 0) AS horas_trabalhadas,
    SAFE_CAST(TRIM(flag_dsr) AS INT64) AS flag_dsr,
    -- padroniza códigos: "ATESTADO MEDICO" -> "ATESTADO_MEDICO"
    NULLIF(REPLACE(UPPER(TRIM(codigo_abono)), ' ', '_'), '') AS codigo_abono
  FROM `brutos.espelho_ponto`
),

-- Premissa 1: o EMP_019 (ID compartilhado por duas pessoas) gera dois registros por dia.
-- Consolida em um registro por colaborador/dia, mantendo o MAIOR número de horas:
-- sem como atribuir a batida a cada pessoa, a dúvida é resolvida a favor do colaborador.
consolidado AS (
  SELECT
    id_colaborador,
    data_registro,
    MAX(jornada_esperada_horas) AS jornada_esperada_horas,
    MAX(horas_trabalhadas)      AS horas_trabalhadas,
    MAX(flag_dsr)               AS flag_dsr,
    MAX(codigo_abono)           AS codigo_abono,
    COUNT(*)                    AS qtd_registros_origem
  FROM base
  GROUP BY id_colaborador, data_registro
)

SELECT
  p.id_colaborador,
  p.data_registro,
  FORMAT_DATE('%A', p.data_registro)        AS dia_semana,
  EXTRACT(DAYOFWEEK FROM p.data_registro)   AS dia_semana_num,      -- 1 = domingo
  DATE_TRUNC(p.data_registro, ISOWEEK)      AS semana_inicio,       -- segunda-feira da semana
  p.jornada_esperada_horas,
  p.horas_trabalhadas,
  p.flag_dsr,
  p.codigo_abono,
  p.qtd_registros_origem
FROM consolidado AS p
-- Premissa 8: só mantém batidas dentro do vínculo ativo (descarta EMP_051 pós-desligamento)
JOIN `tratamento.colaboradores` AS c
  ON c.id_colaborador = p.id_colaborador
 AND p.data_registro >= c.data_admissao
 AND p.data_registro <= COALESCE(c.data_desligamento, DATE '9999-12-31')
WHERE p.data_registro BETWEEN DATE '2025-06-01' AND DATE '2025-08-31';
