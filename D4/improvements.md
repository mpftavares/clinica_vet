# Melhorias às entregas anteriores

IBD 2026/27 — Clínica Veterinária — Mariana Tavares

Este documento descreve as correções às Entregas 1, 2 e 3 feitas durante a
Entrega 4, agrupadas por entrega e pelo critério de avaliação de cada entrega.
Cada alteração tem quatro partes: entrega e critério, estado inicial,
justificação e nova versão. As alterações 1 e 3 respondem ao feedback recebido
na Entrega 1. As versões corrigidas de todos os ficheiros estão em
`final_project/`.

O relatório da Entrega 1 foi atualizado nesta entrega: a nova versão,
`D1/requirement_analysis_v2.pdf`, fica na pasta da Entrega 1, ao lado da
original (`D1/requirement_analysis.docx`), que se mantém. Além das alterações 1
e 2, a nova versão alinha o texto com o modelo implementado na Entrega 2:
descreve clientes e colaboradores como pessoas (domínio, nova definição
«Pessoa» e RN02: «O NIF identifica unicamente uma pessoa; a mesma pessoa pode
ser cliente e colaborador») e usa «anexo», o nome da entidade no modelo ER, em
vez de «ficheiro».

| # | Entrega | Critério | Alteração | Ficheiros em `final_project/` |
|---|---|---|---|---|
| 1 | D1 | Requirement Analysis | Animal identificado como stakeholder | `D1/requirement_analysis_v2.pdf` |
| 2 | D1 | Requirement Analysis | RN22: resultados laboratoriais permitidos em episódios encerrados | `D1/requirement_analysis_v2.pdf` |
| 3 | D1 | ER Diagram | Generalização Pessoa, especializada em Cliente e Colaborador (feita na D2, mantém-se) | `D1/vet_clinic.drawio`, `D2/schema.sql` |
| 4 | D2 | Implemented Database Schema | Triggers em `internamento` e `pedido_laboratorial` (RN22, RN37) | `D2/schema.sql`, `D2/testes_integridade.sql` |
| 5 | D2 | Implemented Database Schema | Trigger que impede alterar uma marcação com consulta (RN15) | `D2/schema.sql`, `D2/testes_integridade.sql` |
| 6 | D2 | Implemented Database Schema | Trigger dos resultados sem a validação do episódio (exceção à RN22) | `D2/schema.sql`, `D2/testes_integridade.sql` |
| 7 | D2 | Implemented Database Schema | Ids automáticos (SERIAL) em vez de `MAX(id) + 1` | `D2/schema.sql`, `D2/data.sql`, `D2/queries.sql`, `D4/benchmark_data.sql` |
| 8 | D2 | SQL Queries | Q05: temperatura máxima medida só durante o internamento | `D2/queries.sql` |
| 9 | D2 | SQL Queries | Q11: o histórico mostra todos os parâmetros das observações | `D2/queries.sql` |
| 10 | D3 | MongoDB Implementation (CRUD operations and complex queries) | Q05: temperatura máxima medida só durante o internamento | `D3/queries.js` |

---

## Entrega 1 (D1)

### D1 — Requirement Analysis

#### 1. Animal (paciente) como stakeholder

**1. Entrega e critério:** D1 — Requirement Analysis.

**2. Estado inicial:** a tabela de stakeholders do relatório (secção
«Identificação dos stakeholders») tinha Cliente, Veterinário, Enfermeiro,
Técnico de laboratório, Administrativo e Direção clínica. O animal não
aparecia.

**3. Justificação:** responde ao feedback da Entrega 1. O animal não usa o
sistema, mas é quem recebe os cuidados e quem é diretamente afetado pela
qualidade do registo clínico, tal como o cliente, que também já estava
identificado como stakeholder indireto.

**4. Nova versão:** o relatório atualizado (`requirement_analysis_v2.pdf`)
acrescenta à tabela:

| Stakeholder | Responsabilidade e necessidades principais |
|---|---|
| Animal | Stakeholder indireto, não usa o sistema. É o destinatário dos cuidados clínicos e necessita que o seu histórico clínico esteja completo e acessível aos profissionais que o acompanham. |

#### 2. RN22: resultados laboratoriais em episódios encerrados

**1. Entrega e critério:** D1 — Requirement Analysis.

**2. Estado inicial:** a RN22 incluía os resultados entre os registos proibidos
num episódio encerrado:

> RN22. Um episódio encerrado não pode receber novos atos clínicos,
> observações, ficheiros, pedidos laboratoriais, resultados ou internamento.

**3. Justificação:** uma análise é pedida com o episódio aberto, mas o
laboratório pode demorar mais do que o episódio, porque o animal pode ter alta
antes de o resultado chegar. Com a regra original, essas análises ficavam
pendentes para sempre: nos dados da Entrega 2, 8 dos 12 pedidos devolvidos pela
Q14 (pedidos com análises sem resultado) eram de episódios encerrados, à espera
há 132 a 396 dias. O pedido continua a só poder ser feito com o episódio
aberto. A implementação desta exceção é a alteração 6.

**4. Nova versão:** no relatório atualizado (`requirement_analysis_v2.pdf`):

> RN22. Um episódio encerrado não pode receber novos atos clínicos,
> observações, anexos, pedidos laboratoriais ou internamento.

### D1 — ER Diagram

#### 3. Outras especializações: generalização Pessoa

**1. Entrega e critério:** D1 — ER Diagram.

**2. Estado inicial:** no modelo da Entrega 1, Cliente e Colaborador eram
entidades independentes, cada uma com os seus dados pessoais (nome, NIF,
contactos), e a única especialização era Veterinário, de Colaborador.

**3. Justificação:** o feedback da Entrega 1 sugeria que podiam existir outras
especializações. Clientes e colaboradores partilham os dados de identificação e
de contacto, e um colaborador pode também ser cliente da clínica: com entidades
independentes, os dados pessoais ficavam duplicados quando a mesma pessoa tinha
os dois papéis.

**4. Nova versão:** já na Entrega 2, o modelo passou a ter a entidade de nível
superior Pessoa, com especialização total e sobreposta em Cliente e Colaborador
(`vet_clinic.drawio`). No `schema.sql`, `cliente` e `colaborador` têm como
chave primária o id da pessoa:

```sql
CREATE TABLE pessoa (
    id_pessoa   SERIAL PRIMARY KEY,
    nome        VARCHAR(100) NOT NULL,
    nif         VARCHAR(9)   NOT NULL UNIQUE,
    ...
);

CREATE TABLE cliente (
    id_pessoa   INT     PRIMARY KEY,
    ativo       BOOLEAN NOT NULL DEFAULT TRUE,
    FOREIGN KEY (id_pessoa) REFERENCES pessoa (id_pessoa)
);

CREATE TABLE colaborador (
    id_pessoa   INT     PRIMARY KEY,
    id_funcao   INT     NOT NULL,
    ativo       BOOLEAN NOT NULL DEFAULT TRUE,
    FOREIGN KEY (id_pessoa) REFERENCES pessoa (id_pessoa),
    FOREIGN KEY (id_funcao) REFERENCES funcao (id_funcao)
);
```

---

## Entrega 2 (D2)

### D2 — Implemented Database Schema

#### 4. Triggers em `internamento` e `pedido_laboratorial` (RN22 e RN37)

**1. Entrega e critério:** D2 — Implemented Database Schema.

**2. Estado inicial:** a RN22 estava implementada por triggers nos atos
clínicos, observações, anexos e resultados, mas não nos internamentos nem nos
pedidos laboratoriais, e a RN37 (o internamento não começa antes do início do
episódio) também não estava garantida. Era possível, por exemplo, inserir um
internamento num episódio já encerrado.

**3. Justificação:** as duas tabelas pertencem ao registo clínico do episódio e
estão sujeitas às mesmas regras que as outras. A função `fn_validar_episodio`,
já usada pelos outros triggers, rejeita episódios encerrados (RN22) e datas
anteriores ao início do episódio (RN37), por isso basta chamá-la.

**4. Nova versão:** as duas tabelas passam a ter um trigger
`BEFORE INSERT OR UPDATE` que, na inserção, chama `fn_validar_episodio`. Tal
como nos outros triggers, a validação só é feita na inserção (`OLD` é NULL),
para permitir registar depois a alta do internamento
(`UPDATE ... data_hora_fim`), como faz o `data.sql`. O `benchmark_data.sql` da
Entrega 4 desliga também os triggers destas duas tabelas durante a cópia dos
dados, tal como já fazia nas outras tabelas do registo clínico. O
`testes_integridade.sql` tem testes novos para estas regras.

```sql
-- Trigger: garante que o internamento é registado num episódio aberto (RN22)
-- e que não começa antes do início do episódio (RN37).
CREATE OR REPLACE FUNCTION trg_internamento_regras() RETURNS trigger AS $$
DECLARE
    v_ok BOOLEAN;
BEGIN
    IF OLD.id_internamento IS NULL THEN              -- inserção
        SELECT fn_validar_episodio(NEW.id_episodio, NEW.data_hora_inicio) INTO v_ok;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER t_internamento_regras
    BEFORE INSERT OR UPDATE ON internamento
    FOR EACH ROW EXECUTE FUNCTION trg_internamento_regras();

-- Trigger: garante que os pedidos laboratoriais são feitos em episódios
-- abertos (RN22), não antes do início do episódio.
CREATE OR REPLACE FUNCTION trg_pedido_regras() RETURNS trigger AS $$
DECLARE
    v_ok BOOLEAN;
BEGIN
    IF OLD.id_pedido IS NULL THEN                    -- inserção
        SELECT fn_validar_episodio(NEW.id_episodio, NEW.data_hora_pedido) INTO v_ok;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER t_pedido_regras
    BEFORE INSERT OR UPDATE ON pedido_laboratorial
    FOR EACH ROW EXECUTE FUNCTION trg_pedido_regras();
```

#### 5. RN15: marcação com consulta não pode ser alterada

**1. Entrega e critério:** D2 — Implemented Database Schema.

**2. Estado inicial:** a eliminação de uma marcação com consulta já era
impedida pela chave estrangeira de `ato_clinico` para `marcacao` (teste T04),
mas nada impedia a alteração: era possível, por exemplo, mudar a data de uma
marcação que já tinha dado origem a uma consulta.

**3. Justificação:** a RN15 diz que uma marcação só pode ser alterada ou
eliminada enquanto não tiver uma consulta associada. Só metade da regra estava
garantida.

**4. Nova versão:** um novo trigger `BEFORE UPDATE` em `marcacao` rejeita a
alteração quando existe um ato clínico associado à marcação. Ficou separado do
`t_marcacao_regras`, que valida a sobreposição de horários e os colaboradores
ativos, porque esta regra só se aplica às alterações.

```sql
-- Trigger: garante que uma marcação que já originou uma consulta não é
-- alterada (RN15). A eliminação já é impedida pela chave estrangeira de
-- ato_clinico.
CREATE OR REPLACE FUNCTION trg_marcacao_com_consulta() RETURNS trigger AS $$
BEGIN
    IF EXISTS (SELECT * FROM ato_clinico WHERE id_marcacao = OLD.id_marcacao) THEN
        RAISE EXCEPTION 'A marcação % já tem uma consulta e não pode ser alterada', OLD.id_marcacao;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER t_marcacao_com_consulta
    BEFORE UPDATE ON marcacao
    FOR EACH ROW EXECUTE FUNCTION trg_marcacao_com_consulta();
```

#### 6. Resultados laboratoriais em episódios encerrados (exceção à RN22)

**1. Entrega e critério:** D2 — Implemented Database Schema.

**2. Estado inicial:** o trigger dos resultados aplicava a RN22 sem exceções,
chamando `fn_validar_episodio`: um resultado não podia ser registado num
episódio encerrado.

```sql
-- Trigger: garante que os resultados são registados em episódios abertos,
-- apenas por técnicos de laboratório ativos, e que a análise não é realizada
-- antes de ser pedida.
CREATE OR REPLACE FUNCTION trg_resultado_regras() RETURNS trigger AS $$
DECLARE
    v_ok        BOOLEAN;
    v_funcao    VARCHAR(30);
    v_episodio  INT;
    v_data_ped  TIMESTAMP;
BEGIN
    SELECT id_episodio, data_hora_pedido INTO v_episodio, v_data_ped
      FROM pedido_laboratorial
     WHERE id_pedido = NEW.id_pedido;
    IF OLD.id_resultado IS NULL THEN                 -- inserção
        SELECT fn_validar_episodio(v_episodio, NEW.data_hora_realizacao) INTO v_ok;
    END IF;
    SELECT fn_funcao_colaborador_ativo(NEW.id_colaborador) INTO v_funcao;
    IF v_funcao <> 'Técnico de laboratório' THEN
        RAISE EXCEPTION 'Só técnicos de laboratório registam resultados';
    END IF;
    IF NEW.data_hora_realizacao < v_data_ped THEN
        RAISE EXCEPTION 'A análise não pode ser realizada antes de ser pedida';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER t_resultado_regras
    BEFORE INSERT OR UPDATE ON resultado
    FOR EACH ROW EXECUTE FUNCTION trg_resultado_regras();
```

**3. Justificação:** os pedidos de episódios que entretanto foram encerrados
nunca podiam ser completados e ficavam para sempre na lista de análises
pendentes da Q14 (ver a alteração 2, que atualiza a RN22 no relatório da
Entrega 1).

**4. Nova versão:** o trigger dos resultados deixa de validar o episódio, mas
continua a exigir um técnico de laboratório ativo e uma data de realização não
anterior ao pedido. O pedido continua a só poder ser feito com o episódio
aberto (alteração 4).

```sql
-- Trigger: garante que os resultados são registados apenas por técnicos de
-- laboratório ativos e que a análise não é realizada antes de ser pedida.
-- Exceção à RN22: o resultado pode ser registado depois de o episódio estar
-- encerrado, porque a análise foi pedida com o episódio aberto e o
-- laboratório pode demorar mais do que o episódio.
CREATE OR REPLACE FUNCTION trg_resultado_regras() RETURNS trigger AS $$
DECLARE
    v_funcao    VARCHAR(30);
    v_data_ped  TIMESTAMP;
BEGIN
    SELECT data_hora_pedido INTO v_data_ped
      FROM pedido_laboratorial
     WHERE id_pedido = NEW.id_pedido;
    SELECT fn_funcao_colaborador_ativo(NEW.id_colaborador) INTO v_funcao;
    IF v_funcao <> 'Técnico de laboratório' THEN
        RAISE EXCEPTION 'Só técnicos de laboratório registam resultados';
    END IF;
    IF NEW.data_hora_realizacao < v_data_ped THEN
        RAISE EXCEPTION 'A análise não pode ser realizada antes de ser pedida';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER t_resultado_regras
    BEFORE INSERT OR UPDATE ON resultado
    FOR EACH ROW EXECUTE FUNCTION trg_resultado_regras();
```

#### 7. Ids automáticos (SERIAL)

**1. Entrega e critério:** D2 — Implemented Database Schema. A alteração
estende-se ao `data.sql` (Data Population) e à Q18 (SQL Queries).

**2. Estado inicial:** as chaves primárias eram `INT` e os ids eram indicados
em cada inserção. Na Q18 (criar uma marcação), o novo id era calculado como o
maior existente mais um:

```sql
CREATE TABLE marcacao (
    id_marcacao      INT PRIMARY KEY,
    ...

-- Q18. CREATE — Registar uma marcação para um animal.
-- Os ids não são automáticos: o novo id é o maior existente mais um.
INSERT INTO marcacao (id_marcacao, id_animal, id_veterinario, id_registo,
                      data_hora_inicio, data_hora_fim)
SELECT (SELECT MAX(id_marcacao) + 1 FROM marcacao),
       an.id_animal, 1, 15,
       CURRENT_DATE + 30 + INTERVAL '8 hours',
       CURRENT_DATE + 30 + INTERVAL '8 hours 30 minutes'
  FROM animal AS an
 WHERE an.microchip = '620268393600478';
```

**3. Justificação:** calcular `MAX(id) + 1` obriga a ler o maior id em cada
inserção e não é seguro com inserções em simultâneo, porque duas transações
podem ler o mesmo máximo e tentar inserir o mesmo id. Com `SERIAL`, o
PostgreSQL gera o id a partir de uma sequência e a aplicação deixa de o
indicar.

**4. Nova versão:** a alteração aplica-se às 13 tabelas com chave primária
própria (`pessoa`, `funcao`, `servico`, `animal`, `marcacao`, `episodio`,
`internamento`, `ato_clinico`, `anexo`, `observacao`, `analise`,
`pedido_laboratorial` e `resultado`); `cliente`, `colaborador` e `veterinario`
continuam a usar o id da pessoa. Em `schema.sql`, a alteração é a mesma nas 13
tabelas:

```sql
CREATE TABLE marcacao (
    id_marcacao      SERIAL PRIMARY KEY,
    ...
```

O `data.sql` continua a indicar os ids explicitamente, porque as chaves
estrangeiras dos dados de teste dependem deles. Como as sequências não avançam
quando o id é indicado, o `data.sql` acerta no fim cada sequência para o maior
id existente com `setval` (uma linha por tabela, antes do `COMMIT`); o
`benchmark_data.sql` da Entrega 4 faz o mesmo depois da cópia:

```sql
SELECT setval(pg_get_serial_sequence('marcacao', 'id_marcacao'), (SELECT MAX(id_marcacao) FROM marcacao));
```

A Q18 deixa de indicar o id:

```sql
-- Q18. CREATE — Registar uma marcação para um animal.
-- O id é automático (SERIAL): não é indicado no INSERT.
INSERT INTO marcacao (id_animal, id_veterinario, id_registo,
                      data_hora_inicio, data_hora_fim)
SELECT an.id_animal, 1, 15,
       CURRENT_DATE + 30 + INTERVAL '8 hours',
       CURRENT_DATE + 30 + INTERVAL '8 hours 30 minutes'
  FROM animal AS an
 WHERE an.microchip = '620268393600478';
```

### D2 — SQL Queries

#### 8. Q05: temperatura máxima durante o internamento

**1. Entrega e critério:** D2 — SQL Queries.

**2. Estado inicial:** a Q05 procura os animais que, durante o internamento,
tiveram observações com temperatura acima de 40 ºC, e as análises pedidas
nesses episódios. O `EXISTS` considerava só as observações feitas durante o
internamento, mas a subquery do `MAX` não tinha as condições de data, por isso
a temperatura máxima mostrada era a de todo o episódio, incluindo observações
anteriores à admissão no internamento ou posteriores à alta:

```sql
-- Q05. Animais que, durante o internamento, tiveram observações com
-- temperatura acima de 40 ºC, e análises pedidas nesses episódios.
-- LEFT JOIN para listar também os episódios sem pedidos (análise a NULL).
SELECT DISTINCT an.id_animal, an.nome AS animal, an.especie, e.id_episodio,
       (SELECT MAX(o.temperatura)
          FROM observacao AS o
         WHERE o.id_episodio = e.id_episodio) AS temp_maxima,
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
```

**3. Justificação:** como a pergunta é sobre a febre durante o internamento, o
valor mostrado tem de ser calculado no mesmo período do filtro; caso contrário,
a query pode mostrar uma temperatura máxima registada fora do internamento. A
mesma correção foi feita na Q05 do MongoDB (alteração 10).

**4. Nova versão:** a subquery do `MAX` passa a ter as mesmas condições de data
do `EXISTS`. É esta a versão usada como ponto de partida na Entrega 4
(`baseline.sql` e `benchmarks.sql`); a versão otimizada (`optimization.sql`)
segue a mesma lógica.

```sql
-- Q05. Animais que, durante o internamento, tiveram observações com
-- temperatura acima de 40 ºC, e análises pedidas nesses episódios.
-- LEFT JOIN para listar também os episódios sem pedidos (análise a NULL).
-- A temperatura máxima é a das observações feitas durante o internamento.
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
```

#### 9. Q11: todos os parâmetros das observações no histórico clínico

**1. Entrega e critério:** D2 — SQL Queries.

**2. Estado inicial:** a Q11 devolve o histórico clínico de um animal (RF04),
juntando atos clínicos, observações e resultados laboratoriais. A descrição de
cada observação mostrava só a temperatura ou, quando não havia temperatura, as
notas:

```sql
-- Q11. Histórico clínico de um animal, por ordem cronológica (RF04): atos
-- clínicos, observações e resultados laboratoriais de todos os episódios.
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
 ORDER BY data_hora, tipo;
```

**3. Justificação:** uma observação pode registar peso, temperatura, frequência
cardíaca, frequência respiratória e notas, e a restrição `ck_obs_algum` só
exige um deles. Como todas as observações dos dados de teste têm temperatura, o
histórico perdia sempre o peso, as frequências e as notas.

**4. Nova versão:** a descrição passa a juntar todos os parâmetros registados,
com um `CASE` por parâmetro: um parâmetro a NULL dá uma cadeia vazia, para não
anular a concatenação.

```sql
-- Q11. Histórico clínico de um animal, por ordem cronológica (RF04): atos
-- clínicos, observações e resultados laboratoriais de todos os episódios.
-- A descrição da observação junta todos os parâmetros registados (um CASE por
-- parâmetro, porque cada um pode estar a NULL).
SELECT e.id_episodio, a.data_hora, 'Ato clínico' AS tipo,
       s.designacao AS descricao, p.nome AS responsavel
  FROM episodio    AS e
  JOIN ato_clinico AS a ON a.id_episodio = e.id_episodio
  JOIN servico     AS s ON a.id_servico = s.id_servico
  JOIN pessoa      AS p ON a.id_colaborador = p.id_pessoa
 WHERE e.id_animal = 1
UNION ALL
SELECT e.id_episodio, o.data_hora, 'Observação',
       CASE WHEN o.peso IS NULL THEN ''
            ELSE 'Peso ' || CAST(o.peso AS VARCHAR) || ' kg; ' END ||
       CASE WHEN o.temperatura IS NULL THEN ''
            ELSE 'Temperatura ' || CAST(o.temperatura AS VARCHAR) || ' ºC; ' END ||
       CASE WHEN o.freq_cardiaca IS NULL THEN ''
            ELSE 'FC ' || CAST(o.freq_cardiaca AS VARCHAR) || ' bpm; ' END ||
       CASE WHEN o.freq_respiratoria IS NULL THEN ''
            ELSE 'FR ' || CAST(o.freq_respiratoria AS VARCHAR) || ' rpm; ' END ||
       CASE WHEN o.notas IS NULL THEN '' ELSE o.notas END,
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
 ORDER BY data_hora, tipo;
```

---

## Entrega 3 (D3)

### D3 — MongoDB Implementation

#### 10. Q05: temperatura máxima durante o internamento

**1. Entrega e critério:** D3 — MongoDB Implementation (Complete CRUD
operations with at least 10 complex queries, must include aggregation
pipelines).

**2. Estado inicial:** o problema era o mesmo da Q05 do PostgreSQL (alteração
8): a temperatura máxima era calculada com `$max` sobre todas as observações do
episódio, antes de filtrar as do período do internamento:

```javascript
// Q05. Animais que, durante o internamento, tiveram observações com
// temperatura acima de 40 ºC, e análises pedidas nesses episódios.
db.episodios.aggregate([
	{ $match: { internamento: { $exists: true } } },
	{ $addFields: { temp_maxima: { $max: '$observacoes.temperatura' } } },
	{ $unwind: { path: '$pedidos', preserveNullAndEmptyArrays: true } },
	{ $unwind: { path: '$pedidos.analises', preserveNullAndEmptyArrays: true } },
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
```

**3. Justificação:** a query tem de responder à mesma pergunta que a do
PostgreSQL, com a temperatura máxima calculada no período do internamento, para
os dois sistemas devolverem os mesmos resultados.

**4. Nova versão:** o máximo passa a ser calculado com `$group` depois de o
`$match` ficar só com as observações do período do internamento, e o filtro
«acima de 40 ºC» aplica-se a esse máximo, o que mantém a query equivalente à do
PostgreSQL. É esta a versão usada como ponto de partida na Entrega 4
(`baseline.js` e `benchmarks.js`); a versão otimizada (`optimization.js`) segue
a mesma lógica.

```javascript
// Q05. Animais que, durante o internamento, tiveram observações com
// temperatura acima de 40 ºC, e análises pedidas nesses episódios.
// A temperatura máxima é a das observações feitas durante o internamento.
db.episodios.aggregate([
	{ $match: { internamento: { $exists: true } } },
	{ $unwind: { path: '$pedidos', preserveNullAndEmptyArrays: true } },
	{ $unwind: { path: '$pedidos.analises', preserveNullAndEmptyArrays: true } },
	{ $unwind: '$observacoes' },
	{
		$match: {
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
			_id: {
				id_animal: '$animal.id_animal',
				animal: '$animal.nome',
				especie: '$animal.especie',
				id_episodio: '$_id',
				analise_pedida: '$pedidos.analises.nome',
			},
			temp_maxima: { $max: '$observacoes.temperatura' },
		},
	},
	{ $match: { temp_maxima: { $gt: 40 } } },
	{
		$project: {
			_id: 0,
			id_animal: '$_id.id_animal',
			animal: '$_id.animal',
			especie: '$_id.especie',
			id_episodio: '$_id.id_episodio',
			temp_maxima: '$temp_maxima',
			analise_pedida: '$_id.analise_pedida',
		},
	},
	{ $sort: { animal: 1, id_episodio: 1, analise_pedida: 1 } },
]);
```
