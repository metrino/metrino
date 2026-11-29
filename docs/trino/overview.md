# Overview

Trino is a [distributed SQL query engine](https://trino.io/docs/current/overview.html) which we use to connect any important data sources to one federated database.

Run Docker Compose commands from the directory containing the project's
`compose.yaml` / `docker-compose.yml` file.

Build the Trino image and start the Trino service in the background:

``` bash
docker compose up --build -d trino
```

To start Trino along with one or more connector services, include their
Compose service names:

``` bash
docker compose up --build -d trino [connectors]
```

Replace `[connectors]` with the names of the connector services to
start. For example:

``` bash
docker compose up --build -d trino example-http
```

Use the service names defined in the Compose file. If the connector
services are not separate Compose services, omit them from this command.

Check the status of the running services:

``` bash
docker compose ps
```

View Trino's logs while it starts or when troubleshooting:

``` bash
docker compose logs -f trino
```

Trino is ready when its startup has completed. The web UI is available
at:

``` text
http://localhost:8080
```

To stop the services:

``` bash
docker compose stop
```

To stop and remove the containers and Compose network:

``` bash
docker compose down
```

> **Note:** `docker compose down` does not normally remove named
> volumes. Add `-v` only if you intentionally want to remove the Compose
> volumes and their stored data.

------------------------------------------------------------------------

## How to Use the Trino CLI

The Trino Docker image includes the `trino` command-line client. Start
an interactive CLI session inside the running container:

``` bash
docker exec -it trino trino
```

You should see a prompt similar to:

``` text
trino>
```

You can now enter SQL statements directly in the CLI. End each statement
with a semicolon.

### Run SQL queries

For example, list the catalogs currently available to Trino:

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

------------------------------------------------------------------------

## How to Add Catalogs / Connectors

In Trino, a **connector** provides access to a data source, while a
**catalog** configures an instance of that connector. A catalog is
defined by a `.properties` file in Trino's catalog configuration
directory.

### 1. Create the catalog properties file

Create a new `.properties` file in the project's local catalog
directory:

``` text
[project catalog directory]/<catalog_name>.properties
```

The filename (without `.properties`) becomes the catalog name in Trino.

For example, create:

``` text
etc/catalog/example.properties
```

The file must identify the connector with the `connector.name` property.
A minimal example is:

``` properties
connector.name=<connector_name>
```

Add any additional connector-specific configuration required by the data
source. For example:

``` properties
connector.name=<connector_name>
# Add the connector's required properties here.
```

For this project, the connector configuration details are:

-   Connector name: \[Fill in\]
-   Required properties: \[Fill in\]
-   Credentials / environment variables: \[Fill in\]
-   Source endpoint or host: \[Fill in\]

Consult the documentation for the specific connector to determine its
required properties. Do not put credentials in a committed properties
file; use the project's configured secret or environment-variable
mechanism.

### 2. Copy the properties file into the Trino container

If the project does not automatically mount the local catalog directory
into the container, copy the file into Trino's catalog directory:

``` bash
docker cp [project catalog directory]/<catalog_name>.properties trino:/etc/trino/catalog/<catalog_name>.properties
```

For example:

``` bash
docker cp etc/catalog/example.properties trino:/etc/trino/catalog/example.properties
```

The destination directory inside the container is:

``` text
/etc/trino/catalog/
```

### 3. Make Trino load the new catalog

Trino generally loads catalog configuration when the server starts.
Restart the Trino service after adding or changing a catalog file:

``` bash
docker compose restart trino
```

Then reconnect to the CLI and verify that the catalog is present:

``` sql
SHOW CATALOGS;
```

You can verify that the connector can access its source by listing
schemas and tables:

``` sql
SHOW SCHEMAS FROM <catalog_name>;
SHOW TABLES FROM <catalog_name>.<schema_name>;
```

> **Important:** Files copied directly into a running container are not
> automatically persisted when that container is replaced. Keep the
> source `.properties` file in the repository and copy it again after
> recreating the container, or configure a Compose bind mount / volume
> for the catalog directory.
>
> **Project-specific persistence method:** \[Describe whether catalog
> files are copied manually, mounted through Compose, or generated by
> another step.\]

------------------------------------------------------------------------

## How to Add Non-Built-in Plugins Through Docker Compose

Some connectors require a plugin that is not included in the Trino image
being used. These plugin files must be available to the Trino server
under its plugin directory:

``` text
/usr/lib/trino/plugin/
```

This project provides a Docker Compose service named `trino-plugins` for
preparing or installing additional plugins.

### 1. Add the plugin to the project

```{=html}
<!-- Fill in the project's expected plugin source directory and required layout. -->
```
Place the plugin files in:

``` text
[plugin source directory]
```

Plugin directory / file layout:

``` text
[Describe or show the expected directory structure.]
```

Plugin name and version:

-   Plugin: \[Fill in\]
-   Version: \[Fill in\]
-   Source: \[Fill in\]

Make sure the plugin is compatible with the Trino server version used by
this project.

### 2. Run the `trino-plugins` Compose service

Use the Compose service to build or copy the additional plugin files
into the location shared with the Trino container.

```{=html}
<!-- Confirm whether this service is a one-shot copy job or a long-running service, then keep the applicable command. -->
```
For a one-shot plugin setup service:

``` bash
docker compose run --rm trino-plugins
```

If the service is instead defined to run as part of the normal Compose
application, use:

``` bash
docker compose up --build trino-plugins
```

Project-specific behavior of `trino-plugins`:

\[Explain what the service builds or copies, which directories or
volumes it uses, and whether it exits after completing the operation.\]

### 3. Start or restart Trino

After the plugin files have been prepared, start or restart Trino so
that it loads the plugin:

``` bash
docker compose up --build -d trino
```

Or, if Trino is already running:

``` bash
docker compose restart trino
```

If the plugin setup service must run before Trino starts, run it first
and then start Trino.

### 4. Verify the plugin and connector

Check the Trino logs for plugin loading errors:

``` bash
docker compose logs -f trino
```

Then check whether the catalog configured to use the plugin is
available:

``` bash
docker exec -it trino trino
```

``` sql
SHOW CATALOGS;
```

Finally, test access to the connector's schemas and tables:

``` sql
SHOW SCHEMAS FROM <catalog_name>;
SHOW TABLES FROM <catalog_name>.<schema_name>;
```

**Additional plugin notes:**

-   Plugin installation directory: \[Fill in\]
-   Compose volume shared between `trino-plugins` and `trino`: \[Fill
    in\]
-   Plugin build / download steps: \[Fill in\]
-   Any required environment variables: \[Fill in\]
-   Whether the plugin service must be rerun after a clean build or
    container recreation: \[Fill in\]

------------------------------------------------------------------------

## Troubleshooting

  -----------------------------------------------------------------------
  Problem                             Things to check
  ----------------------------------- -----------------------------------
  Trino does not start                Check `docker compose logs trino`
                                      for configuration or plugin errors.

  A catalog does not appear in        Confirm the `.properties` filename
  `SHOW CATALOGS`                     and that it is in
                                      `/etc/trino/catalog/` inside the
                                      container. Restart Trino after
                                      changing catalog configuration.

  A catalog appears, but queries fail Check the connector properties,
                                      source availability, network
                                      connectivity, and credentials.

  A connector cannot be loaded        Confirm that its plugin is
                                      installed in the correct plugin
                                      directory and is compatible with
                                      the Trino version. Review the Trino
                                      startup logs.

  A copied file disappears after      Copy it again or use a Compose bind
  recreating the container            mount / volume so the file is
                                      persisted outside the container.
  -----------------------------------------------------------------------

**Project-specific troubleshooting notes:**\
\[Add known issues, required environment variables, common commands, or
links to project documentation.\]

## References

-   [Trino in a Docker
    container](https://trino.io/docs/current/installation/containers.html)
-   [Trino command-line
    interface](https://trino.io/docs/current/client/cli.html)
-   [Trino deployment and catalog
    configuration](https://trino.io/docs/current/installation/deployment.html)
