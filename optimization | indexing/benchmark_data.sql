-- =============================================================================
-- IBD 2026/27 — Entrega 4 — Clínica Veterinária
-- benchmark_data.sql : aumenta o volume de dados para os benchmarks.
--
-- Execução (depois de schema.sql e data.sql da Entrega 2):
--     psql -d clinica_vet -f benchmark_data.sql
-- Depois, a migração da Entrega 3 (mongo/migrate/migrate.sh) copia os mesmos
-- dados para o MongoDB.
--
-- Os dados da Entrega 2 (144 episódios) são copiados 350 vezes, com ids novos
-- (id + k * 1000, k = 1..350): 50 544 episódios no total. Cada cópia leva os
-- animais, as marcações e todo o registo clínico dos episódios.
--
-- - Datas: as cópias são distribuídas por 5 períodos de 2 anos (deslocamento
--   de 0, 2, 4, 6 ou 8 anos, mais k / 5 dias), simulando 10 anos de histórico.
--   Assim, "últimos 12 meses" seleciona cerca de 10% dos episódios e
--   "últimos 6 meses" cerca de 5%.
-- - Os episódios abertos e os internamentos sem alta só existem nos dados
--   originais: nas cópias, são encerrados uma hora depois do último registo.
-- - As análises ainda sem resultado também só existem nos dados originais
--   (nas cópias, só são copiadas as linhas de pedido com resultado).
-- - Microchip: os animais copiados recebem um microchip novo, único, com 15
--   dígitos: '900' + número da cópia (4 dígitos) + id do animal original
--   (8 dígitos). Os animais sem microchip continuam sem microchip.
-- - Os triggers ficam desligados durante a cópia: os dados copiados já
--   cumprem as regras, e os triggers impediriam, por exemplo, inserir atos em
--   episódios já encerrados. As chaves estrangeiras continuam ativas.
-- - No fim, as sequências dos ids automáticos (SERIAL) são acertadas com
--   setval para o maior id de cada tabela.
-- - Marcações: uma cópia só é inserida se o veterinário não tiver outra
--   marcação nesse período (a regra do trigger t_marcacao_regras). Quando a
--   cópia não é inserida, o ato copiado fica sem marcação (urgência). O índice
--   temporário idx_tmp_marcacao acelera esta verificação e é eliminado no fim,
--   para os benchmarks partirem só das chaves primárias.
--
-- Este ficheiro foi integralmente gerado pelo assistente de inteligência
-- artificial Claude, da Anthropic.
-- =============================================================================

BEGIN;

ALTER TABLE animal       DISABLE TRIGGER USER;
ALTER TABLE marcacao     DISABLE TRIGGER USER;
ALTER TABLE episodio     DISABLE TRIGGER USER;
ALTER TABLE internamento DISABLE TRIGGER USER;
ALTER TABLE ato_clinico  DISABLE TRIGGER USER;
ALTER TABLE anexo        DISABLE TRIGGER USER;
ALTER TABLE observacao   DISABLE TRIGGER USER;
ALTER TABLE pedido_laboratorial DISABLE TRIGGER USER;
ALTER TABLE resultado    DISABLE TRIGGER USER;

-- Cópias: k = número da cópia; desloc = deslocamento das datas.
CREATE TEMPORARY TABLE copia AS
    SELECT k, k * 1000 AS off,
           (k % 5) * INTERVAL '2 years' + (k / 5) * INTERVAL '1 day' AS desloc
      FROM generate_series(1, 350) AS k;

-- Data de encerramento das cópias dos episódios abertos: uma hora depois do
-- último registo do episódio.
CREATE TEMPORARY TABLE fecho AS
    SELECT e.id_episodio,
           GREATEST(e.data_hora_inicio,
                    (SELECT MAX(data_hora) FROM ato_clinico AS a WHERE a.id_episodio = e.id_episodio),
                    (SELECT MAX(data_hora) FROM observacao AS o WHERE o.id_episodio = e.id_episodio),
                    (SELECT MAX(data_hora_inicio) FROM internamento AS i WHERE i.id_episodio = e.id_episodio),
                    (SELECT MAX(data_hora_pedido) FROM pedido_laboratorial AS p WHERE p.id_episodio = e.id_episodio),
                    (SELECT MAX(r.data_hora_registo) FROM resultado AS r
                       JOIN pedido_laboratorial AS p ON r.id_pedido = p.id_pedido
                      WHERE p.id_episodio = e.id_episodio),
                    (SELECT MAX(x.data_hora_upload) FROM anexo AS x
                       JOIN ato_clinico AS a ON x.id_ato = a.id_ato
                      WHERE a.id_episodio = e.id_episodio)) + INTERVAL '1 hour' AS fim
      FROM episodio AS e
     WHERE e.data_hora_fim IS NULL;

INSERT INTO animal (id_animal, id_cliente, nome, especie, raca, sexo, data_nascimento, microchip)
SELECT an.id_animal + c.off, an.id_cliente, an.nome, an.especie, an.raca, an.sexo,
       CAST(an.data_nascimento - c.desloc AS DATE),
       CASE WHEN an.microchip IS NOT NULL
            THEN '900' || LPAD(CAST(c.k AS VARCHAR), 4, '0') || LPAD(CAST(an.id_animal AS VARCHAR), 8, '0')
       END
  FROM animal AS an CROSS JOIN copia AS c;

-- Marcações: uma cópia de cada vez, para que cada cópia seja comparada com as
-- marcações já inseridas pelas cópias anteriores.
CREATE INDEX idx_tmp_marcacao ON marcacao (id_veterinario, data_hora_inicio);
DO $$
DECLARE
    v_k INT;
BEGIN
    FOR v_k IN 1..350 LOOP
        INSERT INTO marcacao (id_marcacao, id_animal, id_veterinario, id_registo, data_hora_inicio, data_hora_fim)
        SELECT m.id_marcacao + c.off, m.id_animal + c.off, m.id_veterinario, m.id_registo,
               m.data_hora_inicio - c.desloc, m.data_hora_fim - c.desloc
          FROM marcacao AS m JOIN copia AS c ON c.k = v_k
         WHERE m.id_marcacao < 1000
           AND NOT EXISTS (SELECT *
                             FROM marcacao AS o
                            WHERE o.id_veterinario = m.id_veterinario
                              AND o.data_hora_inicio < m.data_hora_fim - c.desloc
                              AND o.data_hora_fim > m.data_hora_inicio - c.desloc);
    END LOOP;
END;
$$;
DROP INDEX idx_tmp_marcacao;

INSERT INTO episodio (id_episodio, id_animal, data_hora_inicio, data_hora_fim)
SELECT e.id_episodio + c.off, e.id_animal + c.off, e.data_hora_inicio - c.desloc,
       COALESCE(e.data_hora_fim, f.fim) - c.desloc
  FROM episodio AS e
  LEFT JOIN fecho AS f ON f.id_episodio = e.id_episodio
 CROSS JOIN copia AS c;

INSERT INTO internamento (id_internamento, id_episodio, data_hora_inicio, data_hora_fim)
SELECT i.id_internamento + c.off, i.id_episodio + c.off, i.data_hora_inicio - c.desloc,
       COALESCE(i.data_hora_fim, f.fim) - c.desloc
  FROM internamento AS i
  LEFT JOIN fecho AS f ON f.id_episodio = i.id_episodio
 CROSS JOIN copia AS c;

INSERT INTO ato_clinico (id_ato, id_episodio, id_servico, id_colaborador, id_marcacao, data_hora, notas)
SELECT a.id_ato + c.off, a.id_episodio + c.off, a.id_servico, a.id_colaborador,
       (SELECT m.id_marcacao FROM marcacao AS m WHERE m.id_marcacao = a.id_marcacao + c.off),
       a.data_hora - c.desloc, a.notas
  FROM ato_clinico AS a CROSS JOIN copia AS c;

INSERT INTO anexo (id_anexo, id_ato, id_colaborador, nome, tipo_mime, tamanho_bytes, caminho, data_hora_upload, descricao)
SELECT x.id_anexo + c.off, x.id_ato + c.off, x.id_colaborador, x.nome, x.tipo_mime, x.tamanho_bytes,
       x.caminho || '.' || c.k, x.data_hora_upload - c.desloc, x.descricao
  FROM anexo AS x CROSS JOIN copia AS c;

INSERT INTO observacao (id_observacao, id_episodio, id_colaborador, data_hora, peso, temperatura,
                        freq_cardiaca, freq_respiratoria, notas)
SELECT o.id_observacao + c.off, o.id_episodio + c.off, o.id_colaborador, o.data_hora - c.desloc,
       o.peso, o.temperatura, o.freq_cardiaca, o.freq_respiratoria, o.notas
  FROM observacao AS o CROSS JOIN copia AS c;

INSERT INTO pedido_laboratorial (id_pedido, id_episodio, id_veterinario, data_hora_pedido, notas)
SELECT p.id_pedido + c.off, p.id_episodio + c.off, p.id_veterinario, p.data_hora_pedido - c.desloc, p.notas
  FROM pedido_laboratorial AS p CROSS JOIN copia AS c;

INSERT INTO linha_pedido (id_pedido, id_analise)
SELECT lp.id_pedido + c.off, lp.id_analise
  FROM linha_pedido AS lp CROSS JOIN copia AS c
 WHERE EXISTS (SELECT * FROM resultado AS r
                WHERE r.id_pedido = lp.id_pedido AND r.id_analise = lp.id_analise);

INSERT INTO resultado (id_resultado, id_pedido, id_analise, id_colaborador, valor_obtido,
                       data_hora_realizacao, data_hora_registo, notas)
SELECT r.id_resultado + c.off, r.id_pedido + c.off, r.id_analise, r.id_colaborador, r.valor_obtido,
       r.data_hora_realizacao - c.desloc, r.data_hora_registo - c.desloc, r.notas
  FROM resultado AS r CROSS JOIN copia AS c;

ALTER TABLE animal       ENABLE TRIGGER USER;
ALTER TABLE marcacao     ENABLE TRIGGER USER;
ALTER TABLE episodio     ENABLE TRIGGER USER;
ALTER TABLE internamento ENABLE TRIGGER USER;
ALTER TABLE ato_clinico  ENABLE TRIGGER USER;
ALTER TABLE anexo        ENABLE TRIGGER USER;
ALTER TABLE observacao   ENABLE TRIGGER USER;
ALTER TABLE pedido_laboratorial ENABLE TRIGGER USER;
ALTER TABLE resultado    ENABLE TRIGGER USER;

-- Acerta as sequências dos ids automáticos (SERIAL) depois da cópia.
SELECT setval(pg_get_serial_sequence('animal', 'id_animal'), (SELECT MAX(id_animal) FROM animal));
SELECT setval(pg_get_serial_sequence('marcacao', 'id_marcacao'), (SELECT MAX(id_marcacao) FROM marcacao));
SELECT setval(pg_get_serial_sequence('episodio', 'id_episodio'), (SELECT MAX(id_episodio) FROM episodio));
SELECT setval(pg_get_serial_sequence('internamento', 'id_internamento'), (SELECT MAX(id_internamento) FROM internamento));
SELECT setval(pg_get_serial_sequence('ato_clinico', 'id_ato'), (SELECT MAX(id_ato) FROM ato_clinico));
SELECT setval(pg_get_serial_sequence('anexo', 'id_anexo'), (SELECT MAX(id_anexo) FROM anexo));
SELECT setval(pg_get_serial_sequence('observacao', 'id_observacao'), (SELECT MAX(id_observacao) FROM observacao));
SELECT setval(pg_get_serial_sequence('pedido_laboratorial', 'id_pedido'), (SELECT MAX(id_pedido) FROM pedido_laboratorial));
SELECT setval(pg_get_serial_sequence('resultado', 'id_resultado'), (SELECT MAX(id_resultado) FROM resultado));

COMMIT;

-- Atualiza as estatísticas usadas pelo otimizador.
ANALYZE;
