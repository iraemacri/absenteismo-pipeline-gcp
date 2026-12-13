-- =============================================================================
-- Tratamento: escalas contratuais
-- Origem:  brutos.escalas
-- Destino: tratamento.escalas
-- Premissas aplicadas: 17 e 18 (ver docs/premissas.md)
-- =============================================================================
CREATE OR REPLACE TABLE `tratamento.escalas` AS
SELECT
  TRIM(id_escala)                                              AS id_escala,
  TRIM(descricao)                                              AS descricao,
  TRIM(dias_trabalho)                                          AS dias_trabalho,
  TRIM(dia_dsr)                                                AS dia_dsr,
  SAFE_CAST(REPLACE(TRIM(horas_diarias), ',', '.') AS NUMERIC) AS horas_diarias,
  SAFE_CAST(REPLACE(TRIM(horas_sabado),  ',', '.') AS NUMERIC) AS horas_sabado,
  SAFE_CAST(TRIM(divisor_folha) AS INT64)                      AS divisor_folha,
  -- Premissa 17: jornada semanal contratual extraída da descrição ("Jornada 44h semanais")
  -- A 12x36 não declara jornada semanal e fica nula (sem colaboradores vinculados)
  SAFE_CAST(REGEXP_EXTRACT(descricao, r'(\d+)h semanais') AS INT64) AS jornada_semanal
FROM `brutos.escalas`;
