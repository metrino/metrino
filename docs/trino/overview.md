# Overview

Trino is a [distributed SQL query engine](https://trino.io/docs/current/overview.html) which we use to connect any important data sources to one federated database.

To build and run trino:

``` bash
docker compose up --build -d trino
```

The compose file comes with 3 example sources to connect to trino for testing:

``` bash
docker compose up --build -d trino example-http example-jdbc
```

Once running, users can see Trino action through localhost or through the Trino CLI.

``` text
http://localhost:8080
```

## References

-   [Trino in a Docker
    container](https://trino.io/docs/current/installation/containers.html)
-   [Trino command-line
    interface](https://trino.io/docs/current/client/cli.html)
-   [Trino deployment and catalog
    configuration](https://trino.io/docs/current/installation/deployment.html)
