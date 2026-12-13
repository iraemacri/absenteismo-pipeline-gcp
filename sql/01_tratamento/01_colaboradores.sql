-- =============================================================================
-- Tratamento: colaboradores
-- Origem:  brutos.colaboradores (tudo texto, como veio do arquivo)
-- Destino: tratamento.colaboradores (1 linha por colaborador ativo no período)
-- Premissas aplicadas: 1 a 7 (ver docs/premissas.md)
-- =============================================================================
CREATE OR REPLACE TABLE `tratamento.colaboradores` AS

WITH base AS (
  SELECT
    TRIM(id_colaborador)                                   AS id_colaborador,
    TRIM(nome)                                             AS nome,
    TRIM(cargo)                                            AS cargo,
    TRIM(departamento)                                     AS departamento,
    -- remove "R$" e espaços; "A combinar" vira "ACOMBINAR"
    UPPER(REGEXP_REPLACE(salario_mensal, r'R\$|\s', ''))   AS salario_txt,
    NULLIF(NULLIF(UPPER(TRIM(id_escala)), 'NULL'), '')     AS id_escala_origem,
    TRIM(data_admissao)                                    AS data_admissao_txt,
    TRIM(data_desligamento)                                AS data_desligamento_txt,
    NULLIF(NULLIF(UPPER(TRIM(id_gestor)), 'NULL'), '')     AS id_gestor,
    CAST(_linha_origem AS INT64)                           AS linha_origem
  FROM `brutos.colaboradores`
),

convertido AS (
  SELECT
    * EXCEPT (salario_txt, data_admissao_txt, data_desligamento_txt),

    -- Premissa 2 e 3: salário em múltiplos formatos; texto não numérico vira NULL
    CASE
      WHEN salario_txt IN ('', 'NULL', 'ACOMBINAR') THEN NULL
      -- vírgula = decimal brasileiro ("2.721,03" / "2301,08")
      WHEN STRPOS(salario_txt, ',') > 0
        THEN SAFE_CAST(REPLACE(REPLACE(salario_txt, '.', ''), ',', '.') AS NUMERIC)
      -- ponto seguido de exatamente 3 dígitos = separador de milhar ("5.036")
      WHEN REGEXP_CONTAINS(salario_txt, r'^\d{1,3}(\.\d{3})+$')
        THEN SAFE_CAST(REPLACE(salario_txt, '.', '') AS NUMERIC)
      ELSE SAFE_CAST(salario_txt AS NUMERIC)
    END AS salario_mensal,

    -- Premissa 5: datas em dd/mm/aaaa ou aaaa-mm-dd
    COALESCE(
      SAFE.PARSE_DATE('%d/%m/%Y', data_admissao_txt),
      SAFE.PARSE_DATE('%Y-%m-%d', SUBSTR(data_admissao_txt, 1, 10))
    ) AS data_admissao,
    COALESCE(
      SAFE.PARSE_DATE('%d/%m/%Y', data_desligamento_txt),
      SAFE.PARSE_DATE('%Y-%m-%d', SUBSTR(data_desligamento_txt, 1, 10))
    ) AS data_desligamento,

    -- Premissa 1: sinaliza IDs repetidos na origem
    COUNT(*) OVER (PARTITION BY id_colaborador) > 1 AS id_duplicado_na_origem
  FROM base
),

-- Premissa 4: escala predominante de cada departamento, usada quando a escala vier nula
escala_departamento AS (
  SELECT departamento, id_escala_origem AS id_escala
  FROM base
  WHERE id_escala_origem IS NOT NULL
  GROUP BY departamento, id_escala_origem
  QUALIFY ROW_NUMBER() OVER (PARTITION BY departamento ORDER BY COUNT(*) DESC) = 1
)

SELECT
  c.id_colaborador,
  c.nome,
  c.cargo,
  c.departamento,
  c.salario_mensal,
  COALESCE(c.id_escala_origem, e.id_escala)   AS id_escala,
  c.data_admissao,
  c.data_desligamento,
  c.id_gestor,
  -- flags de qualidade de dados (vão para o painel e para o log de pendências)
  c.salario_mensal IS NULL                     AS custo_nao_calculavel,
  c.id_escala_origem IS NULL                   AS escala_inferida,
  c.id_duplicado_na_origem
FROM convertido AS c
LEFT JOIN escala_departamento AS e USING (departamento)
-- Premissa 7: apenas vínculos ativos em algum momento de jun–ago/2025
WHERE c.data_admissao <= DATE '2025-08-31'
  AND (c.data_desligamento IS NULL OR c.data_desligamento >= DATE '2025-06-01')
-- Premissa 1: em ID duplicado, mantém o primeiro registro do arquivo
QUALIFY ROW_NUMBER() OVER (PARTITION BY c.id_colaborador ORDER BY c.linha_origem) = 1;
