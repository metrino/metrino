---
outline: [2, 3]
---

# Setting up Metabase

Once Metrino is [deployed](./deployment.md), there are a few things to set up in Metabase itself before anyone can use it. You'll make the first admin account, connect Metabase to Trino, give Metrino an API key, and then add the people who will use it. All of this happens in your browser, except for one command to store the API key.

If you haven't used Metabase as an admin before, [Metabase's docs](https://www.metabase.com/docs/latest/) explain everything on this page in more detail. Most of what follows happens in Metabase's **Admin** settings, which you can open from the grid icon in the top right corner.

In the commands below, replace anything in angle brackets, like `<namespace>`, with your own value. If you used the deploy template, `<namespace>` and `<app-name>` are the `namespace` and `app` at the top of your `justfile`.

## Create the first admin account

Open your Metabase address (the `ingress.host` you chose, like `https://metabase.example.org`) in your browser. The first time it opens, Metabase shows a setup page that walks you through creating your account. That first account is an admin, so it can change every setting. [Metabase's setup guide](https://www.metabase.com/docs/latest/getting-started/setting-up-metabase) goes through each step.

A few things to keep in mind:

- **Do this right away.** Until someone finishes the setup page, anyone who can open your Metabase address can make the admin account, and whoever finishes first gets it. If the address doesn't open yet, its DNS record probably isn't pointing at your cluster yet ([Install the chart](./deployment.md#install-the-chart) explains what it needs).
- **Make sure it opens with `https://`.** Metrino doesn't make HTTPS certificates itself; your cluster's ingress controller provides them, and Google sign-in only works over HTTPS. If your address only opens with `http://`, ask whoever manages your cluster how they set up HTTPS for apps.
- **Use your work email,** the one you sign in to Google with. Metrino tells Trino who is running each query by their Metabase email, and if you turn on [Google sign-in](#turn-on-google-sign-in) later, your account will match your Google account.
- **Skip adding data on the setup page.** When it asks you to add your data, choose to add it later. You'll connect Trino in the next step, and it needs a few settings the setup page doesn't show.

If you open your Metabase address and it asks you to sign in instead of showing the setup page, someone else may have gotten to it first. That's unlikely, but if it happens, uninstall Metrino and delete Metabase's database so that it starts fresh:

```bash
helm uninstall <app-name> -n <namespace>
kubectl delete pvc -n <namespace> -l app.kubernetes.io/instance=<app-name>
```

Then deploy again (run the **Deploy** workflow, or the `helm install` command from [Install the chart](./deployment.md#install-the-chart)) and go straight to the setup page. The passwords and certificate you made during the install are kept, so you don't need to make them again.

## Connect Metabase to Trino

Metabase gets all of its data through Trino. Each Metabase connection (Metabase calls them "databases") reads one Trino catalog, which is one of the data sources you listed under `trino.catalogs` in your values file. Trino also comes with two test catalogs, `tpch` and `tpcds`, full of generated sample data, so you can try things out before connecting your own data.

Metabase doesn't talk to Trino directly. Instead, it goes through a small reverse proxy that runs next to Metabase, which looks up who is running each query and tells Trino. That's how Trino knows which data to show each person. If a connection skips the proxy and points straight at Trino, every query on it gets denied.

To add a connection, go to **Admin** > **Databases** > **Add a database**, and choose **Starburst** as the database type. Starburst is a company that builds on Trino, and its connector works with Trino too. Then fill in:

| Setting | Value |
|---|---|
| Display name | Whatever you'd like people to see, like `Sample data` |
| Host | `127.0.0.1` |
| Port | `9090` (or your `metabase.reverseProxyPort`, if you changed it) |
| Catalog | The catalog's name, like `tpch` |
| Username | `trino` |
| Password | Leave this empty |
| Use a secure connection (SSL) | Off |
| Optimized prepared statements | On |

Here's why a few of those are the way they are:

- **Host and port** point at the reverse proxy, not at Trino. Use `127.0.0.1` rather than `localhost`, since the proxy only listens on that address.
- **Username and password:** Metabase uses the `trino` user to look at which tables and columns exist, and the proxy signs in to Trino for it, so Metabase doesn't need a password. The connection stays inside Metabase's pod, which is why SSL can be off.
- **Optimized prepared statements** has to be on, or any question with a filter will fail. With it off, Trino's [JDBC driver](https://trino.io/docs/current/client/jdbc.html) sends those questions in two parts, and only the first part says who is asking. With it on, they go as one.

Click **Save**, and Metabase will start reading the catalog's tables. Repeat this for each catalog you want in Metabase. [Metabase's Starburst guide](https://www.metabase.com/docs/latest/databases/connections/starburst) describes the rest of the settings, which you can leave as they are.

## Create the Metabase API key

Metrino needs a Metabase [API key](https://www.metabase.com/docs/latest/people-and-groups/api-keys) to look up who ran each query and which groups each person is in. Until you add one, every query through Metabase fails, and nobody is in any group.

To make one, go to **Admin** > **Settings** > **Authentication**, scroll down to **API Keys**, and click **Manage** > **Create API Key**. Give it a name like `Metrino`, and choose the **Administrators** group. Metabase only shows you the key once, so copy it before closing the window.

Then store the key in your cluster. If you used the [deploy template](./deployment.md#using-the-deploy-template-recommended), run this from your repo and paste the key when it asks (it won't show what you paste):

```bash
just rotate-api-key
```

Otherwise, you can run these two commands, pasting the key after the first one. Reading it this way keeps the key out of your shell history:

```bash
read -rs METABASE_API_KEY
printf '%s' "$METABASE_API_KEY" | kubectl create secret generic metabase-api-key -n <namespace> \
  --from-file=api-key=/dev/stdin --dry-run=client -o yaml | kubectl apply -f -
unset METABASE_API_KEY
```

Metrino will pick up the key within about a minute, without needing a restart.

### Rotating the API key

To replace the key, for example if it might have leaked, create a new one the same way, store it with the same command, and then delete the old key in Metabase.

## Turn on Google sign-in

Metabase can let people sign in with their Google accounts instead of a separate Metabase password. It's optional, but it means one less password for everyone, and it makes sure each person's Metabase email is the same as their Google email. [Metabase's guide to Google sign-in](https://www.metabase.com/docs/latest/people-and-groups/google-sign-in) has the full details.

First, you will need a Google OAuth client, which is how Google knows which app people are signing in to. You can create one in the Google Cloud console by following [Google's guide](https://support.google.com/cloud/answer/15549257). If you haven't used Google Cloud's sign-in features before, it will first ask you to register your app, which includes choosing who can sign in. If your organization uses Google Workspace, you can limit sign-in to your organization's accounts there ([Google's guide to the audience setting](https://support.google.com/cloud/answer/15549945)). Otherwise, Google starts your app in testing mode, where only the test users you list on the same page can sign in. Add your people as test users, or publish the app when you're ready for everyone.

When creating the client:

- Choose **Web application** as the application type.
- Under **Authorized JavaScript origins**, add your Metabase address, like `https://metabase.example.org`.
- Leave **Authorized redirect URIs** empty. Metabase doesn't need one.

Metabase only needs the client ID, which ends in `.apps.googleusercontent.com`. Google also gives you a client secret, which Metabase doesn't use. If you plan to turn on the [web panel](./web-panel.md), it can use this same client, and it does need the secret, so it's worth saving it somewhere safe now (Google only shows it once).

Then, in Metabase, go to **Admin** > **Settings** > **Authentication**, click **Set up** on **Sign in with Google**, and paste the client ID.

The same page has a **Domain** field. If you fill it in with your organization's email domain, like `example.org`, anyone with an email at that domain can make their own Metabase account just by signing in with Google. If you leave it empty, only people you've added yourself can sign in. Metabase's free edition takes one domain.

## Add people and groups

In Metrino, what each person can see depends on their Metabase groups. Your access rules (`rules/rules.rego` in the deploy template) say which groups can read which data, and Metrino copies each person's groups to Trino about every 30 seconds.

**Create your groups first.** Go to **Admin** > **People** > **Groups** and click **Add a group** for each group your access rules name. The names have to match the rules exactly, including capital letters and spaces. A group the rules don't name can't read any data, so a typo hides data rather than showing too much. The **Administrators** group is already there, and it can read everything.

**Then add people.** Go to **Admin** > **People** and click **Invite someone**. Use the email they sign in with, which is their Google email if you turned on Google sign-in. If you filled in the **Domain** field, people can also make their own accounts by signing in.

**Put each person in a group.** Click into a group and use **Add members**, or pick their groups from the list in **Admin** > **People**. New accounts start out only in **All Users**, a group every Metabase account is in. Metrino doesn't pass All Users on to Trino, so someone who isn't in any other group can sign in but won't see any data. That way, nobody sees anything until you've decided what they should see.

If someone leaves, open the menu next to their name in **Admin** > **People** and choose **Deactivate**. Their queries stop working right away. [Metabase's guide to managing people](https://www.metabase.com/docs/latest/people-and-groups/managing) covers the rest, like resetting passwords and reactivating accounts.

## Check that it works

Sign in as someone in one of your groups (or ask them to), open a table they should be able to read, and make sure it loads.

You can also look at the logs to see what Metrino is doing. The commands below use `kubectl`, but you can also read the same logs in your cloud provider's console or another tool from [Looking inside your cluster](./cluster-tools.md#looking-inside-your-cluster). Each query through the reverse proxy logs a line like `Metabase user 7 is alice@example.org`:

```bash
kubectl logs deploy/metabase-deployment -c trino-reverse-proxy -n <namespace>
```

And each time the groups change, Metrino logs how many people are in each one, like `metabase-sync: wrote /groups/group.txt (Administrators: 1, Analysts: 3)`:

```bash
kubectl logs deploy/<app-name>-trino-coordinator -c metabase-sync -n <namespace>
```

If a query fails with an error about prepared statements, check that **Optimized prepared statements** is on for that connection. If everyone's queries fail, check that the [API key](#create-the-metabase-api-key) is stored.
