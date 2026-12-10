# AI and LLM

Metrino works with AI clients through the **Metabase MCP server**, which is built into Metabase. A person connects an AI client, such as Claude Code, to Metabase and asks questions of their data in plain language. This page explains what AI use means for your data and lists what to decide before you turn it on. The setup steps are in [Metabase MCP server](./mcp).

The rest of Metrino does not use AI. A person writes and tests the access rules.

## How it fits together

The MCP server runs inside Metabase. Every request runs as the person who is signed in, so Metabase permissions and the OPA access rules decide which data comes back. Turning the server on does not give anyone more access than they already have.

## What goes where

| Data | Where it goes |
|---|---|
| The person's question | The person's AI client and its provider |
| Table and column names | The AI client |
| Query result rows | The AI client |
| Student records that appear in answers | The AI client |
| Credentials | The client holds an OAuth token. Passwords are not shared |

"AI client" means the application the person uses, such as Claude Code, together with the provider it sends text to. Treat that provider as a recipient of any data the client reads.

## Before you turn it on

1. **Decide who may use it.** Each person gets only the data they can already see. Do not enable the server as a way of giving someone more access.
2. **Review the provider's terms.** For each AI client, check that the terms allow education records, that your organization remains the owner of the data, that your data is not used for training, and where logs are stored and for how long. FERPA expects each school or district to make this decision itself.
3. **Record the decision.** Write down the date, the provider, the version of the terms and who approved it.
4. **Tell people what not to type.** Questions, and any names inside them, are sent to the provider.
5. **Test each role.** Ask the same question as an Administrator, an Analyst and a Teacher, and confirm that the answers differ the way the access rules say they should.

## Turning it off

| To remove | What to do |
|---|---|
| The MCP server for everyone | An administrator turns it off in Metabase's admin settings. This disconnects every client |
| One person's access | Deactivate them in Metabase, or have them remove the connector. Their token stops working when their Metabase access does |

## Audit

The MCP server's calls appear in Metabase's own logs. Choose a retention period that matches your records policy, because the text of a question may contain personal information.
