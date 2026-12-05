---
outline: [2, 3]
---

# Open Policy Agent

Metrino uses [Open Policy Agent (OPA)](https://www.openpolicyagent.org/docs) to decide what each person can read. OPA runs next to Trino, and Trino asks it about every table and column in every query (see the [Security Overview](./security.md) for how the pieces fit together). OPA's decisions are written in a language called [Rego](https://www.openpolicyagent.org/docs/policy-language).

You don't need to learn much Rego to use Metrino. Metrino comes with its own access policy, which does the hard work, and you only write a short **rules file** that lists which groups can read what. In the [deploy template](./deployment.md#using-the-deploy-template-recommended), it's `rules/rules.rego`.

## The rules file

The rules file is a list of names, each with the Metabase groups that can read it. A name can be a whole catalog (one of your data sources), a schema, a table or a single column, written with dots between the parts, like `catalog.schema.table.column`:

```rego
package trino

rules := {
	"my_database": ["Analysts"],
	"my_database.public.people.email": [],
	"my_database.public.orders": ["Analysts", "Sales"],
}
```

This lets the Analysts group read everything in the `my_database` catalog, except the `email` column of the `people` table, which nobody but Administrators can see. It also lets the Sales group read the `orders` table, and nothing else.

A few things to know about how the rules work:

- **The most specific name wins.** A column's own entry counts over its table's, a table's over its schema's, and a schema's over its catalog's. A more specific entry replaces the broader one rather than adding to it: that's why the `email` column above is hidden even though Analysts can read the rest of `my_database`, and why the `orders` entry has to list Analysts again.
- **Anything the rules don't mention, only Administrators can read.** So nobody else can read a new data source's data until you add it to the rules, though they may still see its name and its tables' names.
- **Group names have to match Metabase's exactly,** including capital letters and spaces. A misspelled group just can't read anything.
- **Being in any one of the listed groups is enough.**
- **A hidden column comes back empty** (`NULL`), and to read a column, a group also needs to be able to read its table.

The comment at the top of the deploy template's `rules/rules.rego` has the full details.

## Testing the rules

Next to the rules file is `rules/rules_test.rego`, a set of tests that say what your rules promise, like "Analysts can read orders" or "nobody but Administrators sees emails". Here's what tests for the example above could look like:

```rego
test_analysts_read_orders if {
	can_select(analyst, table("my_database", "public", "orders"))
}

test_analysts_dont_see_emails if {
	hidden(analyst, column("my_database", "public", "people", "email", "varchar"))
}
```

Whenever you change the rules, update the tests to match. If a change lets a group see more, it should change a test too, so that whoever reviews the change can see exactly what it does. You can run the tests with `just test` in your repo, and GitHub runs them for you each time you push. (These tests come with the deploy template. With a manual installation, you can run your own with [`opa test`](https://www.openpolicyagent.org/docs/policy-testing).) [OPA's guide to testing](https://www.openpolicyagent.org/docs/policy-testing) explains how tests work in more detail.

## Changing the rules

With the deploy template, changing who can read what works like any other change to your repo:

1. Edit `rules/rules.rego`, and update `rules/rules_test.rego` to match.
2. Run `just test` to check them.
3. Commit and push your change (or open a pull request, if someone else should review it first).
4. Once your change is on your `main` branch and GitHub's checks have passed, run the **Deploy** workflow from your repo's **Actions** tab, on `main`. The Deploy workflow doesn't run the tests itself, and it deploys whichever branch you pick, so this is what makes sure only tested, reviewed rules go live.

Once it's deployed, OPA picks up the new rules within about a minute, without restarting anything.

If you installed Metrino [manually](./deployment.md#manual-installation), pass your rules file to `helm upgrade` with `--set-file`. Include `--version` with the Metrino version you're running now, or Helm will also upgrade Metrino to the newest version:

```bash
helm upgrade <app-name> oci://ghcr.io/metrino/metrino/charts/metrino --version <version> -n <namespace> \
  -f values.yaml --set-file accessPolicy.rules=rules.rego
```

If you ever leave out `--set-file`, the rules are removed, and only Administrators can read anything until you run it again with them.

## Row-level rules

Metrino's rules work down to tables and columns, but not rows. If you need different people to see different rows of the same table, like each person seeing only their own team's records, Trino and OPA can do that, but Metrino doesn't turn it on, and we haven't tested it.

Trino can ask OPA for [row filters](https://trino.io/docs/current/security/opa-access-control.html#row-filtering), which are conditions it adds to a query, like an extra `WHERE` clause. Adding them to Metrino would take two things:

- Trino has to be told where to ask for row filters, with the `opa.policy.row-filters-uri` setting. Metrino doesn't set it, so it would need to be added to the chart's Trino settings.
- A `rowFilters` rule in your rules file that returns the conditions for each table. Trino's docs have an example. A condition can use `current_user`, which in Metrino is the person's Metabase email.
