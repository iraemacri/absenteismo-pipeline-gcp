# Pipeline de Absenteísmo — Python + BigQuery + Data Studio + Reverse ETL

> **Sobre este projeto:** laboratório construído a partir de um case técnico de engenharia de dados.
> Os dados são **fictícios** e contêm imperfeições intencionais (formatos inconsistentes, IDs duplicados,
> cadastros incompletos), tratadas e documentadas em [docs/premissas.md](docs/premissas.md).
> Os arquivos de entrada não são versionados. O pipeline é idempotente e está preparado para
> execução diária — basta substituir os arquivos em `dados/brutos/` e reexecutar.

Solução de ponta a ponta para o controle de absenteísmo do time de operações:
separa faltas injustificadas de abonadas, calcula a perda de DSR e o impacto na folha,
evidencia o padrão de "emenda" de fim de semana e devolve a ação disciplinar recomendada
para a planilha dos gestores — **sem tocar no histórico manual**.

**Período analisado:** junho a agosto de 2025.

| Entrega | Link |
|---|---|
| Painel (Data Studio) | https://datastudio.google.com/reporting/9541182c-41c6-4e3e-b83d-33d5524c85b3 |
| Planilha dos gestores atualizada | https://docs.google.com/spreadsheets/d/1HjNiwxUIKdtFROMRgubd-_m_9Hjl8yGUirDAvyh54PA/edit?usp=sharing |
| Premissas e decisões sobre os dados | [docs/premissas.md](docs/premissas.md) |

> O Looker Studio voltou a se chamar **Data Studio** em abril de 2026. É a mesma ferramenta pedida no briefing.

---

## 1. Principais resultados

| Indicador | Valor |
|---|---|
| Faltas injustificadas | **31** |
| DSRs perdidos | **31** |
| Desconto total calculado | **R$ 9.945,15** (subestimado — ver abaixo) |
| Suspensões recomendadas | **7** |
| Advertências escritas recomendadas | **3** |
| Colaboradores sem salário cadastrado | **10** |

**O que os dados mostram:**

- **A suspeita da "emenda" se confirma:** 27 das 31 faltas (87%) caíram em **segunda (16) ou sexta (11)**.
  O maior foco é **Logística às segundas-feiras (7 faltas)**.
- **O problema está piorando:** a última semana de agosto teve o maior número de faltas do período (6).
- **Concentração por liderança:** a equipe do gestor Lucas Martins soma 10 das 31 faltas. A colaboradora com
  mais faltas (5) é a própria coordenadora de Logística — o problema também passa pela liderança.
- **O desconto está subestimado:** 10 colaboradores têm salário "A combinar" ou vazio. As faltas deles entram
  na régua disciplinar, mas o custo não pode ser calculado. Por isso Atendimento aparece com desconto quase
  zero, apesar de ter faltas.
- **Faltas = DSRs perdidos (31 = 31) não é coincidência de cálculo:** nenhum colaborador faltou mais de uma vez
  na mesma semana (validado em SQL), então cada falta gerou exatamente uma perda de DSR. É coerente com o
  padrão de emenda: uma falta pontual na segunda ou na sexta, e não dias seguidos.

**Pendências para o RH corrigir na origem:**

- **EMP_003 (Rodrigo Souza):** o gestor anotou *"Justificou com atestado após conversa"*, mas não há código de
  abono no ponto — por isso o pipeline recomenda suspensão. O atestado precisa ser lançado no sistema de
  ponto; na próxima execução, a recomendação se corrige sozinha. É exatamente por isso que a coluna é
  *recomendada*: a decisão final continua com o gestor.
- **EMP_019:** duas pessoas com o mesmo ID no cadastro.
- **EMP_005:** tem como gestor o EMP_051, já desligado. O time de TI não tem gestor cadastrado.
- **10 salários** sem valor numérico.

---

## 2. Arquitetura

```
 Arquivos brutos (.csv / .xlsx)
            │
            ▼   Python (src/ingestao)
 ┌──────────────────────┐
 │ BigQuery: brutos     │  dados exatamente como vieram, tudo texto + colunas de controle
 └──────────┬───────────┘
            ▼   SQL (sql/01_tratamento)
 ┌──────────────────────┐
 │ BigQuery: tratamento │  tipagem, limpeza, deduplicação, filtros de vínculo
 └──────────┬───────────┘
            ▼   SQL (sql/02_regras_negocio)
 ┌──────────────────────┐
 │ BigQuery:            │  apuração diária, DSR semanal, custo e ação disciplinar
 │ regras_negocio       │
 └─────┬──────────┬─────┘
       ▼          ▼   Python (src/reverse_etl)
  Data Studio   Google Sheets dos gestores (só colunas calculadas)
```

**Por que três camadas?** A camada `brutos` preserva a origem sem nenhuma transformação: toda regra de limpeza
fica em SQL, versionada e auditável. Se uma premissa mudar, basta ajustar a query e reprocessar — os dados de
origem continuam intactos.

### Tabelas finais

| Tabela | Granularidade | Uso |
|---|---|---|
| `regras_negocio.apuracao_diaria` | colaborador × dia | classificação de cada dia (falta injustificada, abonada, atraso, jornada cumprida); base do mapa de calor |
| `regras_negocio.dsr_semanal` | colaborador × semana ISO | perda de DSR e detecção de semanas consecutivas |
| `regras_negocio.resumo_colaborador` | colaborador | totais, valor hora, diária DSR, desconto e ação disciplinar; base do painel e do Reverse ETL |

---

## 3. Estrutura do repositório

```
absenteismo-pipeline-gcp/
├── dados/brutos/               ← arquivos de entrada (fora do Git: dados confidenciais)
├── credenciais/                ← chave da conta de serviço (fora do Git)
├── src/
│   ├── pipeline.py             ← orquestrador: executa todas as etapas em ordem
│   ├── testar_conexao.py       ← valida acesso ao BigQuery e à planilha
│   ├── ingestao/carregar_brutos.py
│   ├── carga/executar_sql.py   ← executa os .sql de uma camada, em ordem
│   └── reverse_etl/atualizar_planilha_gestores.py
├── sql/
│   ├── 01_tratamento/          ← colaboradores, escalas, espelho de ponto
│   └── 02_regras_negocio/      ← apuração diária, DSR semanal, resumo por colaborador
├── docs/premissas.md           ← todas as decisões sobre imperfeições dos dados
├── requirements.txt
└── .env.example
```

---

## 4. Como executar

**Pré-requisitos:** Python 3.10+ e um projeto no Google Cloud com BigQuery (o sandbox gratuito é suficiente).

**1. Ambiente**
```bash
python -m venv .venv
.venv\Scripts\activate          # Windows  (Linux/Mac: source .venv/bin/activate)
pip install -r requirements.txt
```

**2. Google Cloud**
- Criar os datasets `brutos`, `tratamento` e `regras_negocio`, todos na mesma região (`southamerica-east1`).
- Criar uma conta de serviço com os papéis **BigQuery Data Editor** e **BigQuery Job User**
  (menor privilégio: apenas gravar tabelas e executar queries) e salvar a chave em `credenciais/gcp-chave.json`.
- Ativar a **Google Sheets API** no projeto.
- Importar `template_acoes_disciplinares.xlsx` para o Google Sheets e compartilhar com o e-mail da conta de serviço como **Editor**.

**3. Configuração**

Copiar `.env.example` para `.env` e preencher o ID do projeto e o ID da planilha.
Colocar os arquivos recebidos em `dados/brutos/` (`.csv` ou `.xlsx`).

**4. Execução**
```bash
python src/testar_conexao.py        # valida os acessos (somente leitura)
python src/pipeline.py --simular    # executa tudo, sem escrever na planilha
python src/pipeline.py              # execução completa
```

Cada etapa também pode ser executada isoladamente:
```bash
python src/ingestao/carregar_brutos.py
python src/carga/executar_sql.py 01_tratamento
python src/carga/executar_sql.py 02_regras_negocio
python src/reverse_etl/atualizar_planilha_gestores.py --simular
```

Todas as etapas são **idempotentes**: as cargas usam `WRITE_TRUNCATE` e as tabelas usam
`CREATE OR REPLACE`, então reprocessar não duplica dados.

---

## 5. Decisões técnicas

### Regras de negócio
- **Falta injustificada:** dia de trabalho previsto pela escala, com 0 horas trabalhadas e sem código de abono.
- **Abonos:** `ATESTADO MEDICO`, `DECLARACAO_HORAS` e `FOLGA_COMPENSATORIA` não geram desconto, perda de DSR nem contagem disciplinar.
- **Atrasos e saídas antecipadas:** entram no desconto em horas, com tolerância de 10 minutos diários (CLT, art. 58, §1º),
  mas não contam como falta na régua disciplinar nem geram perda de DSR.
- **DSR:** uma ou mais faltas injustificadas na semana ISO (segunda a domingo) geram a perda de 1 DSR.
  "Consecutivo" = perda também na semana imediatamente anterior.
- **Custo:** fórmulas do Financeiro aplicadas sem alteração. Sem salário cadastrado, o custo fica nulo — não é estimado.

A lista completa, com a justificativa de cada caso, está em [docs/premissas.md](docs/premissas.md).

### Reverse ETL — preservação do histórico dos gestores
O script de atualização da planilha foi desenhado para que seja impossível sobrescrever as anotações manuais:

1. Escreve **somente** as 4 colunas calculadas (`Total_Faltas_Injustificadas`, `Total_DSR_Perdido`,
   `Acao_Disciplinar_Recomendada`, `Data_Ultimo_Processamento`).
2. Localiza as colunas **pelo nome do cabeçalho**, não pela letra — se um gestor inserir ou mover colunas, o script continua correto.
3. Aborta sem escrever nada se as colunas calculadas não estiverem lado a lado.
4. Cruza por `ID_Colaborador` e **não cria nem apaga linhas**; divergências são registradas em log.
5. **Verifica a preservação:** tira uma "foto" das colunas manuais antes da escrita, relê depois e compara.
   Qualquer diferença interrompe a execução com erro.
6. Modo `--simular` para conferir o que seria escrito antes de executar.

### Qualidade e rastreabilidade
- Colunas de controle na camada bruta: `_linha_origem`, `_arquivo_origem` e `_carregado_em`.
- Flags de qualidade na camada tratada: `custo_nao_calculavel`, `escala_inferida` e `id_duplicado_na_origem`,
  exibidas no painel.
- Ingestão tolerante a formato: `.csv` ou `.xlsx`, separador `,` ou `;`, encoding UTF-8 ou cp1252.

### Segurança e LGPD
- Dados de colaboradores e a chave da conta de serviço **não são versionados** (`.gitignore`).
- Configurações sensíveis isoladas em `.env`; o repositório traz apenas o modelo `.env.example`.
- Dados armazenados na região `southamerica-east1` (São Paulo).

---

## 6. Validações realizadas

| Validação | Resultado |
|---|---|
| Linhas carregadas na camada bruta | 46 colaboradores, 4 escalas, 3.779 registros de ponto |
| Colaboradores ativos no período | 40 (EMP_001 a EMP_040) |
| Registros de ponto após tratamento | 3.680 |
| Regras recalculadas de forma independente em Python | mesmos totais: 30 sem ação, 7 suspensões, 3 advertências |
| Faltas na mesma semana (máximo por colaborador) | 1 — explica faltas = DSRs perdidos |
| Reverse ETL | 40 linhas atualizadas, colunas manuais verificadas como intactas |
| Filtros do painel | departamento e gestor filtram as duas fontes de dados |

---

## 7. Evolução para produção

Os arquivos têm periodicidades diferentes em produção (ponto e cadastro diários, escalas eventuais, planilha
revisada às segundas). Próximos passos para operar de forma contínua:

- **Orquestração:** agendar o `pipeline.py` diariamente após a chegada do ponto (Cloud Scheduler + Cloud Run Job,
  ou Airflow/Cloud Composer), com o Reverse ETL antes da revisão semanal de segunda-feira.
- **Ingestão incremental:** carregar o ponto por partição de data em vez de carga completa.
- **Testes de dados:** migrar as regras para dbt ou Dataform, com testes de unicidade, nulos e valores aceitos.
- **Alertas:** notificar o RH quando surgirem novas inconsistências (ID duplicado, salário ausente, batida após desligamento).
- **Credenciais:** substituir a chave JSON por Workload Identity em ambiente gerenciado.

---

## 8. Uso de IA

Utilizei IA como assistente na escrita de código e documentação. Decisões de negócio, premissas,
validações e o painel foram conduzidos por mim, e revisei todo o código.
