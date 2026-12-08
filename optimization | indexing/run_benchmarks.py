#!/usr/bin/env python3
# =============================================================================
# IBD 2026/27 — Entrega 4 — Clínica Veterinária
# run_benchmarks.py : corre benchmarks.sql e benchmarks.js e grava
#                     benchmarks.csv.
#
# Execução (na pasta dos ficheiros, com o PostgreSQL e o MongoDB a correr):
#     python3 run_benchmarks.py
# Opções: --runs N (repetições por query, por omissão 5)
#         --fases F [F ...] (só as fases indicadas; por omissão, todas), ex.:
#             python3 run_benchmarks.py --fases Before_Optimization
# Ligação: variáveis PGHOST, PGPORT, PGUSER e PGDATABASE (por omissão
# clinica_vet) para o psql e MONGO_URI (por omissão
# mongodb://localhost:27017/clinica_vet) para o mongosh.
#
# Para cada bloco "@<query> <fase>" de benchmarks.sql / benchmarks.js:
#   - corre a query uma vez para aquecer a cache e depois N vezes;
#   - execution_time_ms e planning_time_ms são a média das N execuções. No
#     PostgreSQL é o "Execution Time" do EXPLAIN ANALYZE; no MongoDB é o tempo
#     no servidor indicado pelo explain("executionStats") (o maior
#     executionTimeMillis / executionTimeMillisEstimate do plano). Nos dois
#     casos não inclui o envio dos resultados para o cliente;
#   - o custo, os blocos lidos, os documentos examinados e o tipo de scan
#     vêm do plano da última execução.
# As fases Before_Optimization e After_Rewriting_Only correm sem os índices
# de indexes.sql / indexes.js; After_Index_Only e After_Full_Optimization
# correm com os índices criados. Os índices são removidos no fim.
#
# Usa apenas a biblioteca padrão do Python e os comandos psql e mongosh.
#
# Este ficheiro foi integralmente gerado pelo assistente de inteligência
# artificial Claude, da Anthropic.
# =============================================================================
import argparse
import csv
import json
import os
import re
import subprocess
import sys

DIR = os.path.dirname(os.path.abspath(__file__))
PGDATABASE = os.environ.get('PGDATABASE', 'clinica_vet')
MONGO_URI = os.environ.get('MONGO_URI', 'mongodb://localhost:27017/clinica_vet')
SEM_INDICES = ['Before_Optimization', 'After_Rewriting_Only']
COM_INDICES = ['After_Index_Only', 'After_Full_Optimization']
ORDEM = SEM_INDICES + COM_INDICES


def blocos(ficheiro, comentario):
    """Divide o ficheiro nos blocos que começam por '<comentario> @Qnn fase'."""
    texto = open(os.path.join(DIR, ficheiro), encoding='utf-8').read()
    marca = re.compile(r'^' + re.escape(comentario) + r' @(\w+) (\w+)\s*$', re.M)
    pos = list(marca.finditer(texto))
    res = []
    for i, m in enumerate(pos):
        fim = pos[i + 1].start() if i + 1 < len(pos) else len(texto)
        corpo = texto[m.end():fim]
        # o bloco termina na primeira linha de secção (=====)
        corpo = re.split(r'^' + re.escape(comentario) + r' ={10,}', corpo, flags=re.M)[0]
        linhas = [l for l in corpo.split('\n') if not l.strip().startswith(comentario)]
        res.append((m.group(1), m.group(2), '\n'.join(linhas).strip()))
    return res


def correr(cmd, entrada=None):
    r = subprocess.run(cmd, input=entrada, capture_output=True, text=True)
    if r.returncode != 0:
        sys.exit('Erro ao executar %s:\n%s' % (cmd[0], r.stderr))
    return r.stdout


# ------------------------------------------------------------------ PostgreSQL
def psql(sql):
    return correr(['psql', '-X', '-q', '-At', '-v', 'ON_ERROR_STOP=1', '-d', PGDATABASE], sql)


def indices_sql(criar):
    texto = open(os.path.join(DIR, 'indexes.sql'), encoding='utf-8').read()
    if criar:
        psql(texto + '\nANALYZE;\n')
    else:
        drops = re.findall(r'^--\s*(DROP INDEX[^;]*;)', texto, re.M)
        psql('\n'.join(drops) + '\nANALYZE;\n')


def nos(plano):
    yield plano
    for filho in plano.get('Plans', []):
        yield from nos(filho)


def medir_pg(sql, runs):
    sql = sql.replace('EXPLAIN (ANALYZE, BUFFERS)', 'EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON)')
    psql(sql)  # aquecimento
    tempos, planeamento = [], []
    for _ in range(runs):
        resultado = json.loads(psql(sql))[0]
        tempos.append(resultado['Execution Time'])
        planeamento.append(resultado['Planning Time'])
    plano = resultado['Plan']
    scans = []
    for no in nos(plano):
        t = no['Node Type']
        if 'Scan' in t and t not in scans:
            scans.append(t)
    return {
        'execution_time_ms': sum(tempos) / runs,
        'planning_time_ms': '%.3f' % (sum(planeamento) / runs),
        'cost_or_docs_examined': '%.2f' % plano['Total Cost'],
        'scan_type': ' + '.join(scans) or 'N/A',
        'buffers_hit': plano.get('Shared Hit Blocks', 0),
        'buffers_read': plano.get('Shared Read Blocks', 0),
        'rows_returned': plano['Actual Rows'],
    }


# --------------------------------------------------------------------- MongoDB
MEDIR_JS = r'''
function percorrer(o, f) {
    if (Array.isArray(o)) { o.forEach(x => percorrer(x, f)); return; }
    if (o && typeof o === 'object') {
        f(o);
        Object.keys(o).forEach(k => percorrer(o[k], f));
    }
}
function medir(explicar, executar, runs) {
    explicar();  // aquecimento
    const tempos = [];
    let plano = null;
    for (let i = 0; i < runs; i++) {
        plano = explicar();
        // tempo no servidor: o maior executionTimeMillis(Estimate) do plano,
        // porque o tempo de cada fase inclui o das fases anteriores
        let t = 0;
        percorrer(plano, o => {
            ['executionTimeMillis', 'executionTimeMillisEstimate'].forEach(k => {
                // os valores podem vir como number ou como Long
                if (o[k] !== undefined && o[k] !== null && Number(o[k]) > t) t = Number(o[k]);
            });
        });
        tempos.push(t);
    }
    const n = executar().length;
    const stages = [];
    let docs = 0, chaves = 0;
    percorrer(plano, o => {
        if (typeof o.stage === 'string' &&
            /SCAN|FETCH|PROJECTION_COVERED|EOF/.test(o.stage) && !stages.includes(o.stage))
            stages.push(o.stage);
        if (o.totalDocsExamined !== undefined) docs += Number(o.totalDocsExamined);
        if (o.totalKeysExamined !== undefined) chaves += Number(o.totalKeysExamined);
    });
    print(JSON.stringify({
        execution_time_ms: tempos.reduce((a, b) => a + b, 0) / runs,
        docs: docs, keys: chaves, scan_type: stages.join(' + ') || 'N/A', rows_returned: n,
    }));
}
'''


def mongosh(js):
    return correr(['mongosh', MONGO_URI, '--quiet', '--eval', js])


def indices_js(criar):
    texto = open(os.path.join(DIR, 'indexes.js'), encoding='utf-8').read()
    if criar:
        mongosh(texto)
    else:
        drops = re.findall(r'^//\s*(db\.\w+\.dropIndex\([^;]*;)', texto, re.M)
        mongosh('\n'.join(drops))


def medir_mongo(codigo, runs):
    m = re.match(r'printjson\((.*)\);?\s*$', codigo, re.S)
    if not m:
        sys.exit('Bloco de benchmarks.js sem printjson(...):\n' + codigo)
    explicar = m.group(1).strip()
    executar = explicar.replace('.explain("executionStats")', '', 1)
    executar += '.toArray()'  # aggregate e find devolvem um cursor
    js = MEDIR_JS + 'medir(() => %s, () => %s, %d);' % (explicar, executar, runs)
    r = json.loads(mongosh(js).strip().split('\n')[-1])
    return {
        'execution_time_ms': r['execution_time_ms'],
        'planning_time_ms': 'N/A',
        'cost_or_docs_examined': '%d docs' % r['docs'],
        'scan_type': r['scan_type'],
        'keys_examined': r['keys'],
        'rows_returned': r['rows_returned'],
    }


# ---------------------------------------------------------------------- Main
def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--runs', type=int, default=5)
    ap.add_argument('--fases', nargs='+', choices=ORDEM, default=ORDEM,
                    help='fases a medir (por omissão, todas)')
    args = ap.parse_args()

    tem_indices = (os.path.exists(os.path.join(DIR, 'indexes.sql')),
                   os.path.exists(os.path.join(DIR, 'indexes.js')))
    sql = blocos('benchmarks.sql', '--')
    js = blocos('benchmarks.js', '//')
    linhas = []
    for base, lista, medir, indices, tem in (
            ('PostgreSQL', sql, medir_pg, indices_sql, tem_indices[0]),
            ('MongoDB', js, medir_mongo, indices_js, tem_indices[1])):
        for grupo, criar in ((SEM_INDICES, False), (COM_INDICES, True)):
            if not any(f in args.fases for f in grupo):
                continue
            if tem:
                indices(criar)
            for q, fase, codigo in lista:
                if fase not in grupo or fase not in args.fases:
                    continue
                print('%-10s %-4s %-24s' % (base, q, fase), end=' ', flush=True)
                r = medir(codigo, args.runs)
                print('%10.2f ms  %s' % (r['execution_time_ms'], r['scan_type']))
                linhas.append(dict(query_id=q, database=base, stage=fase, **r))
        if tem:
            indices(False)

    base_t = {(l['query_id'], l['database']): l['execution_time_ms']
              for l in linhas if l['stage'] == 'Before_Optimization'}
    for l in linhas:
        b = base_t.get((l['query_id'], l['database']))
        t = l['execution_time_ms']
        l['speedup_ratio'] = '%.1fx' % (b / t) if b and t else 'N/A'
        l['execution_time_ms'] = '%.2f' % t
    linhas.sort(key=lambda l: (l['query_id'], l['database'] != 'PostgreSQL', ORDEM.index(l['stage'])))

    colunas = ['query_id', 'database', 'stage', 'execution_time_ms', 'planning_time_ms',
               'cost_or_docs_examined', 'scan_type', 'speedup_ratio',
               'rows_returned', 'buffers_hit', 'buffers_read', 'keys_examined']
    with open(os.path.join(DIR, 'benchmarks.csv'), 'w', newline='', encoding='utf-8') as f:
        w = csv.DictWriter(f, fieldnames=colunas, restval='N/A')
        w.writeheader()
        w.writerows(linhas)
    print('benchmarks.csv gravado (%d linhas).' % len(linhas))


if __name__ == '__main__':
    main()
