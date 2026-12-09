-- =============================================================================
-- IBD 2026/27 — Entrega 4 — Clínica Veterinária
-- indexes.sql : índices do PostgreSQL, organizados por query. As justificações
-- estão no relatório.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- Q02. Veterinários que realizaram mais consultas em cada mês (últimos 12
--      meses), com o número de consultas com marcação e de urgências sem
--      marcação.
-- -----------------------------------------------------------------------------

CREATE INDEX idx_ato_servico_data ON ato_clinico (id_servico, data_hora, id_colaborador, id_marcacao);

-- -----------------------------------------------------------------------------
-- Q05. Animais que, durante o internamento, tiveram observações com
--      temperatura acima de 40 ºC, e análises pedidas nesses episódios.
-- -----------------------------------------------------------------------------

CREATE INDEX idx_observacao_episodio_temp ON observacao (id_episodio, temperatura);

-- -----------------------------------------------------------------------------
-- Q06. Serviços com mais anexos nos últimos seis meses e espaço ocupado, por
--      tipo de anexo.
-- -----------------------------------------------------------------------------

CREATE INDEX idx_anexo_upload ON anexo (data_hora_upload, id_ato, tipo_mime, tamanho_bytes);

-- -----------------------------------------------------------------------------
-- Q10. Duração média dos internamentos terminados nos últimos 12 meses, por
--      espécie, e número médio de atos realizados durante cada internamento.
-- -----------------------------------------------------------------------------

CREATE INDEX idx_ato_episodio_data ON ato_clinico (id_episodio, data_hora);

-- -----------------------------------------------------------------------------
-- Q14. Pedidos laboratoriais com análises ainda sem resultado, do mais antigo
--      para o mais recente.
-- -----------------------------------------------------------------------------

CREATE INDEX idx_resultado_pedido_analise ON resultado (id_pedido, id_analise);

-- -----------------------------------------------------------------------------
-- Limpeza:
-- DROP INDEX IF EXISTS idx_ato_servico_data;
-- DROP INDEX IF EXISTS idx_observacao_episodio_temp;
-- DROP INDEX IF EXISTS idx_anexo_upload;
-- DROP INDEX IF EXISTS idx_ato_episodio_data;
-- DROP INDEX IF EXISTS idx_resultado_pedido_analise;
