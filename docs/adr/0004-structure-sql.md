# ADR 0004: `structure.sql` instead of `schema.rb`

- Status: accepted
- Date: 2026-12

## Decision

Use `config.active_record.schema_format = :sql`. Exclusion constraints,
partial unique indexes, CHECK constraints and immutability triggers are part
of the domain rules, and `schema.rb` cannot represent triggers.

## Consequences

Regenerating `db/structure.sql` requires a `pg_dump` matching the server
version (17). `test/db/constraints_test.rb` asserts the constraints exist and
behave as expected.
