-- =============================================================================
-- IBD 2026/27 — Entrega 4 — Clínica Veterinária
-- baseline.sql : tempos de execução das 12 queries da baseline (PostgreSQL).
--
-- Execução (com os dados de benchmark_data.sql e SEM os índices de indexes.sql):
--     psql -d clinica_vet -f baseline.sql
--
-- Cada query é executada 6 vezes com EXPLAIN (ANALYZE, FORMAT JSON); de cada
-- execução guarda-se o "Execution Time" do plano (tempo no servidor, em ms).
-- O resultado mostra os 6 tempos e a média das execuções 2 a 6: a primeira é
-- descartada porque aquece a cache (os dados passam do disco para memória).
--
-- As queries são as da Entrega 2 (queries.sql) com equivalente em MongoDB na
-- Entrega 3: Q01, Q02, Q05 a Q11, Q13, Q14 e Q16.
--
-- Este ficheiro foi gerado pelo assistente de inteligência artificial Claude,
-- da Anthropic.
-- =============================================================================

DROP TABLE IF EXISTS baseline_tempos;
CREATE TEMPORARY TABLE baseline_tempos (
    query    VARCHAR(3),
    execucao INT,
    tempo_ms NUMERIC(12,3)
);

DO $$
DECLARE
    v_q     RECORD;
    v_i     INT;
    v_plano JSON;
BEGIN
    FOR v_q IN
        SELECT * FROM (VALUES
        -- Q01. Animais com mais de três episódios clínicos nos últimos 12 meses e
        -- respetivos clientes.
        ('Q01', $q$
        SELECT an.id_animal, an.nome AS animal, an.especie,
               pc.nome AS cliente, pc.telefone,
               COUNT(*) AS n_episodios
          FROM episodio AS e
          JOIN animal   AS an ON e.id_animal = an.id_animal
          JOIN pessoa   AS pc ON an.id_cliente = pc.id_pessoa
         WHERE e.data_hora_inicio >= CURRENT_TIMESTAMP - INTERVAL '12 months'
         GROUP BY an.id_animal, an.nome, an.especie, pc.nome, pc.telefone
        HAVING COUNT(*) > 3
         ORDER BY n_episodios DESC, an.nome
        $q$),
        -- Q02. Veterinários que realizaram mais consultas em cada mês (últimos 12
        -- meses), com o número de consultas com marcação e de urgências sem marcação.
        -- O WITH calcula o total por mês e veterinário.
        ('Q02', $q$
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
         ORDER BY ano, mes, veterinario
        $q$),
        -- Q05. Animais que, durante o internamento, tiveram observações com
        -- temperatura acima de 40 ºC, e análises pedidas nesses episódios.
        -- LEFT JOIN para listar também os episódios sem pedidos (análise a NULL).
        -- A temperatura máxima é a das observações feitas durante o internamento.
        ('Q05', $q$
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
         ORDER BY an.nome, e.id_episodio, al.nome
        $q$),
        -- Q06. Serviços com mais anexos nos últimos seis meses e espaço ocupado, por
        -- tipo de anexo. A subquery no SELECT dá o total do serviço, usado para
        -- ordenar os serviços pelo número total de anexos.
        ('Q06', $q$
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
         ORDER BY total_servico DESC, s.designacao, n_anexos DESC
        $q$),
        -- Q07. Percentagem de resultados fora dos valores de referência, por análise,
        -- nos últimos seis meses. Quando um limite de referência é NULL, a comparação
        -- com esse limite dá "unknown" e só conta o outro limite.
        ('Q07', $q$
        SELECT al.nome AS analise, al.unidade_medida,
               COUNT(*) AS n_resultados,
               SUM(CASE WHEN r.valor_obtido < al.valor_ref_min OR r.valor_obtido > al.valor_ref_max
                        THEN 1 ELSE 0 END) AS fora_referencia,
               ROUND(100.0 * SUM(CASE WHEN r.valor_obtido < al.valor_ref_min OR r.valor_obtido > al.valor_ref_max
                                      THEN 1 ELSE 0 END) / COUNT(*), 1) AS pct_fora
          FROM resultado AS r
          JOIN analise   AS al ON r.id_analise = al.id_analise
         WHERE r.data_hora_registo >= CURRENT_TIMESTAMP - INTERVAL '6 months'
         GROUP BY al.id_analise, al.nome, al.unidade_medida
         ORDER BY pct_fora DESC, al.nome
        $q$),
        -- Q08. Técnicos de laboratório com mais resultados registados nos últimos seis
        -- meses e tempo médio entre o pedido e o registo (média de intervalos).
        ('Q08', $q$
        SELECT p.nome AS tecnico,
               COUNT(*) AS n_resultados,
               AVG(r.data_hora_registo - pl.data_hora_pedido) AS tempo_medio_resposta
          FROM resultado           AS r
          JOIN pedido_laboratorial AS pl ON r.id_pedido = pl.id_pedido
          JOIN pessoa              AS p  ON r.id_colaborador = p.id_pessoa
         WHERE r.data_hora_registo >= CURRENT_TIMESTAMP - INTERVAL '6 months'
         GROUP BY p.id_pessoa, p.nome
         ORDER BY n_resultados DESC
        $q$),
        -- Q09. Episódios abertos há mais de 24 horas (corpo de fn_episodios_abertos(24),
        -- porque o EXPLAIN de uma chamada à função não mostra o plano da query).
        ('Q09', $q$
        SELECT e.id_episodio, e.data_hora_inicio,
               CURRENT_TIMESTAMP - e.data_hora_inicio,
               an.nome, an.especie, pc.nome, pc.telefone,
               EXISTS (SELECT * FROM internamento AS i
                        WHERE i.id_episodio = e.id_episodio AND i.data_hora_fim IS NULL)
          FROM episodio AS e
          JOIN animal   AS an ON e.id_animal = an.id_animal
          JOIN pessoa   AS pc ON an.id_cliente = pc.id_pessoa
         WHERE e.data_hora_fim IS NULL
           AND e.data_hora_inicio < CURRENT_TIMESTAMP - INTERVAL '24 hours'
         ORDER BY e.data_hora_inicio
        $q$),
        -- Q10. Duração média dos internamentos terminados nos últimos 12 meses, por
        -- espécie, e número médio de atos realizados durante cada internamento.
        ('Q10', $q$
        SELECT especie,
               COUNT(*)            AS n_internamentos,
               AVG(duracao)        AS duracao_media,
               ROUND(AVG(n_atos), 1) AS media_atos
          FROM vw_internamentos
         WHERE data_hora_fim >= CURRENT_TIMESTAMP - INTERVAL '12 months'
         GROUP BY especie
         ORDER BY duracao_media DESC
        $q$),
        -- Q11. Histórico clínico de um animal, por ordem cronológica (RF04): atos
        -- clínicos, observações e resultados laboratoriais de todos os episódios.
        ('Q11', $q$
        SELECT e.id_episodio, a.data_hora, 'Ato clínico' AS tipo,
               s.designacao AS descricao, p.nome AS responsavel
          FROM episodio    AS e
          JOIN ato_clinico AS a ON a.id_episodio = e.id_episodio
          JOIN servico     AS s ON a.id_servico = s.id_servico
          JOIN pessoa      AS p ON a.id_colaborador = p.id_pessoa
         WHERE e.id_animal = 1
        UNION ALL
        SELECT e.id_episodio, o.data_hora, 'Observação',
               CASE WHEN o.temperatura IS NULL THEN o.notas
                    ELSE 'Temperatura ' || CAST(o.temperatura AS VARCHAR) || ' ºC' END,
               p.nome
          FROM episodio   AS e
          JOIN observacao AS o ON o.id_episodio = e.id_episodio
          JOIN pessoa     AS p ON o.id_colaborador = p.id_pessoa
         WHERE e.id_animal = 1
        UNION ALL
        SELECT e.id_episodio, r.data_hora_realizacao, 'Resultado laboratorial',
               al.nome || ': ' || CAST(r.valor_obtido AS VARCHAR) || ' ' || al.unidade_medida,
               p.nome
          FROM episodio            AS e
          JOIN pedido_laboratorial AS pl ON pl.id_episodio = e.id_episodio
          JOIN resultado           AS r  ON r.id_pedido = pl.id_pedido
          JOIN analise             AS al ON r.id_analise = al.id_analise
          JOIN pessoa              AS p  ON r.id_colaborador = p.id_pessoa
         WHERE e.id_animal = 1
         ORDER BY data_hora, tipo
        $q$),
        -- Q13. Animais atualmente internados (RF13), com as horas de internamento.
        ('Q13', $q$
        SELECT v.animal, v.especie, v.cliente, v.telefone, v.inicio_internamento,
               CURRENT_TIMESTAMP - v.inicio_internamento AS tempo_internado
          FROM vw_episodios_abertos AS v
         WHERE v.internado
         ORDER BY v.inicio_internamento
        $q$),
        -- Q14. Pedidos laboratoriais com análises ainda sem resultado (RF23), do mais
        -- antigo para o mais recente.
        ('Q14', $q$
        SELECT id_pedido, data_hora_pedido, animal, especie, veterinario,
               COUNT(*) AS analises_pendentes, MAX(tempo_espera) AS tempo_espera
          FROM vw_analises_pendentes
         GROUP BY id_pedido, data_hora_pedido, animal, especie, veterinario
         ORDER BY data_hora_pedido
        $q$),
        -- Q16. Atividade por espécie dos animais com episódios: animais e episódios.
        ('Q16', $q$
        SELECT an.especie,
               COUNT(DISTINCT an.id_animal)  AS animais,
               COUNT(DISTINCT e.id_episodio) AS episodios
          FROM animal   AS an
          JOIN episodio AS e ON e.id_animal = an.id_animal
         GROUP BY an.especie
         ORDER BY episodios DESC
        $q$)
        ) AS t (query, texto)
    LOOP
        FOR v_i IN 1..6 LOOP
            -- EXECUTE corre um comando construído como texto; INTO guarda o
            -- plano (JSON) devolvido pelo EXPLAIN.
            EXECUTE 'EXPLAIN (ANALYZE, FORMAT JSON) ' || v_q.texto INTO v_plano;
            INSERT INTO baseline_tempos
            VALUES (v_q.query, v_i, CAST(v_plano -> 0 ->> 'Execution Time' AS NUMERIC));
        END LOOP;
        RAISE NOTICE '% medida', v_q.query;
    END LOOP;
END;
$$;

-- Uma linha por query: os 6 tempos e a média sem a primeira execução.
SELECT query,
       MAX(CASE WHEN execucao = 1 THEN tempo_ms END) AS t1_descartado,
       MAX(CASE WHEN execucao = 2 THEN tempo_ms END) AS t2,
       MAX(CASE WHEN execucao = 3 THEN tempo_ms END) AS t3,
       MAX(CASE WHEN execucao = 4 THEN tempo_ms END) AS t4,
       MAX(CASE WHEN execucao = 5 THEN tempo_ms END) AS t5,
       MAX(CASE WHEN execucao = 6 THEN tempo_ms END) AS t6,
       ROUND(AVG(CASE WHEN execucao > 1 THEN tempo_ms END), 2) AS media_ms
  FROM baseline_tempos
 GROUP BY query
 ORDER BY query;
