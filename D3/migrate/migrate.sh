#!/bin/sh
# =============================================================================
# IBD 2026/27 — Entrega 3 — Clínica Veterinária
# migrate.sh : migra o registo clínico do PostgreSQL para o MongoDB
#             (coleção "episodios").
#
# Este ficheiro foi integralmente gerado pelo assistente de inteligência
# artificial Claude, da Anthropic.
#
# Execução (macOS / Linux), a partir de qualquer pasta:
#     sh D3/migrate/migrate.sh
#
# Requisitos: psql (PostgreSQL), mongosh e mongoimport (MongoDB Database
# Tools) no PATH; a base clinica_vet criada e populada (schema.sql, data.sql).
#
# Passos:
#   1. mongosh    corre D3/model.js: apaga e recria a coleção episodios
#                 com o validador $jsonSchema (a migração pode repetir-se).
#   2. psql       corre data_export.sql e grava episodios.jsonl, com um
#                 documento JSON por episódio e por linha.
#   3. mongoimport importa episodios.jsonl para a coleção episodios.
#   4. testes     corre D3/tests/consistency.sql (PostgreSQL) e
#                 D3/tests/consistency.js (MongoDB), que fazem as mesmas
#                 contagens, e compara-as linha a linha; termina com erro se
#                 algum teste tiver valores diferentes.
#
# Ligações (alterar aqui se necessário):
#   PGDATABASE    base de dados PostgreSQL (o psql usa também PGHOST, PGPORT,
#                 PGUSER e PGPASSWORD, se estiverem definidas)
#   MONGO_URI     servidor MongoDB
#   EPISODIOS_JSON ficheiro onde é gravada a exportação (por omissão,
#                 episodios.jsonl nesta pasta)
# =============================================================================

PGDATABASE="${PGDATABASE:-clinica_vet}"
MONGO_URI="${MONGO_URI:-mongodb://localhost:27017}"

# Termina no primeiro comando que falhar.
set -e

# Pasta deste script (D3/migrate/), para os caminhos não dependerem de onde é
# executado.
DIR="$(cd "$(dirname "$0")" && pwd)"
EPISODIOS_JSON="${EPISODIOS_JSON:-$DIR/episodios.jsonl}"

echo "1/4 Criar a coleção episodios (D3/model.js)"
mongosh "$MONGO_URI" --quiet --file "$DIR/../model.js"

echo "2/4 Exportar o PostgreSQL para episodios.jsonl (data_export.sql)"
# ON_ERROR_STOP=1: o psql termina com erro se alguma instrução SQL falhar.
psql -q -At -v ON_ERROR_STOP=1 -d "$PGDATABASE" \
     -f "$DIR/data_export.sql" -o "$EPISODIOS_JSON"
echo "    $(wc -l < "$EPISODIOS_JSON" | tr -d ' ') documentos exportados em $EPISODIOS_JSON"

echo "3/4 Importar episodios.jsonl para o MongoDB (mongoimport)"
mongoimport --uri "$MONGO_URI/clinica_vet" --collection episodios \
            --file "$EPISODIOS_JSON"

echo "4/4 Testes de consistência (D3/tests/consistency.sql e .js)"
# Os resultados vão para ficheiros temporários (mktemp), apagados no fim.
PG_TXT="$(mktemp)"
MONGO_TXT="$(mktemp)"
trap 'rm -f "$PG_TXT" "$MONGO_TXT"' EXIT
psql -q -At -v ON_ERROR_STOP=1 -d "$PGDATABASE" \
     -f "$DIR/../tests/consistency.sql" -o "$PG_TXT"
mongosh "$MONGO_URI" --quiet --file "$DIR/../tests/consistency.js" > "$MONGO_TXT"

# Junta as duas listas lado a lado (paste) e compara os valores de cada
# teste (awk); ambas têm uma linha "teste|valor" por teste, pela mesma ordem.
paste -d'|' "$PG_TXT" "$MONGO_TXT" | awk -F'|' '
  BEGIN { printf "    %-28s %12s %12s\n", "teste", "PostgreSQL", "MongoDB" }
  {
    estado = ($1 == $3 && $2 == $4) ? "OK" : "FALHA"
    if (estado == "FALHA") falhas++
    printf "    %-28s %12s %12s  %s\n", $1, $2, $4, estado
  }
  END {
    if (falhas > 0) { print "    " falhas " teste(s) com valores diferentes."; exit 1 }
    print "    Todos os testes iguais (" NR ")."
  }'

echo "Migração concluída."