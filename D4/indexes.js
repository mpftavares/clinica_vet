// =============================================================================
// IBD 2026/27 — Entrega 4 — Clínica Veterinária
// indexes.js : índices do MongoDB, organizados por query. As justificações
// estão no relatório.
// Execução: mongosh clinica_vet --file indexes.js
// =============================================================================

// -----------------------------------------------------------------------------
// Q02. Veterinários que realizaram mais consultas em cada mês (últimos 12
//      meses), com o número de consultas com marcação e de urgências sem
//      marcação.
// -----------------------------------------------------------------------------

db.episodios.createIndex(
	{ 'atos.servico.designacao': 1, 'atos.data_hora': 1 },
	{ name: 'idx_atos_servico_data' },
);

// -----------------------------------------------------------------------------
// Q05. Animais que, durante o internamento, tiveram observações com
//      temperatura acima de 40 ºC, e análises pedidas nesses episódios.
// -----------------------------------------------------------------------------

db.episodios.createIndex({ 'observacoes.temperatura': 1 }, { name: 'idx_obs_temperatura' });

// -----------------------------------------------------------------------------
// Q06. Serviços com mais anexos nos últimos seis meses e espaço ocupado, por
//      tipo de anexo.
// -----------------------------------------------------------------------------

db.episodios.createIndex({ 'atos.anexos.data_hora_upload': 1 }, { name: 'idx_anexos_upload' });

// -----------------------------------------------------------------------------
// Q10. Duração média dos internamentos terminados nos últimos 12 meses, por
//      espécie, e número médio de atos realizados durante cada internamento.
// -----------------------------------------------------------------------------

db.episodios.createIndex({ 'internamento.data_hora_fim': 1 }, { name: 'idx_internamento_fim' });

// -----------------------------------------------------------------------------
// Q14. Pedidos laboratoriais com análises ainda sem resultado, do mais antigo
//      para o mais recente.
// -----------------------------------------------------------------------------

db.episodios.createIndex(
	{ 'pedidos.analises.resultado.id_resultado': 1 },
	{ name: 'idx_analises_resultado' },
);

// -----------------------------------------------------------------------------
// Limpeza:
// db.episodios.dropIndex('idx_atos_servico_data');
// db.episodios.dropIndex('idx_obs_temperatura');
// db.episodios.dropIndex('idx_anexos_upload');
// db.episodios.dropIndex('idx_internamento_fim');
// db.episodios.dropIndex('idx_analises_resultado');
