-- =============================================================================
-- Regras de negócio: DSR semanal
-- Destino: regras_negocio.dsr_semanal (1 linha por colaborador por semana)
-- Premissas aplicadas: 12, 15 e 16 (ver docs/premissas.md)
--   - semana ISO (segunda a domingo)
--   - 1 ou mais faltas injustificadas na semana = perda de 1 DSR
--   - atrasos/saídas antecipadas NÃO geram perda de DSR
--   - "consecutivo" = perda de DSR também na semana imediatamente anterior
-- =============================================================================
CREATE OR REPLACE TABLE `regras_negocio.dsr_semanal` AS

WITH semana AS (
  SELECT
    id_colaborador,
    semana_inicio,
    COUNTIF(falta_injustificada)        AS faltas_injustificadas,
    COUNTIF(falta_abonada)              AS faltas_abonadas,
    SUM(horas_faltadas_injustificadas)  AS horas_faltadas_injustificadas,
    COUNTIF(falta_injustificada) > 0    AS perdeu_dsr
  FROM `regras_negocio.apuracao_diaria`
  GROUP BY id_colaborador, semana_inicio
)

SELECT
  s.*,
  s.perdeu_dsr
    AND LAG(s.perdeu_dsr) OVER w
    AND LAG(s.semana_inicio) OVER w = DATE_SUB(s.semana_inicio, INTERVAL 7 DAY)
    AS dsr_perdido_consecutivo
FROM semana AS s
WINDOW w AS (PARTITION BY s.id_colaborador ORDER BY s.semana_inicio);
