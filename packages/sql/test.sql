-- Runs the shared cpf.isValid and cnpj.isValid cases (spec/cases) through brasil_interface.sql. Any difference fails.
-- One transaction, rolled back at the end, so each run starts from an empty database.
\set ON_ERROR_STOP on
\set cpf `cat ../../spec/cases/cpf.json`
\set cnpj `cat ../../spec/cases/cnpj.json`
BEGIN;
-- Twice: running the script again must update it.
\ir brasil_interface.sql
\ir brasil_interface.sql

CREATE TEMP TABLE answers AS
SELECT
  c ->> 'id' AS id,
  (c #>> '{expect,returns}')::boolean AS want,
  CASE c ->> 'fn'
    WHEN 'cpf.isValid' THEN brasil_interface.cpf_is_valid(c #>> '{args,0}')
    ELSE brasil_interface.cnpj_is_valid(c #>> '{args,0}')
  END AS got
FROM jsonb_array_elements((:'cpf'::jsonb -> 'cases') || (:'cnpj'::jsonb -> 'cases')) AS c
-- A column of type text holds text or NULL, so a case with another JSON type has no meaning here.
WHERE c ->> 'fn' IN ('cpf.isValid', 'cnpj.isValid') AND jsonb_typeof(c #> '{args,0}') = 'string';

DO $$
DECLARE
  wrong text := (SELECT string_agg(id, ', ') FROM answers WHERE got IS DISTINCT FROM want);
BEGIN
  ASSERT wrong IS NULL, 'wrong answer: ' || wrong;
  ASSERT (SELECT count(*) > 60 AND bool_or(want) AND NOT bool_and(want) FROM answers), 'cases are missing';
  ASSERT brasil_interface.cpf_is_valid(NULL) IS NULL AND brasil_interface.cnpj_is_valid(NULL) IS NULL, 'NULL must give NULL';
END
$$;

-- The use the script is for: a CHECK that lets NULL pass and refuses a wrong number.
CREATE TEMP TABLE customer (cpf text CHECK (brasil_interface.cpf_is_valid(cpf)));
INSERT INTO customer VALUES (NULL), ('172.868.097-25');
DO $$
BEGIN
  INSERT INTO customer VALUES ('172.868.097-26');
  RAISE 'the CHECK let a wrong CPF pass';
EXCEPTION WHEN check_violation THEN
  NULL;
END
$$;

-- A function of the caller with the name of a built-in one must not change the answer.
CREATE SCHEMA hostile;
CREATE FUNCTION hostile.translate(text, text, text) RETURNS text LANGUAGE sql IMMUTABLE AS $$ SELECT 'x' $$;
SET LOCAL search_path = hostile, pg_catalog, pg_temp;
DO $$
BEGIN
  ASSERT brasil_interface.cpf_is_valid('172.868.097-25'), 'the search_path of the caller changed the answer';
END
$$;

SELECT count(*) || ' cases pass' AS sql FROM answers;
ROLLBACK;
