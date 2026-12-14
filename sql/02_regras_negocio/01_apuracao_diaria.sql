-- =============================================================================
-- Regras de negócio: apuração diária
-- Destino: regras_negocio.apuracao_diaria (1 linha por colaborador por dia)
-- Classifica cada dia e calcula as horas faltadas injustificadas.
-- Premissas aplicadas: 10 a 13 (ver docs/premissas.md)
-- Base do mapa de calor de faltas por dia da semana no painel.
-- =============================================================================
CREATE OR REPLACE TABLE `regras_negocio.apuracao_diaria` AS

WITH dia AS (
  SELECT
    p.*,
    -- dia de trabalho previsto pela escala (exclui DSR e dias sem jornada)
    p.flag_dsr = 0 AND p.jornada_esperada_horas > 0   AS dia_util,
    p.codigo_abono IS NOT NULL                        AS abonado,
    GREATEST(p.jornada_esperada_horas - p.horas_trabalhadas, 0) AS horas_nao_trabalhadas
  FROM `tratamento.espelho_ponto` AS p
)

SELECT
  d.id_colaborador,
  c.nome,
  c.departamento,
  c.cargo,
  c.id_gestor,
  -- mesmo nome de campo do resumo_colaborador: permite que o filtro de gestor
  -- do painel atue sobre as duas tabelas (premissa 9: gestor nulo ou desligado)
  COALESCE(g.nome, 'Sem gestor ativo') AS nome_gestor,
  d.data_registro,
  d.semana_inicio,
  CASE d.dia_semana_num
    WHEN 1 THEN 'Domingo' WHEN 2 THEN 'Segunda' WHEN 3 THEN 'Terça'
    WHEN 4 THEN 'Quarta'  WHEN 5 THEN 'Quinta'  WHEN 6 THEN 'Sexta'
    WHEN 7 THEN 'Sábado'
  END AS dia_semana,
  d.dia_semana_num,
  d.jornada_esperada_horas,
  d.horas_trabalhadas,
  d.codigo_abono,

  -- Classificação do dia
  CASE
    WHEN NOT d.dia_util                                   THEN 'Descanso'
    WHEN d.horas_trabalhadas = 0 AND d.abonado            THEN 'Falta abonada'
    WHEN d.horas_trabalhadas = 0                          THEN 'Falta injustificada'
    WHEN d.horas_nao_trabalhadas > 10 / 60 AND NOT d.abonado THEN 'Atraso / saída antecipada'
    ELSE 'Jornada cumprida'
  END AS situacao_dia,

  -- Premissa 10: falta = dia útil, 0 horas e sem abono
  d.dia_util AND d.horas_trabalhadas = 0 AND NOT d.abonado AS falta_injustificada,
  d.dia_util AND d.horas_trabalhadas = 0 AND d.abonado     AS falta_abonada,

  -- Horas que geram desconto:
  --   falta injustificada  -> jornada inteira
  --   atraso/saída cedo    -> diferença, se acima da tolerância de 10 min/dia (CLT, art. 58 §1º)
  --   dia abonado ou DSR   -> zero (premissas 11 e 13)
  CASE
    WHEN NOT d.dia_util OR d.abonado              THEN 0
    WHEN d.horas_nao_trabalhadas > 10 / 60        THEN d.horas_nao_trabalhadas
    ELSE 0
  END AS horas_faltadas_injustificadas

FROM dia AS d
JOIN `tratamento.colaboradores` AS c USING (id_colaborador)
LEFT JOIN `tratamento.colaboradores` AS g ON g.id_colaborador = c.id_gestor;
