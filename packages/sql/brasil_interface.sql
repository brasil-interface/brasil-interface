-- brasil-interface for PostgreSQL 15 or newer: https://brasil-interface.com.br/sql/
-- Checks CPF and CNPJ inside the database, with the answers of cpf.isValid and cnpj.isValid of the library.
-- One script with no extension: run it in the database, and again to update. The database encoding must be UTF8.
--
--   ALTER TABLE customer ADD CONSTRAINT customer_cpf CHECK (brasil_interface.cpf_is_valid(cpf));
--   SELECT id FROM customer WHERE NOT brasil_interface.cpf_is_valid(cpf);
--
-- NULL gives NULL, so a CHECK lets an empty column pass; add NOT NULL when the column must be filled.
-- A CHECK does not test old rows again after you update this script.
-- Every function fixes its search_path, so no schema of the caller can replace a function used here.
-- SPDX-License-Identifier: MIT

CREATE SCHEMA IF NOT EXISTS brasil_interface;

-- Internal. The value trimmed (C-NORM-2) and without the separators, or NULL over 256 characters (C-NORM-8).
CREATE OR REPLACE FUNCTION brasil_interface._bare(value text, separators text) RETURNS text
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE SET search_path = pg_catalog AS $$
  SELECT translate(
    btrim(value, E'\t\n\u000B\f\r \u0085\u00A0\u1680\u2000\u2001\u2002\u2003\u2004\u2005\u2006\u2007\u2008\u2009\u200A\u2028\u2029\u202F\u205F\u3000'),
    separators, '')
  WHERE char_length(value) <= 256
$$;

-- Internal. The digits followed by their mod-11 check digit (cpf.R3, cnpj.R5). A character is worth its
-- ASCII code minus 48. The weights grow from 2 at the right end up to `top`, and start again at 2.
CREATE OR REPLACE FUNCTION brasil_interface._with_check_digit(body text, top integer) RETURNS text
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE SET search_path = pg_catalog AS $$
  SELECT body || CASE WHEN total % 11 < 2 THEN 0 ELSE 11 - total % 11 END
  FROM (
    SELECT sum((ascii(substr(body, i, 1)) - 48) * (2 + (char_length(body) - i) % (top - 1))) AS total
    FROM generate_series(1, char_length(body)) AS i
  ) AS weighted
$$;

-- Whether the value is a CPF with the right check digits. Accepts `.`, `-` and spaces.
CREATE OR REPLACE FUNCTION brasil_interface.cpf_is_valid(value text) RETURNS boolean
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE SET search_path = pg_catalog AS $$
  SELECT coalesce(
    bare ~ '^[0-9]{11}$'
      AND bare <> repeat(left(bare, 1), 11)
      AND bare = brasil_interface._with_check_digit(brasil_interface._with_check_digit(left(bare, 9), 11), 11),
    false)
  FROM (SELECT brasil_interface._bare(value, '.- ')) AS t (bare)
$$;

-- Whether the value is a CNPJ with the right check digits, letters included. Accepts `.`, `/`, `-` and spaces.
CREATE OR REPLACE FUNCTION brasil_interface.cnpj_is_valid(value text) RETURNS boolean
LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE SET search_path = pg_catalog AS $$
  SELECT coalesce(
    bare ~ '^[0-9A-Z]{12}[0-9]{2}$'
      AND bare = brasil_interface._with_check_digit(brasil_interface._with_check_digit(left(bare, 12), 9), 9),
    false)
  FROM (
    -- Not upper(): it follows the locale and folds letters outside ASCII.
    SELECT translate(brasil_interface._bare(value, './- '), 'abcdefghijklmnopqrstuvwxyz', 'ABCDEFGHIJKLMNOPQRSTUVWXYZ')
  ) AS t (bare)
$$;
