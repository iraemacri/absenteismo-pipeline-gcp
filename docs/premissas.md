# Premissas e decisões técnicas

Os arquivos recebidos contêm ruídos intencionais e situações não cobertas pelo briefing.
Abaixo estão as decisões tomadas para cada caso, com a justificativa. Todas são parametrizáveis
e podem ser revistas com a área de Gente & Gestão.

Período analisado: **01/06/2025 a 31/08/2025**.

---

## 1. Cadastro de colaboradores (`base_colaboradores`)

| # | Situação encontrada | Decisão | Justificativa |
|---|---|---|---|
| 1 | `EMP_019` aparece para duas pessoas (Gustavo Carvalho e Ana Lima Santos); no ponto, cada dia do EMP_019 aparece duplicado — em 10 dias, com horas diferentes | Cadastro: manter o primeiro registro do arquivo (Gustavo Carvalho, Analista de CX). Ponto: consolidar em um registro por dia, mantendo o **maior** número de horas | "Ana Lima Santos" tem cargo de Auxiliar de Produção lotada em Atendimento — incoerente com o departamento. Como não é possível atribuir cada batida a uma pessoa, a dúvida é resolvida a favor do colaborador (sem desconto indevido). Caso sinalizado como **pendência para o RH** corrigir na origem |
| 2 | Salário em múltiplos formatos (`R$ 2.721,03`, `R$5614`, `2589.9`, `"2301,08"`, `5.036`) | Padronizar para numérico. Ponto seguido de exatamente 3 dígitos é tratado como separador de milhar (`5.036` → 5036) | Comparando com colaboradores do mesmo cargo, 5,036 não é um salário plausível |
| 3 | Salário `A combinar` ou `NULL` | Não imputar valor. Faltas e ação disciplinar são calculadas normalmente; o custo fica nulo com a flag `custo_nao_calculavel` | O desconto vai para a folha: estimar salário geraria um valor financeiro sem lastro. O painel exibe quantos colaboradores estão sem salário cadastrado |
| 4 | `id_escala` nulo (EMP_016 e EMP_023) | Inferir a escala pelo departamento (Logística → `ESC_44H`; Atendimento → `ESC_36H_NOT`), com a flag `escala_inferida` | Todos os demais colaboradores desses departamentos estão nessas escalas |
| 5 | Datas em dois formatos (`dd/mm/aaaa` e `aaaa-mm-dd`) | Converter ambos para `DATE` | — |
| 6 | Espaços extras em nomes e salários | Aplicar `TRIM` | — |
| 7 | Colaboradores desligados antes de junho/2025 (EMP_051 a EMP_055) | Excluídos da análise | Não possuíam vínculo ativo no período |
| 8 | `EMP_051` possui batidas de ponto após o desligamento (7 registros) | Registros descartados | Inconsistência do sistema de ponto; não há vínculo que justifique apuração |
| 9 | Gestor inválido (EMP_005 reporta ao EMP_051, desligado; time de TI sem gestor) | Dado mantido; exibido como "Sem gestor ativo" | Não cabe ao pipeline inventar hierarquia. Pendência para o RH |

## 2. Espelho de ponto

| # | Situação | Decisão | Justificativa |
|---|---|---|---|
| 10 | Definição de falta | Dia de trabalho (`flag_dsr = 0` e jornada esperada > 0) com 0 horas trabalhadas e sem código de abono | — |
| 11 | Códigos de abono (`ATESTADO MEDICO`, `DECLARACAO_HORAS`, `FOLGA_COMPENSATORIA`) | Os três abonam: não geram desconto, perda de DSR nem contagem disciplinar | Folga compensatória é banco de horas acordado, não ausência |
| 12 | Horas parciais (atrasos e saídas antecipadas) | Entram no desconto em horas, mas **não** contam como falta na régua disciplinar nem geram perda de DSR. Diferenças de até **10 minutos por dia** são desconsideradas | O briefing cita "sair mais cedo" como custo, mas a régua disciplinar é baseada em faltas. A tolerância segue o art. 58, §1º, da CLT, que veda o desconto de variações de até 10 minutos diários |
| 13 | Horas acima da jornada | Não compensam faltas de outros dias | Hora extra segue processo próprio |
| 14 | Horas trabalhadas negativas | Tratadas como 0 | Erro de registro do sistema |

## 3. Regras de DSR e custo

| # | Tema | Decisão |
|---|---|---|
| 15 | Semana de referência | Segunda a domingo (semana ISO). Uma ou mais faltas injustificadas na semana geram a perda de **1 DSR**. Na escala noturna (DSR em SEG e DOM) também se considera 1 DSR por semana, para não punir em dobro |
| 16 | DSRs consecutivos | Perda de DSR em semanas ISO imediatamente seguidas |
| 17 | Jornada semanal | Conforme a jornada contratual declarada na tabela de escalas: 44h, 40h e 36h. Observação: a `ESC_44H` descreve 8,8h (seg–sex) + 4,4h (sáb), o que soma 48,4h — e o espelho de ponto segue essa distribuição. Para a fórmula do DSR foi mantida a jornada contratual de 44h; a divergência é sinalizada para revisão do RH |
| 18 | Escala 12x36 | Carregada e documentada, mas sem colaboradores vinculados; sem regra específica |

Fórmulas (definidas pelo Financeiro):

- Valor Hora = Salário Mensal / Divisor Contratual
- Valor Diária DSR = Valor Hora × (Jornada Semanal / 6)
- Desconto Total = (Horas Faltadas Injustificadas × Valor Hora) + (DSRs Perdidos × Valor Diária DSR)

## 4. Atualização da planilha dos gestores (Reverse ETL)

| # | Tema | Decisão |
|---|---|---|
| 19 | Colunas escritas | Apenas `Total_Faltas_Injustificadas`, `Total_DSR_Perdido`, `Acao_Disciplinar_Recomendada` e `Data_Ultimo_Processamento`. As colunas manuais dos gestores nunca são lidas para escrita nem sobrescritas |
| 20 | Divergência entre o cálculo e a planilha | O pipeline não cria nem apaga linhas. Divergências são registradas em log — a planilha pertence aos gestores |

## 5. Outras observações

- O arquivo de ponto foi recebido como `espelho_ponto_marcaoes`; o nome foi padronizado para `espelho_ponto_marcacoes`.
- O briefing cita arquivos `.csv`, mas parte deles foi recebida em `.xlsx`. A ingestão aceita os dois formatos.
- Os CSVs podem chegar com separador `,` ou `;` (exportação do Excel em pt-BR) e em UTF-8 ou cp1252. A ingestão detecta ambos automaticamente.
- A semana de 26/05/2025 contém apenas o domingo 01/06 dentro do período; no gráfico de evolução semanal ela é omitida para não sugerir uma semana inteira sem faltas.
- Dados processados e armazenados na região `southamerica-east1` (São Paulo), considerando que se trata de dados pessoais de colaboradores (LGPD).
