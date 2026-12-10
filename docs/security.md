---
outline: [2, 3]
---

# Security Overview

Metrino's main job is making sure each person only sees the data they're allowed to see. This page explains how that works, which parts decide what, and where you go to change each one.

The short version: **Trino is where data access is enforced, and Metabase is where people and their groups are managed.** Every query, from any dashboard, question or SQL editor, runs in Trino as the person who asked for it, and Trino checks each one against your access rules before returning any data. Metabase decides who has an account and which groups they're in, and Trino uses those groups to decide what each person can read.

## Who you are

Everyone who uses Metrino has a Metabase account, which they sign in to with a password or, if you've turned it on, their Google account. Admins create these accounts and can deactivate them in Metabase ([Setting up Metabase](./metabase-setup.md) explains how).

If you've turned on the [web panel](./web-panel.md), people sign in to it with Google too, through [OAuth2 Proxy](https://oauth2-proxy.github.io/oauth2-proxy/). The web panel only lets in people whose Google email matches an active Metabase account in at least one group besides All Users.

If you've turned on [direct access](./direct-access.md), people can also sign in to Trino itself with Google. Trino knows them by their Google email, so they're in the same groups as the Metabase account with that email.

## Your groups

Each person's role comes from their Metabase groups, like Analysts or Administrators. Metrino copies every group (except All Users, which everyone is in) from Metabase to Trino about every 30 seconds. So when you add someone to a group, or take them out of one, their access changes within a minute, and deactivating someone in Metabase stops their queries right away.

## What data you can read

This is the main control, and it's enforced in Trino, so it applies the same way no matter how someone asks for the data.

When someone runs a query in Metabase, it goes through a small reverse proxy that looks up who is running it and tells Trino. Trino then asks [Open Policy Agent (OPA)](https://www.openpolicyagent.org/docs) whether that person can read each table and column in the query, using [Trino's OPA integration](https://trino.io/docs/current/security/opa-access-control.html). With [direct access](./direct-access.md), people's queries go straight to Trino instead, but Trino asks OPA about them the same way. OPA answers using Metrino's access policy together with your rules file, which says which groups can read what. In short:

- **Administrators can read everything.**
- **Everyone else can read only what your rules file allows** for one of their groups. Anything the rules don't mention, only Administrators can read.
- **Hidden columns come back empty.** If a group can read a table but not one of its columns, that column shows up as empty (`NULL`) for them.
- **Nobody can change data through Metrino.** Trino refuses any query that would write to a data source, whatever the rules say.

The rules file is where you'll make most access changes. [Open Policy Agent](./opa.md) explains how to read and change it.

## What you see in Metabase

Metabase has its own [permissions](https://www.metabase.com/docs/latest/permissions/introduction), which control what people see in Metabase itself, like which databases they can build questions on and which dashboards they can open. These don't decide what data someone can read (Trino does that), but they're the right place for broader decisions, like which teams see which dashboards.

- **[Data permissions](https://www.metabase.com/docs/latest/permissions/data)** decide which databases each group can ask new questions of. In Metabase's free edition, this is the **Create queries** setting. You'll find it under **Admin** > **Permissions**.
- **[Collection permissions](https://www.metabase.com/docs/latest/permissions/collections)** decide which collections, and so which dashboards and saved questions, each group can see or edit.

By default, Metabase lets everyone see every database you add. That's not a leak, since Trino still won't return data a group isn't allowed to read, but people will see tables that only give them errors. If you'd like to avoid that, you can set Metabase's permissions to match your rules: for example, set **Create queries** to **No** for the All Users group, and then allow each group only the databases your rules let it read. Like Trino, Metabase gives each person the most access any of their groups has.

## Checking it

If you've turned on the [web panel](./web-panel.md), its admin page, **Who can read what**, shows each group's access to every table Metabase knows about through the reverse proxy, including which columns are hidden. Only Administrators can open it. It asks OPA the same questions Trino does, so it shows what your rules allow, as of Metabase's last scan of your data sources. It also warns you about any Metabase connection that skips the reverse proxy, since Trino can't tell who is running queries on those.

You can also check by signing in as someone in a group, or asking them to, and opening a table they should (or shouldn't) be able to read.

## Keep in mind

A few things in Metabase can share data in ways Trino can't check, because Trino only sees who ran the query, not who ends up looking at the results:

- **Dashboard subscriptions and alerts** email results to everyone on the list, using what [the person who set them up can see](https://www.metabase.com/docs/latest/permissions/notifications), not what each recipient can see. Only add people who are allowed to see that data.
- **Result caching** saves a query's results and shows them to the next person who runs the same query, even if they're in a different group. Metabase's [caching](https://www.metabase.com/docs/latest/configuring-metabase/caching) is off by default, under **Admin** > **Performance**, and it should stay off.
- **Anyone who can manage your cluster or your deploy repo** can change who sees what, so keep that list of people short.

## Between Metrino's parts

Trino requires a password from everything that connects to it, and only accepts them over HTTPS. These are set up for you when you [deploy Metrino](./deployment.md), and you don't need to change them.

Unless you turn on [direct access](./direct-access.md), Trino also has no web address outside your cluster, so people reach their data through Metabase. With direct access, people can sign in to Trino at its own address with Google, and Metabase's and Prometheus's passwords work there too. Only Metabase's account can run queries as someone else, so signing in doesn't let anyone pretend to be another person.

## Common changes

| To... | Go to |
|---|---|
| Add a person, or put them in a different group | [Add people and groups](./metabase-setup.md#add-people-and-groups) |
| Remove someone's access | Deactivate them in Metabase ([Add people and groups](./metabase-setup.md#add-people-and-groups)) |
| Change which tables or columns a group can read | [Changing the rules](./opa.md#changing-the-rules) |
| Change which dashboards or databases a group sees in Metabase | [What you see in Metabase](#what-you-see-in-metabase) |
| Check that the rules work as expected | [Checking it](#checking-it) |
| Let people query Trino from their own SQL tools | [Direct Access to Trino](./direct-access.md) |
