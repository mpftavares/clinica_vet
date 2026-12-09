-- =============================================================================
-- IBD 2026/27 — Entrega 4 — Clínica Veterinária
-- optimization.sql : versões otimizadas das 5 queries (PostgreSQL).
-- Usar com os índices de indexes.sql. Cada query tem um comentário breve com
-- o racional da otimização; a análise completa está no relatório.
-- =============================================================================

-- Q02. Veterinários que realizaram mais consultas em cada mês (últimos 12
-- meses), com o número de consultas com marcação e de urgências sem marcação.
-- Otimização: o máximo de cada mês era uma subquery correlacionada, avaliada
-- para cada linha; passa a ser calculado uma vez (maximo) e junto por JOIN.
-- O agrupamento usa só colunas de ato_clinico (cobertas pelo índice) e o
-- nome do veterinário só é procurado no fim, para as linhas do resultado.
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

-- Q05. Animais que, durante o internamento, tiveram observações com
-- temperatura acima de 40 ºC, e análises pedidas nesses episódios.
-- Otimização: o EXISTS e a subquery correlacionada do MAX liam as observações
-- uma vez por cada linha do resultado; passam a duas agregações feitas uma só
-- vez, antes das junções: os episódios com febre durante o internamento
-- (febre) e a temperatura máxima de cada um desses episódios (maximo).
WITH febre AS (
    SELECT DISTINCT i.id_episodio
      FROM internamento AS i
      JOIN observacao   AS o ON o.id_episodio = i.id_episodio
     WHERE o.temperatura > 40
       AND o.data_hora >= i.data_hora_inicio
       AND (i.data_hora_fim IS NULL OR o.data_hora <= i.data_hora_fim)
),
maximo AS (
    SELECT o.id_episodio, MAX(o.temperatura) AS temp_maxima
      FROM febre      AS f
      JOIN observacao AS o ON o.id_episodio = f.id_episodio
     GROUP BY o.id_episodio
)
SELECT DISTINCT an.id_animal, an.nome AS animal, an.especie, e.id_episodio,
       m.temp_maxima, al.nome AS analise_pedida
  FROM maximo                   AS m
  JOIN episodio                 AS e  ON m.id_episodio = e.id_episodio
  JOIN animal                   AS an ON e.id_animal = an.id_animal
  LEFT JOIN pedido_laboratorial AS pl ON pl.id_episodio = e.id_episodio
  LEFT JOIN linha_pedido        AS lp ON lp.id_pedido = pl.id_pedido
  LEFT JOIN analise             AS al ON lp.id_analise = al.id_analise
 ORDER BY an.nome, e.id_episodio, al.nome;

-- Q06. Serviços com mais anexos nos últimos seis meses e espaço ocupado, por
-- tipo de anexo.
-- Otimização: o total de cada serviço era uma subquery correlacionada no
-- SELECT, que voltava a ler os anexos para cada grupo; passa a ser a soma dos
-- totais por tipo (por_servico), e os anexos são lidos uma só vez.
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

-- Q10. Duração média dos internamentos terminados nos últimos 12 meses, por
-- espécie, e número médio de atos realizados durante cada internamento.
-- Otimização: a view vw_internamentos contava os atos de todos os
-- internamentos com uma subquery correlacionada e só depois filtrava os
-- últimos 12 meses; agora filtra-se primeiro e os atos desses internamentos
-- são contados numa só junção agrupada (atos).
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

-- Q14. Pedidos laboratoriais com análises ainda sem resultado (RF23), do mais
-- antigo para o mais recente.
-- Otimização: a view vw_analises_pendentes junta todas as tabelas para cada
-- análise pendente e só depois agrupa; agora conta-se primeiro as análises
-- pendentes por pedido (pendentes) e só depois se junta o resto. Nas
-- medições não houve ganho: o NOT EXISTS tem de comparar todas as linhas de
-- pedido com os resultados de qualquer forma.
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
