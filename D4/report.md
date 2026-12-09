# IBD 2026/27 — Entrega 4 — Otimização e Indexação

Clínica Veterinária — Mariana Tavares — Faculdade de Ciências da Universidade
de Lisboa

## 1. Metodologia

### 1.1 Dados para a análise

Os dados da Entrega 2 (144 episódios, cerca de 1650 registos) são poucos para
avaliar o desempenho: com tabelas tão pequenas, o otimizador do PostgreSQL
escolhe quase sempre a leitura sequencial, porque ler todas as páginas da
tabela é mais barato do que percorrer um índice.

Por isso, pedi ao assistente de inteligência artificial Claude, da Anthropic,
que gerasse o script `benchmark_data.sql`, que aumenta o volume de dados do
PostgreSQL a partir dos dados da Entrega 2:

- Os dados da Entrega 2 são copiados 350 vezes, com ids novos (`id + k ×
  1000`, k = 1..350). Cada cópia leva os animais, as marcações e todo o registo
  clínico dos episódios. A base de dados passa a ter 50 544 episódios e cerca
  de 516 mil registos.
- As datas das cópias são deslocadas por 5 períodos de 2 anos (0, 2, 4, 6 ou 8
  anos, mais k / 5 dias), simulando 10 anos de histórico. Assim, os filtros das
  queries mantêm uma seletividade realista: «últimos 12 meses» seleciona cerca
  de 10% dos episódios e «últimos 6 meses» cerca de 5%.
- Os episódios abertos, os internamentos sem alta e as análises sem resultado
  só existem nos dados originais. Nas cópias, os episódios abertos são
  encerrados uma hora depois do último registo, e só são copiadas as análises
  com resultado.
- Os animais copiados recebem um microchip novo e único ('900' + número da
  cópia + id do animal original).
- Os triggers são desligados durante a cópia (`DISABLE TRIGGER USER`): os
  dados copiados são registos históricos que já cumprem as regras, e os
  triggers impediriam, por exemplo, inserir atos em episódios já encerrados. As
  chaves estrangeiras e as restantes restrições continuam ativas.
- As marcações são copiadas uma de cada vez, e cada uma só é inserida se o
  veterinário não tiver outra marcação nesse período (a regra do trigger
  `t_marcacao_regras`). Quando não é inserida, o ato copiado fica sem marcação
  (urgência).
- No fim, o script corre `ANALYZE`, para atualizar as estatísticas usadas pelo
  otimizador.

Os mesmos dados passam para o MongoDB com a migração da Entrega 3
(`D3/migrate/migrate.sh`), sem alterações. Os 18 testes de consistência,
gerados pelo mesmo assistente, dão os mesmos valores nas duas bases de dados.

### 1.2 Baseline e seleção das queries

Para escolher as queries a otimizar, pedi ao Claude que gerasse automaticamente
os scripts `baseline.sql` (PostgreSQL) e `baseline.js` (MongoDB), que medem as
12 queries equivalentes da Entrega 3 nas seguintes condições. A baseline foi
medida antes de qualquer otimização: antes de criar os índices da Entrega 4 e
antes de reescrever as queries.

- Queries: as 12 queries da Entrega 2 (`queries.sql`) que têm equivalente em
  MongoDB na Entrega 3 (`D3/queries.js`), tal como foram entregues.
- Dados: os dados aumentados com `benchmark_data.sql`.
- Índices: apenas os criados automaticamente pelas chaves primárias e
  restrições UNIQUE (PostgreSQL) e o índice de `_id` (MongoDB).
- Cada query é executada 6 vezes. A primeira execução é descartada e o tempo
  apresentado é a média das execuções 2 a 6 (ver 1.3).
- Tempo medido: no PostgreSQL, o `Execution Time` do `EXPLAIN (ANALYZE, FORMAT
  JSON)`; no MongoDB, o maior `executionTimeMillis` /
  `executionTimeMillisEstimate` do `explain('executionStats')`.

### 1.3 Porque é descartada a primeira medição

A primeira execução de uma query não é representativa do seu custo normal,
porque inclui trabalho que só acontece uma vez:

- **Leitura do disco para memória.** Os dois sistemas guardam em memória as
  páginas de dados lidas recentemente. Na primeira execução, parte das páginas
  pode ainda não estar em memória e tem de ser lida do disco; nas seguintes, já
  está. Como o custo de uma query é dominado pelas transferências de blocos do
  disco, essa primeira leitura pesa no tempo.
- **Preparação da execução.** Na primeira execução, o PostgreSQL carrega para
  memória a informação do catálogo (tabelas, colunas, índices) que o otimizador
  consulta; o MongoDB avalia os planos candidatos e guarda o vencedor na cache,
  que as execuções seguintes reutilizam.

Descartar a primeira execução põe todas as medições na mesma situação, com os
dados já em memória. Assim, as diferenças entre queries, entre fases (antes e
depois da otimização) e entre sistemas refletem a forma como cada query é
executada, e não o estado da cache no momento da medição.

Os resultados confirmam o efeito, sobretudo nas queries rápidas, em que a
leitura inicial é mais lenta que as restantes.

## 2. Resultados da baseline

Tempos em milissegundos.

### 2.1 PostgreSQL (`baseline.sql`)

| Query | 1.ª (descartada) | 2.ª | 3.ª | 4.ª | 5.ª | 6.ª | Média 2–6 |
|---|---:|---:|---:|---:|---:|---:|---:|
| Q01 | 75,316 | 28,935 | 19,028 | 14,560 | 12,273 | 11,127 | 17,18 |
| Q02 | 84,595 | 18,917 | 18,790 | 18,692 | 18,735 | 18,671 | 18,76 |
| Q05 | 18 204,306 | 18 450,581 | 18 256,712 | 18 299,459 | 18 906,699 | 18 255,587 | 18 433,81 |
| Q06 | 88,698 | 63,010 | 62,319 | 62,456 | 61,748 | 63,236 | 62,55 |
| Q07 | 24,214 | 9,887 | 7,773 | 7,806 | 7,090 | 7,151 | 7,94 |
| Q08 | 8,374 | 8,807 | 8,665 | 8,120 | 8,431 | 8,357 | 8,48 |
| Q09 | 2,450 | 1,149 | 1,133 | 1,131 | 1,039 | 1,139 | 1,12 |
| Q10 | 3 438,446 | 3 495,330 | 3 419,812 | 3 401,658 | 3 442,677 | 3 363,324 | 3 424,56 |
| Q11 | 14,621 | 14,783 | 14,755 | 14,784 | 14,935 | 14,772 | 14,81 |
| Q13 | 1,025 | 1,070 | 1,081 | 1,064 | 1,067 | 1,101 | 1,08 |
| Q14 | 8,893 | 5,843 | 5,909 | 6,032 | 5,627 | 5,783 | 5,84 |
| Q16 | 56,502 | 43,672 | 38,941 | 39,393 | 38,978 | 38,901 | 39,98 |

### 2.2 MongoDB (`baseline.js`)

| Query | 1.ª (descartada) | 2.ª | 3.ª | 4.ª | 5.ª | 6.ª | Média 2–6 |
|---|---:|---:|---:|---:|---:|---:|---:|
| Q01 | 744 | 35 | 20 | 14 | 12 | 12 | 18,60 |
| Q02 | 89 | 66 | 64 | 63 | 62 | 62 | 63,40 |
| Q05 | 114 | 106 | 107 | 107 | 106 | 106 | 106,40 |
| Q06 | 69 | 64 | 64 | 64 | 64 | 64 | 64,00 |
| Q07 | 52 | 51 | 52 | 52 | 52 | 51 | 51,60 |
| Q08 | 53 | 50 | 49 | 48 | 49 | 48 | 48,80 |
| Q09 | 10 | 9 | 9 | 9 | 9 | 9 | 9,00 |
| Q10 | 14 | 14 | 13 | 13 | 13 | 13 | 13,20 |
| Q11 | 9 | 7 | 7 | 7 | 7 | 7 | 7,00 |
| Q13 | 10 | 9 | 9 | 9 | 9 | 9 | 9,00 |
| Q14 | 56 | 50 | 50 | 50 | 49 | 51 | 50,00 |
| Q16 | 21 | 19 | 19 | 18 | 20 | 19 | 19,00 |

### 2.3 Comparação das médias

Média das execuções 2 a 6 de cada query, em milissegundos, ordenada pelo tempo
no MongoDB (do mais lento para o mais rápido).

| Query | MongoDB (ms) | PostgreSQL (ms) |
|---|---:|---:|
| Q05 | 106,40 | 18 433,81 |
| Q06 | 64,00 | 62,55 |
| Q02 | 63,40 | 18,76 |
| Q07 | 51,60 | 7,94 |
| Q14 | 50,00 | 5,84 |
| Q08 | 48,80 | 8,48 |
| Q16 | 19,00 | 39,98 |
| Q01 | 18,60 | 17,18 |
| Q10 | 13,20 | 3 424,56 |
| Q09 | 9,00 | 1,12 |
| Q13 | 9,00 | 1,08 |
| Q11 | 7,00 | 14,81 |

## 3. Queries selecionadas para otimização

Das 12 queries da baseline foram escolhidas 5 para otimizar, com dois
critérios: o tempo de execução medido na baseline e a relevância da query para
o funcionamento da clínica.

| Query | Pergunta | MongoDB (ms) | PostgreSQL (ms) | Critério |
|---|---|---:|---:|---|
| Q05 | Animais internados com temperatura acima de 40 ºC e análises pedidas | 106,40 | 18 433,81 | Tempo: a mais lenta nos dois sistemas; no PostgreSQL demora cerca de 18 s |
| Q10 | Duração média dos internamentos e atos por internamento, por espécie | 13,20 | 3 424,56 | Tempo: a segunda mais lenta no PostgreSQL (cerca de 3,4 s) |
| Q06 | Serviços com mais anexos e espaço ocupado, por tipo de anexo | 64,00 | 62,55 | Tempo: entre as três mais lentas nos dois sistemas (2.ª no MongoDB, 3.ª no PostgreSQL) |
| Q02 | Veterinários com mais consultas em cada mês, com e sem marcação | 63,40 | 18,76 | Relevância: carga de trabalho dos veterinários e proporção de urgências |
| Q14 | Pedidos laboratoriais com análises ainda sem resultado | 50,00 | 5,84 | Relevância: é a lista de trabalho diária do laboratório |

A Q05 e a Q10 foram escolhidas pela diferença de tempo no PostgreSQL, várias
ordens de grandeza acima das restantes queries, que permite mostrar o efeito da
reescrita e dos índices. A Q06 é a única que está entre as mais lentas nos dois
sistemas. A Q02 e a Q14 são consultas que a clínica faz com frequência: a Q02
apoia a gestão da agenda e da carga de trabalho dos veterinários, e a Q14 é
usada pelos técnicos de laboratório para saber que análises têm de processar.

## 4. Estratégia de indexação

Foram criados 10 índices, 5 em cada sistema, um por query selecionada
(`indexes.sql` e `indexes.js`). Todos são B+-tree, o tipo por omissão nos dois
sistemas. A utilização de cada índice está confirmada no plano de execução
(coluna `scan_type` de `benchmarks.csv`).

### 4.1 Q02 — consultas por veterinário e por mês

**PostgreSQL: `idx_ato_servico_data` em `ato_clinico (id_servico, data_hora,
id_colaborador, id_marcacao)`.** A query filtra os atos por serviço (igualdade:
Consulta) e por data (intervalo: últimos 12 meses). Num índice composto, as
entradas estão ordenadas pela primeira coluna e, dentro dela, pela segunda. Com
a igualdade primeiro, o sistema vai diretamente às consultas e percorre só o
intervalo de datas dentro delas; com a ordem inversa, percorreria as datas de
todos os serviços. As duas últimas colunas são as que a query lê (agrupamento
por veterinário e contagem das consultas com marcação): o índice cobre a query,
que é respondida só com o índice (Index Only Scan), sem ir à tabela. É B+-tree
porque o intervalo de datas precisa das chaves ordenadas; um índice hash só
serve igualdades.

**MongoDB: `idx_atos_servico_data` em `{ 'atos.servico.designacao': 1,
'atos.data_hora': 1 }`.** A mesma regra (igualdade antes do intervalo), para o
`$match` inicial com `$elemMatch`. Como os campos estão dentro do array `atos`,
o índice é multikey (uma entrada por ato); um índice composto pode ser multikey
porque os dois campos estão no mesmo array.

### 4.2 Q05 — febre durante o internamento

**PostgreSQL: `idx_observacao_episodio_temp` em `observacao (id_episodio,
temperatura)`.** A query procura as observações de cada episódio (igualdade na
chave estrangeira) e a temperatura máxima. Dentro de cada episódio, as entradas
estão ordenadas pela temperatura, por isso o máximo é a última entrada dessa
parte do índice e o filtro «acima de 40 ºC» é um intervalo. Sem este índice,
cada execução da subquery lia a tabela `observacao` inteira.

**MongoDB: `idx_obs_temperatura` em `{ 'observacoes.temperatura': 1 }`.** O
`$match` inicial escolhe os episódios com alguma observação acima de 40 ºC
antes de desdobrar os arrays. A condição é um intervalo, por isso B+-tree; o
índice é multikey (uma entrada por observação). Um índice `hashed` não serviria
o intervalo e nem pode ser criado sobre campos dentro de arrays.

### 4.3 Q06 — anexos dos últimos 6 meses

**PostgreSQL: `idx_anexo_upload` em `anexo (data_hora_upload, id_ato,
tipo_mime, tamanho_bytes)`.** A única condição é o intervalo de datas, por isso
a data é a primeira coluna. As restantes são as colunas que a query lê (junção
ao ato, agrupamento por tipo e soma dos tamanhos): o índice cobre a query
(Index Only Scan).

**MongoDB: `idx_anexos_upload` em `{ 'atos.anexos.data_hora_upload': 1 }`.**
Escolhe os episódios com anexos nos últimos 6 meses antes de desdobrar os atos
e os anexos. É multikey sobre um array dentro de outro array (anexos dentro de
atos).

### 4.4 Q10 — internamentos e atos realizados

**PostgreSQL: `idx_ato_episodio_data` em `ato_clinico (id_episodio,
data_hora)`.** Para cada internamento, a query conta os atos do episódio
(igualdade) realizados entre o início e o fim do internamento (intervalo): a
igualdade vem primeiro, pela mesma razão da Q02. Sem este índice, cada contagem
lia a tabela `ato_clinico` inteira.

**MongoDB: `idx_internamento_fim` em `{ 'internamento.data_hora_fim': 1 }`.** O
filtro da data de alta é um intervalo. O índice não é multikey, porque
`internamento` é um subdocumento e não um array. Ao contrário do PostgreSQL,
aqui compensa: a alternativa é ler todos os documentos da coleção, que são
muito maiores do que as linhas de `internamento`. Os atos estão no mesmo
documento, por isso não é preciso um segundo índice.

### 4.5 Q14 — análises pendentes

**PostgreSQL: `idx_resultado_pedido_analise` em `resultado (id_pedido,
id_analise)`, criado de propósito para mostrar que não ajuda.** O `NOT EXISTS`
procura, para cada linha de pedido, um resultado com o mesmo pedido e a mesma
análise: duas igualdades em duas colunas. Um B+-tree composto serve esta
condição (no PostgreSQL, um índice hash só pode ter uma coluna), e as folhas
ordenadas por `(id_pedido, id_analise)`, tal como a chave primária de
`linha_pedido`, permitem comparar as duas tabelas já ordenadas (Merge Anti
Join). Mas já existia um índice igual, criado pela restrição `UNIQUE
(id_pedido, id_analise)` de `resultado`, e o `NOT EXISTS` tem de verificar
todas as linhas de pedido de qualquer forma. Só guardar um estado «pendente» em
cada linha de pedido evitaria ler as duas tabelas, mas duplicaria informação.

**MongoDB: `idx_analises_resultado` em `{
'pedidos.analises.resultado.id_resultado': 1 }`.** As análises sem resultado
ficam no índice com o valor null, e a query procura essa igualdade: B+-tree
multikey (um `hashed` não pode ser criado sobre campos dentro de arrays). O
objetivo era encontrar as poucas análises pendentes sem ler todos os
documentos, mas a igualdade a null também apanha os documentos em que o campo
não existe, o que torna o índice pouco seletivo (ver 5.3).

## 5. Resultados da otimização

As medições foram feitas com o `run_benchmarks.py`, que corre os blocos de
`benchmarks.sql` e `benchmarks.js` com o mesmo método da baseline: cada query é
executada uma vez para aquecer a cache e depois mais 5 vezes, e o tempo é a
média dessas 5. Cada query selecionada foi medida em quatro fases:

- **Before_Optimization**: query original, sem os índices novos;
- **After_Rewriting_Only**: query reescrita, sem os índices novos;
- **After_Index_Only**: query original, com os índices novos;
- **After_Full_Optimization**: query reescrita, com os índices novos.

Os resultados completos estão em `benchmarks.csv`. Tempos em milissegundos.

### 5.1 PostgreSQL

| Query | Before | Só reescrita | Só índices | Reescrita + índices |
|---|---:|---:|---:|---:|
| Q02 | 20,80 | 12,36 | 3,36 | 1,61 |
| Q05 | 18 632,64 | 38,06 | 35,13 | 35,44 |
| Q06 | 62,96 | 13,46 | 27,70 | 7,83 |
| Q10 | 3 464,54 | 13,21 | 6,34 | 6,31 |
| Q14 | 6,39 | 6,31 | 6,29 | 6,13 |

![Tempos do PostgreSQL por fase](graficos/grafico_postgres_fases.png)

O gráfico usa uma escala logarítmica, porque os tempos vão de 1,6 ms a quase 19
s.

Blocos lidos antes e depois da otimização completa:

| Query | Before | Reescrita + índices |
|---|---:|---:|
| Q02 | 1 458 | 65 |
| Q05 | 8 403 540 | 34 147 |
| Q06 | 18 588 | 1 463 |
| Q10 | 1 251 750 | 5 612 |
| Q14 | 447 | 381 |

### 5.2 MongoDB

| Query | Before | Só reescrita | Só índices | Reescrita + índices | Documentos examinados (final) |
|---|---:|---:|---:|---:|---:|
| Q02 | 62,00 | 29,00 | 66,60 | 17,00 | 5 119 |
| Q05 | 104,60 | 63,60 | 108,60 | 59,00 | 12 636 |
| Q06 | 66,80 | 31,20 | 66,20 | 8,00 | 912 |
| Q10 | 17,00 | 17,20 | 8,60 | 8,60 | 869 |
| Q14 | 54,00 | 19,80 | 53,60 | 20,20 | 34 406 |

![Tempos do MongoDB por fase](graficos/grafico_mongodb_fases.png)

Antes da otimização, todas as queries leem os 50 544 documentos da coleção
(COLLSCAN). Na fase final, todas usam o índice criado (IXSCAN).

![Documentos examinados no MongoDB](graficos/grafico_mongodb_documentos.png)

### 5.3 Análise por query

**Q05.** Era a query mais lenta: cerca de 19 s no PostgreSQL. A query original
tem duas subqueries correlacionadas (o `EXISTS` da febre durante o internamento
e o `MAX` da temperatura do episódio), executadas para cada linha. Sem índice,
cada execução lê a tabela `observacao` inteira (mais de 8 milhões de blocos
lidos no total). Cada uma das técnicas, sozinha, resolve o problema:

- a reescrita identifica uma única vez os episódios com febre durante o
  internamento e calcula, num `GROUP BY`, o máximo de cada um, e depois junta o
  resultado (38 ms);
- o índice `idx_observacao_episodio_temp` torna cada execução da subquery
  barata: vai diretamente às observações do episódio (35 ms).

Juntas, ficam também em 35 ms: com o índice, a reescrita já não acrescenta
ganho. No MongoDB, a reescrita filtra os episódios com temperatura acima de 40
ºC antes de desdobrar os arrays e reduz o tempo de 105 ms para 64 ms; com o
índice, desce para 59 ms. O índice só é usado quando esse `$match` está no
início da pipeline: com a pipeline original continua a ler a coleção toda.

**Q10.** No PostgreSQL, a subquery correlacionada conta os atos de cada
internamento e lia a tabela `ato_clinico` inteira em cada execução (3,5 s). A
reescrita, que conta os atos uma vez e junta o resultado, baixa para 13 ms; o
índice `idx_ato_episodio_data`, sozinho, baixa para 6 ms. Com o índice, a
reescrita já não acrescenta ganho (6,31 ms contra 6,34 ms). No MongoDB, os atos
estão no mesmo documento do internamento, por isso a reescrita não muda nada
(17–18 ms); o ganho vem todo do índice na data de alta, que reduz os documentos
lidos de 50 544 para 869.

**Q06.** É a query onde as duas técnicas mais se complementam. No PostgreSQL, a
reescrita passa de 63 ms para 13 ms, o índice sozinho para 28 ms, e as duas
juntas para 8 ms: o índice cobre a query (Index Only Scan), por isso a
reescrita já não precisa de ir à tabela `anexo`. No MongoDB, o índice nos
anexos só é usado com a pipeline reescrita, e aí o ganho é o maior de todos: de
67 ms para 8 ms, com 912 documentos lidos em vez de 50 544.

**Q02.** No PostgreSQL, o índice que cobre a query faz quase todo o trabalho
(de 21 ms para 3 ms; o número de blocos lidos desce de 1 458 para 43). A
reescrita junta-lhe mais um pouco, até 1,6 ms. No MongoDB, como na Q05 e na
Q06, o índice só é usado com a pipeline reescrita: de 62 ms para 17 ms, com 5
119 documentos lidos.

**Q14.** Nenhum dos índices criados ajuda, nos dois sistemas:

- No PostgreSQL, o tempo fica nos 6 ms em todas as fases. O índice
  `idx_resultado_pedido_analise` repete as colunas do `UNIQUE (id_pedido,
  id_analise)` de `resultado`, que já tinha um índice; o `NOT EXISTS` tem de
  comparar todas as linhas de pedido com os resultados de qualquer forma. A
  reescrita também não muda o tempo.
- No MongoDB, a reescrita (filtrar com `$elemMatch` antes dos `$unwind`) baixa
  o tempo de 54 ms para 20 ms. O índice é usado (IXSCAN), mas não acrescenta
  ganho: examina 34 406 dos 50 544 documentos. Isto acontece porque, num índice
  do MongoDB, a igualdade a `null` também apanha os documentos em que o campo
  não existe. Dos 34 406 documentos, 32 994 são episódios sem pedidos
  laboratoriais e 1 400 são episódios com pedidos sem análises; só 12 têm de
  facto análises pendentes. O índice é pouco seletivo e ler 68% da coleção
  através dele custa o mesmo que lê-la toda.

### 5.4 Conclusão

- **As subqueries correlacionadas eram o maior problema.** As duas queries
  mais lentas no PostgreSQL (Q05 e Q10) tinham subqueries correlacionadas sem
  índice. Tanto a reescrita como o índice certo resolvem o problema sozinhos.
- **No MongoDB, o índice depende da ordem da pipeline.** Um índice só é usado
  pelo `$match` que está no início da pipeline. Nas queries em que o `$match`
  vinha depois de um `$unwind` (Q02, Q05, Q06 e Q14), criar o índice sem
  reescrever a pipeline não mudou nada (COLLSCAN). Por isso, no MongoDB, a
  reescrita é condição para o índice ter efeito.
- **Índices que cobrem a query** (Q02 e Q06 no PostgreSQL) reduzem muito os
  blocos lidos, porque a query é respondida só com o índice.
- **Um índice só compensa se for seletivo.** Na Q14, o índice do PostgreSQL
  repete um que já existia e o do MongoDB apanha a maior parte da coleção.
  Nenhum dos dois melhora o tempo, mas ambos têm custo em cada escrita.
- **Custo nas escritas.** Cada índice tem de ser atualizado sempre que se
  insere, altera ou apaga uma linha (ou documento) da tabela indexada, e ocupa
  espaço. Os 8 índices que trouxeram ganho são sobre atos, observações, anexos
  e internamentos, tabelas que na clínica recebem escritas ao longo do dia, uma
  de cada vez e em pequeno número. No entanto, as consultas leriam tabelas
  inteiras sem eles. Por isso, estima-se que o custo compense, no entanto, o
  custo das escritas não foi medido.

## 6. PostgreSQL ou MongoDB: a migração foi favorável?

Em parte. Os resultados justificam a migração do registo clínico pelo modelo de
dados e pelo padrão de acesso, mas não mostram que o MongoDB seja mais rápido
em geral.

**Na baseline, o MongoDB ganha nas perguntas sobre o conteúdo de um episódio:**
Q05 (106 ms contra 18 434 ms), Q10 (13 ms contra 3 425 ms), Q11 (7,0 ms contra
14,8 ms) e Q16 (19,0 ms contra 40,0 ms). O documento embebido evita as junções
e as subqueries correlacionadas que, no PostgreSQL, liam tabelas com mais de
100 mil linhas para cada linha do resultado. **O PostgreSQL ganha nas perguntas
analíticas que atravessam muitos episódios** (Q02, Q07, Q08, Q09, Q13 e Q14,
entre 3 e 9 vezes mais rápido): no MongoDB, estas obrigam a ler a coleção toda
e a desdobrar os arrays com `$unwind`, enquanto as tabelas normalizadas são
pequenas e baratas de ler.

**Depois da otimização, o PostgreSQL iguala ou supera o MongoDB nas cinco
queries** (Q02: 1,6 contra 17,0 ms; Q05: 35,4 contra 59,0 ms; Q06: 7,8 contra
8,0 ms; Q10: 6,3 contra 8,6 ms; Q14: 6,1 contra 20,2 ms). As grandes diferenças
da baseline vinham sobretudo de as queries SQL originais terem subqueries
correlacionadas sem índice, e não de uma limitação do modelo relacional.

**A favor da migração:** o histórico clínico (RF04) e a consulta de um
episódio, os acessos mais frequentes no dia a dia da clínica, leem-se num só
documento, sem junções; o esquema flexível acomoda observações com parâmetros
opcionais e anexos com metadados variáveis; e o modelo embebido protege contra
queries pouco otimizadas sobre o episódio, como se viu na Q05 e na Q10.
**Contra:** as consultas de gestão (indicadores, cargas de trabalho, análises
pendentes) ficam mais lentas e mais complexas de escrever; os dados ficam em
dois sistemas, o que exige migração e testes de consistência; e as regras de
negócio garantidas pelos triggers do PostgreSQL não são garantidas pelo
validador do MongoDB, que só valida a estrutura dos documentos.
