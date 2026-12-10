# IBD 2026/27 — Clínica Veterinária — Entrega 4

Otimização e indexação das queries da base de dados da clínica veterinária,
em PostgreSQL e em MongoDB.

Autora: Mariana Tavares — Faculdade de Ciências da Universidade de Lisboa

## Conteúdo do arquivo

Na raiz do arquivo:

| Ficheiro / pasta | Conteúdo |
|---|---|
| `improvements.md` | Correções às Entregas 1, 2 e 3. |
| `final_project/` | Versão final de todo o projeto (Entregas 1 a 4), com as correções de `improvements.md`. Os ficheiros desta entrega estão em `final_project/D4/` (tabela seguinte). |

Na pasta `final_project/D4/`:

| Ficheiro / pasta | Conteúdo |
|---|---|
| `report.md`, `report.pdf` | Relatório técnico (a versão em PDF é gerada a partir do `report.md`): metodologia, baseline, seleção das queries, estratégia de indexação, resultados antes e depois por query e técnica, gráficos e trade-offs. |
| `graficos/` | Gráficos comparativos usados no relatório. |
| `benchmark_data.sql` | Aumenta o volume de dados do PostgreSQL (50 544 episódios, cerca de 516 mil registos). |
| `baseline.sql`, `baseline.js` | Tempos das 12 queries da Entrega 3, sem índices novos, para escolher as queries a otimizar. |
| `optimization.sql`, `optimization.js` | Versões otimizadas das 5 queries selecionadas (Q02, Q05, Q06, Q10, Q14). |
| `indexes.sql`, `indexes.js` | Índices criados, organizados por query (5 em cada sistema). |
| `benchmarks.sql`, `benchmarks.js` | As 5 queries em 4 fases (antes, só reescrita, só índices, reescrita + índices), com `EXPLAIN (ANALYZE, BUFFERS)` / `explain("executionStats")`. |
| `run_benchmarks.py` | Corre os benchmarks nos dois sistemas e grava `benchmarks.csv`. |
| `benchmarks.csv` | Resultados dos benchmarks. |
| `episodios.jsonl` | Documentos migrados para o MongoDB a partir dos dados aumentados (50 544 episódios). |
| `video.qt` | Demonstração (até 5 minutos). |

Organização de `final_project/`:

| Pasta / ficheiros | Entrega |
|---|---|
| `D1/` | 1 — requisitos e modelo ER (`requirement_analysis.docx`, `vet_clinic.drawio`) e o relatório atualizado nesta entrega (`requirement_analysis_v2.pdf`, alterações 1 e 2 de `improvements.md`) |
| `D2/` | 2 — PostgreSQL (`schema.sql`, `data.sql`, `procedures.sql`, `views.sql`, `queries.sql`, `testes_integridade.sql`) |
| `D3/` | 3 — MongoDB (modelo, migração, testes de consistência, CRUD, queries) |
| `D4/` | 4 — os ficheiros desta entrega |

O `final_project/D2/README.md` e o `final_project/D3/README.md` descrevem as
Entregas 2 e 3.

## Requisitos

- PostgreSQL 14 ou superior (testado em PostgreSQL 16), com o `psql`.
- MongoDB 7 ou superior (testado em MongoDB 8.0), a correr em
  `localhost:27017`, com o `mongosh` e o `mongoimport` (MongoDB Database
  Tools). No macOS: `brew install mongosh mongodb-database-tools`.
- Python 3 (só a biblioteca padrão), para o `run_benchmarks.py`.

Nos comandos abaixo, `<utilizador>` é o utilizador administrador do
PostgreSQL (`postgres` no Windows e no Linux; no macOS com Homebrew, a opção
`-U <utilizador>` pode ser omitida).

## 1. Criar e povoar a base de dados PostgreSQL

Na pasta `final_project/D2/`:

```bash
createdb -U <utilizador> clinica_vet
psql -U <utilizador> -d clinica_vet -f schema.sql
psql -U <utilizador> -d clinica_vet -f data.sql
psql -U <utilizador> -d clinica_vet -f procedures.sql
psql -U <utilizador> -d clinica_vet -f views.sql
```

Confirmar: `SELECT COUNT(*) FROM episodio;` deve devolver 144.

## 2. Aumentar o volume de dados

Na pasta `final_project/D4/`:

```bash
psql -U <utilizador> -d clinica_vet -f benchmark_data.sql
```

Demora cerca de 30 segundos. Confirmar: `SELECT COUNT(*) FROM episodio;` deve
devolver 50 544. O script copia os dados 350 vezes, com ids e datas novos, e
termina com `ANALYZE` (ver a secção 1.1 do relatório).

## 3. Migrar os dados para o MongoDB

Na pasta `final_project/`:

```bash
EPISODIOS_JSON=D4/episodios.jsonl sh D3/migrate/migrate.sh      # macOS / Linux

set EPISODIOS_JSON=D4\episodios.jsonl                          # Windows
D3\migrate\migrate.bat
```

Resultado esperado: `50544 document(s) imported successfully` e, no fim,
`Todos os testes iguais (18).` A exportação demora alguns minutos. A variável
`EPISODIOS_JSON` faz o script gravar os documentos em `D4/episodios.jsonl`, para
não substituir o `D3/migrate/episodios.jsonl` com os 144 episódios da Entrega 3.

## 4. Baseline

Sem os índices desta entrega (no PostgreSQL ficam só as chaves primárias e as
restrições `UNIQUE`; no MongoDB, só o índice de `_id`):

```bash
psql -U <utilizador> -d clinica_vet -f baseline.sql
mongosh clinica_vet --file baseline.js
```

Cada script corre as 12 queries 6 vezes e mostra os 6 tempos e a média das
execuções 2 a 6 (a primeira é descartada; ver a secção 1.3 do relatório).

## 5. Benchmarks

```bash
python3 run_benchmarks.py
```

O script corre os blocos de `benchmarks.sql` e `benchmarks.js` nas 4 fases e
grava `benchmarks.csv`. Cria os índices de `indexes.sql` e `indexes.js` antes
das fases com índices e remove-os no fim, por isso deve começar sem eles.
Opções:

- `--runs N`: número de execuções medidas por query (por omissão, 5, depois
  de uma execução para aquecer a cache);
- `--fases F [F ...]`: só as fases indicadas, por exemplo
  `--fases Before_Optimization`.

Ligações: variáveis `PGHOST`, `PGPORT`, `PGUSER` e `PGDATABASE` (por omissão
`clinica_vet`) e `MONGO_URI` (por omissão
`mongodb://localhost:27017/clinica_vet`).

## 6. Queries otimizadas e índices

Para usar a versão otimizada fora dos benchmarks, criar os índices e correr
as queries:

```bash
psql -U <utilizador> -d clinica_vet -f indexes.sql
psql -U <utilizador> -d clinica_vet -f optimization.sql
mongosh clinica_vet --file indexes.js
mongosh clinica_vet --file optimization.js
```

Os comandos para remover os índices estão comentados no fim de
`indexes.sql` e `indexes.js`.

## Correções às entregas anteriores

O `improvements.md` descreve as 10 correções às Entregas 1 a 3, agrupadas por
entrega e por critério de avaliação. As versões corrigidas estão em
`final_project/`. A Q05 corrigida é a usada nesta entrega (baseline, benchmarks
e versão otimizada).

## Uso de inteligência artificial

Foram integralmente gerados pelo assistente de inteligência artificial
Claude, da Anthropic, a pedido da autora: `benchmark_data.sql`,
`baseline.sql`, `baseline.js`, `benchmarks.sql`, `benchmarks.js`,
`run_benchmarks.py`, os gráficos, o relatório em PDF (`report.pdf`) e
este README.

Todos os restantes ficheiros desta entrega foram validados e formatados 
pelo Claude.
