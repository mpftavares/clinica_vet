// =============================================================================
// IBD 2026/27 — Entrega 4 — Clínica Veterinária
// optimization.js : versões otimizadas das 5 queries (MongoDB).
// Usar com os índices de indexes.js. Cada query tem um comentário breve com
// o racional da otimização; a análise completa está no relatório.
// =============================================================================

// Q02. Veterinários que realizaram mais consultas em cada mês (últimos 12
// meses), com o número de consultas com marcação e de urgências sem marcação.
// Otimização: a pipeline original começava por $unwind dos atos de todos os
// episódios. Agora o primeiro $match ($elemMatch nas consultas dos últimos 12
// meses) escolhe só os episódios com consultas no período e pode usar o
// índice; o $project deixa só os campos usados antes do $unwind dos atos. O
// $match depois do $unwind continua necessário para descartar os outros atos.
db.episodios.aggregate([
	{
		$match: {
			atos: {
				$elemMatch: {
					'servico.designacao': 'Consulta',
					data_hora: {
						$gte: new Date(new Date().setMonth(new Date().getMonth() - 12)),
					},
				},
			},
		},
	},
	{
		$project: {
			_id: 0,
			'atos.servico.designacao': 1,
			'atos.data_hora': 1,
			'atos.colaborador': 1,
			'atos.id_marcacao': 1,
		},
	},
	{ $unwind: '$atos' },
	{
		$match: {
			'atos.servico.designacao': 'Consulta',
			'atos.data_hora': {
				$gte: new Date(new Date().setMonth(new Date().getMonth() - 12)),
			},
		},
	},
	{
		$group: {
			_id: {
				ano: { $year: '$atos.data_hora' },
				mes: { $month: '$atos.data_hora' },
				id_veterinario: '$atos.colaborador.id_colaborador',
				veterinario: '$atos.colaborador.nome',
			},
			total: { $sum: 1 },
			com_marcacao: {
				$sum: { $cond: [{ $gt: ['$atos.id_marcacao', null] }, 1, 0] },
			},
		},
	},
	{
		$group: {
			_id: { ano: '$_id.ano', mes: '$_id.mes' },
			maximo: { $max: '$total' },
			veterinarios: {
				$push: {
					veterinario: '$_id.veterinario',
					total: '$total',
					com_marcacao: '$com_marcacao',
				},
			},
		},
	},
	{ $unwind: '$veterinarios' },
	{ $match: { $expr: { $eq: ['$veterinarios.total', '$maximo'] } } },
	{
		$project: {
			_id: 0,
			ano: '$_id.ano',
			mes: '$_id.mes',
			veterinario: '$veterinarios.veterinario',
			total: '$veterinarios.total',
			com_marcacao: '$veterinarios.com_marcacao',
			urgencias: {
				$subtract: ['$veterinarios.total', '$veterinarios.com_marcacao'],
			},
		},
	},
	{ $sort: { ano: 1, mes: 1, veterinario: 1 } },
]);

// Q05. Animais que, durante o internamento, tiveram observações com
// temperatura acima de 40 ºC, e análises pedidas nesses episódios.
// Otimização: a pipeline original fazia $unwind dos pedidos, análises e
// observações de todos os internamentos (produto dos três arrays) antes de
// filtrar. Agora o $match inicial só aceita episódios com alguma temperatura
// acima de 40 ºC (usa o índice), o $project deixa só os campos usados, as
// observações são filtradas antes de desdobrar os pedidos e as análises, e
// estes só são desdobrados nos episódios que ficam.
db.episodios.aggregate([
	{
		$match: {
			internamento: { $exists: true },
			'observacoes.temperatura': { $gt: 40 },
		},
	},
	{
		$project: {
			animal: 1,
			internamento: 1,
			'observacoes.temperatura': 1,
			'observacoes.data_hora': 1,
			'pedidos.analises.nome': 1,
		},
	},
	{ $addFields: { temp_maxima: { $max: '$observacoes.temperatura' } } },
	{ $unwind: '$observacoes' },
	{
		$match: {
			'observacoes.temperatura': { $gt: 40 },
			$expr: {
				$gte: ['$observacoes.data_hora', '$internamento.data_hora_inicio'],
			},
			$or: [
				{ 'internamento.data_hora_fim': { $exists: false } },
				{
					$expr: {
						$lte: ['$observacoes.data_hora', '$internamento.data_hora_fim'],
					},
				},
			],
		},
	},
	{
		$group: {
			_id: '$_id',
			animal: { $first: '$animal' },
			temp_maxima: { $first: '$temp_maxima' },
			pedidos: { $first: '$pedidos' },
		},
	},
	{ $unwind: { path: '$pedidos', preserveNullAndEmptyArrays: true } },
	{ $unwind: { path: '$pedidos.analises', preserveNullAndEmptyArrays: true } },
	{
		$group: {
			_id: {
				id_animal: '$animal.id_animal',
				animal: '$animal.nome',
				especie: '$animal.especie',
				id_episodio: '$_id',
				temp_maxima: '$temp_maxima',
				analise_pedida: '$pedidos.analises.nome',
			},
		},
	},
	{
		$project: {
			_id: 0,
			id_animal: '$_id.id_animal',
			animal: '$_id.animal',
			especie: '$_id.especie',
			id_episodio: '$_id.id_episodio',
			temp_maxima: '$_id.temp_maxima',
			analise_pedida: '$_id.analise_pedida',
		},
	},
	{ $sort: { animal: 1, id_episodio: 1, analise_pedida: 1 } },
]);

// Q06. Serviços com mais anexos nos últimos seis meses e espaço ocupado, por
// tipo de anexo.
// Otimização: a pipeline original fazia $unwind dos atos e dos anexos de todos os
// episódios e só depois filtrava a data. Agora o $match inicial escolhe só os
// episódios com anexos nos últimos 6 meses (usa o índice) e o $project deixa
// só os campos dos anexos antes dos $unwind.
db.episodios.aggregate([
	{
		$match: {
			'atos.anexos.data_hora_upload': {
				$gte: new Date(new Date().setMonth(new Date().getMonth() - 6)),
			},
		},
	},
	{
		$project: {
			_id: 0,
			'atos.servico.designacao': 1,
			'atos.anexos.data_hora_upload': 1,
			'atos.anexos.tipo_mime': 1,
			'atos.anexos.tamanho_bytes': 1,
		},
	},
	{ $unwind: '$atos' },
	{ $unwind: '$atos.anexos' },
	{
		$match: {
			'atos.anexos.data_hora_upload': {
				$gte: new Date(new Date().setMonth(new Date().getMonth() - 6)),
			},
		},
	},
	{
		$group: {
			_id: {
				servico: '$atos.servico.designacao',
				tipo_mime: '$atos.anexos.tipo_mime',
			},
			n_anexos: { $sum: 1 },
			bytes: { $sum: '$atos.anexos.tamanho_bytes' },
		},
	},
	{
		$group: {
			_id: '$_id.servico',
			total_servico: { $sum: '$n_anexos' },
			tipos: {
				$push: {
					tipo_mime: '$_id.tipo_mime',
					n_anexos: '$n_anexos',
					bytes: '$bytes',
				},
			},
		},
	},
	{ $unwind: '$tipos' },
	{
		$project: {
			_id: 0,
			servico: '$_id',
			tipo_mime: '$tipos.tipo_mime',
			n_anexos: '$tipos.n_anexos',
			espaco_mb: { $round: [{ $divide: ['$tipos.bytes', 1048576] }, 2] },
			total_servico: '$total_servico',
		},
	},
	{ $sort: { total_servico: -1, servico: 1, n_anexos: -1 } },
]);

// Q10. Duração média dos internamentos terminados nos últimos 12 meses, por
// espécie, e número médio de atos realizados durante cada internamento.
// Otimização: a pipeline original já começava pelo $match da data de alta; a
// reescrita só acrescenta um $project que deixa os campos usados antes do
// $unwind dos atos. O ganho desta query vem do índice na data de alta.
db.episodios.aggregate([
	{
		$match: {
			'internamento.data_hora_fim': {
				$gte: new Date(new Date().setMonth(new Date().getMonth() - 12)),
			},
		},
	},
	{
		$project: {
			'animal.especie': 1,
			internamento: 1,
			'atos.data_hora': 1,
			duracao_horas: {
				$divide: [
					{
						$subtract: [
							'$internamento.data_hora_fim',
							'$internamento.data_hora_inicio',
						],
					},
					3600000,
				],
			},
		},
	},
	{ $unwind: { path: '$atos', preserveNullAndEmptyArrays: true } },
	{
		$addFields: {
			durante: {
				$cond: [
					{
						$and: [
							{ $gte: ['$atos.data_hora', '$internamento.data_hora_inicio'] },
							{ $lte: ['$atos.data_hora', '$internamento.data_hora_fim'] },
						],
					},
					1,
					0,
				],
			},
		},
	},
	{
		$group: {
			_id: {
				id_episodio: '$_id',
				especie: '$animal.especie',
				duracao_horas: '$duracao_horas',
			},
			n_atos: { $sum: '$durante' },
		},
	},
	{
		$group: {
			_id: '$_id.especie',
			n_internamentos: { $sum: 1 },
			duracao_media_horas: { $avg: '$_id.duracao_horas' },
			media_atos: { $avg: '$n_atos' },
		},
	},
	{
		$project: {
			_id: 0,
			especie: '$_id',
			n_internamentos: '$n_internamentos',
			duracao_media_horas: { $round: ['$duracao_media_horas', 1] },
			media_atos: { $round: ['$media_atos', 1] },
		},
	},
	{ $sort: { duracao_media_horas: -1 } },
]);

// Q14. Pedidos laboratoriais com análises ainda sem resultado, do mais
// antigo para o mais recente.
// Otimização: a pipeline original fazia $unwind dos pedidos e das análises de
// todos os episódios. Agora o $match inicial ($elemMatch nas análises sem
// resultado) escolhe só os episódios com análises pendentes e o $project
// deixa só os campos usados, antes dos $unwind.
db.episodios.aggregate([
	{
		$match: {
			'pedidos.analises': { $elemMatch: { 'resultado.id_resultado': null } },
		},
	},
	{
		$project: {
			'animal.nome': 1,
			'animal.especie': 1,
			'pedidos.id_pedido': 1,
			'pedidos.data_hora_pedido': 1,
			'pedidos.veterinario.nome': 1,
			'pedidos.analises.nome': 1,
			'pedidos.analises.resultado.id_resultado': 1,
		},
	},
	{ $unwind: '$pedidos' },
	{ $unwind: '$pedidos.analises' },
	{ $match: { 'pedidos.analises.resultado': { $exists: false } } },
	{
		$group: {
			_id: {
				id_pedido: '$pedidos.id_pedido',
				data_hora_pedido: '$pedidos.data_hora_pedido',
				animal: '$animal.nome',
				especie: '$animal.especie',
				veterinario: '$pedidos.veterinario.nome',
			},
			analises_pendentes: { $sum: 1 },
			analises: { $push: '$pedidos.analises.nome' },
		},
	},
	{
		$project: {
			_id: 0,
			id_pedido: '$_id.id_pedido',
			data_hora_pedido: '$_id.data_hora_pedido',
			animal: '$_id.animal',
			especie: '$_id.especie',
			veterinario: '$_id.veterinario',
			analises_pendentes: '$analises_pendentes',
			analises: '$analises',
			horas_espera: {
				$round: [
					{
						$divide: [
							{ $subtract: ['$$NOW', '$_id.data_hora_pedido'] },
							3600000,
						],
					},
					1,
				],
			},
		},
	},
	{ $sort: { data_hora_pedido: 1 } },
]);
