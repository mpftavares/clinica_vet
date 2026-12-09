-- =============================================================================
-- IBD 2026/27 — Entrega 4 — Clínica Veterinária
-- benchmarks.sql : medição das queries com EXPLAIN (ANALYZE, BUFFERS).
--
-- Execução (depois de benchmark_data.sql):
--     psql -d clinica_vet -f benchmarks.sql
-- Cada bloco começa por um marcador "-- @<query> <fase>", usado por
-- run_benchmarks.py para correr cada query 5 vezes e gravar benchmarks.csv.
--
-- Mede as 5 queries selecionadas (Q02, Q05, Q06, Q10, Q14) em quatro fases.
-- As 12 queries da Entrega 3 são medidas em baseline.sql.
--
-- Secções:
--   1. Antes da otimização: queries originais, sem os índices novos.
--   2. Ablation: só reescrita (sem índices novos) e só índices (query
--      original).
--   3. Otimizado: queries reescritas com os índices de indexes.sql.
-- =============================================================================

-- =============================================================================
-- 1. ANTES DA OTIMIZAÇÃO (Before_Optimization): queries originais, sem
--    os índices de indexes.sql.
-- =============================================================================

-- @Q02 Before_Optimization
-- Q02. Veterinários que realizaram mais consultas em cada mês (últimos 12
-- meses), com o número de consultas com marcação e de urgências sem marcação.
-- O WITH calcula o total por mês e veterinário.
EXPLAIN (ANALYZE, BUFFERS)
WITH por_mes AS (
    SELECT EXTRACT(YEAR FROM a.data_hora)  AS ano,
           EXTRACT(MONTH FROM a.data_hora) AS mes,
           p.nome AS veterinario,
           COUNT(*) AS total,
           SUM(CASE WHEN a.id_marcacao IS NOT NULL THEN 1 ELSE 0 END) AS com_marcacao,
           SUM(CASE WHEN a.id_marcacao IS NULL THEN 1 ELSE 0 END)     AS urgencias
      FROM ato_clinico AS a
      JOIN servico     AS s ON a.id_servico = s.id_servico
      JOIN pessoa      AS p ON a.id_colaborador = p.id_pessoa
     WHERE s.designacao = 'Consulta'
       AND a.data_hora >= CURRENT_TIMESTAMP - INTERVAL '12 months'
     GROUP BY EXTRACT(YEAR FROM a.data_hora), EXTRACT(MONTH FROM a.data_hora),
              a.id_colaborador, p.nome
)
SELECT ano, mes, veterinario, total, com_marcacao, urgencias
  FROM por_mes AS pm
 WHERE pm.total = (SELECT MAX(x.total)
                     FROM por_mes AS x
                    WHERE x.ano = pm.ano AND x.mes = pm.mes)
 ORDER BY ano, mes, veterinario;

-- @Q05 Before_Optimization
-- Q05. Animais que, durante o internamento, tiveram observações com
-- temperatura acima de 40 ºC, e análises pedidas nesses episódios.
-- LEFT JOIN para listar também os episódios sem pedidos (análise a NULL).
-- A temperatura máxima é a das observações feitas durante o internamento.
EXPLAIN (ANALYZE, BUFFERS)
SELECT DISTINCT an.id_animal, an.nome AS animal, an.especie, e.id_episodio,
       (SELECT MAX(o.temperatura)
          FROM observacao AS o
         WHERE o.id_episodio = e.id_episodio
           AND o.data_hora >= i.data_hora_inicio
           AND (i.data_hora_fim IS NULL OR o.data_hora <= i.data_hora_fim)) AS temp_maxima,
       al.nome AS analise_pedida
  FROM internamento             AS i
  JOIN episodio                 AS e  ON i.id_episodio = e.id_episodio
  JOIN animal                   AS an ON e.id_animal = an.id_animal
  LEFT JOIN pedido_laboratorial AS pl ON pl.id_episodio = e.id_episodio
  LEFT JOIN linha_pedido        AS lp ON lp.id_pedido = pl.id_pedido
  LEFT JOIN analise             AS al ON lp.id_analise = al.id_analise
 WHERE EXISTS (SELECT *
                 FROM observacao AS o
                WHERE o.id_episodio = e.id_episodio
                  AND o.temperatura > 40
                  AND o.data_hora >= i.data_hora_inicio
                  AND (i.data_hora_fim IS NULL OR o.data_hora <= i.data_hora_fim))
 ORDER BY an.nome, e.id_episodio, al.nome;

-- @Q06 Before_Optimization
-- Q06. Serviços com mais anexos nos últimos seis meses e espaço ocupado, por
-- tipo de anexo. A subquery no SELECT dá o total do serviço, usado para
-- ordenar os serviços pelo número total de anexos.
EXPLAIN (ANALYZE, BUFFERS)
SELECT s.designacao AS servico, x.tipo_mime,
       COUNT(*) AS n_anexos,
       ROUND(SUM(x.tamanho_bytes) / 1048576.0, 2) AS espaco_mb,
       (SELECT COUNT(*)
          FROM anexo       AS x2
          JOIN ato_clinico AS a2 ON x2.id_ato = a2.id_ato
         WHERE a2.id_servico = s.id_servico
           AND x2.data_hora_upload >= CURRENT_TIMESTAMP - INTERVAL '6 months') AS total_servico
  FROM anexo       AS x
  JOIN ato_clinico AS a ON x.id_ato = a.id_ato
  JOIN servico     AS s ON a.id_servico = s.id_servico
 WHERE x.data_hora_upload >= CURRENT_TIMESTAMP - INTERVAL '6 months'
 GROUP BY s.id_servico, s.designacao, x.tipo_mime
 ORDER BY total_servico DESC, s.designacao, n_anexos DESC;

-- @Q10 Before_Optimization
-- Q10. Duração média dos internamentos terminados nos últimos 12 meses, por
-- espécie, e número médio de atos realizados durante cada internamento.
EXPLAIN (ANALYZE, BUFFERS)
SELECT especie,
       COUNT(*)            AS n_internamentos,
       AVG(duracao)        AS duracao_media,
       ROUND(AVG(n_atos), 1) AS media_atos
  FROM vw_internamentos
 WHERE data_hora_fim >= CURRENT_TIMESTAMP - INTERVAL '12 months'
 GROUP BY especie
 ORDER BY duracao_media DESC;

-- @Q14 Before_Optimization
-- Q14. Pedidos laboratoriais com análises ainda sem resultado (RF23), do mais
-- antigo para o mais recente.
EXPLAIN (ANALYZE, BUFFERS)
SELECT id_pedido, data_hora_pedido, animal, especie, veterinario,
       COUNT(*) AS analises_pendentes, MAX(tempo_espera) AS tempo_espera
  FROM vw_analises_pendentes
 GROUP BY id_pedido, data_hora_pedido, animal, especie, veterinario
 ORDER BY data_hora_pedido;


-- =============================================================================
-- 2. ABLATION
-- 2a. Só reescrita (After_Rewriting_Only): queries de optimization.sql, sem
--     os índices de indexes.sql.
-- =============================================================================

-- @Q02 After_Rewriting_Only
-- Q02. Veterinários que realizaram mais consultas em cada mês (últimos 12
-- meses), com o número de consultas com marcação e de urgências sem marcação.
EXPLAIN (ANALYZE, BUFFERS)
WITH por_mes AS (
    SELECT EXTRACT(YEAR FROM a.data_hora)  AS ano,
           EXTRACT(MONTH FROM a.data_hora) AS mes,
           a.id_colaborador,
           COUNT(*) AS total,
           COUNT(a.id_marcacao) AS com_marcacao
      FROM ato_clinico AS a
     WHERE a.id_servico = (SELECT id_servico FROM servico WHERE designacao = 'Consulta')
       AND a.data_hora >= CURRENT_TIMESTAMP - INTERVAL '12 months'
     GROUP BY EXTRACT(YEAR FROM a.data_hora), EXTRACT(MONTH FROM a.data_hora), a.id_colaborador
),
maximo AS (
    SELECT ano, mes, MAX(total) AS total
      FROM por_mes
     GROUP BY ano, mes
)
SELECT pm.ano, pm.mes, p.nome AS veterinario, pm.total, pm.com_marcacao,
       pm.total - pm.com_marcacao AS urgencias
  FROM por_mes AS pm
  JOIN maximo  AS mx ON mx.ano = pm.ano AND mx.mes = pm.mes AND mx.total = pm.total
  JOIN pessoa  AS p  ON pm.id_colaborador = p.id_pessoa
 ORDER BY pm.ano, pm.mes, veterinario;

-- @Q05 After_Rewriting_Only
-- Q05. Animais que, durante o internamento, tiveram observações com
-- temperatura acima de 40 ºC, e análises pedidas nesses episódios.
EXPLAIN (ANALYZE, BUFFERS)
WITH febre AS (
    SELECT i.id_episodio, MAX(o.temperatura) AS temp_maxima
      FROM internamento AS i
      JOIN observacao   AS o ON o.id_episodio = i.id_episodio
     WHERE o.data_hora >= i.data_hora_inicio
       AND (i.data_hora_fim IS NULL OR o.data_hora <= i.data_hora_fim)
     GROUP BY i.id_episodio
    HAVING MAX(o.temperatura) > 40
)
SELECT DISTINCT an.id_animal, an.nome AS animal, an.especie, e.id_episodio,
       f.temp_maxima, al.nome AS analise_pedida
  FROM febre                    AS f
  JOIN episodio                 AS e  ON f.id_episodio = e.id_episodio
  JOIN animal                   AS an ON e.id_animal = an.id_animal
  LEFT JOIN pedido_laboratorial AS pl ON pl.id_episodio = e.id_episodio
  LEFT JOIN linha_pedido        AS lp ON lp.id_pedido = pl.id_pedido
  LEFT JOIN analise             AS al ON lp.id_analise = al.id_analise
 ORDER BY an.nome, e.id_episodio, al.nome;

-- @Q06 After_Rewriting_Only
-- Q06. Serviços com mais anexos nos últimos seis meses e espaço ocupado, por
-- tipo de anexo.
EXPLAIN (ANALYZE, BUFFERS)
WITH por_tipo AS (
    SELECT a.id_servico, x.tipo_mime,
           COUNT(*) AS n_anexos,
           SUM(x.tamanho_bytes) AS bytes
      FROM anexo       AS x
      JOIN ato_clinico AS a ON x.id_ato = a.id_ato
     WHERE x.data_hora_upload >= CURRENT_TIMESTAMP - INTERVAL '6 months'
     GROUP BY a.id_servico, x.tipo_mime
),
por_servico AS (
    SELECT id_servico, SUM(n_anexos) AS total_servico
      FROM por_tipo
     GROUP BY id_servico
)
SELECT s.designacao AS servico, pt.tipo_mime, pt.n_anexos,
       ROUND(pt.bytes / 1048576.0, 2) AS espaco_mb,
       ps.total_servico
  FROM por_tipo    AS pt
  JOIN por_servico AS ps ON pt.id_servico = ps.id_servico
  JOIN servico     AS s  ON pt.id_servico = s.id_servico
 ORDER BY ps.total_servico DESC, s.designacao, pt.n_anexos DESC;

-- @Q10 After_Rewriting_Only
-- Q10. Duração média dos internamentos terminados nos últimos 12 meses, por
-- espécie, e número médio de atos realizados durante cada internamento.
EXPLAIN (ANALYZE, BUFFERS)
WITH internamentos AS (
    SELECT id_internamento, id_episodio, data_hora_inicio, data_hora_fim
      FROM internamento
     WHERE data_hora_fim >= CURRENT_TIMESTAMP - INTERVAL '12 months'
),
atos AS (
    SELECT i.id_internamento, COUNT(*) AS n_atos
      FROM internamentos AS i
      JOIN ato_clinico   AS a ON a.id_episodio = i.id_episodio
                             AND a.data_hora >= i.data_hora_inicio
                             AND a.data_hora <= i.data_hora_fim
     GROUP BY i.id_internamento
)
SELECT an.especie,
       COUNT(*)                                  AS n_internamentos,
       AVG(i.data_hora_fim - i.data_hora_inicio) AS duracao_media,
       ROUND(AVG(CASE WHEN at.n_atos IS NULL THEN 0 ELSE at.n_atos END), 1) AS media_atos
  FROM internamentos AS i
  LEFT JOIN atos     AS at ON at.id_internamento = i.id_internamento
  JOIN episodio      AS e  ON i.id_episodio = e.id_episodio
  JOIN animal        AS an ON e.id_animal = an.id_animal
 GROUP BY an.especie
 ORDER BY duracao_media DESC;

-- @Q14 After_Rewriting_Only
-- Q14. Pedidos laboratoriais com análises ainda sem resultado (RF23), do mais
-- antigo para o mais recente.
EXPLAIN (ANALYZE, BUFFERS)
WITH pendentes AS (
    SELECT lp.id_pedido, COUNT(*) AS analises_pendentes
      FROM linha_pedido AS lp
     WHERE NOT EXISTS (SELECT *
                         FROM resultado AS r
                        WHERE r.id_pedido = lp.id_pedido
                          AND r.id_analise = lp.id_analise)
     GROUP BY lp.id_pedido
)
SELECT pl.id_pedido, pl.data_hora_pedido, an.nome AS animal, an.especie,
       pv.nome AS veterinario, pe.analises_pendentes,
       CURRENT_TIMESTAMP - pl.data_hora_pedido AS tempo_espera
  FROM pendentes           AS pe
  JOIN pedido_laboratorial AS pl ON pl.id_pedido = pe.id_pedido
  JOIN episodio            AS e  ON pl.id_episodio = e.id_episodio
  JOIN animal              AS an ON e.id_animal = an.id_animal
  JOIN pessoa              AS pv ON pl.id_veterinario = pv.id_pessoa
 ORDER BY pl.data_hora_pedido;


-- =============================================================================
-- 2b. Só índices (After_Index_Only): queries originais, com os índices.
--     Antes desta secção, criar os índices: psql -d clinica_vet -f indexes.sql
-- =============================================================================

-- @Q02 After_Index_Only
-- Q02. Veterinários que realizaram mais consultas em cada mês (últimos 12
-- meses), com o número de consultas com marcação e de urgências sem marcação.
-- O WITH calcula o total por mês e veterinário.
EXPLAIN (ANALYZE, BUFFERS)
WITH por_mes AS (
    SELECT EXTRACT(YEAR FROM a.data_hora)  AS ano,
           EXTRACT(MONTH FROM a.data_hora) AS mes,
           p.nome AS veterinario,
           COUNT(*) AS total,
           SUM(CASE WHEN a.id_marcacao IS NOT NULL THEN 1 ELSE 0 END) AS com_marcacao,
           SUM(CASE WHEN a.id_marcacao IS NULL THEN 1 ELSE 0 END)     AS urgencias
      FROM ato_clinico AS a
      JOIN servico     AS s ON a.id_servico = s.id_servico
      JOIN pessoa      AS p ON a.id_colaborador = p.id_pessoa
     WHERE s.designacao = 'Consulta'
       AND a.data_hora >= CURRENT_TIMESTAMP - INTERVAL '12 months'
     GROUP BY EXTRACT(YEAR FROM a.data_hora), EXTRACT(MONTH FROM a.data_hora),
              a.id_colaborador, p.nome
)
SELECT ano, mes, veterinario, total, com_marcacao, urgencias
  FROM por_mes AS pm
 WHERE pm.total = (SELECT MAX(x.total)
                     FROM por_mes AS x
                    WHERE x.ano = pm.ano AND x.mes = pm.mes)
 ORDER BY ano, mes, veterinario;

-- @Q05 After_Index_Only
-- Q05. Animais que, durante o internamento, tiveram observações com
-- temperatura acima de 40 ºC, e análises pedidas nesses episódios.
-- LEFT JOIN para listar também os episódios sem pedidos (análise a NULL).
-- A temperatura máxima é a das observações feitas durante o internamento.
EXPLAIN (ANALYZE, BUFFERS)
SELECT DISTINCT an.id_animal, an.nome AS animal, an.especie, e.id_episodio,
       (SELECT MAX(o.temperatura)
          FROM observacao AS o
         WHERE o.id_episodio = e.id_episodio
           AND o.data_hora >= i.data_hora_inicio
           AND (i.data_hora_fim IS NULL OR o.data_hora <= i.data_hora_fim)) AS temp_maxima,
       al.nome AS analise_pedida
  FROM internamento             AS i
  JOIN episodio                 AS e  ON i.id_episodio = e.id_episodio
  JOIN animal                   AS an ON e.id_animal = an.id_animal
  LEFT JOIN pedido_laboratorial AS pl ON pl.id_episodio = e.id_episodio
  LEFT JOIN linha_pedido        AS lp ON lp.id_pedido = pl.id_pedido
  LEFT JOIN analise             AS al ON lp.id_analise = al.id_analise
 WHERE EXISTS (SELECT *
                 FROM observacao AS o
                WHERE o.id_episodio = e.id_episodio
                  AND o.temperatura > 40
                  AND o.data_hora >= i.data_hora_inicio
                  AND (i.data_hora_fim IS NULL OR o.data_hora <= i.data_hora_fim))
 ORDER BY an.nome, e.id_episodio, al.nome;

-- @Q06 After_Index_Only
-- Q06. Serviços com mais anexos nos últimos seis meses e espaço ocupado, por
-- tipo de anexo. A subquery no SELECT dá o total do serviço, usado para
-- ordenar os serviços pelo número total de anexos.
EXPLAIN (ANALYZE, BUFFERS)
SELECT s.designacao AS servico, x.tipo_mime,
       COUNT(*) AS n_anexos,
       ROUND(SUM(x.tamanho_bytes) / 1048576.0, 2) AS espaco_mb,
       (SELECT COUNT(*)
          FROM anexo       AS x2
          JOIN ato_clinico AS a2 ON x2.id_ato = a2.id_ato
         WHERE a2.id_servico = s.id_servico
           AND x2.data_hora_upload >= CURRENT_TIMESTAMP - INTERVAL '6 months') AS total_servico
  FROM anexo       AS x
  JOIN ato_clinico AS a ON x.id_ato = a.id_ato
  JOIN servico     AS s ON a.id_servico = s.id_servico
 WHERE x.data_hora_upload >= CURRENT_TIMESTAMP - INTERVAL '6 months'
 GROUP BY s.id_servico, s.designacao, x.tipo_mime
 ORDER BY total_servico DESC, s.designacao, n_anexos DESC;

-- @Q10 After_Index_Only
-- Q10. Duração média dos internamentos terminados nos últimos 12 meses, por
-- espécie, e número médio de atos realizados durante cada internamento.
EXPLAIN (ANALYZE, BUFFERS)
SELECT especie,
       COUNT(*)            AS n_internamentos,
       AVG(duracao)        AS duracao_media,
       ROUND(AVG(n_atos), 1) AS media_atos
  FROM vw_internamentos
 WHERE data_hora_fim >= CURRENT_TIMESTAMP - INTERVAL '12 months'
 GROUP BY especie
 ORDER BY duracao_media DESC;

-- @Q14 After_Index_Only
-- Q14. Pedidos laboratoriais com análises ainda sem resultado (RF23), do mais
-- antigo para o mais recente.
EXPLAIN (ANALYZE, BUFFERS)
SELECT id_pedido, data_hora_pedido, animal, especie, veterinario,
       COUNT(*) AS analises_pendentes, MAX(tempo_espera) AS tempo_espera
  FROM vw_analises_pendentes
 GROUP BY id_pedido, data_hora_pedido, animal, especie, veterinario
 ORDER BY data_hora_pedido;


-- =============================================================================
-- 3. OTIMIZADO (After_Full_Optimization): queries de optimization.sql, com
--    os índices de indexes.sql.
-- =============================================================================

-- @Q02 After_Full_Optimization
-- Q02. Veterinários que realizaram mais consultas em cada mês (últimos 12
-- meses), com o número de consultas com marcação e de urgências sem marcação.
EXPLAIN (ANALYZE, BUFFERS)
WITH por_mes AS (
    SELECT EXTRACT(YEAR FROM a.data_hora)  AS ano,
           EXTRACT(MONTH FROM a.data_hora) AS mes,
           a.id_colaborador,
           COUNT(*) AS total,
           COUNT(a.id_marcacao) AS com_marcacao
      FROM ato_clinico AS a
     WHERE a.id_servico = (SELECT id_servico FROM servico WHERE designacao = 'Consulta')
       AND a.data_hora >= CURRENT_TIMESTAMP - INTERVAL '12 months'
     GROUP BY EXTRACT(YEAR FROM a.data_hora), EXTRACT(MONTH FROM a.data_hora), a.id_colaborador
),
maximo AS (
    SELECT ano, mes, MAX(total) AS total
      FROM por_mes
     GROUP BY ano, mes
)
SELECT pm.ano, pm.mes, p.nome AS veterinario, pm.total, pm.com_marcacao,
       pm.total - pm.com_marcacao AS urgencias
  FROM por_mes AS pm
  JOIN maximo  AS mx ON mx.ano = pm.ano AND mx.mes = pm.mes AND mx.total = pm.total
  JOIN pessoa  AS p  ON pm.id_colaborador = p.id_pessoa
 ORDER BY pm.ano, pm.mes, veterinario;

-- @Q05 After_Full_Optimization
-- Q05. Animais que, durante o internamento, tiveram observações com
-- temperatura acima de 40 ºC, e análises pedidas nesses episódios.
EXPLAIN (ANALYZE, BUFFERS)
WITH febre AS (
    SELECT i.id_episodio, MAX(o.temperatura) AS temp_maxima
      FROM internamento AS i
      JOIN observacao   AS o ON o.id_episodio = i.id_episodio
     WHERE o.data_hora >= i.data_hora_inicio
       AND (i.data_hora_fim IS NULL OR o.data_hora <= i.data_hora_fim)
     GROUP BY i.id_episodio
    HAVING MAX(o.temperatura) > 40
)
SELECT DISTINCT an.id_animal, an.nome AS animal, an.especie, e.id_episodio,
       f.temp_maxima, al.nome AS analise_pedida
  FROM febre                    AS f
  JOIN episodio                 AS e  ON f.id_episodio = e.id_episodio
  JOIN animal                   AS an ON e.id_animal = an.id_animal
  LEFT JOIN pedido_laboratorial AS pl ON pl.id_episodio = e.id_episodio
  LEFT JOIN linha_pedido        AS lp ON lp.id_pedido = pl.id_pedido
  LEFT JOIN analise             AS al ON lp.id_analise = al.id_analise
 ORDER BY an.nome, e.id_episodio, al.nome;

-- @Q06 After_Full_Optimization
-- Q06. Serviços com mais anexos nos últimos seis meses e espaço ocupado, por
-- tipo de anexo.
EXPLAIN (ANALYZE, BUFFERS)
WITH por_tipo AS (
    SELECT a.id_servico, x.tipo_mime,
           COUNT(*) AS n_anexos,
           SUM(x.tamanho_bytes) AS bytes
      FROM anexo       AS x
      JOIN ato_clinico AS a ON x.id_ato = a.id_ato
     WHERE x.data_hora_upload >= CURRENT_TIMESTAMP - INTERVAL '6 months'
     GROUP BY a.id_servico, x.tipo_mime
),
por_servico AS (
    SELECT id_servico, SUM(n_anexos) AS total_servico
      FROM por_tipo
     GROUP BY id_servico
)
SELECT s.designacao AS servico, pt.tipo_mime, pt.n_anexos,
       ROUND(pt.bytes / 1048576.0, 2) AS espaco_mb,
       ps.total_servico
  FROM por_tipo    AS pt
  JOIN por_servico AS ps ON pt.id_servico = ps.id_servico
  JOIN servico     AS s  ON pt.id_servico = s.id_servico
 ORDER BY ps.total_servico DESC, s.designacao, pt.n_anexos DESC;

-- @Q10 After_Full_Optimization
-- Q10. Duração média dos internamentos terminados nos últimos 12 meses, por
-- espécie, e número médio de atos realizados durante cada internamento.
EXPLAIN (ANALYZE, BUFFERS)
WITH internamentos AS (
    SELECT id_internamento, id_episodio, data_hora_inicio, data_hora_fim
      FROM internamento
     WHERE data_hora_fim >= CURRENT_TIMESTAMP - INTERVAL '12 months'
),
atos AS (
    SELECT i.id_internamento, COUNT(*) AS n_atos
      FROM internamentos AS i
      JOIN ato_clinico   AS a ON a.id_episodio = i.id_episodio
                             AND a.data_hora >= i.data_hora_inicio
                             AND a.data_hora <= i.data_hora_fim
     GROUP BY i.id_internamento
)
SELECT an.especie,
       COUNT(*)                                  AS n_internamentos,
       AVG(i.data_hora_fim - i.data_hora_inicio) AS duracao_media,
       ROUND(AVG(CASE WHEN at.n_atos IS NULL THEN 0 ELSE at.n_atos END), 1) AS media_atos
  FROM internamentos AS i
  LEFT JOIN atos     AS at ON at.id_internamento = i.id_internamento
  JOIN episodio      AS e  ON i.id_episodio = e.id_episodio
  JOIN animal        AS an ON e.id_animal = an.id_animal
 GROUP BY an.especie
 ORDER BY duracao_media DESC;

-- @Q14 After_Full_Optimization
-- Q14. Pedidos laboratoriais com análises ainda sem resultado (RF23), do mais
-- antigo para o mais recente.
EXPLAIN (ANALYZE, BUFFERS)
WITH pendentes AS (
    SELECT lp.id_pedido, COUNT(*) AS analises_pendentes
      FROM linha_pedido AS lp
     WHERE NOT EXISTS (SELECT *
                         FROM resultado AS r
                        WHERE r.id_pedido = lp.id_pedido
                          AND r.id_analise = lp.id_analise)
     GROUP BY lp.id_pedido
)
SELECT pl.id_pedido, pl.data_hora_pedido, an.nome AS animal, an.especie,
       pv.nome AS veterinario, pe.analises_pendentes,
       CURRENT_TIMESTAMP - pl.data_hora_pedido AS tempo_espera
  FROM pendentes           AS pe
  JOIN pedido_laboratorial AS pl ON pl.id_pedido = pe.id_pedido
  JOIN episodio            AS e  ON pl.id_episodio = e.id_episodio
  JOIN animal              AS an ON e.id_animal = an.id_animal
  JOIN pessoa              AS pv ON pl.id_veterinario = pv.id_pessoa
 ORDER BY pl.data_hora_pedido;
