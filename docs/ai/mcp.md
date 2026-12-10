# Metabase's MCP server

The Model Context Protocol (MCP) lets an AI client, such as Claude Code, call tools on another system. Metabase
has an MCP server built in, so a person can ask an AI client questions about the data in Metabase. This page
explains what the server offers, how to turn it on and connect to it, and what to watch for. For what to decide
before you allow it, see [AI and LLM](./).

## What it offers

The server runs inside Metabase, at `https://<metabase-host>/api/metabase-mcp`. A connected AI client can search
content, browse tables, read the glossary, run structured and SQL queries, draw charts, and create or edit
questions and dashboards.

Every call runs as the signed-in Metabase user, so Metabase permissions apply. The queries reach Trino through
the reverse proxy as that user, so OPA applies as well. The server cannot read anything the person could not
read in Metabase.

## Turning it on

An Administrator turns it on in Metabase's admin settings, on the MCP page under the AI section. The exact
location depends on the Metabase version. The server is off until someone does this, and turning it off again
disconnects every client.

## Connecting

With Claude Code:

```bash
claude mcp add --transport http --scope user metabase https://<metabase-host>/api/metabase-mcp
```

Then start `claude`, run `/mcp`, choose `metabase` and sign in. Metabase asks the person to approve the
permissions the client requests. If the Google account is an Administrator, the client acts as that
administrator.

To check the connection later, run `claude mcp list`. If a tool fails with an authorization error, a permission
was probably left out on the consent screen. Re-authenticate from `/mcp`.

## Practical advice

- **Use a normal account for everyday questions.** An administrator's connection can read every table in the
  catalog, and the results go to the AI client. Keep the administrator sign-in for administration.
- **Test each role.** Sign in as an Analyst and as a Teacher and ask the same question. The answers should
  differ exactly as the access rules say. The structured-query tools may work for roles that cannot run raw
  SQL, so test this on your Metabase version.
- **Remember where the results go.** The model reads the rows. See [AI and LLM](./) for what to review before
  you allow that.

## What it does not know

Metabase's server knows Metabase and nothing else. It cannot see the following:

| What | Where it lives |
|---|---|
| Which group may read which table or column | The OPA rules (`opa/rules.rego`) |
| Whether the group sync is current or failing | The sync's status file in the web pod |
| Which Trino catalogs exist, and which Metabase connections bypass the proxy | Trino and the schema file |
| Chart settings, image versions and ingress hosts | The Helm values |

Administrators can see the first three on the admin page of the Metrino web site.
