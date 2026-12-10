# Adding Connectors to Trino

To add connectors to trino, users must copy plugins to the docker image as well as any properties files.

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

### Example Connectors

Three example connectors are provided to guide users on how to install and configure connectors.

- HTTP: A simple CRUD server which serves GET requests, responding with data from CSV files. This connector utilizes Trino's provided
OpenAPI connector.
- JDBC: A postgresql image, connected through JDBC using Trino's Postgresql Connector.
- Gsheets: A unconventional but popular database connector. This example highlights Trino's ability to translate syntax to action, mapping SQL queries to cells on google sheets. Uses the Trino gsheets connector (Does not work on its own, requires a [Google API Account](https://support.google.com/googleapi/answer/6158841?sjid=1850631671323047225-NA))

To see how these connectors are configured for Kubernetes, refer to:
```
helm/templates/sample-connectors.yaml
```