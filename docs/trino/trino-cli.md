# Trino Command Line Interface (CLI)

Trino provides a interactive shell which can be used locally for testing. This allows users
to test connectors and OPA rules from Trino instead of Metabase through Starburst.

To run, first ensure at least the trino service is running from Docker Compose.

To run Trino CLI:
```bash
docker exec -it trino trino
```

You should see a prompt similar to:

``` text
trino>
```

You can now enter SQL statements directly in the CLI. End each statement
with a semicolon.

### Run SQL queries

The main use for Trino CLI is to run SQL statements:

``` sql
SHOW CATALOGS;
```

List schemas in a catalog:

``` sql
SHOW SCHEMAS FROM <catalog_name>;
```

List tables in a schema:

``` sql
SHOW TABLES FROM <catalog_name>.<schema_name>;
```

Query a table using its fully qualified name:

``` sql
SELECT *
FROM <catalog_name>.<schema_name>.<table_name>
LIMIT 10;
```

A Trino table reference normally has three parts:

``` text
catalog.schema.table
```

For example, if the catalog is `example`, the schema is `public`, and
the table is `users`, the fully qualified table name is:

``` sql
SELECT *
FROM example.public.users;
```

You can set a default catalog and schema for the current CLI session
with `USE`:

``` sql
USE <catalog_name>.<schema_name>;
```

After setting the default, queries can omit the catalog and schema:

``` sql
SELECT *
FROM <table_name>
LIMIT 10;
```

Useful CLI commands include:

``` text
SHOW CATALOGS;
SHOW SCHEMAS FROM <catalog_name>;
SHOW TABLES FROM <catalog_name>.<schema_name>;
DESCRIBE <catalog_name>.<schema_name>.<table_name>;
```

To leave the interactive CLI:

``` text
quit
```

or:

``` text
exit
```

### Run a query without entering the interactive CLI

You can also pass a query directly to the CLI:

``` bash
docker exec -it trino trino --execute "SHOW CATALOGS"
```

For more information on running the CLI, refer to the [official documentation](https://trino.io/docs/current/client/cli.html) by Trino.