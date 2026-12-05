# Docs: how Metrino's security works and how to change it

## Why

The Security pages (`security.md`, `opa.md`) are headings only, and `administration.md` is empty. Admins need to
know where each kind of access is decided and how to change it, without reading the chart or the Rego policy.

## Decisions (the user's)

1. **Trino is the primary place security rules are enforced.** Metabase is where people get accounts and are put
   in groups.
2. **Table and column rules per group** are changed in the Rego rules file, committed to GitHub, and put live by
   running the Deploy workflow.
3. **Broader access,** like who sees a data source or a dashboard, is set in Metabase's admin settings. Tightening
   Metabase's data permissions to match the rules is optional: it keeps people from seeing databases whose data
   Trino won't give them.
4. **The web panel,** if turned on, lets admins check that the rules work as expected.
5. **Not much detail:** link to Trino, Metabase, OPA and oauth2-proxy's docs instead of explaining them.
6. **Row-level rules:** docs only, brief, and marked untested. Trino's OPA integration can filter rows
   (`opa.policy.row-filters-uri` and a `rowFilters` rule, per Trino's OPA docs), but Metrino doesn't set it, so
   adding it would need that setting in the chart plus a rule. Link Trino's example.

## Design (my calls, from the conversation)

Same voice and audience as the deployment pages; written fresh, README only as a fact source.

### Security Overview (`docs/security.md`)

How the layers fit together, one short section each, in the order a query meets them:

- **Who you are:** Metabase accounts, signed in with Google or a password ([Setting up Metabase](./metabase-setup.md)).
  The web panel's own Google sign-in goes through oauth2-proxy (link).
- **Your groups:** Metabase groups, copied to Trino about every 30 seconds; All Users isn't copied.
- **What data you can read (the main control):** every query reaches Trino through the reverse proxy, which tells
  Trino who is asking; Trino asks OPA, which applies Metrino's policy and your rules file. Administrators read
  everything; anything the rules don't name, only Administrators read; hidden columns come back empty. Trino also
  refuses all writes. Links: Trino's OPA access control, OPA.
- **What you see in Metabase:** Metabase's data permissions (which databases a group can browse or query) and
  collection permissions (which dashboards and questions it can see). Optional, but matching them to the rules
  avoids tables that only show errors. Links: Metabase's data and collection permissions docs.
- **Checking it:** the web panel's admin page, "Who can read what", shows each group's access per table and warns
  about Metabase connections that skip the proxy.
- **Between the parts:** Trino requires passwords and HTTPS from everything that connects; Trino isn't reachable
  from outside the cluster. One or two sentences, no setup detail.

### Open Policy Agent (`docs/opa.md`)

The rules file and how to change it:

- What OPA and Rego are, in two sentences, with links (OPA docs, Rego).
- The rules format, from `rules/rules.rego`'s own comment: keys from catalog down to column, the groups that may
  read each, most specific key wins, a column with `[]` is hidden from everyone but Administrators. One short
  example.
- Tests: `rules_test.rego` states what the rules promise; a change that lets a group see more should change a
  test; `just test` runs them, and the check workflow runs them on every push.
- Making a change live: edit, test, commit and push (or a pull request), then run the **Deploy** workflow. OPA
  picks up the new rules within about a minute, without a restart. Manual installs: the `helm upgrade` with
  `--set-file accessPolicy.rules=...`.
- **Row-level rules (not built in):** brief, marked as untested. What a row filter is; that Trino's OPA plugin
  supports them through `opa.policy.row-filters-uri`; that Metrino doesn't set it, so it would need adding to the
  chart's Trino settings plus a `rowFilters` rule in the rules file; that a filter can use `current_user`, which
  is the person's Metabase email. Link Trino's row filtering section.

### No Administration page (decided after review of this design)

A separate Administration page would only repeat the other pages, so the Security Overview ends with a
"Common changes" table instead: each task in a line, linking to where it's explained. `administration.md` is
left as it is, for later day-to-day upkeep that isn't about security.

## Non-goals

- Changing the chart or the policy, including turning on row filters.
- Step-by-step guides to Metabase's permission screens.
- Documenting Prometheus or the web panel's other pages.

## Left to the builder

- Every link checked to return 200; Metabase permission names checked against Metabase's docs (including what
  the free edition has).
- Wording; the user sees it before anything is committed.
