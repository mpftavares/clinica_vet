# IBD 2026/27 — Entrega 4 — Otimização e Indexação

Clínica Veterinária — Mariana Tavares — Faculdade de Ciências da Universidade de Lisboa

## 1. Metodologia

### 1.1 Dados para a análise

Os dados da Entrega 2 (144 episódios, cerca de 1650 registos) são poucos para
avaliar o desempenho: com tabelas tão pequenas, o otimizador do PostgreSQL
escolhe quase sempre a leitura sequencial, porque ler todas as páginas da
tabela é mais barato do que percorrer um índice.

Por isso, pedi ao assistente de inteligência artificial Claude, da Anthropic,
que gerasse o script `benchmark_data.sql`, que aumenta o volume de dados do
PostgreSQL a partir dos dados da Entrega 2:

- Os dados da Entrega 2 são copiados 350 vezes, com ids novos
  (`id + k × 1000`, k = 1..350). Cada cópia leva os animais, as marcações e
  todo o registo clínico dos episódios. A base de dados passa a ter
  50 544 episódios e cerca de 516 mil registos.
- As datas das cópias são deslocadas por 5 períodos de 2 anos (0, 2, 4, 6 ou
  8 anos, mais k / 5 dias), simulando 10 anos de histórico. Assim, os filtros
  das queries mantêm uma seletividade realista: «últimos 12 meses» seleciona
  cerca de 10% dos episódios e «últimos 6 meses» cerca de 5%.
- Os episódios abertos, os internamentos sem alta e as análises sem resultado
  só existem nos dados originais. Nas cópias, os episódios abertos são
  encerrados uma hora depois do último registo, e só são copiadas as análises
  com resultado.
- Os animais copiados recebem um microchip novo e único ('900' + número da
  cópia + id do animal original).
- Os triggers são desligados durante a cópia (`DISABLE TRIGGER USER`): os
  dados copiados são registos históricos que já cumprem as regras, e os
  triggers impediriam, por exemplo, inserir atos em episódios já encerrados.
  As chaves estrangeiras e as restantes restrições continuam ativas.
- As marcações são copiadas uma de cada vez, e cada uma só é inserida se
  o veterinário não tiver outra marcação nesse período (a regra do trigger
  `t_marcacao_regras`). Quando não é inserida, o ato copiado fica sem
  marcação (urgência).
- No fim, o script corre `ANALYZE`, para atualizar as estatísticas usadas
  pelo otimizador.

Os mesmos dados passam para o MongoDB com a migração da Entrega 3
(`mongo/migrate/migrate.sh`), sem alterações. Os 18 testes de consistência
dão os mesmos valores nas duas bases de dados.

### 1.2 Baseline e seleção das queries

Para escolher as queries a otimizar, pedi ao Claude que gerasse
automaticamente os scripts `baseline.sql` (PostgreSQL) e `baseline.js`
(MongoDB), que medem as 12 queries equivalentes da Entrega 3 nas seguintes
condições. A baseline foi medida antes de qualquer otimização: antes de criar
os índices da Entrega 4 e antes de reescrever as queries.

- Queries: as 12 queries da Entrega 2 (`queries.sql`) que têm equivalente em
  MongoDB na Entrega 3 (`mongo/queries.js`). A Q05 foi corrigida antes das
  medições, nos dois sistemas, para que a temperatura máxima devolvida seja a
  das observações feitas durante o internamento, e não a de todo o episódio
  (ver `improvements.md`).
- Dados: os dados aumentados com `benchmark_data.sql`.
- Índices: apenas os criados automaticamente pelas chaves primárias e
  restrições UNIQUE (PostgreSQL) e o índice de `_id` (MongoDB).
- Cada query é executada 6 vezes. A primeira execução é descartada e o
  tempo apresentado é a média das execuções 2 a 6 (ver 1.3).
- Tempo medido: no PostgreSQL, o `Execution Time` do
  `EXPLAIN (ANALYZE, FORMAT JSON)`; no MongoDB, o maior
  `executionTimeMillis` / `executionTimeMillisEstimate` do
  `explain('executionStats')`.

### 1.3 Porque é descartada a primeira medição

A primeira execução de uma query não é representativa do seu custo normal,
porque inclui trabalho que só acontece uma vez:

- **Leitura do disco para memória.** Os dois sistemas guardam em memória as
  páginas de dados lidas recentemente. Na primeira execução, parte das páginas pode ainda não estar
  em memória e tem de ser lida do disco; nas seguintes, já está. Como o
  custo de uma query é dominado pelas transferências de blocos do disco,
  essa primeira leitura pesa no tempo.
- **Preparação da execução.** Na primeira execução, o PostgreSQL carrega
  para memória a informação do catálogo (tabelas, colunas, índices) que o
  otimizador consulta; o MongoDB avalia os planos candidatos e guarda o
  vencedor na cache, que as execuções
  seguintes reutilizam.

Descartar a primeira execução põe todas as medições na mesma situação, com
os dados já em memória. Assim, as diferenças entre queries, entre fases
(antes e depois da otimização) e entre sistemas refletem a forma como cada
query é executada, e não o estado da cache no momento da medição.

Os resultados confirmam o efeito, sobretudo nas queries rápidas, em que a
leitura inicial é uma fração grande do tempo total:

| Query | Sistema | 1.ª execução (ms) | Média das execuções 2 a 6 (ms) |
|---|---|---:|---:|
| Q01 | PostgreSQL | 72,5 | 16,3 |
| Q06 | PostgreSQL | 119,7 | 57,7 |
| Q01 | MongoDB | 716 | 15,8 |

Nas queries longas, o efeito desaparece no próprio tempo da query: na Q05
do PostgreSQL, a primeira execução (22 721 ms) até foi mais rápida do que a
média das seguintes (23 083 ms), uma variação normal entre execuções.

## 2. Resultados da baseline

Tempos em milissegundos.

### 2.1 PostgreSQL (`baseline.sql`)

| Query | 1.ª (descartada) | 2.ª | 3.ª | 4.ª | 5.ª | 6.ª | Média 2–6 |
|---|---:|---:|---:|---:|---:|---:|---:|
| Q01 | 72,549 | 27,169 | 17,464 | 13,968 | 11,994 | 11,094 | 16,34 |
| Q02 | 95,017 | 19,079 | 19,041 | 18,843 | 18,747 | 18,763 | 18,89 |
| Q05 | 22 720,982 | 22 591,733 | 22 537,566 | 23 339,729 | 23 683,611 | 23 261,466 | 23 082,82 |
| Q06 | 119,742 | 57,387 | 57,821 | 57,755 | 57,870 | 57,878 | 57,74 |
| Q07 | 24,878 | 6,830 | 6,742 | 6,679 | 6,688 | 6,700 | 6,73 |
| Q08 | 8,209 | 7,977 | 8,020 | 7,940 | 7,982 | 7,920 | 7,97 |
| Q09 | 1,381 | 1,080 | 1,104 | 1,061 | 1,115 | 1,125 | 1,10 |
| Q10 | 3 305,716 | 3 319,977 | 3 307,869 | 3 290,827 | 3 349,060 | 3 395,759 | 3 332,70 |
| Q11 | 14,809 | 14,675 | 14,419 | 14,586 | 15,289 | 15,319 | 14,86 |
| Q13 | 1,142 | 1,126 | 1,120 | 1,127 | 1,104 | 1,112 | 1,12 |
| Q14 | 7,302 | 5,521 | 5,608 | 5,711 | 5,712 | 5,675 | 5,65 |
| Q16 | 37,163 | 36,728 | 36,876 | 36,676 | 36,832 | 36,493 | 36,72 |

### 2.2 MongoDB (`baseline.js`)

| Query | 1.ª (descartada) | 2.ª | 3.ª | 4.ª | 5.ª | 6.ª | Média 2–6 |
|---|---:|---:|---:|---:|---:|---:|---:|
| Q01 | 716 | 26 | 17 | 14 | 12 | 10 | 15,80 |
| Q02 | 76 | 62 | 61 | 61 | 61 | 61 | 61,20 |
| Q05 | 175 | 168 | 168 | 168 | 168 | 168 | 168,00 |
| Q06 | 69 | 64 | 64 | 64 | 64 | 64 | 64,00 |
| Q07 | 51 | 50 | 50 | 50 | 50 | 50 | 50,00 |
| Q08 | 50 | 49 | 49 | 49 | 49 | 49 | 49,00 |
| Q09 | 10 | 9 | 9 | 9 | 9 | 9 | 9,00 |
| Q10 | 14 | 13 | 13 | 13 | 13 | 13 | 13,00 |
| Q11 | 9 | 7 | 7 | 7 | 7 | 7 | 7,00 |
| Q13 | 10 | 10 | 10 | 10 | 10 | 9 | 9,80 |
| Q14 | 54 | 51 | 51 | 50 | 51 | 51 | 50,80 |
| Q16 | 23 | 19 | 19 | 18 | 18 | 18 | 18,40 |

### 2.3 Comparação das médias

Média das execuções 2 a 6 de cada query, em milissegundos, ordenada pelo
tempo no MongoDB (do mais lento para o mais rápido).

| Query | MongoDB (ms) | PostgreSQL (ms) |
|---|---:|---:|
| Q05 | 168,00 | 23 082,82 |
| Q06 | 64,00 | 57,74 |
| Q02 | 61,20 | 18,89 |
| Q14 | 50,80 | 5,65 |
| Q07 | 50,00 | 6,73 |
| Q08 | 49,00 | 7,97 |
| Q16 | 18,40 | 36,72 |
| Q01 | 15,80 | 16,34 |
| Q10 | 13,00 | 3 332,70 |
| Q13 | 9,80 | 1,12 |
| Q09 | 9,00 | 1,10 |
| Q11 | 7,00 | 14,86 |

## 3. Queries selecionadas para otimização

Das 12 queries da baseline foram escolhidas 5 para otimizar, com dois
critérios: o tempo de execução medido na baseline e a relevância da query
para o funcionamento da clínica.

| Query | Pergunta | MongoDB (ms) | PostgreSQL (ms) | Critério |
|---|---|---:|---:|---|
| Q05 | Animais internados com temperatura acima de 40 ºC e análises pedidas | 168,00 | 23 082,82 | Tempo: a mais lenta nos dois sistemas; no PostgreSQL demora cerca de 23 s |
| Q10 | Duração média dos internamentos e atos por internamento, por espécie | 13,00 | 3 332,70 | Tempo: a segunda mais lenta no PostgreSQL (cerca de 3,3 s) |
| Q06 | Serviços com mais anexos e espaço ocupado, por tipo de anexo | 64,00 | 57,74 | Tempo: entre as três mais lentas nos dois sistemas (2.ª no MongoDB, 3.ª no PostgreSQL) |
| Q02 | Veterinários com mais consultas em cada mês, com e sem marcação | 61,20 | 18,89 | Relevância: carga de trabalho dos veterinários e proporção de urgências |
| Q14 | Pedidos laboratoriais com análises ainda sem resultado | 50,80 | 5,65 | Relevância: é a lista de trabalho diária do laboratório |

A Q05 e a Q10 foram escolhidas pela diferença de tempo no PostgreSQL, várias
ordens de grandeza acima das restantes queries, que permite mostrar o efeito
da reescrita e dos índices. A Q06 é a única que está entre as mais lentas nos
dois sistemas. A Q02 e a Q14 são consultas que a clínica faz com frequência:
a Q02 apoia a gestão da agenda e da carga de trabalho dos veterinários, e a
Q14 é usada pelos técnicos de laboratório para saber que análises têm de
processar.

## 4. Estratégia de indexação

Foram criados 10 índices, 5 em cada sistema, um por query selecionada
(`indexes.sql` e `indexes.js`). Todos são B+-tree, o tipo por omissão nos dois
sistemas (`CREATE INDEX` sem `USING`; valor `1` no `createIndex`). Como cada
índice tem de ser atualizado em todas as escritas na tabela ou na coleção, só
ficaram os índices que as queries usam e que trouxeram ganho; os que foram
testados sem ganho são indicados em cada query. A utilização de cada índice
está confirmada no plano de execução (coluna `scan_type` de `benchmarks.csv`).

### 4.1 Q02 — consultas por veterinário e por mês

**PostgreSQL: `idx_ato_servico_data` em `ato_clinico (id_servico, data_hora,
id_colaborador, id_marcacao)`.** A query filtra os atos por serviço (igualdade:
Consulta) e por data (intervalo: últimos 12 meses). Num índice composto, as
entradas estão ordenadas pela primeira coluna e, dentro dela, pela segunda.
Com a igualdade primeiro, o sistema vai diretamente às consultas e percorre só
o intervalo de datas dentro delas; com a ordem inversa, percorreria as datas
de todos os serviços. As duas últimas colunas são as que a query lê
(agrupamento por veterinário e contagem das consultas com marcação): o índice
cobre a query, que é respondida só com o índice (Index Only Scan), sem ir à
tabela. É B+-tree porque o intervalo de datas precisa das chaves ordenadas; um
índice hash só serve igualdades.

**MongoDB: `idx_atos_servico_data` em `{ 'atos.servico.designacao': 1,
'atos.data_hora': 1 }`.** A mesma regra (igualdade antes do intervalo), para o
`$match` inicial com `$elemMatch`. Como os campos estão dentro do array
`atos`, o índice é multikey (uma entrada por ato); um índice composto pode ser
multikey porque os dois campos estão no mesmo array.

### 4.2 Q05 — febre durante o internamento

**PostgreSQL: `idx_observacao_episodio_temp` em `observacao (id_episodio,
temperatura)`.** A query procura as observações de cada episódio (igualdade
na chave estrangeira) e a temperatura máxima. Dentro de cada episódio, as
entradas estão ordenadas pela temperatura, por isso o máximo é a última
entrada dessa parte do índice e o filtro «acima de 40 ºC» é um intervalo. Sem
este índice, cada execução da subquery lia a tabela `observacao` inteira.
Também foi testado um índice em `pedido_laboratorial (id_episodio)`, para a
junção aos pedidos, mas não trouxe ganho: a junção é feita uma só vez e o
PostgreSQL resolve-a bem lendo a tabela. Não foi criado.

**MongoDB: `idx_obs_temperatura` em `{ 'observacoes.temperatura': 1 }`.** O
`$match` inicial escolhe os episódios com alguma observação acima de 40 ºC
antes de desdobrar os arrays. A condição é um intervalo, por isso B+-tree; o
índice é multikey (uma entrada por observação). Um índice `hashed` não serviria
o intervalo e nem pode ser criado sobre campos dentro de arrays.

### 4.3 Q06 — anexos dos últimos 6 meses

**PostgreSQL: `idx_anexo_upload` em `anexo (data_hora_upload, id_ato,
tipo_mime, tamanho_bytes)`.** A única condição é o intervalo de datas, por isso
a data é a primeira coluna. As restantes são as colunas que a query lê
(junção ao ato, agrupamento por tipo e soma dos tamanhos): o índice cobre a
query (Index Only Scan).

**MongoDB: `idx_anexos_upload` em `{ 'atos.anexos.data_hora_upload': 1 }`.**
Escolhe os episódios com anexos nos últimos 6 meses antes de desdobrar os
atos e os anexos. É multikey sobre um array dentro de outro array (anexos
dentro de atos).

### 4.4 Q10 — internamentos e atos realizados

**PostgreSQL: `idx_ato_episodio_data` em `ato_clinico (id_episodio,
data_hora)`.** Para cada internamento, a query conta os atos do episódio
(igualdade) realizados entre o início e o fim do internamento (intervalo): a
igualdade vem primeiro, pela mesma razão da Q02. Sem este índice, cada
contagem lia a tabela `ato_clinico` inteira. Também foi testado um índice em
`internamento (data_hora_fim)`, para o filtro dos últimos 12 meses, mas quase
não alterou o tempo: a tabela tem cerca de 9 mil linhas e o filtro seleciona
cerca de 10% delas, por isso lê-la toda é quase tão barato como usar o
índice. Não foi criado.

**MongoDB: `idx_internamento_fim` em `{ 'internamento.data_hora_fim': 1 }`.**
O filtro da data de alta é um intervalo. O índice não é multikey, porque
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
todas as linhas de pedido de qualquer forma. Só guardar um estado «pendente»
em cada linha de pedido evitaria ler as duas tabelas, mas duplicaria
informação.

**MongoDB: `idx_analises_resultado` em
`{ 'pedidos.analises.resultado.id_resultado': 1 }`.** As análises sem
resultado ficam no índice com o valor null, e a query procura essa igualdade:
B+-tree multikey (um `hashed` não pode ser criado sobre campos dentro de
arrays). O objetivo era encontrar as poucas análises pendentes sem ler todos
os documentos, mas a igualdade a null também apanha os documentos em que o
campo não existe, o que torna o índice pouco seletivo (ver 5.3).

## 5. Resultados da otimização

As medições foram feitas com o `run_benchmarks.py`, que corre os blocos de
`benchmarks.sql` e `benchmarks.js` com o mesmo método da baseline: cada query
é executada uma vez para aquecer a cache e depois mais 5 vezes, e o tempo é a
média dessas 5. Cada query selecionada foi medida em quatro fases:

- **Before_Optimization**: query original, sem os índices novos;
- **After_Rewriting_Only**: query reescrita, sem os índices novos;
- **After_Index_Only**: query original, com os índices novos;
- **After_Full_Optimization**: query reescrita, com os índices novos.

Separar a reescrita dos índices permite ver quanto do ganho vem de cada
técnica. Os resultados completos estão em `benchmarks.csv`. O número de linhas
devolvidas é igual nas quatro fases de cada query, nos dois sistemas; as
reescritas devolvem o mesmo resultado que as queries originais. Os tempos da
fase Before_Optimization são de uma corrida diferente da baseline, por isso
variam um pouco em relação à secção 2.

Tempos em milissegundos; entre parênteses, quantas vezes a fase é mais rápida
do que a Before_Optimization.

### 5.1 PostgreSQL

| Query | Before | Só reescrita | Só índices | Reescrita + índices |
|---|---:|---:|---:|---:|
| Q02 | 20,58 | 12,34 (1,7×) | 3,10 (6,6×) | 1,73 (11,9×) |
| Q05 | 23 953,44 | 37,02 (647×) | 40,51 (591×) | 34,64 (692×) |
| Q06 | 61,85 | 13,39 (4,6×) | 27,03 (2,3×) | 7,89 (7,8×) |
| Q10 | 3 431,10 | 13,31 (258×) | 6,06 (566×) | 6,30 (544×) |
| Q14 | 6,46 | 6,02 (1,1×) | 6,16 (1,0×) | 6,14 (1,1×) |

![Tempos do PostgreSQL por fase](graficos/grafico_postgres_fases.png)

O gráfico usa uma escala logarítmica, porque os tempos vão de 1,7 ms a quase
24 s.

Blocos lidos (buffers) antes e depois da otimização completa:

| Query | Before | Reescrita + índices |
|---|---:|---:|
| Q02 | 1 458 | 65 |
| Q05 | 8 403 540 | 19 272 |
| Q06 | 18 588 | 1 463 |
| Q10 | 1 254 630 | 5 624 |
| Q14 | 447 | 381 |

### 5.2 MongoDB

| Query | Before | Só reescrita | Só índices | Reescrita + índices | Documentos examinados (final) |
|---|---:|---:|---:|---:|---:|
| Q02 | 61,40 | 34,80 (1,8×) | 61,20 (1,0×) | 16,00 (3,8×) | 5 134 |
| Q05 | 168,20 | 82,40 (2,0×) | 165,40 (1,0×) | 73,40 (2,3×) | 12 636 |
| Q06 | 68,20 | 30,40 (2,2×) | 65,00 (1,0×) | 7,40 (9,2×) | 922 |
| Q10 | 17,40 | 18,00 (1,0×) | 8,80 (2,0×) | 9,00 (1,9×) | 871 |
| Q14 | 51,00 | 18,60 (2,7×) | 50,40 (1,0×) | 19,20 (2,7×) | 34 406 |

![Tempos do MongoDB por fase](graficos/grafico_mongodb_fases.png)

Antes da otimização, todas as queries leem os 50 544 documentos da coleção
(COLLSCAN). Na fase final, todas usam o índice criado (IXSCAN).

![Documentos examinados no MongoDB](graficos/grafico_mongodb_documentos.png)

### 5.3 Análise por query

**Q05.** Era a query mais lenta: cerca de 24 s no PostgreSQL. A query original
tem uma subquery correlacionada, que calcula a temperatura máxima do
internamento e é executada uma vez por cada linha do resultado. Sem índice,
cada execução lê a tabela `observacao` inteira (mais de 8 milhões de blocos
lidos no total). Cada uma das técnicas, sozinha, resolve o problema:

- a reescrita calcula o máximo de cada internamento uma única vez, num
  `GROUP BY`, e depois junta o resultado (37 ms);
- o índice `idx_observacao_episodio_temp` torna cada execução da subquery
  barata: vai diretamente às observações do episódio (40 ms).

Juntas, ficam em 35 ms, cerca de 690 vezes mais rápido. No MongoDB, a reescrita
filtra os episódios com temperatura acima de 40 ºC antes de desdobrar os
arrays e reduz o tempo para metade. O índice só é usado quando esse `$match`
está no início da pipeline: com a pipeline original continua a ler a coleção
toda.

**Q10.** No PostgreSQL, a subquery correlacionada conta os atos de cada
internamento e lia a tabela `ato_clinico` inteira em cada execução (3,4 s). A
reescrita, que conta os atos uma vez e junta o resultado, baixa para 13 ms; o
índice `idx_ato_episodio_data`, sozinho, baixa para 6 ms. Com o índice, a
reescrita já não acrescenta ganho (6,30 ms contra 6,06 ms; a diferença é
variação entre corridas). No MongoDB, os atos estão no mesmo documento do
internamento, por isso a reescrita não muda nada (17–18 ms); o ganho vem
todo do índice na data de alta, que reduz os documentos lidos de 50 544 para
871.

**Q06.** É a query onde as duas técnicas mais se complementam. No PostgreSQL,
a reescrita passa de 62 ms para 13 ms, o índice sozinho para 27 ms, e as duas
juntas para 8 ms: o índice cobre a query (Index Only Scan), por isso a
reescrita já não precisa de ir à tabela `anexo`. No MongoDB, o índice nos
anexos só é usado com a pipeline reescrita, e aí o ganho é o maior de todos:
de 68 ms para 7 ms (9×), com 922 documentos lidos em vez de 50 544.

**Q02.** No PostgreSQL, o índice que cobre a query faz quase todo o trabalho
(de 21 ms para 3 ms; o número de blocos lidos desce de 1 458 para 43). A
reescrita junta-lhe mais um pouco, até 1,7 ms. No MongoDB, como na Q05 e na
Q06, o índice só é usado com a pipeline reescrita: de 61 ms para 16 ms, com
5 134 documentos lidos.

**Q14.** Nenhum dos índices criados ajuda, nos dois sistemas:

- No PostgreSQL, o tempo fica nos 6 ms em todas as fases. O índice
  `idx_resultado_pedido_analise` repete as colunas do `UNIQUE (id_pedido,
  id_analise)` de `resultado`, que já tinha um índice; o `NOT EXISTS` tem de
  comparar todas as linhas de pedido com os resultados de qualquer forma. A
  reescrita também não muda o tempo.
- No MongoDB, a reescrita (filtrar com `$elemMatch` antes dos `$unwind`)
  baixa o tempo de 51 ms para 19 ms. O índice é usado (IXSCAN), mas não
  acrescenta ganho: examina 34 406 dos 50 544 documentos. Isto acontece
  porque, num índice do MongoDB, a igualdade a `null` também apanha os
  documentos em que o campo não existe. Dos 34 406 documentos, 32 994 são
  episódios sem pedidos laboratoriais e 1 400 são episódios com pedidos sem
  análises; só 12 têm de facto análises pendentes. O índice é pouco seletivo
  e ler 68% da coleção através dele custa o mesmo que lê-la toda.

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
- **Custo nas escritas.** Os outros 8 índices têm o mesmo custo: cada
  inserção ou alteração de atos, observações, anexos ou internamentos tem de
  atualizar também o índice. Numa clínica, estas tabelas recebem escritas ao
  longo do dia, mas em volume pequeno quando comparado com o número de
  consultas a relatórios como estes, por isso o custo compensa.

## 6. PostgreSQL ou MongoDB: a migração foi favorável?

Em parte. Os resultados justificam a migração do registo clínico pelo modelo
de dados e pelo padrão de acesso, mas não mostram que o MongoDB seja mais
rápido em geral.

**Na baseline, o MongoDB ganha nas perguntas sobre o conteúdo de um
episódio:** Q05 (168 ms contra 23 083 ms), Q10 (13 ms contra 3 333 ms), Q11
(7,0 ms contra 14,9 ms) e Q16 (18,4 ms contra 36,7 ms). O documento embebido
evita as junções e as subqueries correlacionadas que, no PostgreSQL, liam
tabelas com mais de 100 mil linhas para cada linha do resultado. **O
PostgreSQL ganha nas perguntas analíticas que atravessam muitos episódios**
(Q02, Q07, Q08, Q09, Q13 e Q14, entre 3 e 9 vezes mais rápido): no MongoDB,
estas obrigam a ler a coleção toda e a desdobrar os arrays com `$unwind`,
enquanto as tabelas normalizadas são pequenas e baratas de ler.

**Depois da otimização, o PostgreSQL iguala ou supera o MongoDB nas cinco
queries** (Q02: 1,7 contra 16,0 ms; Q05: 34,6 contra 73,4 ms; Q06: 7,9 contra
7,4 ms; Q10: 6,3 contra 9,0 ms; Q14: 6,1 contra 19,2 ms). As grandes
diferenças da baseline vinham sobretudo de as queries SQL originais terem
subqueries correlacionadas sem índice, e não de uma limitação do modelo
relacional.

**A favor da migração:** o histórico clínico (RF04) e a consulta de um
episódio, os acessos mais frequentes no dia a dia da clínica, leem-se num só
documento, sem junções; o esquema flexível acomoda observações com
parâmetros opcionais e anexos com metadados variáveis; e o modelo embebido
protege contra queries pouco otimizadas sobre o episódio, como se viu na Q05
e na Q10. **Contra:** as consultas de gestão (indicadores, cargas de
trabalho, análises pendentes) ficam mais lentas e mais complexas de escrever;
os dados ficam em dois sistemas, o que exige migração e testes de
consistência; e as regras de negócio garantidas pelos triggers do PostgreSQL
não são garantidas pelo validador do MongoDB, que só valida a estrutura dos
documentos.
